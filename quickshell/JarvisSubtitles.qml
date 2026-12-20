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
    property bool pinned: false
    property bool voiceEnabled: true
    property bool thinking: false
    property bool listening: false
    property bool isError: false
    property bool copied: false
    property double lastTs: -1

    // Smooth free-drag coordinates (-1 = horizontally centered near top)
    property real cardX: -1
    property real cardY: 22

    // Orb plasma animation phase (runs ONLY while HUD is visible -> 0% CPU when hidden)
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

    function submitPrompt(rawText) {
        const q = rawText.trim()
        root.inputOpen = false
        if (q === "") {
            if (root.subtitleText === "") root.dismissAll()
            return
        }
        root.isError = false
        root.listening = false
        root.thinking = true
        root.statusText = "THINKING"
        root.subtitleText = q
        root.showing = true
        hideTimer.interval = 20000
        hideTimer.restart()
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
            if (root.inputOpen) {
                promptInput.forceActiveFocus()
                promptInput.selectAll()
            }
        }
    }

    Timer {
        id: hideTimer
        interval: 12000
        onTriggered: {
            if (!root.pinned && !root.listening && !root.inputOpen) {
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
        running: win.visible
        repeat: true
        onTriggered: {
            const speed = root.listening ? 0.11 : (root.thinking ? 0.13 : 0.055)
            root.orbPhase = (root.orbPhase + speed) % 628.318
            orbCanvas.requestPaint()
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
            if (root.inputOpen) {
                root.inputOpen = false
                if (!root.showing) root.dismissAll()
            } else {
                promptInput.text = ""
                root.openPrompt()
            }
        }
        function openInput(): void {
            promptInput.text = ""
            root.openPrompt()
        }
        function show(text: string): void {
            root.thinking = false
            root.listening = false
            root.isError = false
            root.subtitleText = text
            root.showing = text !== ""
            if (root.showing) {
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
                    if (!root.pinned && !root.inputOpen) root.dismissAll()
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
                if (root.showing) {
                    hideTimer.interval = Number(data.durationMs) || Math.max(9000, Math.min(20000, root.subtitleText.length * 110))
                    hideTimer.restart()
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

    PanelWindow {
        id: win

        // Full-screen transparent overlay with strict input mask = ONLY the floating Orb HUD!
        visible: hudRoot.opacity > 0.01 && (root.hudActive || root.subtitleText !== "")
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "jarvis-subtitles"
        WlrLayershell.keyboardFocus: root.inputOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        anchors { top: true; bottom: true; left: true; right: true }

        mask: Region { item: root.hudActive ? hudRoot : null }

        Item {
            id: canvasRoot
            anchors.fill: parent

            // Unified Draggable Orb + Frosted Glass Capsule Container
            Item {
                id: hudRoot
                property real targetWidth: root.inputOpen
                    ? 580
                    : Math.min(640, Math.max(380, subLabel.implicitWidth + 128))
                property real capsuleHeight: root.inputOpen
                    ? (root.showing && root.subtitleText !== "" ? Math.max(96, subLabel.implicitHeight + 76) : 64)
                    : Math.max(72, subLabel.implicitHeight + 48)

                width: targetWidth
                height: Math.max(88, capsuleHeight + 12)
                x: root.cardX < 0 ? Math.round((canvasRoot.width - width) / 2) : Math.max(10, Math.min(canvasRoot.width - width - 10, root.cardX))
                y: Math.max(10, Math.min(canvasRoot.height - height - 10, root.cardY))

                opacity: root.hudActive ? 1.0 : 0.0
                scale: root.hudActive ? 1.0 : 0.90
                Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
                Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                // Frosted Obsidian-Glass Capsule (docked seamlessly with the Glowing Fluid Orb!)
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

                    // Subtle top glass specular highlight
                    Rectangle {
                        anchors.top: parent.top
                        anchors.topMargin: 1
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width * 0.56
                        height: 1.5
                        radius: 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "transparent" }
                            GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.38) }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }

                    // Drag anywhere on the capsule to move the HUD freely!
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

                    // ── MODE A: Sleek Interactive Prompt Bar (Replaces boxy Rofi!) ──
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
                            focus: root.inputOpen
                            Keys.onReturnPressed: root.submitPrompt(text)
                            Keys.onEnterPressed: root.submitPrompt(text)
                            Keys.onEscapePressed: {
                                root.inputOpen = false
                                if (!root.showing) root.dismissAll()
                            }
                        }

                        Row {
                            id: inputActions
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 5

                            HudBtn {
                                label: "MIC"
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
                                        Quickshell.env("HOME") + "/jarvis/venv/bin/python",
                                        Quickshell.env("HOME") + "/jarvis/jarvis.py",
                                        "--voxa-toggle"
                                    ])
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
                                }
                            }
                            HudBtn {
                                label: "✕"
                                accentColor: root.accentCol
                                onClicked: root.dismissAll()
                            }
                        }
                    }

                    // ── MODE B: Ambient Header Row (Status + Organic Wave + Hover Controls) ──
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

                            // Subtle ChatGPT-style fluid capsule equalizer dots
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
                                        height: 3.5

                                        SequentialAnimation on height {
                                            running: root.showing && (root.thinking || root.listening || root.voiceEnabled)
                                            loops: Animation.Infinite
                                            NumberAnimation {
                                                to: Math.max(4, (root.listening ? 14 : (root.thinking ? 11 : 12)) - Math.abs(index - 3) * 2.0)
                                                duration: 210 + (index % 3) * 75
                                                easing.type: Easing.InOutSine
                                            }
                                            NumberAnimation {
                                                to: 3.5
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
                                label: "+NEW"
                                accentColor: root.accentCol
                                onClicked: {
                                    Quickshell.execDetached([
                                        Quickshell.env("HOME") + "/jarvis/venv/bin/python",
                                        Quickshell.env("HOME") + "/jarvis/jarvis.py",
                                        "--new-chat"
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

                    // Main Jarvis Response Text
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

                        // Choose palette inspired by ChatGPT Voice Orb + TNSA Cosmic Orb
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
                            // Iconic ChatGPT Sky-Blue + TNSA Deep Cobalt-Indigo Luminous Orb!
                            cOuter = "rgba(56, 189, 248, 0.38)"
                            cCore = "#0c2d6b"
                            cCloudA = "rgba(56, 189, 248, 0.94)"
                            cCloudB = "rgba(129, 140, 248, 0.80)"
                            cGlow = "rgba(56, 189, 248, 0.70)"
                        }

                        const breathe = 1.0 + Math.sin(t * 1.4) * (root.listening ? 0.08 : 0.045)
                        const R = 28 * breathe

                        // 1. Soft Outer Ambient Bloom Halo
                        const haloGrad = ctx.createRadialGradient(cx, cy, R * 0.55, cx, cy, R * 1.55)
                        haloGrad.addColorStop(0.0, cOuter)
                        haloGrad.addColorStop(0.55, "rgba(56, 189, 248, 0.08)")
                        haloGrad.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                        ctx.fillStyle = haloGrad
                        ctx.beginPath()
                        ctx.arc(cx, cy, R * 1.55, 0, Math.PI * 2)
                        ctx.fill()

                        // 2. Subtle Reactive Acoustic Ripple Ring (when listening or thinking)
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

                        // 3. Clipped Luminous Fluid Sphere
                        ctx.save()
                        ctx.beginPath()
                        ctx.arc(cx, cy, R, 0, Math.PI * 2)
                        ctx.clip()

                        // Deep sapphire/indigo sphere base
                        const baseGrad = ctx.createRadialGradient(cx - R * 0.25, cy - R * 0.25, 2, cx, cy, R * 1.1)
                        baseGrad.addColorStop(0.0, "#1d4ed8")
                        baseGrad.addColorStop(0.65, cCore)
                        baseGrad.addColorStop(1.0, "#020617")
                        ctx.fillStyle = baseGrad
                        ctx.fillRect(cx - R, cy - R, R * 2, R * 2)

                        // Fluid Cloud Layer A (drifting cyan/emerald/violet plasma)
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

                        // Fluid Cloud Layer B (ChatGPT luminous white-sky vapor plume)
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

                        // Fluid Cloud Layer C (counter-orbiting TNSA cosmic accent)
                        const dx = cx + Math.cos(-t * 1.3 + 4.2) * (R * 0.42)
                        const dy = cy + Math.sin(-t * 0.95 + 3.0) * (R * 0.36)
                        const gC = ctx.createRadialGradient(dx, dy, 1, dx, dy, R * 0.72)
                        gC.addColorStop(0.0, cCloudB)
                        gC.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                        ctx.fillStyle = gC
                        ctx.beginPath()
                        ctx.arc(dx, dy, R * 0.72, 0, Math.PI * 2)
                        ctx.fill()

                        // Top-left crystal specular gloss highlight
                        const specGrad = ctx.createRadialGradient(cx - R * 0.36, cy - R * 0.42, 0.5, cx - R * 0.32, cy - R * 0.36, R * 0.48)
                        specGrad.addColorStop(0.0, "rgba(255, 255, 255, 0.78)")
                        specGrad.addColorStop(0.5, "rgba(255, 255, 255, 0.14)")
                        specGrad.addColorStop(1.0, "rgba(255, 255, 255, 0.0)")
                        ctx.fillStyle = specGrad
                        ctx.beginPath()
                        ctx.arc(cx - R * 0.32, cy - R * 0.36, R * 0.48, 0, Math.PI * 2)
                        ctx.fill()

                        ctx.restore()

                        // 4. Razor-sharp Luminous Glass Rim
                        ctx.strokeStyle = "rgba(224, 242, 254, 0.62)"
                        ctx.lineWidth = 1.25
                        ctx.beginPath()
                        ctx.arc(cx, cy, R, 0, Math.PI * 2)
                        ctx.stroke()
                    }

                    // Click Orb to open quick prompt! Drag Orb to move HUD! Double-click to re-center!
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
}
