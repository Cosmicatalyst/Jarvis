pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root

    property string subtitleText: ""
    property string statusText: "ONLINE"
    property bool showing: false
    property bool inputOpen: false
    property bool fullscreenMode: false
    property bool pinned: false
    property bool voiceEnabled: true
    property bool micMuted: false
    property bool clapOn: true
    property bool thinking: false
    property bool listening: false
    property bool isError: false
    property bool copied: false
    property double lastTs: -1

    // Live Linux telemetry for Mark VII Fullscreen HUD (works on Hyprland & KDE Plasma!)
    property int cpuPct: 0
    property int ramPct: 0
    property real ramUsed: 0.0
    property real ramTot: 16.0
    property int diskPct: 0
    property string batText: "AC POWER"
    property string uptimeText: "--"
    property string desktopEnv: "LINUX"
    property var chatHistory: []

    // Smooth free-drag coordinates (-1 = horizontally centered near top)
    property real cardX: -1
    property real cardY: 22

    // Animation phase (runs ONLY while visible -> 0% CPU when hidden)
    property real orbPhase: 0.0

    property bool hudActive: root.showing || root.inputOpen

    property color accentCol: root.isError
        ? "#fb7185"
        : (root.listening
            ? "#10b981"
            : (root.thinking
                ? "#a855f7"
                : "#38bdf8"))

    function dismissAll() {
        root.pinned = false
        root.showing = false
        root.inputOpen = false
        root.fullscreenMode = false
        root.thinking = false
        root.listening = false
        root.isError = false
        hideTimer.stop()
    }

    function openPrompt() {
        root.inputOpen = true
        root.isError = false
        if (!root.showing) {
            root.statusText = "ASK J.A.R.V.I.S."
        }
        hideTimer.stop()
        focusTimer.restart()
    }

    function toggleFullscreenHud() {
        root.fullscreenMode = !root.fullscreenMode
        if (root.fullscreenMode) {
            root.inputOpen = false
            hideTimer.stop()
            refreshTelemetry()
            histFile.reload()
            fsFocusTimer.restart()
        } else if (root.showing) {
            hideTimer.interval = 12000
            hideTimer.restart()
        }
    }

    function refreshTelemetry() {
        Quickshell.execDetached([
            Quickshell.env("HOME") + "/jarvis/venv/bin/python",
            Quickshell.env("HOME") + "/jarvis/jarvis.py",
            "--telemetry"
        ])
        telemFile.reload()
    }

    function submitPrompt(rawText, keepFullscreen) {
        const q = rawText.trim()
        if (!keepFullscreen) root.inputOpen = false
        if (q === "") {
            if (!keepFullscreen && root.subtitleText === "") root.dismissAll()
            return
        }
        root.isError = false
        root.listening = false
        root.thinking = true
        root.statusText = "THINKING"
        root.subtitleText = q
        root.showing = true
        if (!root.fullscreenMode) {
            hideTimer.interval = 20000
            hideTimer.restart()
        }
        Quickshell.execDetached([
            Quickshell.env("HOME") + "/jarvis/venv/bin/python",
            Quickshell.env("HOME") + "/jarvis/jarvis.py",
            q
        ])
    }

    Timer {
        id: focusTimer
        interval: 40
        onTriggered: {
            if (root.inputOpen && !root.fullscreenMode) {
                promptInput.forceActiveFocus()
                promptInput.selectAll()
            }
        }
    }

    Timer {
        id: fsFocusTimer
        interval: 60
        onTriggered: {
            if (root.fullscreenMode) {
                fsInput.forceActiveFocus()
            }
        }
    }

    Timer {
        id: hideTimer
        interval: 12000
        onTriggered: {
            if (!root.pinned && !root.listening && !root.inputOpen && !root.fullscreenMode) {
                root.dismissAll()
            }
        }
    }

    Timer {
        id: copiedTimer
        interval: 1200
        onTriggered: root.copied = false
    }

    Timer {
        id: orbAnimTimer
        interval: 33
        running: win.visible || fsWin.visible
        repeat: true
        onTriggered: {
            const speed = root.listening ? 0.11 : (root.thinking ? 0.13 : 0.055)
            root.orbPhase = (root.orbPhase + speed) % 628.318
            if (win.visible) orbCanvas.requestPaint()
            if (fsWin.visible) fsCanvas.requestPaint()
        }
    }

    Timer {
        id: telemTimer
        interval: 1600
        running: root.fullscreenMode
        repeat: true
        onTriggered: {
            root.refreshTelemetry()
            histFile.reload()
        }
    }

    Timer {
        interval: 100
        running: true
        repeat: true
        onTriggered: subFile.reload()
    }

    IpcHandler {
        target: "jarvis"
        function toggleInput(): void {
            if (root.fullscreenMode) {
                fsInput.forceActiveFocus()
                return
            }
            if (root.inputOpen) {
                root.inputOpen = false
                if (!root.showing) root.dismissAll()
            } else {
                promptInput.text = ""
                root.openPrompt()
            }
        }
        function openInput(): void {
            if (root.fullscreenMode) {
                fsInput.forceActiveFocus()
                return
            }
            promptInput.text = ""
            root.openPrompt()
        }
        function toggleFullscreen(): void {
            root.toggleFullscreenHud()
        }
        function openFullscreen(): void {
            if (!root.fullscreenMode) {
                root.toggleFullscreenHud()
            } else {
                root.refreshTelemetry()
                histFile.reload()
            }
        }
        function show(text: string): void {
            root.thinking = false
            root.listening = false
            root.isError = false
            root.subtitleText = text
            root.showing = text !== ""
            if (root.showing && !root.fullscreenMode) {
                hideTimer.interval = Math.max(9000, Math.min(20000, text.length * 110))
                hideTimer.restart()
            }
        }
        function hide(): void {
            if (!root.pinned) root.dismissAll()
        }
        function resetPosition(): void {
            root.cardX = -1
            root.cardY = 22
        }
    }

    FileView {
        id: subFile
        path: Qt.resolvedUrl(Quickshell.env("HOME") + "/.cache/43pr/jarvis-subtitle.json")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const data = JSON.parse(text())
                if (typeof data.voiceEnabled === "boolean") root.voiceEnabled = data.voiceEnabled
                const ts = Number(data.ts || 0)

                if (!data.active) {
                    root.lastTs = ts
                    if (!root.pinned && !root.inputOpen && !root.fullscreenMode) {
                        root.showing = false
                        root.thinking = false
                        root.listening = false
                    }
                    return
                }

                if (ts === root.lastTs) return

                root.lastTs = ts
                root.thinking = Boolean(data.thinking)
                root.listening = Boolean(data.listening)
                const st = String(data.status || (root.listening ? "LISTENING" : (root.thinking ? "THINKING" : (root.voiceEnabled ? "ONLINE" : "SILENT"))))
                root.statusText = st
                root.isError = st.toUpperCase().indexOf("ERROR") !== -1
                root.subtitleText = String(data.text || "")
                root.showing = root.subtitleText !== ""
                if (root.fullscreenMode) histFile.reload()
                if (root.showing && !root.fullscreenMode) {
                    hideTimer.interval = Number(data.durationMs) || Math.max(9000, Math.min(20000, root.subtitleText.length * 110))
                    hideTimer.restart()
                }
            } catch (e) {
            }
        }
    }

    FileView {
        id: telemFile
        path: Qt.resolvedUrl("/tmp/jarvis_telemetry.json")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text())
                root.cpuPct = Number(d.cpu || 0)
                root.ramPct = Number(d.ramPct || 0)
                root.ramUsed = Number(d.ramUsed || 0)
                root.ramTot = Number(d.ramTot || 16)
                root.diskPct = Number(d.diskPct || 0)
                root.batText = String(d.bat || "AC POWER")
                root.uptimeText = String(d.uptime || "--")
                root.desktopEnv = String(d.de || "LINUX")
                if (typeof d.micMuted === "boolean") root.micMuted = d.micMuted
                if (typeof d.clapOn === "boolean") root.clapOn = d.clapOn
            } catch (e) {
            }
        }
    }

    FileView {
        id: histFile
        path: Qt.resolvedUrl(Quickshell.env("HOME") + "/.cache/43pr/jarvis-history.json")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const arr = JSON.parse(text())
                if (Array.isArray(arr)) {
                    root.chatHistory = arr.slice(-8)
                }
            } catch (e) {
            }
        }
    }

    // Isolated inline component (100% ComponentBehavior: Bound safe!)
    component HudBtn: Rectangle {
        id: btn
        property string label: ""
        property bool activeState: false
        property color accentColor: "#38bdf8"
        signal clicked()
        width: Math.max(24, btnTxt.implicitWidth + 12)
        height: 22
        radius: 11
        color: activeState
            ? Qt.rgba(btn.accentColor.r, btn.accentColor.g, btn.accentColor.b, 0.24)
            : (btnArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.05))
        border.width: 1
        border.color: activeState ? btn.accentColor : Qt.rgba(1, 1, 1, 0.12)

        Text {
            id: btnTxt
            anchors.centerIn: parent
            text: btn.label
            color: btn.activeState ? "#ffffff" : "#cbd5e1"
            font.family: Theme.fontFamily
            font.pixelSize: 10
            font.bold: true
        }
        MouseArea {
            id: btnArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
        }
    }

    // =========================================================================
    // WINDOW 1: COMPACT FLOATING CHATGPT + TNSA GLOWING FLUID ORB HUD
    // =========================================================================
    PanelWindow {
        id: win

        visible: !root.fullscreenMode && hudRoot.opacity > 0.01 && (root.hudActive || root.subtitleText !== "")
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "jarvis-subtitles"
        WlrLayershell.keyboardFocus: (!root.fullscreenMode && root.inputOpen) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        anchors { top: true; bottom: true; left: true; right: true }

        mask: Region { item: (!root.fullscreenMode && root.hudActive) ? hudRoot : null }

        Item {
            id: canvasRoot
            anchors.fill: parent

            Item {
                id: hudRoot
                property real targetWidth: root.inputOpen
                    ? 620
                    : Math.min(660, Math.max(400, subLabel.implicitWidth + 132))
                property real capsuleHeight: root.inputOpen
                    ? (root.showing && root.subtitleText !== "" ? Math.max(96, subLabel.implicitHeight + 76) : 64)
                    : Math.max(72, subLabel.implicitHeight + 48)

                width: targetWidth
                height: Math.max(88, capsuleHeight + 12)
                x: root.cardX < 0 ? Math.round((canvasRoot.width - width) / 2) : Math.max(10, Math.min(canvasRoot.width - width - 10, root.cardX))
                y: Math.max(10, Math.min(canvasRoot.height - height - 10, root.cardY))

                opacity: (root.hudActive && !root.fullscreenMode) ? 1.0 : 0.0
                scale: (root.hudActive && !root.fullscreenMode) ? 1.0 : 0.90
                Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
                Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                Rectangle {
                    id: capsule
                    anchors.left: parent.left
                    anchors.leftMargin: 34
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: hudRoot.capsuleHeight
                    radius: 28
                    color: Qt.rgba(0.032, 0.045, 0.088, 0.90)
                    border.width: 1.2
                    border.color: Qt.rgba(root.accentCol.r, root.accentCol.g, root.accentCol.b, 0.52)

                    Rectangle {
                        anchors.top: parent.top
                        anchors.topMargin: 1
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width * 0.56
                        height: 2
                        radius: 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "transparent" }
                            GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.38) }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }

                    MouseArea {
                        id: capsuleDrag
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        property real pressX: 0
                        property real pressY: 0
                        onPressed: (mouse) => {
                            if (root.cardX < 0) root.cardX = hudRoot.x
                            pressX = mouse.x
                            pressY = mouse.y
                            if (!root.inputOpen) hideTimer.restart()
                        }
                        onPositionChanged: (mouse) => {
                            if (pressed) {
                                root.cardX = Math.max(10, Math.min(canvasRoot.width - hudRoot.width - 10, root.cardX + (mouse.x - pressX)))
                                root.cardY = Math.max(10, Math.min(canvasRoot.height - hudRoot.height - 10, root.cardY + (mouse.y - pressY)))
                            }
                        }
                        onDoubleClicked: {
                            root.cardX = -1
                            root.cardY = 22
                        }
                    }

                    // ── MODE A: Sleek Interactive Prompt Bar ──
                    Item {
                        id: inputBox
                        visible: root.inputOpen
                        anchors.top: parent.top
                        anchors.topMargin: 12
                        anchors.left: parent.left
                        anchors.leftMargin: 56
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        height: 40

                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Ask J.A.R.V.I.S. anything..."
                            color: "#64748b"
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            visible: promptInput.text === ""
                        }

                        TextInput {
                            id: promptInput
                            anchors.left: parent.left
                            anchors.right: inputActions.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            color: "#f8fafc"
                            selectionColor: Qt.rgba(0.22, 0.74, 0.97, 0.42)
                            selectedTextColor: "#ffffff"
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            clip: true
                            focus: root.inputOpen && !root.fullscreenMode
                            Keys.onReturnPressed: root.submitPrompt(text, false)
                            Keys.onEnterPressed: root.submitPrompt(text, false)
                            Keys.onEscapePressed: {
                                root.inputOpen = false
                                if (!root.showing) root.dismissAll()
                            }
                        }

                        Row {
                            id: inputActions
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            HudBtn {
                                label: "TALK"
                                accentColor: "#10b981"
                                onClicked: {
                                    root.inputOpen = false
                                    Quickshell.execDetached([
                                        Quickshell.env("HOME") + "/jarvis/venv/bin/python",
                                        Quickshell.env("HOME") + "/jarvis/jarvis.py",
                                        "--listen-toggle"
                                    ])
                                }
                            }
                            HudBtn {
                                label: "VOXA"
                                accentColor: "#38bdf8"
                                onClicked: {
                                    root.inputOpen = false
                                    Quickshell.execDetached([
                                        Quickshell.env("HOME") + "/voxa/voxa.py",
                                        "--toggle"
                                    ])
                                }
                            }
                            HudBtn {
                                label: root.micMuted ? "MIC✕" : "MIC"
                                activeState: root.micMuted
                                accentColor: root.micMuted ? "#fb7185" : "#10b981"
                                onClicked: {
                                    root.micMuted = !root.micMuted
                                    Quickshell.execDetached([
                                        Quickshell.env("HOME") + "/jarvis/venv/bin/python",
                                        Quickshell.env("HOME") + "/jarvis/jarvis.py",
                                        "--toggle-mic"
                                    ])
                                }
                            }
                            HudBtn {
                                label: "⛶"
                                accentColor: "#00e5ff"
                                onClicked: root.toggleFullscreenHud()
                            }
                            HudBtn {
                                label: "✕"
                                accentColor: root.accentCol
                                onClicked: root.dismissAll()
                            }
                        }
                    }

                    // ── MODE B: Ambient Header Row ──
                    Item {
                        id: topBar
                        visible: !root.inputOpen
                        anchors.top: parent.top
                        anchors.topMargin: 11
                        anchors.left: parent.left
                        anchors.leftMargin: 56
                        anchors.right: parent.right
                        anchors.rightMargin: 16
                        height: 22

                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8

                            Text {
                                text: "J.A.R.V.I.S."
                                color: root.accentCol
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.bold: true
                                font.letterSpacing: 1.6
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Row {
                                spacing: 3
                                height: 14
                                anchors.verticalCenter: parent.verticalCenter

                                Repeater {
                                    model: 7
                                    delegate: Rectangle {
                                        required property int index
                                        width: 2.5
                                        radius: 1.25
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: (index === 3) ? "#ffffff" : root.accentCol
                                        opacity: 0.9
                                        height: 4

                                        SequentialAnimation on height {
                                            running: root.showing && (root.thinking || root.listening || root.voiceEnabled)
                                            loops: Animation.Infinite
                                            NumberAnimation {
                                                to: Math.max(4, (root.listening ? 14 : (root.thinking ? 11 : 12)) - Math.abs(index - 3) * 2)
                                                duration: 210 + (index % 3) * 75
                                                easing.type: Easing.InOutSine
                                            }
                                            NumberAnimation {
                                                to: 4
                                                duration: 220 + ((6 - index) % 3) * 75
                                                easing.type: Easing.InOutSine
                                            }
                                        }
                                    }
                                }
                            }

                            Text {
                                text: root.statusText
                                color: "#94a3b8"
                                font.family: Theme.fontFamily
                                font.pixelSize: 9
                                font.bold: true
                                font.letterSpacing: 0.9
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !controlsRow.showControls
                            }
                        }

                        Row {
                            id: controlsRow
                            property bool showControls: capsuleDrag.containsMouse || orbMouse.containsMouse || hoverWatcher.containsMouse || root.pinned
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            opacity: showControls ? 1.0 : 0.0
                            Behavior on opacity { NumberAnimation { duration: 160 } }

                            HudBtn {
                                label: "ASK"
                                accentColor: root.accentCol
                                onClicked: {
                                    promptInput.text = ""
                                    root.openPrompt()
                                }
                            }
                            HudBtn {
                                label: "⛶"
                                accentColor: "#00e5ff"
                                onClicked: root.toggleFullscreenHud()
                            }
                            HudBtn {
                                label: root.micMuted ? "MIC✕" : "MIC"
                                activeState: root.micMuted
                                accentColor: root.micMuted ? "#fb7185" : "#10b981"
                                onClicked: {
                                    root.micMuted = !root.micMuted
                                    Quickshell.execDetached([
                                        Quickshell.env("HOME") + "/jarvis/venv/bin/python",
                                        Quickshell.env("HOME") + "/jarvis/jarvis.py",
                                        "--toggle-mic"
                                    ])
                                    hideTimer.restart()
                                }
                            }
                            HudBtn {
                                label: "↻"
                                accentColor: root.accentCol
                                visible: !root.thinking
                                onClicked: {
                                    Quickshell.execDetached([
                                        Quickshell.env("HOME") + "/jarvis/venv/bin/python",
                                        Quickshell.env("HOME") + "/jarvis/jarvis.py",
                                        "--replay"
                                    ])
                                    hideTimer.restart()
                                }
                            }
                            HudBtn {
                                label: root.voiceEnabled ? "VOL" : "MUTE"
                                activeState: root.voiceEnabled
                                accentColor: root.accentCol
                                onClicked: {
                                    root.voiceEnabled = !root.voiceEnabled
                                    Quickshell.execDetached([
                                        Quickshell.env("HOME") + "/jarvis/venv/bin/python",
                                        Quickshell.env("HOME") + "/jarvis/jarvis.py",
                                        "--toggle-voice"
                                    ])
                                    hideTimer.restart()
                                }
                            }
                            HudBtn {
                                label: root.copied ? "✓" : "COPY"
                                activeState: root.copied
                                accentColor: root.accentCol
                                visible: !root.thinking
                                onClicked: {
                                    Quickshell.execDetached(["wl-copy", "--", root.subtitleText])
                                    root.copied = true
                                    copiedTimer.restart()
                                }
                            }
                            HudBtn {
                                label: root.pinned ? "PIN" : "pin"
                                activeState: root.pinned
                                accentColor: root.accentCol
                                onClicked: root.pinned = !root.pinned
                            }
                            HudBtn {
                                label: "✕"
                                accentColor: root.accentCol
                                onClicked: {
                                    root.dismissAll()
                                    Quickshell.execDetached(["pkill", "-f", "mpv.*jarvis_speech"])
                                }
                            }
                        }

                        MouseArea {
                            id: hoverWatcher
                            anchors.fill: controlsRow
                            hoverEnabled: true
                            acceptedButtons: Qt.NoButton
                        }
                    }

                    Text {
                        id: subLabel
                        visible: root.showing && root.subtitleText !== ""
                        anchors.top: root.inputOpen ? inputBox.bottom : topBar.bottom
                        anchors.topMargin: root.inputOpen ? 4 : 5
                        anchors.left: parent.left
                        anchors.leftMargin: 56
                        anchors.right: parent.right
                        anchors.rightMargin: 18
                        text: root.subtitleText
                        color: root.thinking ? "#cbd5e1" : "#f8fafc"
                        font.family: Theme.fontFamily
                        font.pixelSize: root.inputOpen ? 12 : 14
                        lineHeight: 1.28
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignLeft
                    }
                }

                // ── CHATGPT + TNSA GLOWING FLUID PLASMA ORB ──
                Canvas {
                    id: orbCanvas
                    width: 88
                    height: 88
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    antialiasing: true

                    onPaint: {
                        const ctx = getContext("2d")
                        const w = width
                        const h = height
                        const cx = w / 2
                        const cy = h / 2
                        const t = root.orbPhase
                        ctx.clearRect(0, 0, w, h)

                        let cOuter, cCore, cCloudA, cCloudB, cGlow
                        if (root.isError) {
                            cOuter = "rgba(251, 113, 133, 0.36)"
                            cCore = "#881337"
                            cCloudA = "rgba(251, 113, 133, 0.90)"
                            cCloudB = "rgba(251, 191, 36, 0.72)"
                            cGlow = "rgba(244, 63, 94, 0.65)"
                        } else if (root.listening) {
                            cOuter = "rgba(16, 185, 129, 0.38)"
                            cCore = "#064e3b"
                            cCloudA = "rgba(52, 211, 153, 0.92)"
                            cCloudB = "rgba(34, 211, 238, 0.78)"
                            cGlow = "rgba(16, 185, 129, 0.72)"
                        } else if (root.thinking) {
                            cOuter = "rgba(168, 85, 247, 0.40)"
                            cCore = "#1e1b4b"
                            cCloudA = "rgba(192, 132, 252, 0.92)"
                            cCloudB = "rgba(56, 189, 248, 0.85)"
                            cGlow = "rgba(139, 92, 246, 0.72)"
                        } else {
                            cOuter = "rgba(56, 189, 248, 0.38)"
                            cCore = "#0c2d6b"
                            cCloudA = "rgba(56, 189, 248, 0.94)"
                            cCloudB = "rgba(129, 140, 248, 0.80)"
                            cGlow = "rgba(56, 189, 248, 0.70)"
                        }

                        const breathe = 1.0 + Math.sin(t * 1.4) * (root.listening ? 0.08 : 0.045)
                        const R = 28 * breathe

                        const haloGrad = ctx.createRadialGradient(cx, cy, R * 0.55, cx, cy, R * 1.55)
                        haloGrad.addColorStop(0.0, cOuter)
                        haloGrad.addColorStop(0.55, "rgba(56, 189, 248, 0.08)")
                        haloGrad.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                        ctx.fillStyle = haloGrad
                        ctx.beginPath()
                        ctx.arc(cx, cy, R * 1.55, 0, Math.PI * 2)
                        ctx.fill()

                        if (root.listening || root.thinking) {
                            const rip = ((t * 0.45) % 1.0)
                            ctx.strokeStyle = cGlow
                            ctx.lineWidth = 1.6 * (1.0 - rip)
                            ctx.globalAlpha = 0.65 * (1.0 - rip)
                            ctx.beginPath()
                            ctx.arc(cx, cy, R + rip * 14, 0, Math.PI * 2)
                            ctx.stroke()
                            ctx.globalAlpha = 1.0
                        }

                        ctx.save()
                        ctx.beginPath()
                        ctx.arc(cx, cy, R, 0, Math.PI * 2)
                        ctx.clip()

                        const baseGrad = ctx.createRadialGradient(cx - R * 0.25, cy - R * 0.25, 2, cx, cy, R * 1.1)
                        baseGrad.addColorStop(0.0, "#1d4ed8")
                        baseGrad.addColorStop(0.65, cCore)
                        baseGrad.addColorStop(1.0, "#020617")
                        ctx.fillStyle = baseGrad
                        ctx.fillRect(cx - R, cy - R, R * 2, R * 2)

                        const ax = cx + Math.cos(t * 1.1) * (R * 0.38)
                        const ay = cy + Math.sin(t * 1.5) * (R * 0.34)
                        const gA = ctx.createRadialGradient(ax, ay, 1, ax, ay, R * 0.92)
                        gA.addColorStop(0.0, cCloudA)
                        gA.addColorStop(0.55, cCloudB)
                        gA.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                        ctx.fillStyle = gA
                        ctx.beginPath()
                        ctx.arc(ax, ay, R * 0.92, 0, Math.PI * 2)
                        ctx.fill()

                        const bx = cx + Math.cos(t * 0.85 + 2.4) * (R * 0.34)
                        const by = cy + Math.sin(t * 1.25 + 1.1) * (R * 0.36)
                        const gB = ctx.createRadialGradient(bx, by, 1, bx, by, R * 0.78)
                        gB.addColorStop(0.0, "rgba(255, 255, 255, 0.92)")
                        gB.addColorStop(0.38, "rgba(186, 230, 253, 0.65)")
                        gB.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                        ctx.fillStyle = gB
                        ctx.beginPath()
                        ctx.arc(bx, by, R * 0.78, 0, Math.PI * 2)
                        ctx.fill()

                        const dx = cx + Math.cos(-t * 1.3 + 4.2) * (R * 0.42)
                        const dy = cy + Math.sin(-t * 0.95 + 3.0) * (R * 0.36)
                        const gC = ctx.createRadialGradient(dx, dy, 1, dx, dy, R * 0.72)
                        gC.addColorStop(0.0, cCloudB)
                        gC.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                        ctx.fillStyle = gC
                        ctx.beginPath()
                        ctx.arc(dx, dy, R * 0.72, 0, Math.PI * 2)
                        ctx.fill()

                        const specGrad = ctx.createRadialGradient(cx - R * 0.36, cy - R * 0.42, 0.5, cx - R * 0.32, cy - R * 0.36, R * 0.48)
                        specGrad.addColorStop(0.0, "rgba(255, 255, 255, 0.78)")
                        specGrad.addColorStop(0.5, "rgba(255, 255, 255, 0.14)")
                        specGrad.addColorStop(1.0, "rgba(255, 255, 255, 0.0)")
                        ctx.fillStyle = specGrad
                        ctx.beginPath()
                        ctx.arc(cx - R * 0.32, cy - R * 0.36, R * 0.48, 0, Math.PI * 2)
                        ctx.fill()

                        ctx.restore()

                        ctx.strokeStyle = "rgba(224, 242, 254, 0.62)"
                        ctx.lineWidth = 1.25
                        ctx.beginPath()
                        ctx.arc(cx, cy, R, 0, Math.PI * 2)
                        ctx.stroke()
                    }

                    MouseArea {
                        id: orbMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                        property real pressX: 0
                        property real pressY: 0
                        property bool dragged: false

                        onPressed: (mouse) => {
                            if (root.cardX < 0) root.cardX = hudRoot.x
                            pressX = mouse.x
                            pressY = mouse.y
                            dragged = false
                        }
                        onPositionChanged: (mouse) => {
                            if (pressed) {
                                const dx = mouse.x - pressX
                                const dy = mouse.y - pressY
                                if (Math.abs(dx) > 3 || Math.abs(dy) > 3) dragged = true
                                if (dragged) {
                                    root.cardX = Math.max(10, Math.min(canvasRoot.width - hudRoot.width - 10, root.cardX + dx))
                                    root.cardY = Math.max(10, Math.min(canvasRoot.height - hudRoot.height - 10, root.cardY + dy))
                                }
                            }
                        }
                        onReleased: {
                            if (!dragged) {
                                if (root.inputOpen) {
                                    root.inputOpen = false
                                } else {
                                    promptInput.text = ""
                                    root.openPrompt()
                                }
                            }
                        }
                        onDoubleClicked: {
                            root.cardX = -1
                            root.cardY = 22
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // WINDOW 2: IRON MAN MARK VII FULLSCREEN HOLOGRAPHIC HUD (HYPRLAND & KDE!)
    // Toggle anytime with Super+Alt+F or click ⛶ on the Orb HUD!
    // =========================================================================
    PanelWindow {
        id: fsWin

        visible: fsBackdrop.opacity > 0.01
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "jarvis-fullscreen"
        WlrLayershell.keyboardFocus: root.fullscreenMode ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        anchors { top: true; bottom: true; left: true; right: true }

        Rectangle {
            id: fsBackdrop
            anchors.fill: parent
            color: Qt.rgba(0.012, 0.032, 0.068, 0.94)
            opacity: root.fullscreenMode ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

            // Animated Mark VII Holographic Blueprint + Rotating Multi-Ring Arc Reactor + Radial Equalizer!
            Canvas {
                id: fsCanvas
                anchors.fill: parent
                antialiasing: true

                onPaint: {
                    const ctx = getContext("2d")
                    const w = width
                    const h = height
                    const t = root.orbPhase
                    ctx.clearRect(0, 0, w, h)

                    const accent = root.isError ? "#fb7185" : (root.listening ? "#10b981" : (root.thinking ? "#a855f7" : "#00d4ff"))
                    const accent2 = root.listening ? "#34d399" : (root.thinking ? "#c084fc" : "#38bdf8")
                    const gold = "#f59e0b"

                    // 1. Subtle Stark Holographic Blueprint Grid
                    const step = Math.max(54, Math.floor(Math.min(w, h) / 14))
                    ctx.strokeStyle = "rgba(14, 70, 110, 0.22)"
                    ctx.lineWidth = 1
                    ctx.beginPath()
                    for (let x = 0; x < w; x += step) { ctx.moveTo(x, 0); ctx.lineTo(x, h) }
                    for (let y = 0; y < h; y += step) { ctx.moveTo(0, y); ctx.lineTo(w, y) }
                    ctx.stroke()

                    // 2. Corner Targeting Brackets
                    const pad = 24
                    const bl = Math.floor(Math.min(w, h) * 0.055)
                    const corners = [[pad, pad, 1, 1], [w - pad, pad, -1, 1], [pad, h - pad, 1, -1], [w - pad, h - pad, -1, -1]]
                    for (let k = 0; k < corners.length; k++) {
                        const [x1, y1, sx, sy] = corners[k]
                        ctx.strokeStyle = accent
                        ctx.lineWidth = 2.4
                        ctx.beginPath()
                        ctx.moveTo(x1 + sx * bl, y1); ctx.lineTo(x1, y1); ctx.lineTo(x1, y1 + sy * bl)
                        ctx.stroke()
                        ctx.strokeStyle = gold
                        ctx.lineWidth = 1.2
                        ctx.beginPath()
                        ctx.moveTo(x1 + sx * 10, y1 + sy * 10); ctx.lineTo(x1 + sx * bl * 0.45, y1 + sy * 10)
                        ctx.stroke()
                    }

                    // 3. Centerpiece Multi-Ring Rotating Arc Reactor + Radial 36-Bar Equalizer + Glowing Fluid Orb Core!
                    const cx = w / 2
                    const cy = h * 0.43
                    const sc = Math.max(0.68, Math.min(w / 1920.0, h / 1080.0))
                    const R_outer = 195 * sc
                    const R_mid = 148 * sc
                    const R_eq = 104 * sc
                    const breathe = 1.0 + 0.04 * Math.sin(t * 1.1)
                    const R_core = 68 * sc * breathe

                    // Horizon crosshairs
                    ctx.strokeStyle = "rgba(14, 80, 125, 0.30)"
                    ctx.lineWidth = 1
                    ctx.beginPath()
                    ctx.moveTo(w * 0.28, cy); ctx.lineTo(w * 0.72, cy)
                    ctx.moveTo(cx, h * 0.12); ctx.lineTo(cx, h * 0.72)
                    ctx.stroke()

                    // Shockwave pulse ring when active
                    if (root.listening || root.thinking || root.showing) {
                        const rip = (t * 0.28) % 1.0
                        ctx.strokeStyle = accent
                        ctx.globalAlpha = 0.55 * (1.0 - rip)
                        ctx.lineWidth = 1.6
                        ctx.beginPath()
                        ctx.arc(cx, cy, R_eq + rip * (R_outer - R_eq + 32), 0, Math.PI * 2)
                        ctx.stroke()
                        ctx.globalAlpha = 1.0
                    }

                    // 60 rotating outer compass degree ticks
                    const rot1 = t * 0.35
                    for (let i = 0; i < 60; i++) {
                        const ang = (i * Math.PI * 2) / 60 + rot1
                        const major = (i % 5 === 0)
                        const r0 = R_outer - (major ? 12 : 5)
                        const r1 = R_outer + (major ? 4 : 0)
                        ctx.strokeStyle = (i % 15 === 0) ? gold : (major ? accent : "rgba(13, 74, 110, 0.85)")
                        ctx.lineWidth = major ? 2.0 : 1.0
                        ctx.beginPath()
                        ctx.moveTo(cx + Math.cos(ang) * r0, cy + Math.sin(ang) * r0)
                        ctx.lineTo(cx + Math.cos(ang) * r1, cy + Math.sin(ang) * r1)
                        ctx.stroke()
                    }

                    // 4 clockwise armored outer arcs
                    ctx.strokeStyle = accent
                    ctx.lineWidth = 3.2
                    for (let s = 0; s < 4; s++) {
                        const a0 = rot1 * 1.4 + s * (Math.PI / 2)
                        ctx.beginPath()
                        ctx.arc(cx, cy, R_outer - 18, a0, a0 + 0.95)
                        ctx.stroke()
                    }

                    // 5 counter-rotating middle arcs
                    const rot2 = -t * 0.55
                    for (let s = 0; s < 5; s++) {
                        const a0 = rot2 + s * (Math.PI * 2 / 5)
                        ctx.strokeStyle = (s === 0) ? gold : accent2
                        ctx.lineWidth = 2.2
                        ctx.beginPath()
                        ctx.arc(cx, cy, R_mid, a0, a0 + 0.72)
                        ctx.stroke()
                    }

                    // 36-bar radial acoustic equalizer around the core
                    for (let i = 0; i < 36; i++) {
                        const ang = (i * Math.PI * 2) / 36 - t * 0.2
                        let amp = 0.25 + 0.15 * Math.sin(t * 1.2 + i * 0.5)
                        if (root.listening) amp = 0.4 + 0.6 * Math.abs(Math.sin(t * 2.6 + i * 0.65))
                        else if (root.thinking) amp = 0.35 + 0.55 * (0.5 + 0.5 * Math.sin(t * 2.2 - i * 0.45))
                        else if (root.showing) amp = 0.3 + 0.5 * Math.abs(Math.sin(t * 1.8 + i * 0.7))
                        const len = (8 + amp * 26) * sc
                        ctx.strokeStyle = (i % 6 === 0) ? "#ffffff" : accent
                        ctx.lineWidth = 2.4
                        ctx.beginPath()
                        ctx.moveTo(cx + Math.cos(ang) * R_eq, cy + Math.sin(ang) * R_eq)
                        ctx.lineTo(cx + Math.cos(ang) * (R_eq + len), cy + Math.sin(ang) * (R_eq + len))
                        ctx.stroke()
                    }

                    // Inner ChatGPT + TNSA Fluid Plasma Sphere inside the Arc Reactor!
                    const halo = ctx.createRadialGradient(cx, cy, R_core * 0.4, cx, cy, R_core * 1.55)
                    halo.addColorStop(0.0, root.listening ? "rgba(16, 185, 129, 0.45)" : (root.thinking ? "rgba(168, 85, 247, 0.45)" : "rgba(56, 189, 248, 0.45)"))
                    halo.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                    ctx.fillStyle = halo
                    ctx.beginPath()
                    ctx.arc(cx, cy, R_core * 1.55, 0, Math.PI * 2)
                    ctx.fill()

                    ctx.save()
                    ctx.beginPath()
                    ctx.arc(cx, cy, R_core, 0, Math.PI * 2)
                    ctx.clip()
                    const bg = ctx.createRadialGradient(cx - R_core * 0.25, cy - R_core * 0.25, 2, cx, cy, R_core * 1.1)
                    bg.addColorStop(0.0, "#1d4ed8")
                    bg.addColorStop(0.7, root.listening ? "#064e3b" : (root.thinking ? "#1e1b4b" : "#0c2d6b"))
                    bg.addColorStop(1.0, "#020617")
                    ctx.fillStyle = bg
                    ctx.fillRect(cx - R_core, cy - R_core, R_core * 2, R_core * 2)

                    const px = cx + Math.cos(t * 1.2) * (R_core * 0.36)
                    const py = cy + Math.sin(t * 1.5) * (R_core * 0.32)
                    const pg = ctx.createRadialGradient(px, py, 2, px, py, R_core * 0.9)
                    pg.addColorStop(0.0, accent)
                    pg.addColorStop(0.6, accent2)
                    pg.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                    ctx.fillStyle = pg
                    ctx.beginPath(); ctx.arc(px, py, R_core * 0.9, 0, Math.PI * 2); ctx.fill()

                    const wx = cx + Math.cos(t * 0.8 + 2.2) * (R_core * 0.32)
                    const wy = cy + Math.sin(t * 1.1 + 1.1) * (R_core * 0.34)
                    const wg = ctx.createRadialGradient(wx, wy, 2, wx, wy, R_core * 0.72)
                    wg.addColorStop(0.0, "rgba(255, 255, 255, 0.92)")
                    wg.addColorStop(0.45, "rgba(186, 230, 253, 0.55)")
                    wg.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                    ctx.fillStyle = wg
                    ctx.beginPath(); ctx.arc(wx, wy, R_core * 0.72, 0, Math.PI * 2); ctx.fill()
                    ctx.restore()

                    ctx.strokeStyle = "rgba(224, 242, 254, 0.78)"
                    ctx.lineWidth = 1.6
                    ctx.beginPath(); ctx.arc(cx, cy, R_core, 0, Math.PI * 2); ctx.stroke()
                }
            }

            // Top Stark Header Bar
            Item {
                anchors.top: parent.top
                anchors.topMargin: 28
                anchors.left: parent.left
                anchors.leftMargin: 96
                anchors.right: parent.right
                anchors.rightMargin: 96
                height: 28

                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "STARK INDUSTRIES  //  J.A.R.V.I.S. MARK VII  ·  " + root.desktopEnv
                    color: "#38bdf8"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.bold: true
                    font.letterSpacing: 1.5
                }
                Text {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: "SUPER+ALT+F: COLLAPSE  ·  ESC: MINI ORB  ·  SUPER+ALT+M: MIC"
                    color: "#64748b"
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.bold: true
                }
            }

            // Left Panel: Live Linux System Telemetry
            Rectangle {
                anchors.left: parent.left
                anchors.leftMargin: 36
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -30
                width: 248
                height: 280
                radius: 16
                color: Qt.rgba(0.02, 0.06, 0.12, 0.78)
                border.width: 1
                border.color: Qt.rgba(0.22, 0.74, 0.97, 0.35)

                Column {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 12

                    Text {
                        text: "SYSTEM TELEMETRY"
                        color: "#38bdf8"
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        font.bold: true
                        font.letterSpacing: 1.4
                    }

                    // CPU
                    Column {
                        width: parent.width
                        spacing: 4
                        Text { text: "CPU LOAD  ·  " + root.cpuPct + "%"; color: "#cbd5e1"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true }
                        Rectangle {
                            width: parent.width; height: 6; radius: 3; color: "#0f2238"
                            Rectangle { width: parent.width * Math.min(1, root.cpuPct / 100); height: 6; radius: 3; color: "#38bdf8" }
                        }
                    }

                    // RAM
                    Column {
                        width: parent.width
                        spacing: 4
                        Text { text: "MEMORY  ·  " + root.ramUsed + " / " + root.ramTot + " GB (" + root.ramPct + "%)"; color: "#cbd5e1"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true }
                        Rectangle {
                            width: parent.width; height: 6; radius: 3; color: "#0f2238"
                            Rectangle { width: parent.width * Math.min(1, root.ramPct / 100); height: 6; radius: 3; color: "#818cf8" }
                        }
                    }

                    // Disk
                    Column {
                        width: parent.width
                        spacing: 4
                        Text { text: "STORAGE  ·  " + root.diskPct + "% USED"; color: "#cbd5e1"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true }
                        Rectangle {
                            width: parent.width; height: 6; radius: 3; color: "#0f2238"
                            Rectangle { width: parent.width * Math.min(1, root.diskPct / 100); height: 6; radius: 3; color: "#10b981" }
                        }
                    }

                    Rectangle { width: parent.width; height: 1; color: Qt.rgba(1, 1, 1, 0.08) }

                    Text { text: "POWER    :  " + root.batText; color: "#94a3b8"; font.family: Theme.fontFamily; font.pixelSize: 11 }
                    Text { text: "UPTIME   :  " + root.uptimeText; color: "#94a3b8"; font.family: Theme.fontFamily; font.pixelSize: 11 }
                    Text { text: "MIC      :  " + (root.micMuted ? "MUTED" : "ONLINE"); color: root.micMuted ? "#fb7185" : "#34d399"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true }
                    Text { text: "CLAP     :  " + (root.clapOn ? "ARMED (2x)" : "PAUSED"); color: root.clapOn ? "#38bdf8" : "#64748b"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true }
                }
            }

            // Right Panel: Live Conversation Log
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 36
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -30
                width: 268
                height: 280
                radius: 16
                color: Qt.rgba(0.02, 0.06, 0.12, 0.78)
                border.width: 1
                border.color: Qt.rgba(0.22, 0.74, 0.97, 0.35)
                clip: true

                Column {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 8

                    Text {
                        text: "DIALOGUE FEED"
                        color: "#38bdf8"
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        font.bold: true
                        font.letterSpacing: 1.4
                    }

                    Repeater {
                        model: root.chatHistory
                        delegate: Text {
                            required property var modelData
                            width: parent.width
                            text: (modelData.role === "user" ? "[YOU] " : "[J.A.R.V.I.S.] ") + String(modelData.content || "")
                            color: modelData.role === "user" ? "#7dd3fc" : "#e2e8f0"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            // Prominent Spoken Caption Box below the Arc Reactor
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: fsDock.top
                anchors.bottomMargin: 22
                width: Math.min(parent.width - 140, 760)
                height: Math.max(74, fsCaption.implicitHeight + 36)
                radius: 18
                color: Qt.rgba(0.02, 0.06, 0.13, 0.88)
                border.width: 1.3
                border.color: root.accentCol

                Text {
                    anchors.top: parent.top
                    anchors.topMargin: 8
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    text: "▸ " + root.statusText
                    color: root.accentCol
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.bold: true
                    font.letterSpacing: 1.2
                }
                Text {
                    id: fsCaption
                    anchors.top: parent.top
                    anchors.topMargin: 24
                    anchors.left: parent.left
                    anchors.leftMargin: 18
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    text: root.subtitleText !== "" ? root.subtitleText : "All systems online, sir. Type below or speak anytime."
                    color: "#f8fafc"
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    wrapMode: Text.WordWrap
                    horizontalAlignment: Text.AlignHCenter
                }
            }

            // Bottom Tactical Input & Control Dock
            Rectangle {
                id: fsDock
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 32
                width: Math.min(parent.width - 72, 980)
                height: 52
                radius: 26
                color: Qt.rgba(0.03, 0.07, 0.14, 0.94)
                border.width: 1.3
                border.color: Qt.rgba(0.22, 0.74, 0.97, 0.55)

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 22
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Command J.A.R.V.I.S. (Enter to send, Esc to collapse)..."
                    color: "#64748b"
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    visible: fsInput.text === ""
                }

                TextInput {
                    id: fsInput
                    anchors.left: parent.left
                    anchors.leftMargin: 22
                    anchors.right: fsControls.left
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    color: "#f8fafc"
                    selectionColor: Qt.rgba(0.22, 0.74, 0.97, 0.42)
                    selectedTextColor: "#ffffff"
                    font.family: Theme.fontFamily
                    font.pixelSize: 14
                    clip: true
                    focus: root.fullscreenMode
                    Keys.onReturnPressed: {
                        root.submitPrompt(text, true)
                        text = ""
                    }
                    Keys.onEnterPressed: {
                        root.submitPrompt(text, true)
                        text = ""
                    }
                    Keys.onEscapePressed: root.fullscreenMode = false
                }

                Row {
                    id: fsControls
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    HudBtn {
                        label: "TALK"
                        accentColor: "#10b981"
                        onClicked: Quickshell.execDetached([Quickshell.env("HOME") + "/jarvis/venv/bin/python", Quickshell.env("HOME") + "/jarvis/jarvis.py", "--listen-toggle"])
                    }
                    HudBtn {
                        label: "VOXA"
                        accentColor: "#38bdf8"
                        onClicked: Quickshell.execDetached([Quickshell.env("HOME") + "/voxa/voxa.py", "--toggle"])
                    }
                    HudBtn {
                        label: root.micMuted ? "MIC OFF" : "MIC ON"
                        activeState: root.micMuted
                        accentColor: root.micMuted ? "#fb7185" : "#10b981"
                        onClicked: {
                            root.micMuted = !root.micMuted
                            Quickshell.execDetached([Quickshell.env("HOME") + "/jarvis/venv/bin/python", Quickshell.env("HOME") + "/jarvis/jarvis.py", "--toggle-mic"])
                        }
                    }
                    HudBtn {
                        label: root.voiceEnabled ? "VOL" : "MUTE"
                        activeState: root.voiceEnabled
                        accentColor: "#38bdf8"
                        onClicked: {
                            root.voiceEnabled = !root.voiceEnabled
                            Quickshell.execDetached([Quickshell.env("HOME") + "/jarvis/venv/bin/python", Quickshell.env("HOME") + "/jarvis/jarvis.py", "--toggle-voice"])
                        }
                    }
                    HudBtn {
                        label: root.clapOn ? "CLAP" : "clap"
                        activeState: root.clapOn
                        accentColor: "#38bdf8"
                        onClicked: {
                            root.clapOn = !root.clapOn
                            Quickshell.execDetached([Quickshell.env("HOME") + "/jarvis/clap_wake.py", "--toggle"])
                        }
                    }
                    HudBtn {
                        label: "+NEW"
                        accentColor: "#38bdf8"
                        onClicked: {
                            Quickshell.execDetached([Quickshell.env("HOME") + "/jarvis/venv/bin/python", Quickshell.env("HOME") + "/jarvis/jarvis.py", "--new-chat"])
                            root.chatHistory = []
                        }
                    }
                    HudBtn {
                        label: "↙ MINI"
                        activeState: true
                        accentColor: "#00e5ff"
                        onClicked: root.fullscreenMode = false
                    }
                    HudBtn {
                        label: "✕"
                        accentColor: "#fb7185"
                        onClicked: root.dismissAll()
                    }
                }
            }
        }
    }
}
