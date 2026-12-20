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

## 🪟 Windows 10 / 11 One-Click Custom Installer (Recommended!)
No Git, no manual ZIP, no Notepad editing! Automatically installs Python 3.12 if missing, sets up `venv` (timeout-proof!), creates Desktop & Startup shortcuts, and opens a sleek GUI Setup Wizard with a live **Test API Connection** button.

**Option 1 — Copy-paste 1 line into PowerShell (fastest):**
```powershell
irm https://raw.githubusercontent.com/Cosmicatalyst/Jarvis/main/install_windows.ps1 | iex
```

**Option 2 — Single Double-Click File:**
Download **`Install-JARVIS-Windows.bat`** from the [Latest Release](https://github.com/Cosmicatalyst/Jarvis/releases/latest) and double-click it!

> **Tip:** To avoid free Gemini daily quota timeouts, paste a free **Groq API key** ([console.groq.com/keys](https://console.groq.com/keys) — 14,400 requests/day, no credit card!) right inside the Setup Wizard!

### Windows Hotkeys
| Hotkey | Action |
|---|---|
| `Alt + A` | Toggle Glowing Orb Input Bar (with Mic & Voxa buttons) |
| `Alt + S` | Voice Talk to Jarvis (auto-stops on silence) |
| `Alt + V` | **Voxa Dictation** (clean & paste straight at cursor) |
| `Alt + Shift + V` | **Voxa Command Mode** (voice-edit highlighted text) |
| `Clap-Clap!` | **Double-Clap to Wake** hands-free! (toggle via `CLAP` pill) |

## 🐧 Arch Linux Usage
- `./rofi_jarvis.sh` — Open Rofi prompt
- `~/jarvis/venv/bin/python ~/jarvis/jarvis.py --listen` — Voice Talk to Jarvis
- `~/jarvis/venv/bin/python ~/jarvis/jarvis.py --dictate` — Voxa Dictation (`wl-copy` + `wtype`)
- `~/jarvis/venv/bin/python ~/jarvis/jarvis.py --new-chat` — Clear conversation memory
