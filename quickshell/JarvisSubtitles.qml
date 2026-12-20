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
    property string userName: "COSMIC"
    property bool fsTransparent: true
    property var cpuHistory: [12, 18, 15, 22, 19, 25, 20, 17, 24, 21, 18, 16, 20, 23, 19, 15]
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
                if (d.userName) root.userName = String(d.userName).toUpperCase()
                if (typeof d.fsTransparent === "boolean") root.fsTransparent = d.fsTransparent
                if (typeof d.micMuted === "boolean") root.micMuted = d.micMuted
                if (typeof d.clapOn === "boolean") root.clapOn = d.clapOn
                const nextHist = root.cpuHistory.slice(-23)
                nextHist.push(root.cpuPct)
                root.cpuHistory = nextHist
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
    // WINDOW 2: REALISTIC MARK VII OPTICAL HELMET VISOR HUD (HYPRLAND & KDE!)
    // Supports live GLASS (transparent) vs SOLID cockpit backdrop toggle!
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
            color: root.fsTransparent ? Qt.rgba(0.012, 0.032, 0.062, 0.42) : Qt.rgba(0.012, 0.025, 0.050, 0.96)
            opacity: root.fullscreenMode ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 220 } }

            // Cinema-grade Optical Helmet Visor: Azimuth tape, pitch ladders, 120-tick vernier, 3D orbital gyroscopes & callouts!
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

                    const ice = root.isError ? "rgba(251, 113, 133, 0.88)" : (root.listening ? "rgba(52, 211, 153, 0.88)" : (root.thinking ? "rgba(192, 132, 252, 0.88)" : "rgba(125, 211, 252, 0.86)"))
                    const dim = root.isError ? "rgba(251, 113, 133, 0.24)" : (root.listening ? "rgba(16, 185, 129, 0.24)" : (root.thinking ? "rgba(168, 85, 247, 0.24)" : "rgba(56, 189, 248, 0.22)"))
                    const faint = "rgba(148, 210, 252, 0.08)"
                    const amber = "rgba(245, 158, 11, 0.78)"

                    // 1. Helmet Visor Edge Vignette (creates depth & realistic smoked visor optics)
                    const vig = ctx.createRadialGradient(w * 0.5, h * 0.45, Math.min(w, h) * 0.25, w * 0.5, h * 0.5, Math.max(w, h) * 0.75)
                    vig.addColorStop(0.0, "rgba(0, 0, 0, 0.0)")
                    vig.addColorStop(0.75, root.fsTransparent ? "rgba(2, 6, 14, 0.24)" : "rgba(2, 6, 14, 0.45)")
                    vig.addColorStop(1.0, root.fsTransparent ? "rgba(1, 4, 10, 0.62)" : "rgba(1, 4, 10, 0.88)")
                    ctx.fillStyle = vig
                    ctx.fillRect(0, 0, w, h)

                    // 2. Ultra-fine Optical Scanline Micro-Texture (4px pitch, barely perceptible realism)
                    ctx.fillStyle = "rgba(186, 230, 253, 0.022)"
                    for (let y = 0; y < h; y += 4) {
                        ctx.fillRect(0, y, w, 1)
                    }

                    // 3. Precision Optical Corner Fiducials (thin hairline aerospace cross-brackets)
                    const pad = 26
                    const bl = 38
                    const corners = [[pad, pad, 1, 1], [w - pad, pad, -1, 1], [pad, h - pad, 1, -1], [w - pad, h - pad, -1, -1]]
                    for (let k = 0; k < corners.length; k++) {
                        const [x1, y1, sx, sy] = corners[k]
                        ctx.strokeStyle = ice
                        ctx.lineWidth = 1.2
                        ctx.beginPath()
                        ctx.moveTo(x1 + sx * bl, y1); ctx.lineTo(x1, y1); ctx.lineTo(x1, y1 + sy * bl)
                        ctx.stroke()
                        ctx.fillStyle = amber
                        ctx.fillRect(x1 + sx * 6 - 1, y1 + sy * 6 - 1, 3, 3)
                    }

                    // 4. Top Avionics Azimuth Heading Tape (smoothly drifting realistic compass)
                    const tapeW = Math.min(w * 0.46, 620)
                    const tapeX0 = (w - tapeW) / 2
                    const tapeY = 58
                    ctx.strokeStyle = dim
                    ctx.lineWidth = 0.9
                    ctx.beginPath()
                    ctx.moveTo(tapeX0, tapeY); ctx.lineTo(tapeX0 + tapeW, tapeY)
                    ctx.stroke()

                    const headingOffset = (Math.sin(t * 0.12) * 18)
                    ctx.font = "9px 'JetBrains Mono', monospace"
                    ctx.textAlign = "center"
                    for (let i = -18; i <= 18; i++) {
                        const tx = w / 2 + i * (tapeW / 36) + (headingOffset % (tapeW / 36))
                        if (tx < tapeX0 + 8 || tx > tapeX0 + tapeW - 8) continue
                        const major = (i % 6 === 0)
                        const med = (i % 3 === 0)
                        ctx.strokeStyle = major ? ice : dim
                        ctx.lineWidth = major ? 1.1 : 0.7
                        ctx.beginPath()
                        ctx.moveTo(tx, tapeY)
                        ctx.lineTo(tx, tapeY - (major ? 9 : (med ? 5 : 3)))
                        ctx.stroke()
                        if (major) {
                            const deg = ((i * 10 + 360) % 360)
                            const lbl = deg === 0 ? "N" : (deg === 90 ? "E" : (deg === 270 ? "W" : String(deg).padStart(3, "0")))
                            ctx.fillStyle = deg === 0 ? amber : "rgba(186, 230, 253, 0.72)"
                            ctx.fillText(lbl, tx, tapeY - 13)
                        }
                    }
                    // Precision center heading caret
                    ctx.fillStyle = amber
                    ctx.beginPath()
                    ctx.moveTo(w / 2, tapeY + 2)
                    ctx.lineTo(w / 2 - 4, tapeY + 8)
                    ctx.lineTo(w / 2 + 4, tapeY + 8)
                    ctx.closePath()
                    ctx.fill()

                    // 5. Centerpiece Realistic Optical Reticle + 3D Orbital Gyroscopes + Fresnel Neural Core
                    const cx = w / 2
                    const cy = h * 0.44
                    const sc = Math.max(0.68, Math.min(w / 1920.0, h / 1080.0))
                    const R_vernier = 196 * sc
                    const R_mid = 148 * sc
                    const R_spec = 100 * sc
                    const breathe = 1.0 + 0.025 * Math.sin(t * 1.0)
                    const R_core = 54 * sc * breathe

                    // Curved Aerospace Pitch Ladders flanking the reticle
                    for (let side of [-1, 1]) {
                        const lx = cx + side * (R_vernier + 54 * sc)
                        for (let p = -3; p <= 3; p++) {
                            const py = cy + p * 28 * sc
                            const len = (p === 0) ? 20 * sc : 11 * sc
                            ctx.strokeStyle = (p === 0) ? ice : dim
                            ctx.lineWidth = (p === 0) ? 1.1 : 0.75
                            ctx.beginPath()
                            ctx.moveTo(lx, py)
                            ctx.lineTo(lx - side * len, py)
                            ctx.stroke()
                        }
                    }

                    // Faint hairlines extending along cardinal axes
                    ctx.strokeStyle = faint
                    ctx.lineWidth = 0.8
                    ctx.beginPath()
                    ctx.moveTo(cx - R_vernier - 28 * sc, cy); ctx.lineTo(cx - R_core - 14 * sc, cy)
                    ctx.moveTo(cx + R_core + 14 * sc, cy); ctx.lineTo(cx + R_vernier + 28 * sc, cy)
                    ctx.moveTo(cx, cy - R_vernier - 22 * sc); ctx.lineTo(cx, cy - R_core - 14 * sc)
                    ctx.moveTo(cx, cy + R_core + 14 * sc); ctx.lineTo(cx, cy + R_vernier + 22 * sc)
                    ctx.stroke()

                    // 120-Tick Precision Millimeter Vernier Ring (slow optical drift)
                    const rot1 = t * 0.16
                    for (let i = 0; i < 120; i++) {
                        const ang = (i * Math.PI * 2) / 120 + rot1
                        const major = (i % 10 === 0)
                        const med = (i % 5 === 0)
                        const r0 = R_vernier - (major ? 10 : (med ? 6 : 3))
                        const r1 = R_vernier
                        ctx.strokeStyle = (i % 30 === 0) ? amber : (major ? ice : dim)
                        ctx.lineWidth = major ? 1.1 : 0.65
                        ctx.beginPath()
                        ctx.moveTo(cx + Math.cos(ang) * r0, cy + Math.sin(ang) * r0)
                        ctx.lineTo(cx + Math.cos(ang) * r1, cy + Math.sin(ang) * r1)
                        ctx.stroke()
                    }

                    // Fine concentric optical lens rings (hairline precision)
                    ctx.strokeStyle = dim
                    ctx.lineWidth = 0.85
                    ctx.beginPath(); ctx.arc(cx, cy, R_vernier - 14 * sc, 0, Math.PI * 2); ctx.stroke()
                    ctx.beginPath(); ctx.arc(cx, cy, R_mid, 0, Math.PI * 2); ctx.stroke()

                    // 4 Precision Optical Rangefinder Arcs
                    ctx.strokeStyle = ice
                    ctx.lineWidth = 1.4
                    for (let s = 0; s < 4; s++) {
                        const a0 = -rot1 * 1.4 + s * (Math.PI / 2) + 0.25
                        ctx.beginPath()
                        ctx.arc(cx, cy, R_mid - 6 * sc, a0, a0 + 0.55)
                        ctx.stroke()
                    }

                    // 3D-Projected Orbital Wireframe Gyroscopes (realistic holographic depth!)
                    const orbits = [
                        { tilt: 0.42, rot: t * 0.48, rx: R_mid * 0.88, ry: R_mid * 0.32, col: dim },
                        { tilt: -0.58, rot: -t * 0.36 + 1.2, rx: R_mid * 0.82, ry: R_mid * 0.28, col: dim },
                        { tilt: 1.15, rot: t * 0.28 + 2.4, rx: R_mid * 0.74, ry: R_mid * 0.24, col: "rgba(245, 158, 11, 0.28)" }
                    ]
                    for (let o = 0; o < orbits.length; o++) {
                        const orb = orbits[o]
                        ctx.save()
                        ctx.translate(cx, cy)
                        ctx.rotate(orb.tilt + orb.rot * 0.25)
                        ctx.strokeStyle = orb.col
                        ctx.lineWidth = 0.9
                        ctx.beginPath()
                        ctx.ellipse(0, 0, orb.rx, orb.ry, 0, 0, Math.PI * 2)
                        ctx.stroke()
                        // Orbiting optical satellite node dot
                        const na = orb.rot * 2.2
                        const nx = Math.cos(na) * orb.rx
                        const ny = Math.sin(na) * orb.ry
                        ctx.fillStyle = (o === 2) ? amber : ice
                        ctx.beginPath(); ctx.arc(nx, ny, 2.2, 0, Math.PI * 2); ctx.fill()
                        ctx.restore()
                    }

                    // 48-Bar Ultra-Fine Radial Acoustic Spectrum
                    for (let i = 0; i < 48; i++) {
                        const ang = (i * Math.PI * 2) / 48 - t * 0.12
                        let amp = 0.14 + 0.10 * Math.sin(t * 1.1 + i * 0.5)
                        if (root.listening) amp = 0.30 + 0.70 * Math.abs(Math.sin(t * 2.5 + i * 0.55))
                        else if (root.thinking) amp = 0.25 + 0.55 * (0.5 + 0.5 * Math.sin(t * 2.1 - i * 0.4))
                        else if (root.showing) amp = 0.22 + 0.45 * Math.abs(Math.sin(t * 1.7 + i * 0.6))
                        const len = (5 + amp * 20) * sc
                        ctx.strokeStyle = (i % 12 === 0) ? "rgba(255, 255, 255, 0.85)" : ice
                        ctx.lineWidth = 1.1
                        ctx.beginPath()
                        ctx.moveTo(cx + Math.cos(ang) * R_spec, cy + Math.sin(ang) * R_spec)
                        ctx.lineTo(cx + Math.cos(ang) * (R_spec + len), cy + Math.sin(ang) * (R_spec + len))
                        ctx.stroke()
                    }

                    // 45° Angled Tactical Callout Leader Lines from Reticle
                    const callouts = [
                        { ang: -0.68, txt: "CORE // " + (root.thinking ? "COMPUTING" : (root.listening ? "CAPTURE" : "NOMINAL")), side: 1 },
                        { ang: -2.46, txt: "OPTICS // " + (root.fsTransparent ? "GLASS" : "SOLID"), side: -1 },
                        { ang: 0.68, txt: "OPERATOR // " + root.userName, side: 1 },
                        { ang: 2.46, txt: "LINK // ENCRYPTED", side: -1 }
                    ]
                    ctx.font = "9px 'JetBrains Mono', monospace"
                    for (let j = 0; j < callouts.length; j++) {
                        const co = callouts[j]
                        const sx0 = cx + Math.cos(co.ang) * (R_vernier + 2)
                        const sy0 = cy + Math.sin(co.ang) * (R_vernier + 2)
                        const sx1 = cx + Math.cos(co.ang) * (R_vernier + 24 * sc)
                        const sy1 = cy + Math.sin(co.ang) * (R_vernier + 24 * sc)
                        const sx2 = sx1 + co.side * (66 * sc)
                        ctx.strokeStyle = dim
                        ctx.lineWidth = 0.85
                        ctx.beginPath()
                        ctx.moveTo(sx0, sy0); ctx.lineTo(sx1, sy1); ctx.lineTo(sx2, sy1)
                        ctx.stroke()
                        ctx.fillStyle = "rgba(186, 230, 253, 0.78)"
                        ctx.textAlign = co.side > 0 ? "left" : "right"
                        ctx.fillText(co.txt, sx1 + co.side * 6, sy1 - 5)
                    }

                    // Refined Photorealistic Holographic Neural Core (subtle volumetric depth + Fresnel rim)
                    const halo = ctx.createRadialGradient(cx, cy, R_core * 0.35, cx, cy, R_core * 1.7)
                    halo.addColorStop(0.0, root.listening ? "rgba(16, 185, 129, 0.32)" : (root.thinking ? "rgba(168, 85, 247, 0.32)" : "rgba(56, 189, 248, 0.32)"))
                    halo.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                    ctx.fillStyle = halo
                    ctx.beginPath(); ctx.arc(cx, cy, R_core * 1.7, 0, Math.PI * 2); ctx.fill()

                    ctx.save()
                    ctx.beginPath(); ctx.arc(cx, cy, R_core, 0, Math.PI * 2); ctx.clip()
                    const bg = ctx.createRadialGradient(cx - R_core * 0.25, cy - R_core * 0.25, 2, cx, cy, R_core * 1.15)
                    bg.addColorStop(0.0, "rgba(30, 64, 175, 0.85)")
                    bg.addColorStop(0.7, root.listening ? "rgba(6, 78, 59, 0.88)" : (root.thinking ? "rgba(30, 27, 75, 0.88)" : "rgba(8, 32, 68, 0.88)"))
                    bg.addColorStop(1.0, "rgba(2, 6, 20, 0.96)")
                    ctx.fillStyle = bg
                    ctx.fillRect(cx - R_core, cy - R_core, R_core * 2, R_core * 2)

                    const px = cx + Math.cos(t * 0.9) * (R_core * 0.32)
                    const py = cy + Math.sin(t * 1.2) * (R_core * 0.28)
                    const pg = ctx.createRadialGradient(px, py, 2, px, py, R_core * 0.88)
                    pg.addColorStop(0.0, ice)
                    pg.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                    ctx.fillStyle = pg
                    ctx.beginPath(); ctx.arc(px, py, R_core * 0.88, 0, Math.PI * 2); ctx.fill()

                    const wx = cx + Math.cos(t * 0.65 + 2.2) * (R_core * 0.28)
                    const wy = cy + Math.sin(t * 0.9 + 1.1) * (R_core * 0.28)
                    const wg = ctx.createRadialGradient(wx, wy, 1, wx, wy, R_core * 0.58)
                    wg.addColorStop(0.0, "rgba(240, 249, 255, 0.86)")
                    wg.addColorStop(0.45, "rgba(186, 230, 253, 0.38)")
                    wg.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                    ctx.fillStyle = wg
                    ctx.beginPath(); ctx.arc(wx, wy, R_core * 0.58, 0, Math.PI * 2); ctx.fill()
                    ctx.restore()

                    ctx.strokeStyle = "rgba(224, 242, 254, 0.65)"
                    ctx.lineWidth = 1.1
                    ctx.beginPath(); ctx.arc(cx, cy, R_core, 0, Math.PI * 2); ctx.stroke()
                }
            }

            // Top Avionics Header Strip
            Item {
                anchors.top: parent.top
                anchors.topMargin: 24
                anchors.left: parent.left
                anchors.leftMargin: 78
                anchors.right: parent.right
                anchors.rightMargin: 78
                height: 24

                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "MK-VII OPTICAL VISOR  //  OPERATOR: " + root.userName + "  ·  " + root.desktopEnv
                    color: "#7dd3fc"
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.bold: true
                    font.letterSpacing: 1.6
                }
                Text {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: "SUPER+ALT+F: COLLAPSE  ·  ESC: MINI ORB  ·  GLASS/SOLID BELOW"
                    color: "#64748b"
                    font.family: Theme.fontFamily
                    font.pixelSize: 9
                    font.bold: true
                    font.letterSpacing: 0.8
                }
            }

            // Left Hairline Telemetry Module (with Live Real-Time CPU Sparkline!)
            Rectangle {
                anchors.left: parent.left
                anchors.leftMargin: 36
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -24
                width: 242
                height: 292
                radius: 4
                color: root.fsTransparent ? Qt.rgba(0.015, 0.04, 0.08, 0.58) : Qt.rgba(0.02, 0.05, 0.10, 0.82)
                border.width: 1
                border.color: Qt.rgba(0.49, 0.83, 0.99, 0.25)

                Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; height: 2; color: "#38bdf8"; opacity: 0.75 }

                Column {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    Text {
                        text: "SYS.TELEMETRY // LIVE"
                        color: "#7dd3fc"
                        font.family: Theme.fontFamily
                        font.pixelSize: 9
                        font.bold: true
                        font.letterSpacing: 1.5
                    }

                    // Live CPU Sparkline Graph
                    Column {
                        width: parent.width
                        spacing: 4
                        Text { text: "CPU LOAD         " + root.cpuPct + "%"; color: "#e2e8f0"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true }
                        Canvas {
                            id: sparkCanvas
                            width: parent.width
                            height: 36
                            property var pts: root.cpuHistory
                            onPtsChanged: requestPaint()
                            onPaint: {
                                const ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                ctx.strokeStyle = "rgba(125, 211, 252, 0.14)"
                                ctx.lineWidth = 1
                                ctx.strokeRect(0.5, 0.5, width - 1, height - 1)
                                const arr = pts || []
                                if (arr.length < 2) return
                                ctx.beginPath()
                                for (let i = 0; i < arr.length; i++) {
                                    const x = (i / (arr.length - 1)) * width
                                    const y = height - 3 - (Math.min(100, arr[i]) / 100) * (height - 6)
                                    if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
                                }
                                ctx.strokeStyle = "#38bdf8"
                                ctx.lineWidth = 1.4
                                ctx.stroke()
                            }
                        }
                    }

                    Column {
                        width: parent.width
                        spacing: 3
                        Text { text: "MEMORY   " + root.ramUsed + "/" + root.ramTot + " GB (" + root.ramPct + "%)"; color: "#cbd5e1"; font.family: Theme.fontFamily; font.pixelSize: 10 }
                        Rectangle {
                            width: parent.width; height: 3; color: "rgba(125, 211, 252, 0.14)"
                            Rectangle { width: parent.width * Math.min(1, root.ramPct / 100); height: 3; color: "#7dd3fc" }
                        }
                    }

                    Column {
                        width: parent.width
                        spacing: 3
                        Text { text: "STORAGE  " + root.diskPct + "% ALLOCATED"; color: "#cbd5e1"; font.family: Theme.fontFamily; font.pixelSize: 10 }
                        Rectangle {
                            width: parent.width; height: 3; color: "rgba(125, 211, 252, 0.14)"
                            Rectangle { width: parent.width * Math.min(1, root.diskPct / 100); height: 3; color: "#34d399" }
                        }
                    }

                    Rectangle { width: parent.width; height: 1; color: Qt.rgba(1, 1, 1, 0.08) }

                    Text { text: "PWR     " + root.batText; color: "#94a3b8"; font.family: Theme.fontFamily; font.pixelSize: 10 }
                    Text { text: "UPTIME  " + root.uptimeText; color: "#94a3b8"; font.family: Theme.fontFamily; font.pixelSize: 10 }
                    Text { text: "AUDIO   " + (root.micMuted ? "MIC MUTED" : "MIC ONLINE"); color: root.micMuted ? "#fb7185" : "#34d399"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true }
                    Text { text: "WAKE    " + (root.clapOn ? "CLAP + PHRASE ARMED" : "PAUSED"); color: root.clapOn ? "#7dd3fc" : "#64748b"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true }
                }
            }

            // Right Hairline Dialogue Log Module
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 36
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -24
                width: 262
                height: 292
                radius: 4
                color: root.fsTransparent ? Qt.rgba(0.015, 0.04, 0.08, 0.58) : Qt.rgba(0.02, 0.05, 0.10, 0.82)
                border.width: 1
                border.color: Qt.rgba(0.49, 0.83, 0.99, 0.25)
                clip: true

                Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; height: 2; color: "#38bdf8"; opacity: 0.75 }

                Column {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 8

                    Text {
                        text: "COMMS.LOG // ENCRYPTED"
                        color: "#7dd3fc"
                        font.family: Theme.fontFamily
                        font.pixelSize: 9
                        font.bold: true
                        font.letterSpacing: 1.5
                    }

                    Repeater {
                        model: root.chatHistory
                        delegate: Text {
                            required property var modelData
                            width: parent.width
                            text: (modelData.role === "user" ? "[" + root.userName + "] " : "[JARVIS] ") + String(modelData.content || "")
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

            // Crisp Translucent Caption Strip below the Optical Core
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: fsDock.top
                anchors.bottomMargin: 18
                width: Math.min(parent.width - 160, 740)
                height: Math.max(66, fsCaption.implicitHeight + 32)
                radius: 6
                color: root.fsTransparent ? Qt.rgba(0.015, 0.04, 0.08, 0.68) : Qt.rgba(0.02, 0.05, 0.10, 0.90)
                border.width: 1
                border.color: Qt.rgba(root.accentCol.r, root.accentCol.g, root.accentCol.b, 0.55)

                Text {
                    anchors.top: parent.top
                    anchors.topMargin: 7
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    text: "▸ " + root.statusText
                    color: root.accentCol
                    font.family: Theme.fontFamily
                    font.pixelSize: 9
                    font.bold: true
                    font.letterSpacing: 1.4
                }
                Text {
                    id: fsCaption
                    anchors.top: parent.top
                    anchors.topMargin: 22
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    text: root.subtitleText !== "" ? root.subtitleText : ("Welcome, " + root.userName + ". Optical visor online — enter a command or speak.")
                    color: "#f8fafc"
                    font.family: Theme.fontFamily
                    font.pixelSize: 14
                    wrapMode: Text.WordWrap
                    horizontalAlignment: Text.AlignHCenter
                }
            }

            // Bottom Tactical Input & Control Dock (with GLASS / SOLID Toggle!)
            Rectangle {
                id: fsDock
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 28
                width: Math.min(parent.width - 72, 1020)
                height: 48
                radius: 24
                color: root.fsTransparent ? Qt.rgba(0.02, 0.05, 0.10, 0.80) : Qt.rgba(0.03, 0.07, 0.13, 0.95)
                border.width: 1
                border.color: Qt.rgba(0.49, 0.83, 0.99, 0.42)

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 20
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Command J.A.R.V.I.S. (try 'house party protocol', 'run diagnostics', 'go dark')..."
                    color: "#64748b"
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    visible: fsInput.text === ""
                }

                TextInput {
                    id: fsInput
                    anchors.left: parent.left
                    anchors.leftMargin: 20
                    anchors.right: fsControls.left
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    color: "#f8fafc"
                    selectionColor: Qt.rgba(0.22, 0.74, 0.97, 0.42)
                    selectedTextColor: "#ffffff"
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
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
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 5

                    HudBtn {
                        label: root.fsTransparent ? "GLASS" : "SOLID"
                        activeState: root.fsTransparent
                        accentColor: "#7dd3fc"
                        onClicked: {
                            root.fsTransparent = !root.fsTransparent
                            Quickshell.execDetached([Quickshell.env("HOME") + "/jarvis/venv/bin/python", Quickshell.env("HOME") + "/jarvis/jarvis.py", "--toggle-fs-alpha"])
                        }
                    }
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
                        label: root.micMuted ? "MIC✕" : "MIC"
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
