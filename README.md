# ⚡ J.A.R.V.I.S. 2.0 — Voxa Dictation + Conversational AI Assistant (Windows 10/11 & Arch Linux)

A fast, actually-useful Tony Stark desktop AI assistant with **Voxa / Wispr Flow-style voice dictation**, **real multi-turn conversations**, a **movable glassmorphic HUD with smooth fade animations & live sound-wave visualizer**, and **full PC control**!

## ✨ What's New in J.A.R.V.I.S. 2.0
- **Voxa / Wispr Flow Dictation (`Alt + V`) & Voice Command Editing (`Alt + Shift + V`):**
  - Speak anywhere -> transcribed in ~0.25s via free **Groq Whisper (`whisper-large-v3-turbo`)** OR automatically falls back to your free **Google Gemini** key!
  - Automatically removes filler words (*"um"*, *"uh"*), adds punctuation, handles **backtrack corrections** (*"meet at 2, actually 3"* $\to$ *"Meet at 3."*), and pastes straight into your active cursor (Discord, Chrome, Word, VS Code, Minecraft)!
  - **Command Mode (`Alt + Shift + V`):** Highlight any text, speak *"make this formal"* or *"fix grammar"*, and Jarvis rewrites it in place!
- **Real Multi-Turn Conversations + Hands-Free Voice Loop (`Alt + S`):**
  - Persistent 16-turn conversation memory (`+New` button or say *"new chat"* to reset).
  - Toggle **`💬Convo:ON`** on the HUD so Jarvis automatically listens for your follow-up right after speaking — hold a full Iron Man conversation hands-free!
- **Movable Draggable HUD + Live Sound-Wave Equalizer + Smooth Fade In/Out:**
  - **Windows 10/11:** Drag the HUD header anywhere on screen (remembers position across restarts; click `↺` to re-center). Smooth 60 FPS fade-in/fade-out + live 13-bar microphone/voice equalizer!
  - **Arch Linux (Quickshell):** Smooth opacity/scale animations, 9-bar live sound wave, and **`⊞ Move`** corner switcher (`Top-Center` $\to$ `Top-Right` $\to$ `Bottom-Right` $\to$ `Bottom-Left`).
- **Actually Useful PC Controls:**
  - **Open & Close Apps:** *"open discord"*, *"open chrome"*, *"open spotify"*, *"open vscode"*, *"open youtube"*, *"close chrome"*, *"close minecraft"*, etc.
  - **Volume & Media:** *"volume up"*, *"volume down"*, *"mute"*, *"play/pause"*, *"next track"*.
  - **Timers & Quick Notes:** *"set a timer for 5 minutes for pasta"*, *"note buy milk"*, *"show notes"*.
  - **PC Diagnostics & Shortcuts:** *"system stats"* (CPU/RAM/Battery), *"lock pc"*, *"minimize all"*, *"take screenshot"*, *"fix clipboard"*, Screen Vision, Web Search, and Gmail!
- **Built-in `⚙` Settings Window (Windows 10/11):** Paste your free **Groq** (`console.groq.com/keys`), **Gemini**, or **TNSA** API key and switch Jarvis voices right from the HUD — zero `.env` Notepad editing!

## 🪟 Windows 10 / 11 Setup
1. Double-click **`setup_windows.bat`** (installs Python packages including `sounddevice` & `numpy`).
2. Double-click **`run_windows.bat`** to launch Jarvis in the background.
3. Click **`⚙`** on the HUD to paste your free **Groq** or **Gemini** API key!

### Windows Hotkeys
| Hotkey | Action |
|---|---|
| `Alt + A` | Toggle Floating Input Bar (with Talk & Voxa buttons) |
| `Alt + S` | Voice Talk to Jarvis (auto-stops on silence) |
| `Alt + V` | **Voxa Dictation** (clean & paste straight at cursor) |
| `Alt + Shift + V` | **Voxa Command Mode** (voice-edit highlighted text) |

## 🐧 Arch Linux Usage
- `./rofi_jarvis.sh` — Open Rofi prompt
- `~/jarvis/venv/bin/python ~/jarvis/jarvis.py --listen` — Voice Talk to Jarvis
- `~/jarvis/venv/bin/python ~/jarvis/jarvis.py --dictate` — Voxa Dictation (`wl-copy` + `wtype`)
- `~/jarvis/venv/bin/python ~/jarvis/jarvis.py --new-chat` — Clear conversation memory
