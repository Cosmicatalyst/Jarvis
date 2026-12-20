#!/usr/bin/env bash
# Ensure the Quickshell Jarvis Orb HUD is running
if ! pgrep -x quickshell >/dev/null 2>&1 && ! pgrep -x qs >/dev/null 2>&1; then
    QSG_RENDER_LOOP=basic qs -n -p "$HOME/.config/quickshell/jarvis-hud" >/dev/null 2>&1 &
    sleep 0.35
fi

# Primary: Toggle the sleek native ChatGPT/TNSA Glowing Orb Input HUD in Quickshell!
if command -v qs >/dev/null 2>&1; then
    if qs ipc call jarvis toggleInput >/dev/null 2>&1; then
        exit 0
    fi
fi

# Fallback: Rofi only if Quickshell IPC is unavailable
if pgrep -x rofi >/dev/null; then
    pkill -x rofi
    exit 0
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

QUERY=$(rofi -dmenu \
    -p "⚡ Jarvis" \
    -theme-str 'window {width: 540px; height: 68px;} listview {enabled: false;} entry {placeholder: "Ask Jarvis anything..."; horizontal-align: 0.0;}' \
    < /dev/null)

if [ -n "$QUERY" ]; then
    "$SCRIPT_DIR/venv/bin/python" "$SCRIPT_DIR/jarvis.py" "$QUERY"
fi
