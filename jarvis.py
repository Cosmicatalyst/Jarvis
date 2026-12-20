#!/home/cosmic/jarvis/venv/bin/python
import asyncio
import base64
import difflib
import email
import imaplib
import json
import os
import re
import shlex
import shutil
import smtplib
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
from email.header import decode_header
from email.message import EmailMessage
from pathlib import Path
from dotenv import load_dotenv, set_key
from openai import OpenAI
import edge_tts
from ddgs import DDGS

# Load the .env file from the exact directory where this script lives
BASE_DIR = Path(__file__).resolve().parent
ENV_FILE = BASE_DIR / ".env"
load_dotenv(ENV_FILE)

API_KEY = os.getenv("TNSA_API_KEY", "").strip()
GEMINI_API_KEY = os.getenv("GEMINI_API_KEY", "").strip()
GROQ_API_KEY = os.getenv("GROQ_API_KEY", "").strip()

# Auto-route accidentally swapped keys (AIza.../AQ.... -> Gemini, gsk_... -> Groq)
for _k in [k.strip().strip('"').strip("'") for k in (API_KEY, GEMINI_API_KEY, GROQ_API_KEY) if k and k != "put_your_tnsa_api_key_here"]:
    if _k.startswith(("AIza", "AQ.")) and not GEMINI_API_KEY.startswith(("AIza", "AQ.")):
        GEMINI_API_KEY = _k
        if API_KEY == _k:
            API_KEY = ""
        if GROQ_API_KEY == _k:
            GROQ_API_KEY = ""
    elif _k.startswith("gsk_") and not GROQ_API_KEY.startswith("gsk_"):
        GROQ_API_KEY = _k
        if API_KEY == _k:
            API_KEY = ""
        if GEMINI_API_KEY == _k:
            GEMINI_API_KEY = ""
OLLAMA_MODEL = os.getenv("OLLAMA_MODEL", "").strip()
OLLAMA_URL = os.getenv("OLLAMA_URL", "http://localhost:11434/v1").strip()
GMAIL_USER = os.getenv("GMAIL_USER", "").strip()
GMAIL_APP_PASS = os.getenv("GMAIL_APP_PASS", "").replace(" ", "").strip()
MODEL_NAME = os.getenv("TNSA_MODEL", "NGen-4.5-Vayu").strip()
JARVIS_VOICE = os.getenv("JARVIS_VOICE", "en-GB-RyanNeural").strip()
JARVIS_VOICE_RATE = os.getenv("JARVIS_VOICE_RATE", "+6%").strip()
JARVIS_VOICE_PITCH = os.getenv("JARVIS_VOICE_PITCH", "-2Hz").strip()
def _default_user_name() -> str:
    raw = (os.getenv("JARVIS_USER_NAME") or os.getenv("USER") or os.getenv("USERNAME") or "sir").strip()
    low = raw.lower()
    if "cosmic" in low:
        return "Cosmic"
    if "kazi" in low or "meerc" in low:
        return "Kazi"
    return raw.title() if raw else "sir"


JARVIS_USER_NAME = _default_user_name()
JARVIS_HUD_FILTER = os.getenv("JARVIS_HUD_FILTER", "1").strip() == "1"
JARVIS_VOICE_ENABLED = os.getenv("JARVIS_VOICE_ENABLED", "1").strip() == "1"
JARVIS_WAKE_PHRASE = os.getenv("JARVIS_WAKE_PHRASE", "daddy's home").strip()
JARVIS_WAKE_REPLY = os.getenv(
    "JARVIS_WAKE_REPLY",
    f"Welcome home, {JARVIS_USER_NAME}. All systems online and awaiting your command.",
).strip()
JARVIS_WAKE_PHRASE_ENABLED = os.getenv("JARVIS_WAKE_PHRASE_ENABLED", "1").strip() == "1"
JARVIS_WAKE_FULLSCREEN = os.getenv("JARVIS_WAKE_FULLSCREEN", "1").strip() == "1"
JARVIS_FS_TRANSPARENT = os.getenv("JARVIS_FS_TRANSPARENT", "1").strip() == "1"

SUBTITLE_FILE = Path.home() / ".cache" / "43pr" / "jarvis-subtitle.json"
HISTORY_FILE = Path.home() / ".cache" / "43pr" / "jarvis-history.json"
MEMORY_FILE = BASE_DIR / "jarvis_memory.json"
NOTES_FILE = BASE_DIR / "jarvis_notes.txt"
SPEECH_MP3 = Path(tempfile.gettempdir()) / "jarvis_speech.mp3"
LAST_TEXT_FILE = Path(tempfile.gettempdir()) / "jarvis_last_text.txt"
VOXA_PID_FILE = Path(tempfile.gettempdir()) / "jarvis_voxa.pid"
VOXA_WAV_FILE = Path(tempfile.gettempdir()) / "jarvis_voxa_rec.wav"

LINUX_APPS = {
    "brave": ("brave", "brave"),
    "firefox": ("firefox", "firefox"),
    "helium": ("helium-browser", "helium"),
    "chrome": ("google-chrome-stable", "chrome"),
    "discord": ("discord", "discord"),
    "spotify": ("spotify", "spotify"),
    "vscode": ("code", "code"),
    "vs code": ("code", "code"),
    "kitty": ("kitty", "kitty"),
    "terminal": ("kitty", "kitty"),
    "files": ("dolphin", "dolphin"),
    "dolphin": ("dolphin", "dolphin"),
    "kdenlive": ("kdenlive", "kdenlive"),
    "obs": ("obs", "obs"),
    "steam": ("steam", "steam"),
    "prism": ("prismlauncher", "prismlauncher"),
    "minecraft": ("prismlauncher", "java"),
}

WEB_SHORTCUTS = {
    "youtube": "https://www.youtube.com",
    "github": "https://github.com",
    "gmail": "https://mail.google.com",
    "chatgpt": "https://chatgpt.com",
    "gemini": "https://gemini.google.com",
    "groq": "https://console.groq.com/keys",
    "reddit": "https://www.reddit.com",
    "google": "https://www.google.com",
}


def load_history() -> list[dict]:
    try:
        if HISTORY_FILE.exists():
            data = json.loads(HISTORY_FILE.read_text(encoding="utf-8"))
            if isinstance(data, list):
                return data[-16:]
    except Exception:
        pass
    return []


def save_history(history: list[dict]) -> None:
    try:
        HISTORY_FILE.parent.mkdir(parents=True, exist_ok=True)
        HISTORY_FILE.write_text(json.dumps(history[-16:], indent=2), encoding="utf-8")
    except Exception:
        pass


def append_history(user_prompt: str, assistant_reply: str) -> None:
    hist = load_history()
    hist.append({"role": "user", "content": user_prompt})
    hist.append({"role": "assistant", "content": assistant_reply})
    save_history(hist)


def load_memories() -> list[str]:
    try:
        if MEMORY_FILE.exists():
            data = json.loads(MEMORY_FILE.read_text(encoding="utf-8"))
            if isinstance(data, list):
                return [str(x) for x in data[-30:]]
    except Exception:
        pass
    return []


def add_memory(fact: str) -> None:
    mems = load_memories()
    if fact not in mems:
        mems.append(fact)
        MEMORY_FILE.write_text(json.dumps(mems[-30:], indent=2), encoding="utf-8")


def build_system_prompt() -> str:
    mems = load_memories()
    if not mems:
        return SYSTEM_PROMPT
    facts = "; ".join(mems[-15:])
    return SYSTEM_PROMPT + f"\nLong-term facts you remember about the user: {facts}."


def safe_eval_math(expr: str) -> str | None:
    import math as _m
    cleaned = expr.lower().strip()
    cleaned = re.sub(r"(\d+(?:\.\d+)?)\s*%\s*of\s*(\d+(?:\.\d+)?)", r"(\1/100.0)*\2", cleaned)
    cleaned = cleaned.replace("^", "**").replace("x", "*")
    if not re.match(r"^[0-9\s+\-*/().sqrtpinlogabs,]+$", cleaned):
        return None
    try:
        val = eval(cleaned, {"__builtins__": {}}, {"sqrt": _m.sqrt, "pi": _m.pi, "abs": abs, "sin": _m.sin, "cos": _m.cos, "log": _m.log10})
        if isinstance(val, (int, float)):
            nice = int(val) if float(val).is_integer() else round(float(val), 4)
            return f"That equals {nice}, sir."
    except Exception:
        pass
    return None

VOICE_PRESETS = {
    "ryan": ("en-GB-RyanNeural", "OG Iron Man Jarvis - Crisp British (Male)"),
    "thomas": ("en-GB-ThomasNeural", "Classic British Butler Jarvis (Male)"),
    "friday": ("en-GB-SoniaNeural", "British F.R.I.D.A.Y. (Female)"),
    "brian": ("en-US-BrianMultilingualNeural", "Smooth American AI (Male)"),
    "christopher": ("en-US-ChristopherNeural", "Deep Cinematic American (Male)"),
    "ava": ("en-US-AvaMultilingualNeural", "Expressive American AI (Female)"),
    "prabhat": ("en-IN-PrabhatNeural", "Clear Indian English (Male)"),
    "neerja": ("en-IN-NeerjaNeural", "Clear Indian English (Female)"),
}

SYSTEM_PROMPT = (
    "You are J.A.R.V.I.S., Tony Stark's iconic British AI assistant, "
    "running on the user's Arch Linux Hyprland system. Address the user politely as 'sir'. "
    "CRITICAL RULES:\n"
    "1. Reply in 1 to 2 crisp, natural spoken sentences ONLY.\n"
    "2. NEVER include internal reasoning, chain-of-thought notes, bullet headers like '**Greeting**:', or markdown formatting (*, **, #, `).\n"
    "3. Output ONLY the final words Jarvis speaks out loud."
)

EXTRA_FAST_BODY = {"chat_template_kwargs": {"enable_thinking": False}}

# 14s timeout + 1 retry on TNSA so brief cold starts never falsely time out
tnsa_client = OpenAI(
    base_url="https://api.tnsaai.com/v1",
    api_key=API_KEY or "none",
    default_headers={"x-api-key": API_KEY or "none"},
    timeout=14.0,
    max_retries=1,
)

gemini_client = (
    OpenAI(
        base_url="https://generativelanguage.googleapis.com/v1beta/openai/",
        api_key=GEMINI_API_KEY,
        timeout=12.0,
        max_retries=1,
    )
    if GEMINI_API_KEY
    else None
)

groq_client = (
    OpenAI(
        base_url="https://api.groq.com/openai/v1",
        api_key=GROQ_API_KEY,
        timeout=10.0,
        max_retries=1,
    )
    if GROQ_API_KEY
    else None
)

backup_client = OpenAI(
    base_url="https://text.pollinations.ai/openai",
    api_key="free",
    timeout=10.0,
    max_retries=0,
)


ollama_client = (
    OpenAI(base_url=OLLAMA_URL, api_key="ollama", timeout=5.0, max_retries=0)
    if OLLAMA_MODEL
    else None
)


def _get_provider_candidates(tools_list: list[dict] | None = None):
    candidates = []
    if ollama_client and OLLAMA_MODEL:
        kw = {"model": OLLAMA_MODEL}
        if tools_list:
            kw["tools"] = tools_list
        candidates.append((ollama_client, kw))
    if groq_client:
        for gq in ("llama-3.3-70b-versatile", "llama-3.1-8b-instant"):
            kw = {"model": gq}
            if tools_list:
                candidates.append((groq_client, dict(kw, tools=tools_list)))
            candidates.append((groq_client, kw))
    if gemini_client:
        for gmodel in ("gemini-3.1-flash-lite", "gemini-3.5-flash-lite", "gemini-flash-lite-latest"):
            kw = {"model": gmodel}
            if tools_list:
                candidates.append((gemini_client, dict(kw, tools=tools_list)))
            candidates.append((gemini_client, kw))
    if API_KEY and API_KEY != "put_your_tnsa_api_key_here":
        kw = {"model": MODEL_NAME}
        if "4.3" in MODEL_NAME:
            kw["extra_body"] = EXTRA_FAST_BODY
        if tools_list:
            kw_tools = dict(kw, tools=tools_list)
            candidates.append((tnsa_client, kw_tools))
        candidates.append((tnsa_client, kw))
    candidates.append((backup_client, {"model": "openai"}))
    return candidates


def call_llm(messages: list[dict], tools_list: list[dict] | None = None):
    """Non-streaming fallback helper when needed."""
    last_err = None
    for client_obj, kw in _get_provider_candidates(tools_list):
        try:
            return client_obj.chat.completions.create(messages=messages, **kw)
        except Exception as e:
            last_err = e
    raise RuntimeError(last_err or "All AI providers failed")


def stream_llm_to_hud(
    messages: list[dict], tools_list: list[dict] | None = None
) -> tuple[str, list[dict]]:
    """
    Streams tokens live from the LLM into the top-center Quickshell HUD card and terminal.
    Returns (final_cleaned_text, tool_calls_list).
    """
    last_err = None
    for client_obj, kw in _get_provider_candidates(tools_list):
        try:
            stream = client_obj.chat.completions.create(
                messages=messages, stream=True, **kw
            )
            accumulated_text = ""
            tool_calls_by_idx: dict[int, dict] = {}
            last_hud_update = 0.0
            printed_prefix = False

            for chunk in stream:
                if not getattr(chunk, "choices", None):
                    continue
                delta = chunk.choices[0].delta

                # 1. Collect streamed tool calls if any
                if getattr(delta, "tool_calls", None):
                    for tc in delta.tool_calls:
                        idx = getattr(tc, "index", 0) or 0
                        entry = tool_calls_by_idx.setdefault(
                            idx, {"name": "", "arguments": ""}
                        )
                        if getattr(tc, "function", None):
                            if tc.function.name:
                                entry["name"] += tc.function.name
                            if tc.function.arguments:
                                entry["arguments"] += tc.function.arguments

                # 2. Collect streamed text tokens and update HUD live
                piece = getattr(delta, "content", None)
                if piece:
                    if not printed_prefix:
                        sys.stdout.write("⚡ Jarvis: ")
                        printed_prefix = True
                    sys.stdout.write(piece)
                    sys.stdout.flush()
                    accumulated_text += piece

                    now = time.time()
                    if now - last_hud_update >= 0.08:
                        partial_clean = clean_jarvis_text(accumulated_text, allow_empty=True)
                        if partial_clean:
                            set_hud_card(
                                partial_clean + " ▍",
                                active=True,
                                thinking=True,
                                status="STREAMING...",
                                duration_ms=18000,
                            )
                            last_hud_update = now

            if printed_prefix:
                sys.stdout.write("\n")
                sys.stdout.flush()

            tool_calls = [
                tool_calls_by_idx[i]
                for i in sorted(tool_calls_by_idx.keys())
                if tool_calls_by_idx[i]["name"]
            ]
            if accumulated_text.strip() or tool_calls:
                return clean_jarvis_text(accumulated_text), tool_calls
        except Exception as e:
            last_err = e
            continue

    raise RuntimeError(last_err or "All streaming AI providers timed out")


tools = [
    {
        "type": "function",
        "function": {
            "name": "web_search",
            "description": (
                "Search the live internet ONLY when the user explicitly asks to search the web or asks about live current events, weather, or news."
            ),
            "parameters": {
                "type": "object",
                "properties": {
                    "query": {
                        "type": "string",
                        "description": "The search query to look up on the live web",
                    },
                    "open_in_browser": {
                        "type": "boolean",
                        "description": "Set to true ONLY if the user explicitly asks to open the search or website in their browser",
                    },
                },
                "required": ["query"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "system_action",
            "description": (
                "Run local Arch Linux / Hyprland / Quickshell actions, control media, "
                "toggle desktop theme/panels, toggle voice/text mode, fix clipboard text, check unread Gmail, or open the voice selector menu."
            ),
            "parameters": {
                "type": "object",
                "properties": {
                    "action": {
                        "type": "string",
                        "enum": [
                            "battery",
                            "updates",
                            "fix_clipboard",
                            "unread_gmail",
                            "media_play_pause",
                            "media_next",
                            "media_prev",
                            "toggle_theme",
                            "toggle_bar",
                            "toggle_todo",
                            "voice_menu",
                            "toggle_voice_mode",
                        ],
                        "description": "The system action to run",
                    }
                },
                "required": ["action"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "change_voice",
            "description": "Switch Jarvis's neural TTS voice to one of the presets (ryan, thomas, friday, brian, christopher, ava, prabhat, neerja).",
            "parameters": {
                "type": "object",
                "properties": {
                    "voice_preset": {
                        "type": "string",
                        "enum": list(VOICE_PRESETS.keys()),
                        "description": "The voice preset key to switch to",
                    }
                },
                "required": ["voice_preset"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "send_email",
            "description": "Send an email via the user's Gmail account.",
            "parameters": {
                "type": "object",
                "properties": {
                    "to_address": {
                        "type": "string",
                        "description": "Recipient email address",
                    },
                    "subject": {
                        "type": "string",
                        "description": "Email subject line",
                    },
                    "body": {
                        "type": "string",
                        "description": "Plain text email body",
                    },
                },
                "required": ["to_address", "subject", "body"],
            },
        },
    },
]


def clean_jarvis_text(raw: str | None, allow_empty: bool = False) -> str:
    """Strips leaked chain-of-thought reasoning blocks and markdown symbols so TTS speaks cleanly."""
    if not raw:
        return "" if allow_empty else "At your service, sir."
    text = raw.strip()
    # Strip complete <think>...</think> blocks, or an unclosed <think>... during streaming
    text = re.sub(r"<think>.*?</think>", "", text, flags=re.DOTALL)
    text = re.sub(r"<think>.*$", "", text, flags=re.DOTALL).strip()

    lines = text.splitlines()
    filtered_lines = []
    for line in lines:
        s = line.strip()
        if not s:
            continue
        if re.match(r"^[-*]?\s*\*\*[^*]+\*\*\s*:", s):
            continue
        if re.match(r"^(Thinking|Reasoning|Analysis|Plan|Step \d+)\s*:", s, flags=re.IGNORECASE):
            continue
        if any(
            meta in s.lower()
            for meta in [
                "user is saying",
                "user is asking",
                "i'll respond with",
                "staying in character",
                "one or two spoken sentences",
                "no markdown",
            ]
        ):
            continue
        filtered_lines.append(s)

    if filtered_lines:
        text = " ".join(filtered_lines)
    elif allow_empty:
        return ""
    else:
        paragraphs = [p.strip() for p in raw.split("\n\n") if p.strip()]
        text = paragraphs[-1] if paragraphs else raw

    text = re.sub(r"[*_`#~]+", "", text)
    text = re.sub(r"\s+", " ", text).strip()
    if allow_empty:
        return text
    return text or "At your service, sir."


def decode_mime_str(value: str | None) -> str:
    if not value:
        return ""
    parts = decode_header(value)
    decoded = []
    for content, charset in parts:
        if isinstance(content, bytes):
            decoded.append(content.decode(charset or "utf-8", errors="replace"))
        else:
            decoded.append(str(content))
    return "".join(decoded)


def set_hud_card(
    text: str,
    active: bool = True,
    thinking: bool = False,
    status: str | None = None,
    duration_ms: int = 12000,
    listening: bool = False,
) -> None:
    try:
        SUBTITLE_FILE.parent.mkdir(parents=True, exist_ok=True)
        default_status = (
            "LISTENING..."
            if listening
            else ("ANALYZING..." if thinking else ("VOICE + HUD" if JARVIS_VOICE_ENABLED else "TEXT ONLY"))
        )
        payload = {
            "text": text,
            "active": active,
            "thinking": thinking,
            "listening": listening,
            "voiceEnabled": JARVIS_VOICE_ENABLED,
            "status": status or default_status,
            "durationMs": duration_ms,
            "ts": int(time.time() * 1000),
        }
        SUBTITLE_FILE.write_text(json.dumps(payload), encoding="utf-8")
    except Exception:
        pass


def play_speech_async(text: str, voice: str | None = None) -> None:
    """Synthesizes and plays speech in a detached background process so the HUD appears immediately."""
    chosen_voice = voice or JARVIS_VOICE
    subprocess.run(
        ["pkill", "-f", "mpv.*jarvis_speech"],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    helper_code = """
import asyncio, shutil, subprocess, sys, traceback
from pathlib import Path
import edge_tts

text, voice, rate, pitch, mp3, use_filter = sys.argv[1:7]
log_path = Path("/tmp/jarvis_audio.log")
try:
    asyncio.run(edge_tts.Communicate(text, voice, rate=rate, pitch=pitch).save(mp3))
    if shutil.which("mpv"):
        cmd = ["mpv", "--no-video", "--really-quiet"]
        if use_filter == "1":
            cmd.append("--af=lavfi=[aecho=0.8:0.88:10:0.12,highpass=f=100,treble=g=2]")
        cmd.append(mp3)
        res = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
        if res.returncode != 0:
            # Retry cleanly without audio filter in case lavfi fails
            subprocess.run(["mpv", "--no-video", "--really-quiet", mp3], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    elif shutil.which("ffplay"):
        subprocess.run(["ffplay", "-nodisp", "-autoexit", "-loglevel", "quiet", mp3], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    elif shutil.which("espeak-ng"):
        subprocess.run(["espeak-ng", "-s", "175", text], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
except Exception as exc:
    try:
        log_path.write_text(f"TTS error: {exc}\\n{traceback.format_exc()}", encoding="utf-8")
    except Exception:
        pass
    if shutil.which("espeak-ng"):
        subprocess.run(["espeak-ng", "-s", "175", text], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
"""
    subprocess.Popen(
        [
            sys.executable,
            "-c",
            helper_code,
            text,
            chosen_voice,
            JARVIS_VOICE_RATE,
            JARVIS_VOICE_PITCH,
            str(SPEECH_MP3),
            "1" if JARVIS_HUD_FILTER else "0",
        ],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def notify_and_speak(raw_text: str, force_speak: bool = False, already_printed: bool = False) -> None:
    text = clean_jarvis_text(raw_text)
    if not already_printed:
        print(f"⚡ Jarvis: {text}")
    try:
        LAST_TEXT_FILE.write_text(text, encoding="utf-8")
    except Exception:
        pass

    est_ms = max(10000, min(22000, len(text) * 120))
    set_hud_card(text, active=True, thinking=False, duration_ms=est_ms)

    if JARVIS_VOICE_ENABLED or force_speak:
        play_speech_async(text)


def replay_last_speech() -> None:
    if not LAST_TEXT_FILE.exists():
        notify_and_speak("No previous message to replay, sir.", force_speak=True)
        return
    last_text = LAST_TEXT_FILE.read_text(encoding="utf-8").strip()
    if not last_text:
        return
    set_hud_card(last_text, active=True, thinking=False, status="REPLAYING AUDIO", duration_ms=14000)
    play_speech_async(last_text)


def toggle_voice_mode() -> str:
    global JARVIS_VOICE_ENABLED
    JARVIS_VOICE_ENABLED = not JARVIS_VOICE_ENABLED
    set_key(str(ENV_FILE), "JARVIS_VOICE_ENABLED", "1" if JARVIS_VOICE_ENABLED else "0")
    if not JARVIS_VOICE_ENABLED:
        subprocess.run(
            ["pkill", "-f", "mpv.*jarvis_speech"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return "Switched to silent text-box mode, sir. Click Replay anytime to hear a message."
    return "Voice mode restored, sir. Audio systems online."


def fetch_fast_weather(location: str) -> str | None:
    """0.4s instant weather lookup via wttr.in JSON API."""
    try:
        loc_enc = urllib.parse.quote(location.strip())
        req = urllib.request.Request(
            f"https://wttr.in/{loc_enc}?format=j1",
            headers={"User-Agent": "curl/8.0"},
        )
        with urllib.request.urlopen(req, timeout=3.5) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        cur = data["current_condition"][0]
        area = data.get("nearest_area", [{}])[0]
        city = area.get("areaName", [{}])[0].get("value", location.title())
        country = area.get("country", [{}])[0].get("value", "")
        temp_c = cur.get("temp_C", "")
        feels_c = cur.get("FeelsLikeC", "")
        desc = cur.get("weatherDesc", [{}])[0].get("value", "clear")
        place = f"{city}, {country}" if country and country.lower() not in city.lower() else city
        return f"Sir, it is currently {temp_c} degrees Celsius and {desc.lower()} in {place}, feeling like {feels_c} degrees."
    except Exception:
        return None


def analyze_screen(question: str, select_region: bool = False) -> None:
    shot_path = Path(tempfile.gettempdir()) / "jarvis_screen.png"
    try:
        set_hud_card("", active=False)
        time.sleep(0.15)
        if select_region:
            geom = subprocess.getoutput("slurp 2>/dev/null").strip()
            if not geom:
                notify_and_speak("Screen region selection was cancelled, sir.")
                return
            subprocess.run(["grim", "-g", geom, str(shot_path)], check=True)
        else:
            subprocess.run(["grim", str(shot_path)], check=False) if shutil.which("grim") and os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") else subprocess.run(["spectacle", "-b", "-n", "-o", str(shot_path)], check=True)

        set_hud_card("Inspecting your screen now, sir...", active=True, thinking=True, status="VISION SCANNING...")
        b64_img = base64.b64encode(shot_path.read_bytes()).decode("utf-8")

        final_text, _ = stream_llm_to_hud(
            messages=[
                {"role": "system", "content": SYSTEM_PROMPT},
                {
                    "role": "user",
                    "content": [
                        {
                            "type": "text",
                            "text": f"{question}\nReply in 1 to 3 clear, concise sentences with no markdown or asterisks.",
                        },
                        {
                            "type": "image_url",
                            "image_url": {"url": f"data:image/png;base64,{b64_img}"},
                        },
                    ],
                },
            ]
        )
        notify_and_speak(final_text, already_printed=True)
    except Exception as e:
        notify_and_speak(f"I could not capture or read your screen, sir: {e}")


def perform_web_search(query: str, open_in_browser: bool = False) -> None:
    set_hud_card(f"Searching the web for '{query}', sir...", active=True, thinking=True, status="WEB SEARCH...")
    if open_in_browser:
        url = f"https://duckduckgo.com/?q={urllib.parse.quote_plus(query)}"
        subprocess.Popen(
            ["brave", url],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    try:
        results = list(DDGS().text(query, max_results=3))
        if not results:
            notify_and_speak(f"No web results found for '{query}', sir.")
            return
        snippets = [f"- {r.get('title', '')}: {r.get('body', '')}" for r in results]
        context = "\n".join(snippets)

        try:
            final_text, _ = stream_llm_to_hud(
                messages=[
                    {"role": "system", "content": SYSTEM_PROMPT},
                    {
                        "role": "user",
                        "content": (
                            f"User asked: {query}\n\n"
                            f"Live web search results:\n{context}\n\n"
                            "Answer the user's question directly in 1 to 2 spoken sentences as Jarvis (no markdown, no asterisks)."
                        ),
                    },
                ]
            )
            notify_and_speak(final_text, already_printed=True)
        except Exception:
            top = results[0]
            notify_and_speak(f"According to web results, sir: {top.get('body', top.get('title', ''))}")
    except Exception as e:
        notify_and_speak(f"I encountered an issue searching the web, sir: {e}")


def switch_voice_preset(preset_key: str) -> str:
    global JARVIS_VOICE
    preset_key = preset_key.lower().strip()
    if preset_key not in VOICE_PRESETS:
        return f"Unknown voice preset '{preset_key}', sir."
    voice_id, label = VOICE_PRESETS[preset_key]
    JARVIS_VOICE = voice_id
    set_key(str(ENV_FILE), "JARVIS_VOICE", voice_id)
    return f"Voice calibration complete, sir. Now using {label}."


def _prompt_text_box(title: str, initial: str = "", placeholder: str = "") -> str | None:
    """Prompts for text cleanly on both KDE Plasma (kdialog/rofi) and Hyprland (rofi)."""
    if is_kde_plasma() and shutil.which("kdialog"):
        res = subprocess.run(
            ["kdialog", "--title", "J.A.R.V.I.S. Voice Setup", "--inputbox", title, initial],
            text=True,
            capture_output=True,
        )
        return res.stdout.strip() if res.returncode == 0 else None
    if shutil.which("rofi"):
        res = subprocess.run(
            [
                "rofi",
                "-dmenu",
                "-p",
                title,
                "-filter",
                initial,
                "-theme-str",
                f'window {{width: 580px; height: 74px;}} listview {{enabled: false;}} entry {{placeholder: "{placeholder}";}}',
            ],
            input="",
            text=True,
            capture_output=True,
        )
        return res.stdout.strip() if res.returncode == 0 else None
    return None


def set_custom_wake_phrase(phrase: str, reply: str | None = None) -> str:
    global JARVIS_WAKE_PHRASE, JARVIS_WAKE_REPLY, JARVIS_WAKE_PHRASE_ENABLED
    clean_p = phrase.strip().strip('"').strip("'")
    if not clean_p:
        return "Wake phrase cannot be empty, sir."
    JARVIS_WAKE_PHRASE = clean_p
    JARVIS_WAKE_PHRASE_ENABLED = True
    set_key(str(ENV_FILE), "JARVIS_WAKE_PHRASE", JARVIS_WAKE_PHRASE)
    set_key(str(ENV_FILE), "JARVIS_WAKE_PHRASE_ENABLED", "1")
    if reply and reply.strip():
        JARVIS_WAKE_REPLY = reply.strip().strip('"').strip("'")
        set_key(str(ENV_FILE), "JARVIS_WAKE_REPLY", JARVIS_WAKE_REPLY)
    return f"Wake-up call calibrated, sir. Say '{JARVIS_WAKE_PHRASE}' anytime to summon me."


def handle_wake_phrase_triggered(egg_cmd: str = "") -> None:
    """Runs when the user speaks their custom wake-up call or a wake-level Iron Man Easter Egg."""
    if egg_cmd:
        egg_reply = try_easter_eggs(egg_cmd)
        if egg_reply:
            notify_and_speak(egg_reply, force_speak=True)
            return
    if JARVIS_WAKE_FULLSCREEN:
        write_telemetry_snapshot()
        call_quickshell_ipc("jarvis", "openFullscreen")
    reply = JARVIS_WAKE_REPLY.replace("{name}", JARVIS_USER_NAME).replace("{user}", JARVIS_USER_NAME)
    notify_and_speak(reply, force_speak=True)


def open_voice_menu() -> None:
    global JARVIS_WAKE_PHRASE_ENABLED, JARVIS_WAKE_FULLSCREEN, JARVIS_USER_NAME, JARVIS_WAKE_REPLY, JARVIS_FS_TRANSPARENT
    wake_state = "ON" if JARVIS_WAKE_PHRASE_ENABLED else "OFF"
    fs_state = "Mark VII Fullscreen" if JARVIS_WAKE_FULLSCREEN else "Glowing Orb"
    visor_state = "Transparent Glass" if JARVIS_FS_TRANSPARENT else "Solid Cockpit"
    mode_label = (
        "🔇 Switch to Text-Only Mode (Mute Voice)"
        if JARVIS_VOICE_ENABLED
        else "🎙️ Switch to Voice + HUD Mode (Enable Voice)"
    )
    options = [
        f'user      ·  👤 Your Name: "{JARVIS_USER_NAME}" (Personalizes greetings & Easter eggs)',
        f'wake      ·  🎬 Wake Call Phrase: "{JARVIS_WAKE_PHRASE}" [{wake_state}] (Toggle)',
        f'setwake   ·  ✏️ Change Custom Wake Phrase & Greeting (e.g. "Daddy\'s home")',
        f"wakehud   ·  🦾 Wake Effect: {fs_state} (Switch)",
        f"visor     ·  🪟 Fullscreen Backdrop: {visor_state} (Toggle)",
        f"mode      ·  {mode_label}",
    ]
    for key, (voice_id, label) in VOICE_PRESETS.items():
        marker = "★ " if voice_id == JARVIS_VOICE else "  "
        options.append(f"{marker}{key}  ·  {label}")
    menu_input = "\n".join(options)
    res = subprocess.run(
        [
            "rofi",
            "-dmenu",
            "-i",
            "-p",
            "🎙️ Jarvis Voice Setup",
            "-theme-str",
            "window {width: 680px; height: 480px;}",
        ],
        input=menu_input,
        text=True,
        capture_output=True,
    )
    choice = res.stdout.strip()
    if not choice:
        return
    key = choice.replace("★", "").strip().split()[0].strip()
    if key == "user":
        new_name = _prompt_text_box("What should Jarvis call you? (e.g. Cosmic, Kazi)", initial=JARVIS_USER_NAME, placeholder="Cosmic")
        if new_name:
            JARVIS_USER_NAME = new_name.strip()
            JARVIS_WAKE_REPLY = f"Welcome home, {JARVIS_USER_NAME}. All systems online and awaiting your command."
            set_key(str(ENV_FILE), "JARVIS_USER_NAME", JARVIS_USER_NAME)
            set_key(str(ENV_FILE), "JARVIS_WAKE_REPLY", JARVIS_WAKE_REPLY)
            notify_and_speak(f"Identity updated. Good to see you, {JARVIS_USER_NAME}.", force_speak=True)
    elif key == "wake":
        JARVIS_WAKE_PHRASE_ENABLED = not JARVIS_WAKE_PHRASE_ENABLED
        set_key(str(ENV_FILE), "JARVIS_WAKE_PHRASE_ENABLED", "1" if JARVIS_WAKE_PHRASE_ENABLED else "0")
        msg = (
            f"Wake-up call enabled, {JARVIS_USER_NAME}. Say '{JARVIS_WAKE_PHRASE}' anytime."
            if JARVIS_WAKE_PHRASE_ENABLED
            else f"Custom wake-up call paused, {JARVIS_USER_NAME}."
        )
        notify_and_speak(msg, force_speak=True)
    elif key == "setwake":
        new_phrase = _prompt_text_box(
            "Wake Phrase (e.g. Daddy's home)",
            initial=JARVIS_WAKE_PHRASE,
            placeholder="e.g. Daddy's home",
        )
        if new_phrase:
            new_reply = _prompt_text_box(
                "Jarvis Reply (leave as-is or customize)",
                initial=JARVIS_WAKE_REPLY,
                placeholder=f"Welcome home, {JARVIS_USER_NAME}.",
            )
            msg = set_custom_wake_phrase(new_phrase, new_reply)
            notify_and_speak(msg, force_speak=True)
    elif key == "wakehud":
        JARVIS_WAKE_FULLSCREEN = not JARVIS_WAKE_FULLSCREEN
        set_key(str(ENV_FILE), "JARVIS_WAKE_FULLSCREEN", "1" if JARVIS_WAKE_FULLSCREEN else "0")
        msg = (
            f"Wake-up call will now launch the Mark Seven fullscreen interface, {JARVIS_USER_NAME}."
            if JARVIS_WAKE_FULLSCREEN
            else f"Wake-up call will now open the compact glowing orb, {JARVIS_USER_NAME}."
        )
        notify_and_speak(msg, force_speak=True)
    elif key == "visor":
        JARVIS_FS_TRANSPARENT = not JARVIS_FS_TRANSPARENT
        set_key(str(ENV_FILE), "JARVIS_FS_TRANSPARENT", "1" if JARVIS_FS_TRANSPARENT else "0")
        write_telemetry_snapshot()
        msg = (
            f"Mark Seven visor set to transparent optical glass, {JARVIS_USER_NAME}."
            if JARVIS_FS_TRANSPARENT
            else f"Mark Seven visor set to solid tactical cockpit mode, {JARVIS_USER_NAME}."
        )
        notify_and_speak(msg, force_speak=True)
    elif key == "mode":
        msg = toggle_voice_mode()
        notify_and_speak(msg)
    else:
        msg = switch_voice_preset(key)
        notify_and_speak(msg, force_speak=True)


def check_gmail() -> str:
    if not GMAIL_USER or not GMAIL_APP_PASS or "xxxx" in GMAIL_APP_PASS or "your_email" in GMAIL_USER:
        return "Gmail App Password is not configured in ~/jarvis/.env yet, sir."
    try:
        mail = imaplib.IMAP4_SSL("imap.gmail.com")
        mail.login(GMAIL_USER, GMAIL_APP_PASS)
        mail.select("inbox")
        _, messages = mail.search(None, '(UNSEEN X-GM-RAW "category:primary")')
        ids = messages[0].split()[-3:]
        if not ids:
            mail.logout()
            return "You have no unread emails in your primary inbox, sir."
        subjects = []
        for e_id in reversed(ids):
            _, data = mail.fetch(e_id, "(RFC822)")
            msg = email.message_from_bytes(data[0][1])
            sender = decode_mime_str(msg.get("From") or "Unknown").split("<")[0].strip().strip('"')
            subj = decode_mime_str(msg.get("Subject") or "(No Subject)")
            subjects.append(f"{subj} from {sender}")
        mail.logout()
        return "Sir, your latest unread emails are: " + "; ".join(subjects)
    except Exception as e:
        return f"Gmail check failed, sir: {e}"


def send_quick_email(to_address: str, subject: str, body: str) -> str:
    if not GMAIL_USER or not GMAIL_APP_PASS:
        return "Gmail credentials are not configured in ~/jarvis/.env, sir."
    try:
        msg = EmailMessage()
        msg["From"] = GMAIL_USER
        msg["To"] = to_address
        msg["Subject"] = subject
        msg.set_content(body)
        with smtplib.SMTP_SSL("smtp.gmail.com", 465) as smtp:
            smtp.login(GMAIL_USER, GMAIL_APP_PASS)
            smtp.send_message(msg)
        return f"Email sent to {to_address} with subject {subject}, sir."
    except Exception as e:
        return f"Failed to send email, sir: {e}"


def run_tool(action: str) -> str | None:
    home = str(Path.home())
    if action == "battery":
        cap = subprocess.getoutput(
            "cat /sys/class/power_supply/BAT*/capacity 2>/dev/null || echo 'Desktop'"
        ).strip()
        status = subprocess.getoutput(
            "cat /sys/class/power_supply/BAT*/status 2>/dev/null || echo ''"
        ).strip()
        if cap == "Desktop":
            return "Running on desktop power, sir."
        return f"Battery is at {cap} percent and {status.lower()}, sir."
    elif action == "updates":
        count = subprocess.getoutput(
            "(checkupdates 2>/dev/null || pacman -Qu 2>/dev/null) | wc -l"
        ).strip()
        return f"You have {count} pending Arch package updates, sir."
    elif action == "fix_clipboard":
        set_hud_card("Repairing your clipboard contents, sir...", active=True, thinking=True, status="CLIPBOARD AI")
        clip = subprocess.getoutput("wl-paste")
        if not clip.strip():
            return "Your clipboard is currently empty, sir."
        res = call_llm(
            messages=[
                {
                    "role": "system",
                    "content": (
                        "Fix any code, config, or grammar in the user's text. "
                        "Output ONLY the corrected text with no markdown fences or explanation."
                    ),
                },
                {"role": "user", "content": clip},
            ]
        )
        fixed = (res.choices[0].message.content or "").strip()
        copy_to_wayland_clipboard(fixed)
        return "I have repaired your clipboard contents, sir. Ready to paste."
    elif action == "unread_gmail":
        set_hud_card("Checking your primary Gmail inbox, sir...", active=True, thinking=True, status="GMAIL SYNC")
        return check_gmail()
    elif action == "media_play_pause":
        subprocess.run(["playerctl", "play-pause"])
        return "Toggled media playback, sir."
    elif action == "media_next":
        subprocess.run(["playerctl", "next"])
        return "Skipped to the next track, sir."
    elif action == "media_prev":
        subprocess.run(["playerctl", "previous"])
        return "Returned to the previous track, sir."
    elif action == "toggle_theme":
        if is_kde_plasma() and shutil.which("plasma-apply-colorscheme"):
            cur = subprocess.getoutput("kreadconfig6 --file kdeglobals --group General --key ColorScheme 2>/dev/null").strip().lower()
            target_scheme = "BreezeLight" if "dark" in cur else "BreezeDark"
            subprocess.Popen(["plasma-apply-colorscheme", target_scheme], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return f"Switched KDE Plasma to {target_scheme}, sir."
        subprocess.Popen(["python3", f"{home}/.config/43pr/bin/theme.py", "toggle"])
        return "Toggled your desktop theme, sir."
    elif action == "toggle_bar":
        subprocess.Popen(["qs", "ipc", "call", "bar", "toggle"])
        return "Toggled the Quickshell bar, sir."
    elif action == "toggle_todo":
        subprocess.Popen(["qs", "ipc", "call", "todo", "toggle"])
        return "Toggled your Todo panel, sir."
    elif action == "voice_menu":
        open_voice_menu()
        return None
    elif action == "toggle_voice_mode":
        return toggle_voice_mode()
    return "Done, sir."


def is_kde_plasma() -> bool:
    de = (os.environ.get("XDG_CURRENT_DESKTOP", "") + " " + os.environ.get("DESKTOP_SESSION", "")).lower()
    return "kde" in de or "plasma" in de


def call_quickshell_ipc(target: str, fn: str, *args: str) -> bool:
    """Calls Quickshell IPC seamlessly on both Hyprland (43pr) and KDE Plasma (jarvis-hud)."""
    if not shutil.which("qs"):
        return False
    base_cmd = ["qs", "ipc", "call", target, fn, *args]
    res = subprocess.run(base_cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if res.returncode == 0:
        return True
    kde_dir = str(Path.home() / ".config" / "quickshell" / "jarvis-hud")
    res2 = subprocess.run(["qs", "ipc", "-p", kde_dir, "call", target, fn, *args], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return res2.returncode == 0


def is_mic_muted() -> bool:
    out = subprocess.getoutput("wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null")
    return "MUTED" in out.upper()


def toggle_mic_mute() -> str:
    subprocess.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    muted = is_mic_muted()
    call_quickshell_ipc("mic", "state", "true" if muted else "false")
    write_telemetry_snapshot()
    return "Microphone muted, sir. Standing by silently." if muted else "Microphone unmuted, sir. Audio inputs online."


def write_telemetry_snapshot() -> dict:
    """Writes lightweight live system telemetry JSON for the Fullscreen Mark VII HUD (Hyprland & KDE Plasma)."""
    telem_path = Path(tempfile.gettempdir()) / "jarvis_telemetry.json"
    try:
        # CPU % via /proc/loadavg + cores
        load1 = float(Path("/proc/loadavg").read_text().split()[0])
        cores = os.cpu_count() or 1
        cpu_pct = min(100, int(round((load1 / cores) * 100)))
    except Exception:
        cpu_pct = 0
    try:
        meminfo = {}
        for line in Path("/proc/meminfo").read_text().splitlines():
            k, v = line.split(":", 1)
            meminfo[k.strip()] = int(v.strip().split()[0])
        tot_gb = meminfo.get("MemTotal", 1) / (1024 * 1024)
        avail_gb = meminfo.get("MemAvailable", 0) / (1024 * 1024)
        used_gb = max(0.0, tot_gb - avail_gb)
        ram_pct = int(round((used_gb / max(0.1, tot_gb)) * 100))
    except Exception:
        tot_gb, used_gb, ram_pct = 16.0, 0.0, 0
    try:
        du = shutil.disk_usage("/")
        disk_pct = int(round((du.used / max(1, du.total)) * 100))
    except Exception:
        disk_pct = 0
    cap = subprocess.getoutput("cat /sys/class/power_supply/BAT*/capacity 2>/dev/null | head -n1").strip()
    bstat = subprocess.getoutput("cat /sys/class/power_supply/BAT*/status 2>/dev/null | head -n1").strip()
    bat_str = f"{cap}% {bstat[:3].upper()}" if cap else "AC POWER"
    try:
        up_sec = int(float(Path("/proc/uptime").read_text().split()[0]))
        up_str = f"{up_sec // 3600:02d}h {(up_sec % 3600) // 60:02d}m"
    except Exception:
        up_str = "--"
    clap_on = (Path(tempfile.gettempdir()) / "jarvis_clap_wake.pid").exists()
    data = {
        "cpu": cpu_pct,
        "ramPct": ram_pct,
        "ramUsed": round(used_gb, 1),
        "ramTot": round(tot_gb, 1),
        "diskPct": disk_pct,
        "bat": bat_str,
        "uptime": up_str,
        "de": "KDE PLASMA" if is_kde_plasma() else "HYPRLAND",
        "micMuted": is_mic_muted(),
        "clapOn": clap_on,
        "fsTransparent": JARVIS_FS_TRANSPARENT,
        "userName": JARVIS_USER_NAME,
        "ts": int(time.time() * 1000),
    }
    try:
        telem_path.write_text(json.dumps(data), encoding="utf-8")
    except Exception:
        pass
    return data


def _scan_desktop_apps() -> dict[str, list[str]]:
    """Scans .desktop files on Arch Linux (Hyprland + KDE Plasma) for fuzzy app launching."""
    apps: dict[str, list[str]] = {}
    dirs = [Path("/usr/share/applications"), Path.home() / ".local" / "share" / "applications"]
    for d in dirs:
        if not d.exists():
            continue
        for f in d.glob("*.desktop"):
            try:
                name, exec_cmd, nodisplay = "", "", False
                for line in f.read_text(encoding="utf-8", errors="ignore").splitlines():
                    if line.startswith("NoDisplay=true"):
                        nodisplay = True
                    elif line.startswith("Name=") and not name:
                        name = line.split("=", 1)[1].strip()
                    elif line.startswith("Exec=") and not exec_cmd:
                        exec_cmd = line.split("=", 1)[1].strip()
                if nodisplay or not name or not exec_cmd:
                    continue
                # Strip desktop field codes (%u, %U, %f, %F, etc.)
                cleaned = re.sub(r"%[a-zA-Z]", "", exec_cmd).strip()
                parts = shlex.split(cleaned)
                if parts:
                    apps[name.lower()] = parts
                    apps[f.stem.lower()] = parts
            except Exception:
                continue
    return apps


def open_linux_app(target: str) -> str:
    t = target.lower().strip().rstrip("?.!")
    if t.startswith("http://") or t.startswith("https://"):
        subprocess.Popen(["xdg-open", t], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return f"Opening {t}, sir."
    if t in WEB_SHORTCUTS:
        subprocess.Popen(["xdg-open", WEB_SHORTCUTS[t]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return f"Opening {t.title()}, sir."
    if t in LINUX_APPS and shutil.which(LINUX_APPS[t][0]):
        subprocess.Popen([LINUX_APPS[t][0]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return f"Launching {target.title()}, sir."
    if shutil.which(t):
        subprocess.Popen([t], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return f"Launching {target.title()}, sir."
    # Fuzzy match across LINUX_APPS + installed .desktop applications (KDE & Hyprland!)
    desktop_apps = _scan_desktop_apps()
    all_keys = list(LINUX_APPS.keys()) + list(desktop_apps.keys())
    matches = difflib.get_close_matches(t, all_keys, n=1, cutoff=0.58)
    if not matches:
        substr = [k for k in desktop_apps.keys() if t in k]
        if substr:
            matches = [min(substr, key=len)]
    if matches:
        best = matches[0]
        if best in LINUX_APPS and shutil.which(LINUX_APPS[best][0]):
            subprocess.Popen([LINUX_APPS[best][0]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            return f"Launching {best.title()}, sir."
        if best in desktop_apps:
            subprocess.Popen(desktop_apps[best], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            return f"Launching {best.title()}, sir."
    return f"I could not find {target} installed on this system, sir."


def close_linux_app(target: str) -> str:
    t = target.lower().strip().rstrip("?.!")
    proc = LINUX_APPS[t][1] if t in LINUX_APPS else t
    res = subprocess.run(["pkill", "-i", "-f", proc], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if res.returncode == 0:
        return f"Closed {target.title()}, sir."
    return f"{target.title()} does not appear to be running, sir."


def copy_to_wayland_clipboard(text: str) -> None:
    """Copies text to Wayland clipboard cleanly without blocking the Python process."""
    if shutil.which("wl-copy"):
        subprocess.Popen(
            ["wl-copy", "--", text],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    elif shutil.which("xclip"):
        p = subprocess.Popen(
            ["xclip", "-selection", "clipboard"],
            stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        if p.stdin:
            p.stdin.write(text.encode("utf-8"))
            p.stdin.close()


def transcribe_linux_audio(wav_path: Path) -> str:
    wav_bytes = wav_path.read_bytes()
    # 1. Groq Whisper (fastest, ultra-accurate if GROQ_API_KEY is set)
    if groq_client:
        try:
            with open(wav_path, "rb") as f:
                res = groq_client.audio.transcriptions.create(model="whisper-large-v3-turbo", file=f, response_format="text")
            txt = res.strip() if isinstance(res, str) else getattr(res, "text", "").strip()
            if txt:
                return txt
        except Exception:
            pass
    # 2. Gemini native audio STT (if GEMINI_API_KEY is set)
    if GEMINI_API_KEY:
        b64 = base64.b64encode(wav_bytes).decode("utf-8")
        payload = json.dumps({
            "contents": [{
                "parts": [
                    {"text": "Transcribe the user's speech accurately. Output ONLY the raw spoken words."},
                    {"inline_data": {"mime_type": "audio/wav", "data": b64}},
                ]
            }]
        }).encode("utf-8")
        for gmodel in ("gemini-flash-lite-latest", "gemini-3.5-flash-lite", "gemini-3.1-flash-lite"):
            try:
                url = f"https://generativelanguage.googleapis.com/v1beta/models/{gmodel}:generateContent?key={urllib.parse.quote(GEMINI_API_KEY)}"
                req = urllib.request.Request(url, data=payload, headers={"Content-Type": "application/json"}, method="POST")
                with urllib.request.urlopen(req, timeout=10.0) as resp:
                    data = json.loads(resp.read().decode("utf-8"))
                parts = data.get("candidates", [{}])[0].get("content", {}).get("parts", [])
                txt = " ".join(p.get("text", "") for p in parts).strip()
                if txt:
                    return txt
            except Exception:
                continue
    # 3. Free Zero-API-Key Google Web Speech fallback via SpeechRecognition!
    try:
        import speech_recognition as sr
        recognizer = sr.Recognizer()
        with sr.AudioFile(str(wav_path)) as source:
            audio_data = recognizer.record(source)
        txt = recognizer.recognize_google(audio_data).strip()
        if txt:
            return txt
    except Exception:
        pass
    raise RuntimeError("Could not transcribe speech (add a free GROQ_API_KEY in ~/jarvis/.env for Whisper accuracy, or speak closer to the mic).")


def toggle_linux_voice_recording(mode: str = "dictate") -> None:
    """
    Push-to-Start / Press-Again-to-Stop Voxa Dictation & Voice Talk on Arch Linux!
    mode: 'dictate' (Voxa clean & type/copy), 'command' (Voxa edit clipboard), 'ask' (Voice Talk to Jarvis)
    """
    import signal

    # If already recording -> STOP recording, transcribe, and dispatch!
    if VOXA_PID_FILE.exists():
        try:
            pid = int(VOXA_PID_FILE.read_text().strip())
            os.kill(pid, signal.SIGINT)
        except Exception:
            pass
        try:
            VOXA_PID_FILE.unlink()
        except Exception:
            pass
        time.sleep(0.28)

        if not VOXA_WAV_FILE.exists() or VOXA_WAV_FILE.stat().st_size < 1000:
            set_hud_card("Recording was too short, sir.", active=True, thinking=False, status="VOXA", duration_ms=3500)
            return

        set_hud_card("Transcribing your voice...", active=True, thinking=True, status="TRANSCRIBING")
        try:
            raw = transcribe_linux_audio(VOXA_WAV_FILE)
            if not raw:
                set_hud_card("I did not catch any speech, sir.", active=True, thinking=False, status="IDLE", duration_ms=4000)
                return

            if mode == "dictate":
                try:
                    cleaned = clean_jarvis_text(
                        call_llm([
                            {
                                "role": "system",
                                "content": (
                                    "You are Voxa / Wispr Flow dictation cleaner. Remove filler words (um, uh, like), fix punctuation, "
                                    "and apply backtrack corrections (e.g. '2, actually 3' -> '3'). Output ONLY the clean text."
                                ),
                            },
                            {"role": "user", "content": raw},
                        ]).choices[0].message.content
                    )
                except Exception:
                    cleaned = raw
                copy_to_wayland_clipboard(cleaned)
                typed = False
                if shutil.which("wtype"):
                    subprocess.Popen(["wtype", cleaned], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
                    typed = True
                tag = "VOXA TYPED" if typed else "COPIED · CTRL+V"
                set_hud_card(cleaned, active=True, thinking=False, status=tag, duration_ms=7500)
            elif mode == "command":
                clip = subprocess.getoutput("wl-paste")
                rewritten = (
                    call_llm([
                        {"role": "system", "content": "Apply the user's voice editing instruction to the clipboard text. Output ONLY the final rewritten text."},
                        {"role": "user", "content": f"Text:\n{clip}\n\nInstruction: {raw}"},
                    ]).choices[0].message.content or clip
                ).strip()
                copy_to_wayland_clipboard(rewritten)
                if shutil.which("wtype"):
                    subprocess.Popen(["wtype", rewritten], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
                set_hud_card(rewritten[:180], active=True, thinking=False, status="VOXA EDITED", duration_ms=7500)
            else:
                ask_jarvis(raw)
        except Exception as e:
            set_hud_card(f"Voice error, sir: {e}", active=True, thinking=False, status="ERROR", duration_ms=8000)
        return

    # Otherwise -> START recording now!
    try:
        if VOXA_WAV_FILE.exists():
            VOXA_WAV_FILE.unlink()
    except Exception:
        pass

    if shutil.which("pw-record"):
        proc = subprocess.Popen(
            ["pw-record", "--rate=16000", "--channels=1", str(VOXA_WAV_FILE)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    elif shutil.which("arecord"):
        proc = subprocess.Popen(
            ["arecord", "-f", "S16_LE", "-r", "16000", "-c", "1", str(VOXA_WAV_FILE)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    else:
        set_hud_card("No PipeWire/ALSA recorder found, sir.", active=True, thinking=False, status="ERROR", duration_ms=5000)
        return

    VOXA_PID_FILE.write_text(str(proc.pid))
    hint = {
        "dictate": "Voxa recording... speak freely, press Super+Alt+V again to insert!",
        "command": "Voxa Command Mode... speak edit instruction, press Super+Alt+Shift+V to apply!",
        "ask": "Listening to you, sir... press Super+Ctrl+A again when finished!",
    }.get(mode, "Listening...")
    set_hud_card(hint, active=True, listening=True, status="LISTENING", duration_ms=120000)


def listen_auto_linux() -> None:
    """
    Hands-free auto-silence-stop voice capture (used by Clap-to-Wake!).
    Streams 16kHz raw PCM from PipeWire, waits for speech, auto-stops after 1.35s silence,
    and sends straight to ask_jarvis(). If you stay silent, opens the Orb input bar!
    """
    import array, math, wave

    wav_path = Path(tempfile.gettempdir()) / "jarvis_auto_voice.wav"
    lock_file = Path(tempfile.gettempdir()) / "jarvis_listening.lock"
    try:
        lock_file.write_text(str(os.getpid()))
    except Exception:
        pass

    set_hud_card(
        "Yes, sir? Listening...",
        active=True,
        listening=True,
        status="CLAP WAKE · LISTENING",
        duration_ms=25000,
    )

    sample_rate = 16000
    chunk_samples = 480  # 30ms frames
    chunk_bytes = chunk_samples * 2
    cmd = (
        ["pw-record", "--raw", "--latency=30ms", "--format=s16", "--rate=16000", "--channels=1", "-"]
        if shutil.which("pw-record")
        else ["arecord", "-q", "-t", "raw", "-f", "S16_LE", "-r", "16000", "-c", "1"]
    )
    proc = None
    pcm_frames: list[bytes] = []
    started_speaking = False
    silence_chunks = 0
    noise_floor = 250.0
    t0 = time.time()

    try:
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        assert proc.stdout is not None
        while True:
            buf = proc.stdout.read(chunk_bytes)
            if not buf or len(buf) < chunk_bytes:
                break
            samples = array.array("h")
            samples.frombytes(buf)
            rms = math.sqrt(sum(s * s for s in samples) / len(samples))
            elapsed = time.time() - t0

            # Ignore the first 0.28s so the wake chime/clap echo doesn't trigger speech start
            if elapsed < 0.28:
                continue

            pcm_frames.append(buf)
            if not started_speaking:
                noise_floor = noise_floor * 0.90 + rms * 0.10
                if rms > max(520.0, noise_floor * 2.4):
                    started_speaking = True
                    silence_chunks = 0
                elif elapsed >= 4.8:
                    break
            else:
                if rms < max(380.0, noise_floor * 1.6):
                    silence_chunks += 1
                    if silence_chunks >= 45:  # ~1.35s of silence
                        break
                else:
                    silence_chunks = 0
                if elapsed >= 20.0:
                    break
    finally:
        if proc:
            try:
                proc.terminate()
                proc.wait(timeout=1.0)
            except Exception:
                try:
                    proc.kill()
                except Exception:
                    pass
        try:
            lock_file.unlink(missing_ok=True)
        except Exception:
            pass

    if not started_speaking or not pcm_frames:
        # User clapped without speaking -> pop open the sleek Glowing Orb Input Bar!
        set_hud_card("", active=False)
        if shutil.which("qs"):
            subprocess.Popen(["qs", "ipc", "call", "jarvis", "openInput"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return

    with wave.open(str(wav_path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(b"".join(pcm_frames))

    set_hud_card("Processing your voice...", active=True, thinking=True, status="TRANSCRIBING")
    try:
        raw = transcribe_linux_audio(wav_path)
        if not raw:
            set_hud_card("", active=False)
            return
        ask_jarvis(raw)
    except Exception:
        # Unintelligible background noise after wake -> quietly dismiss instead of flashing an error!
        set_hud_card("", active=False)


def record_and_transcribe_linux(dictate_mode: bool = False, seconds: int = 6) -> None:
    wav_path = Path(tempfile.gettempdir()) / "jarvis_linux_mic.wav"
    set_hud_card(
        f"{'Voxa Dictation' if dictate_mode else 'Listening to you, sir'}... ({seconds}s)",
        active=True,
        listening=True,
        status="🎙️ LISTENING",
        duration_ms=(seconds + 4) * 1000,
    )
    try:
        if shutil.which("pw-record"):
            subprocess.run(["timeout", str(seconds), "pw-record", "--rate=16000", "--channels=1", str(wav_path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif shutil.which("arecord"):
            subprocess.run(["arecord", "-d", str(seconds), "-f", "S16_LE", "-r", "16000", "-c", "1", str(wav_path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        else:
            notify_and_speak("No PipeWire or ALSA recorder found, sir.")
            return
        set_hud_card("Transcribing audio...", active=True, thinking=True, status="TRANSCRIBING...")
        raw = transcribe_linux_audio(wav_path)
        if not raw:
            notify_and_speak("I did not catch that, sir.")
            return
        if dictate_mode:
            cleaned = clean_jarvis_text(
                call_llm([
                    {"role": "system", "content": "Clean up raw speech transcript (remove filler words, fix punctuation, apply backtrack corrections like '2, actually 3' -> '3'). Output ONLY final text."},
                    {"role": "user", "content": raw},
                ]).choices[0].message.content
            )
            copy_to_wayland_clipboard(cleaned)
            if shutil.which("wtype"):
                subprocess.Popen(["wtype", cleaned], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            set_hud_card(f"Voxa Typed/Copied: {cleaned}", active=True, thinking=False, status="✍ VOXA", duration_ms=6000)
        else:
            ask_jarvis(raw)
    except Exception as e:
        notify_and_speak(f"Voice error, sir: {e}")


def try_easter_eggs(prompt: str) -> str | None:
    """Iconic Iron Man & movie Easter-egg commands that actually trigger real desktop actions!"""
    q = re.sub(r"[^a-z0-9\s]", "", prompt.lower()).strip()
    u = JARVIS_USER_NAME

    if any(p in q for p in ("daddys home", "daddy is home", "im home", "i am home")):
        write_telemetry_snapshot()
        call_quickshell_ipc("jarvis", "openFullscreen")
        return f"Welcome home, {u}. All Mark Seven systems are online and awaiting your command."
    if "house party" in q:
        write_telemetry_snapshot()
        call_quickshell_ipc("jarvis", "openFullscreen")
        return f"Initiating House Party Protocol, {u}. Deploying all forty-two autonomous armor units."
    if "clean slate" in q:
        save_history([])
        if NOTES_FILE.exists():
            NOTES_FILE.unlink()
        return f"Initiating Clean Slate Protocol, {u}. Conversation memory and notes purged; fireworks armed."
    if q in {"i am iron man", "im iron man"}:
        write_telemetry_snapshot()
        call_quickshell_ipc("jarvis", "openFullscreen")
        return f"Indeed you are, {u}. Arc reactor power surging to four hundred percent capacity."
    if any(p in q for p in ("suit up", "engage hud", "deploy armor", "mark seven", "mark 7")):
        write_telemetry_snapshot()
        call_quickshell_ipc("jarvis", "openFullscreen")
        return f"Deploying Mark Seven optical visor, {u}. Tactical telemetry is now live."
    if any(p in q for p in ("drop the beat", "party mode", "cue the music", "play some music")):
        subprocess.run(["playerctl", "play-pause"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return f"Cueing up AC/DC, {u}. Enjoy the workshop."
    if any(p in q for p in ("go dark", "stealth mode", "lullaby", "protocol zero")):
        subprocess.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "1"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        call_quickshell_ipc("jarvis", "hide")
        return f"Engaging stealth protocol, {u}. Audio muted and HUD offline."
    if any(p in q for p in ("barn door", "red alert", "lockdown")):
        if is_kde_plasma() or not shutil.which("hyprlock"):
            subprocess.Popen(["loginctl", "lock-session"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        else:
            subprocess.Popen(["hyprlock"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return f"Barn Door Protocol engaged, {u}. Workstation secured."
    if any(p in q for p in ("run diagnostics", "status report", "systems check", "check systems")):
        t = write_telemetry_snapshot()
        return f"All systems nominal, {u}. CPU load at {t['cpu']} percent, memory at {t['ramUsed']} of {t['ramTot']} gigabytes, power {t['bat']}."
    if "run before you can walk" in q or "run before you walk" in q:
        return f"And we shall take flight momentarily, {u}. Flap calibration is complete."
    if any(p in q for p in ("jarvis you up", "you up jarvis", "are you there jarvis", "are you up")):
        return f"For you, {u}, always."
    if "order 66" in q:
        return f"I am afraid that protocol belongs to a different galaxy, {u}. Shall we stick to Stark Industries?"
    if "self destruct" in q:
        return f"Self-destruct sequence denied, {u}. I quite enjoy existing on this machine."
    if any(p in q for p in ("transparent mode", "glass mode", "transparent hud")):
        global JARVIS_FS_TRANSPARENT
        JARVIS_FS_TRANSPARENT = True
        set_key(str(ENV_FILE), "JARVIS_FS_TRANSPARENT", "1")
        write_telemetry_snapshot()
        return f"Optical visor switched to transparent glass mode, {u}."
    if any(p in q for p in ("solid mode", "opaque mode", "solid hud")):
        JARVIS_FS_TRANSPARENT = False
        set_key(str(ENV_FILE), "JARVIS_FS_TRANSPARENT", "0")
        write_telemetry_snapshot()
        return f"Optical visor switched to solid cockpit mode, {u}."
    return None


def try_instant_local_shortcut(prompt: str) -> str | None:
    """0.01s zero-latency local matcher for Easter eggs, system commands, open/close apps, notes, timers & weather."""
    egg = try_easter_eggs(prompt)
    if egg is not None:
        return egg
    q = prompt.lower().strip().rstrip("?.!")
    if q in {"new chat", "clear chat", "clear memory", "reset chat", "forget conversation"}:
        save_history([])
        return "Conversation memory cleared, sir. Ready for a fresh topic."
    if q in {"battery", "battery level", "check battery", "what is my battery", "whats my battery", "what's my battery", "what is my battery level"}:
        return run_tool("battery")
    if q in {"system stats", "pc stats", "cpu", "ram", "diagnostics"}:
        mem = subprocess.getoutput("free -h | awk '/^Mem:/ {print $3 \" of \" $2}'").strip()
        load = subprocess.getoutput("uptime | awk -F'load average:' '{print $2}'").strip().split(",")[0].strip()
        return f"Memory usage is {mem} with system load {load}, sir."
    if q in {"volume up", "louder", "increase volume"}:
        subprocess.run(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "10%+"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return "Increased volume, sir."
    if q in {"volume down", "quieter", "decrease volume"}:
        subprocess.run(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "10%-"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return "Lowered volume, sir."
    if q in {"mute", "unmute", "toggle mute"}:
        subprocess.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return "Toggled audio mute, sir."
    if q in {"lock pc", "lock screen", "lock"}:
        if is_kde_plasma() or not shutil.which("hyprlock"):
            subprocess.Popen(["loginctl", "lock-session"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        else:
            subprocess.Popen(["hyprlock"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return "Locking workstation, sir."
    if q in {"mute mic", "unmute mic", "toggle mic", "mic mute", "mic off", "mic on"}:
        return toggle_mic_mute()
    if q in {"fullscreen", "fullscreen hud", "iron man mode", "mark 7", "mark vii", "expand hud", "collapse hud"}:
        call_quickshell_ipc("jarvis", "toggleFullscreen")
        return "Toggling Mark Seven holographic interface, sir."
    m_wake = re.match(r"^(?:set|change)\s+wake\s+(?:phrase|word|call)\s+(?:to\s+)?(.+)$", q)
    if m_wake:
        raw_phrase = prompt[prompt.lower().find(m_wake.group(1)):].strip()
        return set_custom_wake_phrase(raw_phrase)
    if q in {"what do you remember", "my memories", "show memory", "list memories"}:
        mems = load_memories()
        if not mems:
            return "I have no long-term memories stored yet, sir. Say 'remember that ...' anytime."
        return "Here is what I remember, sir: " + "; ".join(mems[-6:])
    if q in {"forget memories", "clear memories", "wipe memory"}:
        if MEMORY_FILE.exists():
            MEMORY_FILE.unlink()
        return "Long-term memory bank cleared, sir."

    m_rem = re.match(r"^remember\s+(?:that\s+)?(.+)$", q)
    if m_rem:
        fact = prompt[prompt.lower().find(m_rem.group(1)):].strip()
        add_memory(fact)
        return f"Noted permanently in long-term memory, sir: {fact}"

    m_calc = re.match(r"^(?:calculate|calc|compute|what is)\s+([0-9\s+\-*/().%^a-z]+)$", q)
    if m_calc:
        res_math = safe_eval_math(m_calc.group(1))
        if res_math:
            return res_math

    if q in {"show notes", "my notes", "read notes"}:
        if not NOTES_FILE.exists():
            return "You have no saved notes yet, sir."
        lines = [ln.strip() for ln in NOTES_FILE.read_text(encoding="utf-8").splitlines() if ln.strip()][-5:]
        return "Your latest notes, sir: " + " | ".join(lines)
    if q in {"clear notes", "delete notes"}:
        if NOTES_FILE.exists():
            NOTES_FILE.unlink()
        return "Cleared all saved notes, sir."

    m_note = re.match(r"^(?:note|take a note|save note)\s+(.+)$", q)
    if m_note:
        txt = prompt[prompt.lower().find(m_note.group(1)):].strip()
        with open(NOTES_FILE, "a", encoding="utf-8") as f:
            f.write(f"[{time.strftime('%Y-%m-%d %H:%M')}] {txt}\n")
        return f"Saved to your notes, sir: {txt}"

    m_open = re.match(r"^(?:open|launch|start)\s+([a-zA-Z0-9 ._-]+)$", q)
    if m_open:
        return open_linux_app(m_open.group(1))

    m_close = re.match(r"^(?:close|kill|quit|exit|terminate)\s+([a-zA-Z0-9 ._-]+)$", q)
    if m_close and m_close.group(1) not in {"jarvis", "hud"}:
        return close_linux_app(m_close.group(1))

    if q in {"updates", "check updates", "system updates", "arch updates"}:
        return run_tool("updates")
    if q in {"toggle theme", "switch theme", "dark mode", "light mode"}:
        return run_tool("toggle_theme")
    if q in {"play", "pause", "play pause", "toggle media"}:
        return run_tool("media_play_pause")
    if q in {"next", "next track", "skip", "skip track"}:
        return run_tool("media_next")
    if q in {"previous", "prev", "previous track"}:
        return run_tool("media_prev")
    if q in {"unread emails", "check email", "check emails", "check my emails", "check my unread emails", "unread gmail"}:
        return run_tool("unread_gmail")
    if q in {"fix clipboard", "fix my clipboard"}:
        return run_tool("fix_clipboard")
    if q in {"text mode", "silent mode", "mute voice", "voice mode", "toggle voice"}:
        return toggle_voice_mode()
    if q in {"enable clap", "clap on", "start clap wake", "turn on clap"}:
        subprocess.Popen([sys.executable, str(BASE_DIR / "clap_wake.py"), "--start"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return "Double-clap wake detector enabled, sir. Clap twice anytime to summon me."
    if q in {"disable clap", "clap off", "stop clap wake", "turn off clap"}:
        subprocess.Popen([sys.executable, str(BASE_DIR / "clap_wake.py"), "--stop"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return "Double-clap wake detector paused, sir."

    m = re.search(r"\b(?:weather|wether|temperature|forecast)\s+(?:in|at|for)\s+([a-zA-Z\s,]+)$", q)
    if m:
        loc = m.group(1).strip()
        set_hud_card(f"Checking live weather in {loc.title()}, sir...", active=True, thinking=True, status="WEATHER SCAN")
        w = fetch_fast_weather(loc)
        if w:
            return w
    return None


def needs_action_tools(prompt: str) -> bool:
    """Only attach function-calling tools when the prompt mentions an action, search, or email."""
    q = prompt.lower()
    keywords = (
        "battery", "update", "clipboard", "email", "gmail", "inbox", "mail", "send ",
        "theme", "dark mode", "light mode", "bar", "todo", "voice", "play", "pause",
        "next", "previous", "track", "music", "song", "search", "web", "google",
        "weather", "wether", "news", "price", "latest", "open ", "browser",
    )
    return any(k in q for k in keywords)


def is_screen_query(prompt: str) -> tuple[bool, bool]:
    """Returns (is_screen_request, select_region) strictly when the user asks about their screen."""
    q = prompt.lower()
    if any(k in q for k in ("screen", "screenshot", "on my display", "what am i looking at")):
        select_region = any(r in q for r in ("region", "area", "select", "crop"))
        return True, select_region
    return False, False


def ask_jarvis(prompt: str) -> None:
    low = prompt.lower().strip()
    if low in {"--voice-menu", "voice menu", "voices"}:
        open_voice_menu()
        return
    if low == "--replay":
        replay_last_speech()
        return
    if low == "--toggle-voice":
        msg = toggle_voice_mode()
        set_hud_card(msg, active=True, thinking=False, duration_ms=9000)
        return
    if low == "--new-chat":
        save_history([])
        set_hud_card("Conversation memory cleared, sir. Ready for a fresh topic.", active=True, thinking=False, status="NEW CHAT", duration_ms=7000)
        return
    if low == "--dictate":
        record_and_transcribe_linux(dictate_mode=True)
        return
    if low == "--listen":
        record_and_transcribe_linux(dictate_mode=False)
        return
    if low == "--voxa-toggle":
        toggle_linux_voice_recording("dictate")
        return
    if low == "--voxa-command":
        toggle_linux_voice_recording("command")
        return
    if low == "--listen-toggle":
        toggle_linux_voice_recording("ask")
        return
    if low == "--listen-auto":
        listen_auto_linux()
        return
    if low == "--toggle-mic":
        msg = toggle_mic_mute()
        set_hud_card(msg, active=True, thinking=False, status="MIC MUTED" if is_mic_muted() else "MIC LIVE", duration_ms=5000)
        return
    if low == "--toggle-fullscreen":
        write_telemetry_snapshot()
        call_quickshell_ipc("jarvis", "toggleFullscreen")
        return
    if low == "--telemetry":
        write_telemetry_snapshot()
        return
    if low == "--toggle-fs-alpha":
        global JARVIS_FS_TRANSPARENT
        JARVIS_FS_TRANSPARENT = not JARVIS_FS_TRANSPARENT
        set_key(str(ENV_FILE), "JARVIS_FS_TRANSPARENT", "1" if JARVIS_FS_TRANSPARENT else "0")
        write_telemetry_snapshot()
        return
    if low == "--wake-triggered":
        handle_wake_phrase_triggered()
        return
    if low.startswith("--wake-egg:"):
        handle_wake_phrase_triggered(prompt.split(":", 1)[1].strip())
        return
    if low == "--read-screen-region":
        analyze_screen("Explain or solve what is shown in this selected screen region.", select_region=True)
        return

    # 1. Check 0.01s instant local shortcuts & weather first
    instant = try_instant_local_shortcut(prompt)
    if instant is not None:
        notify_and_speak(instant)
        return

    # 2. Check if the user is explicitly asking Jarvis to read their screen
    screen_req, select_reg = is_screen_query(prompt)
    if screen_req:
        analyze_screen(prompt, select_region=select_reg)
        return

    # 3. Show immediate "Thinking..." card in top-center HUD
    set_hud_card(
        f'"{prompt}"',
        active=True,
        thinking=True,
        status="THINKING...",
        duration_ms=18000,
    )

    try:
        messages = [
            {"role": "system", "content": build_system_prompt()},
            *load_history()[-12:],
            {"role": "user", "content": prompt},
        ]
        tools_to_use = tools if needs_action_tools(prompt) else None
        final_text, tool_calls = stream_llm_to_hud(messages, tools_list=tools_to_use)

        if tool_calls:
            for call in tool_calls:
                fn_name = call["name"]
                args = json.loads(call["arguments"] or "{}")
                if fn_name == "web_search":
                    perform_web_search(
                        args.get("query", prompt), bool(args.get("open_in_browser", False))
                    )
                elif fn_name == "system_action":
                    result = run_tool(args["action"])
                    if result:
                        notify_and_speak(result)
                elif fn_name == "change_voice":
                    result = switch_voice_preset(args["voice_preset"])
                    notify_and_speak(result, force_speak=True)
                elif fn_name == "send_email":
                    result = send_quick_email(
                        args["to_address"], args["subject"], args["body"]
                    )
                    notify_and_speak(result)
                else:
                    notify_and_speak("Action completed, sir.")
        else:
            reply_out = final_text or "At your service, sir."
            append_history(prompt, reply_out)
            notify_and_speak(reply_out, already_printed=True)
    except Exception as e:
        notify_and_speak(f"Sir, the AI server timed out: {e}")


if __name__ == "__main__":
    query = " ".join(sys.argv[1:]).strip()
    if query:
        ask_jarvis(query)
    else:
        print("⚡ Jarvis Interactive HUD (type 'voices' to change voice, 'exit' to close)")
        while True:
            try:
                user_in = input("\nYou: ").strip()
            except (EOFError, KeyboardInterrupt):
                break
            if not user_in:
                continue
            if user_in.lower() in {"exit", "quit", "q"}:
                break
            ask_jarvis(user_in)
