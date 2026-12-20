#!/usr/bin/env bash
# Toggle J.A.R.V.I.S. Mark VII Fullscreen Holographic HUD on BOTH Hyprland & KDE Plasma Wayland!
KDE_QS_DIR="$HOME/.config/quickshell/jarvis-hud"

if ! pgrep -x quickshell >/dev/null 2>&1 && ! pgrep -x qs >/dev/null 2>&1; then
    QSG_RENDER_LOOP=basic qs -n -p "$KDE_QS_DIR" >/dev/null 2>&1 &
    sleep 0.4
fi

"$HOME/jarvis/venv/bin/python" "$HOME/jarvis/jarvis.py" --telemetry >/dev/null 2>&1 &

if command -v qs >/dev/null 2>&1; then
    qs ipc call jarvis toggleFullscreen >/dev/null 2>&1 || \
    qs ipc -p "$KDE_QS_DIR" call jarvis toggleFullscreen >/dev/null 2>&1
fi
