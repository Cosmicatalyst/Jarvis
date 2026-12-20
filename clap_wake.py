#!/home/cosmic/jarvis/venv/bin/python
"""
J.A.R.V.I.S. Unified Wake Daemon (Arch Linux / PipeWire — Hyprland & KDE Plasma)
1. Double-Clap Wake ("clap-clap!") -> hands-free voice listening
2. Custom Movie Wake-Up Call Phrase (e.g. "Daddy's home" -> "Welcome home, sir." + Mark VII Fullscreen HUD!)
   - Hot-reloads JARVIS_WAKE_PHRASE & JARVIS_WAKE_PHRASE_ENABLED live from ~/jarvis/.env!
   - Smart local VAD gate (zero idle network calls; only transcribes short 0.35s-3.0s speech bursts)
   - Fuzzy phrase matching ("daddy's home", "daddys home", "daddy is home") via free Google Speech / Groq Whisper
   - Auto-pauses whenever mic is muted, Jarvis is speaking, or Voxa is recording!

Usage:
  clap_wake.py            # run daemon in foreground
  clap_wake.py --start    # launch daemon in background
  clap_wake.py --stop     # stop daemon
  clap_wake.py --toggle   # toggle daemon ON/OFF
"""
import array
import difflib
import io
import math
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import wave
from pathlib import Path
from dotenv import dotenv_values

BASE_DIR = Path(__file__).resolve().parent
ENV_FILE = BASE_DIR / ".env"

PID_FILE = Path(tempfile.gettempdir()) / "jarvis_clap_wake.pid"
CHIME_WAV = Path(tempfile.gettempdir()) / "jarvis_wake_chime.wav"
LOG_PATH = Path(tempfile.gettempdir()) / "jarvis_clap.log"
JARVIS_PY = BASE_DIR / "jarvis.py"
VOXA_PID_FILES = (
    Path(tempfile.gettempdir()) / "jarvis_voxa.pid",
    Path(tempfile.gettempdir()) / "voxa_rec.pid",
    Path(tempfile.gettempdir()) / "jarvis_listening.lock",
)


def read_live_config() -> dict:
    vals = dotenv_values(ENV_FILE) if ENV_FILE.exists() else {}
    return {
        "sensitivity": float((vals.get("JARVIS_CLAP_SENSITIVITY") or "1.0").strip()),
        "clap_mode": (vals.get("JARVIS_CLAP_MODE") or "listen").strip().lower(),
        "wake_enabled": (vals.get("JARVIS_WAKE_PHRASE_ENABLED") or "1").strip() == "1",
        "wake_phrase": (vals.get("JARVIS_WAKE_PHRASE") or "daddy's home").strip(),
        "groq_key": (vals.get("GROQ_API_KEY") or "").strip(),
    }


def _norm_phrase(text: str) -> str:
    s = text.lower().replace("’", "'")
    s = re.sub(r"'s\b", "s", s)
    s = re.sub(r"[^a-z0-9\s]", " ", s)
    return re.sub(r"\s+", " ", s).strip()


def phrase_matches(spoken: str, target: str) -> bool:
    sp = _norm_phrase(spoken)
    tg = _norm_phrase(target)
    if not sp or not tg:
        return False
    if tg in sp:
        return True
    # Also allow "daddy is home" <-> "daddys home"
    sp_alt = sp.replace(" is ", "s ")
    tg_alt = tg.replace(" is ", "s ")
    if tg_alt in sp_alt:
        return True
    if difflib.SequenceMatcher(None, sp, tg).ratio() >= 0.72:
        return True
    # Sliding word window match in case user said extra words around the wake phrase
    sp_words = sp.split()
    tg_words = tg.split()
    if len(sp_words) >= len(tg_words) and len(tg_words) >= 1:
        wlen = len(tg_words)
        for i in range(len(sp_words) - wlen + 1):
            window = " ".join(sp_words[i : i + wlen])
            if difflib.SequenceMatcher(None, window, tg).ratio() >= 0.76:
                return True
    return False


def ensure_wake_chime() -> Path:
    """Synthesizes a crisp 0.15s futuristic two-note Jarvis wake chime WAV."""
    if CHIME_WAV.exists() and CHIME_WAV.stat().st_size > 1000:
        return CHIME_WAV
    sr = 22050
    dur = 0.15
    n = int(sr * dur)
    samples = array.array("h")
    for i in range(n):
        t = i / sr
        freq = 660.0 if t < 0.065 else 990.0
        env = math.sin(math.pi * min(1.0, t / dur)) * math.exp(-t * 10.0)
        val = 0.36 * env * (math.sin(2 * math.pi * freq * t) + 0.35 * math.sin(4 * math.pi * freq * t))
        samples.append(int(max(-32767, min(32767, val * 32767))))
    with wave.open(str(CHIME_WAV), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(samples.tobytes())
    return CHIME_WAV


def play_chime() -> None:
    wav = ensure_wake_chime()
    if shutil.which("pw-play"):
        subprocess.Popen(["pw-play", str(wav)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    elif shutil.which("aplay"):
        subprocess.Popen(["aplay", "-q", str(wav)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


def is_daemon_running() -> int | None:
    if not PID_FILE.exists():
        return None
    try:
        pid = int(PID_FILE.read_text().strip())
        os.kill(pid, 0)
        return pid
    except Exception:
        return None


def stop_daemon() -> bool:
    pid = is_daemon_running()
    if pid:
        try:
            os.kill(pid, signal.SIGTERM)
        except Exception:
            pass
        PID_FILE.unlink(missing_ok=True)
        return True
    return False


def start_daemon_bg() -> None:
    if is_daemon_running():
        return
    subprocess.Popen(
        [sys.executable, str(Path(__file__).resolve())],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def is_audio_busy() -> bool:
    """Pause wake detection while mic is muted, Jarvis is speaking, or Voxa/Jarvis is actively recording."""
    for p in VOXA_PID_FILES:
        if p.exists():
            return True
    if shutil.which("wpctl"):
        vol = subprocess.getoutput("wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null")
        if "MUTED" in vol.upper():
            return True
    res = subprocess.run(["pgrep", "-f", "mpv.*jarvis_speech"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return res.returncode == 0


def trigger_clap_wake(clap_mode: str) -> None:
    play_chime()
    if clap_mode == "input" and shutil.which("qs"):
        subprocess.Popen(["qs", "ipc", "call", "jarvis", "openInput"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    else:
        subprocess.Popen(
            [sys.executable, str(JARVIS_PY), "--listen-auto"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )


WAKE_EASTER_EGGS = (
    "house party protocol",
    "clean slate protocol",
    "i am iron man",
    "suit up",
    "go dark",
    "barn door protocol",
    "jarvis you up",
    "drop the beat",
    "run diagnostics",
)


def trigger_phrase_wake(egg_cmd: str = "") -> None:
    play_chime()
    arg = f"--wake-egg:{egg_cmd}" if egg_cmd else "--wake-triggered"
    subprocess.Popen(
        [sys.executable, str(JARVIS_PY), arg],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def _check_utterance_async(pcm_bytes: bytes, target_phrase: str, groq_key: str, on_match) -> None:
    """Runs fast STT on a short 0.4s-3.0s speech burst in a background thread (zero blocking!)."""
    try:
        buf = io.BytesIO()
        with wave.open(buf, "wb") as wf:
            wf.setnchannels(1)
            wf.setsampwidth(2)
            wf.setframerate(16000)
            wf.writeframes(pcm_bytes)
        wav_bytes = buf.getvalue()

        transcript = ""
        if groq_key:
            try:
                from openai import OpenAI
                c = OpenAI(base_url="https://api.groq.com/openai/v1", api_key=groq_key, timeout=5.0, max_retries=0)
                f = io.BytesIO(wav_bytes)
                f.name = "wake.wav"
                res = c.audio.transcriptions.create(model="whisper-large-v3-turbo", file=f, response_format="text")
                transcript = res.strip() if isinstance(res, str) else getattr(res, "text", "").strip()
            except Exception:
                transcript = ""

        if not transcript:
            import speech_recognition as sr
            rec = sr.Recognizer()
            with sr.AudioFile(io.BytesIO(wav_bytes)) as src:
                audio = rec.record(src)
            transcript = rec.recognize_google(audio).strip()

        if transcript:
            try:
                with open(LOG_PATH, "a", encoding="utf-8") as lf:
                    lf.write(f"[{time.strftime('%H:%M:%S')}] heard={transcript!r} target={target_phrase!r}\n")
            except Exception:
                pass
            if phrase_matches(transcript, target_phrase):
                on_match("")
                return
            for egg in WAKE_EASTER_EGGS:
                if phrase_matches(transcript, egg):
                    on_match(egg)
                    return
    except Exception:
        pass


def run_daemon() -> None:
    old = is_daemon_running()
    if old and old != os.getpid():
        try:
            os.kill(old, signal.SIGTERM)
        except Exception:
            pass
    PID_FILE.write_text(str(os.getpid()))
    ensure_wake_chime()

    def _cleanup(*_args):
        PID_FILE.unlink(missing_ok=True)
        sys.exit(0)

    signal.signal(signal.SIGTERM, _cleanup)
    signal.signal(signal.SIGINT, _cleanup)

    chunk_samples = 320  # 20ms frame at 16kHz
    chunk_bytes = chunk_samples * 2
    cooldown_state = {"until": 0.0, "busy_stt": False}

    while True:
        cmd = (
            [
                "pw-record",
                "--raw",
                "--latency=20ms",
                "--format=s16",
                "--rate=16000",
                "--channels=1",
                "--properties=application.name=JarvisWakeDaemon",
                "-",
            ]
            if shutil.which("pw-record")
            else ["arecord", "-q", "-t", "raw", "-f", "S16_LE", "-r", "16000", "-c", "1"]
        )
        proc = None
        try:
            proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            assert proc.stdout is not None

            cfg = read_live_config()
            cfg_check_at = time.monotonic() + 2.5

            noise_floor = 200.0
            recent_rms = [200.0, 200.0, 200.0, 200.0]
            in_spike = False
            spike_start = 0.0
            spike_peak_rms = 0.0
            spike_peak_amp = 0
            last_clap_time = 0.0
            busy_check_at = 0.0
            audio_busy = False

            # Wake-phrase VAD speech buffer
            pre_ring: list[bytes] = []  # last 160ms pre-roll
            speech_buf: list[bytes] = []
            in_speech = False
            speech_silence_frames = 0

            while True:
                buf = proc.stdout.read(chunk_bytes)
                if not buf or len(buf) < chunk_bytes:
                    break

                now = time.monotonic()
                if now >= cfg_check_at:
                    cfg = read_live_config()
                    cfg_check_at = now + 2.5

                if now >= busy_check_at:
                    audio_busy = is_audio_busy()
                    busy_check_at = now + 0.45

                if audio_busy or now < cooldown_state["until"]:
                    in_spike = False
                    in_speech = False
                    speech_buf.clear()
                    continue

                sens = max(0.4, cfg["sensitivity"])
                base_min_rms = max(1400.0, 2300.0 / sens)
                min_peak_amp = max(3800, int(5800 / sens))
                ratio_thresh = max(3.5, 5.0 / max(0.5, sens))

                samples = array.array("h")
                samples.frombytes(buf)
                n = len(samples)

                sum_sq = 0
                diff_sq = 0
                peak_amp = 0
                prev = samples[0]
                for s in samples:
                    a = -s if s < 0 else s
                    if a > peak_amp:
                        peak_amp = a
                    sum_sq += s * s
                    d = s - prev
                    diff_sq += d * d
                    prev = s

                rms = math.sqrt(sum_sq / n)
                snap_ratio = math.sqrt(diff_sq / n) / (rms + 1.0)
                pre_avg = sum(recent_rms) / len(recent_rms)
                trigger_level = max(base_min_rms, noise_floor * ratio_thresh, pre_avg * 3.8)

                # --- 1. DOUBLE-CLAP DETECTOR ---
                if not in_spike:
                    if rms > trigger_level and peak_amp >= min_peak_amp and snap_ratio > 0.30:
                        in_spike = True
                        spike_start = now
                        spike_peak_rms = rms
                        spike_peak_amp = peak_amp
                    else:
                        noise_floor = noise_floor * 0.96 + min(rms, 1200.0) * 0.04
                        recent_rms.pop(0)
                        recent_rms.append(rms)
                else:
                    if rms > spike_peak_rms:
                        spike_peak_rms = rms
                    if peak_amp > spike_peak_amp:
                        spike_peak_amp = peak_amp
                    elapsed_spike = now - spike_start
                    if rms < max(noise_floor * 2.5, spike_peak_rms * 0.44):
                        in_spike = False
                        if 0.015 <= elapsed_spike <= 0.165:
                            dt = now - last_clap_time
                            if 0.14 <= dt <= 0.85:
                                last_clap_time = 0.0
                                cooldown_state["until"] = now + 4.5
                                in_speech = False
                                speech_buf.clear()
                                trigger_clap_wake(cfg["clap_mode"])
                                continue
                            else:
                                last_clap_time = now
                        recent_rms = [rms] * 4
                    elif elapsed_spike > 0.18:
                        in_spike = False
                        recent_rms = [rms] * 4

                # --- 2. CUSTOM WAKE-UP CALL PHRASE DETECTOR ("Daddy's home") ---
                if cfg["wake_enabled"] and cfg["wake_phrase"] and not cooldown_state["busy_stt"]:
                    speech_thresh = max(550.0, noise_floor * 2.6)
                    if not in_speech:
                        pre_ring.append(buf)
                        if len(pre_ring) > 8:
                            pre_ring.pop(0)
                        if rms > speech_thresh:
                            in_speech = True
                            speech_silence_frames = 0
                            speech_buf = list(pre_ring)
                            speech_buf.append(buf)
                    else:
                        speech_buf.append(buf)
                        if rms < max(380.0, noise_floor * 1.7):
                            speech_silence_frames += 1
                        else:
                            speech_silence_frames = 0

                        # End utterance after 0.52s silence (26 frames) OR max 3.2s (160 frames)
                        if speech_silence_frames >= 26 or len(speech_buf) >= 160:
                            active_frames = len(speech_buf) - speech_silence_frames
                            pcm_copy = b"".join(speech_buf)
                            in_speech = False
                            speech_buf.clear()
                            speech_silence_frames = 0
                            # Only check plausible spoken phrases (0.36s .. 3.2s)
                            if 18 <= active_frames <= 160:
                                cooldown_state["busy_stt"] = True
                                target_p = cfg["wake_phrase"]
                                gq_key = cfg["groq_key"]

                                def _worker(data_pcm=pcm_copy, tp=target_p, gk=gq_key):
                                    try:
                                        def _hit(egg=""):
                                            cooldown_state["until"] = time.monotonic() + 7.5
                                            trigger_phrase_wake(egg)
                                        _check_utterance_async(data_pcm, tp, gk, _hit)
                                    finally:
                                        cooldown_state["busy_stt"] = False

                                threading.Thread(target=_worker, daemon=True).start()
        except Exception:
            pass
        finally:
            if proc:
                try:
                    proc.terminate()
                except Exception:
                    pass
        time.sleep(1.5)


if __name__ == "__main__":
    arg = sys.argv[1].lower() if len(sys.argv) > 1 else ""
    if arg == "--start":
        start_daemon_bg()
        print("Jarvis Wake Daemon started.")
    elif arg == "--stop":
        stopped = stop_daemon()
        print("Jarvis Wake Daemon stopped." if stopped else "Jarvis Wake Daemon was not running.")
    elif arg == "--toggle":
        if is_daemon_running():
            stop_daemon()
            subprocess.Popen([sys.executable, str(JARVIS_PY), "disable clap"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        else:
            start_daemon_bg()
            subprocess.Popen([sys.executable, str(JARVIS_PY), "enable clap"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    elif arg == "--status":
        pid = is_daemon_running()
        print(f"RUNNING (pid={pid})" if pid else "STOPPED")
    else:
        run_daemon()
