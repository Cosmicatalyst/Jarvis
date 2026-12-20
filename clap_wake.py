#!/home/cosmic/jarvis/venv/bin/python
"""
J.A.R.V.I.S. Double-Clap Wake Daemon (Arch Linux / PipeWire)
Clap twice crisply ("clap-clap!") anywhere near your laptop to summon Jarvis hands-free!
- Uses <1% CPU via raw 16kHz mono PCM stream from PipeWire (pw-record)
- Adaptive noise floor + transient decay + high-frequency snap check (ignores voice, music & desk bumps)
- Automatically pauses while Jarvis is speaking or Voxa is recording
- Plays a crisp futuristic wake chime and launches `jarvis.py --listen-auto`

Usage:
  clap_wake.py            # run daemon in foreground
  clap_wake.py --start    # launch daemon in background
  clap_wake.py --stop     # stop daemon
  clap_wake.py --toggle   # toggle daemon ON/OFF with HUD notification
"""
import array
import math
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import wave
from pathlib import Path
from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent
load_dotenv(BASE_DIR / ".env")

PID_FILE = Path(tempfile.gettempdir()) / "jarvis_clap_wake.pid"
CHIME_WAV = Path(tempfile.gettempdir()) / "jarvis_wake_chime.wav"
JARVIS_PY = BASE_DIR / "jarvis.py"
VOXA_PID_FILES = (
    Path(tempfile.gettempdir()) / "jarvis_voxa.pid",
    Path(tempfile.gettempdir()) / "voxa_rec.pid",
    Path(tempfile.gettempdir()) / "jarvis_listening.lock",
)

# Tunable sensitivity in .env (0.5 = less sensitive, 1.0 = default, 1.5 = more sensitive)
SENSITIVITY = float(os.getenv("JARVIS_CLAP_SENSITIVITY", "1.0") or "1.0")
CLAP_MODE = os.getenv("JARVIS_CLAP_MODE", "listen").strip().lower()  # "listen" or "input"


def ensure_wake_chime() -> Path:
    """Synthesizes a crisp 0.14s futuristic two-note Jarvis wake chime WAV (no external files)."""
    if CHIME_WAV.exists() and CHIME_WAV.stat().st_size > 1000:
        return CHIME_WAV
    sr = 22050
    dur = 0.15
    n = int(sr * dur)
    samples = array.array("h")
    for i in range(n):
        t = i / sr
        # Two smooth rising tones (660 Hz -> 990 Hz harmonic chime)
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
        PID_FILE.unlink(missing_ok=True)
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
    """Pause clap detection while mic is muted, Jarvis is speaking, or Voxa/Jarvis is actively recording."""
    for p in VOXA_PID_FILES:
        if p.exists():
            return True
    if shutil.which("wpctl"):
        vol = subprocess.getoutput("wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null")
        if "MUTED" in vol.upper():
            return True
    res = subprocess.run(["pgrep", "-f", "mpv.*jarvis_speech"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return res.returncode == 0


def trigger_wake() -> None:
    play_chime()
    if CLAP_MODE == "input" and shutil.which("qs"):
        subprocess.Popen(["qs", "ipc", "call", "jarvis", "openInput"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    else:
        subprocess.Popen(
            [sys.executable, str(JARVIS_PY), "--listen-auto"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )


def run_daemon() -> None:
    # Ensure single instance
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

    sample_rate = 16000
    chunk_samples = 320  # 20ms frame
    chunk_bytes = chunk_samples * 2

    # Calibrated specifically to laptop mic AGC (floor ~150, speech ~1600, crisp clap peak ~6000-14000)
    base_min_rms = max(1400.0, 2300.0 / max(0.4, SENSITIVITY))
    min_peak_amp = max(3800, int(5800 / max(0.4, SENSITIVITY)))
    ratio_thresh = max(3.5, 5.0 / max(0.5, SENSITIVITY))
    log_path = Path(tempfile.gettempdir()) / "jarvis_clap.log"

    while True:
        cmd = (
            [
                "pw-record",
                "--raw",
                "--latency=20ms",
                "--format=s16",
                "--rate=16000",
                "--channels=1",
                "--properties=application.name=JarvisClapWake",
                "-",
            ]
            if shutil.which("pw-record")
            else ["arecord", "-q", "-t", "raw", "-f", "S16_LE", "-r", "16000", "-c", "1"]
        )
        proc = None
        try:
            proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            assert proc.stdout is not None

            noise_floor = 200.0
            recent_rms = [200.0, 200.0, 200.0, 200.0]  # last 80ms before spike
            in_spike = False
            spike_start = 0.0
            spike_peak_rms = 0.0
            spike_peak_amp = 0
            spike_snap_ok = False
            last_clap_time = 0.0
            cooldown_until = 0.0
            busy_check_at = 0.0
            audio_busy = False

            while True:
                buf = proc.stdout.read(chunk_bytes)
                if not buf or len(buf) < chunk_bytes:
                    break

                now = time.monotonic()
                if now >= busy_check_at:
                    audio_busy = is_audio_busy()
                    busy_check_at = now + 0.45

                if audio_busy or now < cooldown_until:
                    in_spike = False
                    continue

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

                if not in_spike:
                    # True clap jumps sharply out of quiet/ambient air (rejects continuous talking!)
                    if rms > trigger_level and peak_amp >= min_peak_amp and snap_ratio > 0.30:
                        in_spike = True
                        spike_start = now
                        spike_peak_rms = rms
                        spike_peak_amp = peak_amp
                        spike_snap_ok = True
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
                    # Crisp clap decays quickly (< 160ms)
                    if rms < max(noise_floor * 2.5, spike_peak_rms * 0.44):
                        in_spike = False
                        if spike_snap_ok and 0.015 <= elapsed_spike <= 0.165:
                            dt = now - last_clap_time
                            try:
                                with open(log_path, "a", encoding="utf-8") as lf:
                                    lf.write(f"[{time.strftime('%H:%M:%S')}] clap rms={spike_peak_rms:.0f} peak={spike_peak_amp} dur={elapsed_spike*1000:.0f}ms dt={dt:.2f}s\n")
                            except Exception:
                                pass
                            if 0.14 <= dt <= 0.85:
                                last_clap_time = 0.0
                                cooldown_until = now + 4.5
                                trigger_wake()
                            else:
                                last_clap_time = now
                        recent_rms = [rms] * 4
                    elif elapsed_spike > 0.18:
                        # Sustained voice/music -> reject!
                        in_spike = False
                        recent_rms = [rms] * 4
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
        print("Clap wake daemon started.")
    elif arg == "--stop":
        stopped = stop_daemon()
        print("Clap wake daemon stopped." if stopped else "Clap wake daemon was not running.")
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
