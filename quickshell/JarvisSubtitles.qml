pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root

    property string subtitleText: ""
    property string statusText: "READY"
    property bool showing: false
    property bool pinned: false
    property bool voiceEnabled: true
    property bool thinking: false
    property bool listening: false
    property bool copied: false
    property double lastTs: -1

    // Free drag coordinates (starts centered at top once screen width is known)
    property real cardX: -1
    property real cardY: 18

    function accentColor() {
        if (root.listening) return "#10b981"
        if (root.thinking) return "#f59e0b"
        return "#00e5ff"
    }

    function dismissCard() {
        root.pinned = false
        root.showing = false
        root.thinking = false
        root.listening = false
        hideTimer.stop()
    }

    Timer {
        id: hideTimer
        interval: 12000
        onTriggered: {
            if (!root.pinned && !root.listening) {
                root.dismissCard()
            }
        }
    }

    Timer {
        id: copiedTimer
        interval: 1200
        onTriggered: root.copied = false
    }

    Timer {
        interval: 100
        running: true
        repeat: true
        onTriggered: subFile.reload()
    }

    IpcHandler {
        target: "jarvis"
        function show(text: string): void {
            root.thinking = false
            root.listening = false
            root.subtitleText = text
            root.showing = text !== ""
            if (root.showing) {
                hideTimer.interval = Math.max(9000, Math.min(20000, text.length * 110))
                hideTimer.restart()
            }
        }
        function hide(): void {
            if (!root.pinned) root.dismissCard()
        }
        function resetPosition(): void {
            root.cardX = -1
            root.cardY = 18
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
                    if (!root.pinned) root.dismissCard()
                    return
                }

                if (ts === root.lastTs) return

                root.lastTs = ts
                root.thinking = Boolean(data.thinking)
                root.listening = Boolean(data.listening)
                root.statusText = String(data.status || (root.listening ? "LISTENING" : (root.thinking ? "THINKING" : (root.voiceEnabled ? "ONLINE" : "SILENT"))))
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

    component MiniIconBtn: Rectangle {
        id: btn
        property string label: ""
        property bool activeState: false
        signal clicked()
        width: Math.max(22, btnTxt.implicitWidth + 10)
        height: 20
        radius: 10
        color: activeState
            ? Qt.rgba(0, 0.9, 1, 0.22)
            : (btnArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.05))
        border.width: 1
        border.color: activeState ? root.accentColor() : Qt.rgba(1, 1, 1, 0.10)

        Text {
            id: btnTxt
            anchors.centerIn: parent
            text: btn.label
            color: btn.activeState ? root.accentColor() : "#e2e8f0"
            font.family: Theme.fontFamily
            font.pixelSize: 9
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

        // Full-screen transparent overlay with strict input mask = ONLY the HUD card!
        // Rest of screen stays 100% click-through while letting you drag Jarvis anywhere!
        visible: card.opacity > 0.01 && root.subtitleText !== ""
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "jarvis-subtitles"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors { top: true; bottom: true; left: true; right: true }

        mask: Region { item: root.showing ? card : null }

        Item {
            id: canvas
            anchors.fill: parent

            // Outer soft glow shadow halo + sleek frosted glass Dynamic Island pill
            Rectangle {
                id: card
                x: root.cardX < 0 ? Math.round((canvas.width - width) / 2) : Math.max(10, Math.min(canvas.width - width - 10, root.cardX))
                y: Math.max(10, Math.min(canvas.height - height - 10, root.cardY))
                width: Math.min(620, Math.max(380, subLabel.implicitWidth + 78))
                height: Math.max(66, subLabel.implicitHeight + 48)
                radius: 20
                color: Qt.rgba(0.035, 0.05, 0.08, 0.92)
                border.width: 1.2
                border.color: Qt.rgba(0, 0.88, 1, root.showing ? 0.55 : 0.0)

                // Smooth glassmorphic Fade-In / Fade-Out & Subtle Scale!
                opacity: root.showing ? 1.0 : 0.0
                scale: root.showing ? 1.0 : 0.94
                Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                // Subtle top holographic shimmer bar
                Rectangle {
                    anchors.top: parent.top
                    anchors.topMargin: 1
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width * 0.42
                    height: 2
                    radius: 1
                    color: root.accentColor()
                    opacity: 0.85

                    SequentialAnimation on opacity {
                        running: root.showing
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.25; duration: 750; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 0.95; duration: 750; easing.type: Easing.InOutSine }
                    }
                }

                // Drag anywhere on the card to move it freely! Double-click to re-center!
                MouseArea {
                    id: dragArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    property real pressOffsetX: 0
                    property real pressOffsetY: 0

                    onPressed: (mouse) => {
                        if (root.cardX < 0) root.cardX = card.x
                        pressOffsetX = mouse.x
                        pressOffsetY = mouse.y
                        hideTimer.restart()
                    }
                    onPositionChanged: (mouse) => {
                        if (pressed) {
                            root.cardX = Math.max(10, Math.min(canvas.width - card.width - 10, root.cardX + (mouse.x - pressOffsetX)))
                            root.cardY = Math.max(10, Math.min(canvas.height - card.height - 10, root.cardY + (mouse.y - pressOffsetY)))
                        }
                    }
                    onDoubleClicked: {
                        root.cardX = -1
                        root.cardY = 18
                    }
                }

                // Left Glowing Mini Arc-Reactor Emblem
                Item {
                    id: reactor
                    width: 34
                    height: 34
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter

                    // Outer pulse ring
                    Rectangle {
                        anchors.centerIn: parent
                        width: 34
                        height: 34
                        radius: 17
                        color: "transparent"
                        border.width: 1.5
                        border.color: root.accentColor()
                        opacity: 0.45

                        SequentialAnimation on scale {
                            running: root.showing
                            loops: Animation.Infinite
                            NumberAnimation { to: 1.12; duration: 900; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 0.94; duration: 900; easing.type: Easing.InOutSine }
                        }
                    }

                    // Middle segmented core ring
                    Rectangle {
                        anchors.centerIn: parent
                        width: 22
                        height: 22
                        radius: 11
                        color: Qt.rgba(0, 0.85, 1, 0.14)
                        border.width: 1.5
                        border.color: root.accentColor()
                    }

                    // Inner hot core
                    Rectangle {
                        anchors.centerIn: parent
                        width: 8
                        height: 8
                        radius: 4
                        color: "#ffffff"
                    }
                }

                // Top Row: Minimal J.A.R.V.I.S. badge + Live 11-bar Sound Wave + Hover-Reveal Controls!
                Item {
                    id: topBar
                    anchors.top: parent.top
                    anchors.topMargin: 10
                    anchors.left: reactor.right
                    anchors.leftMargin: 12
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    height: 20

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        Text {
                            text: "J.A.R.V.I.S."
                            color: root.accentColor()
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.bold: true
                            font.letterSpacing: 1.4
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        // Sleek 11-bar reactive Sound-Wave Equalizer
                        Row {
                            spacing: 2
                            height: 16
                            anchors.verticalCenter: parent.verticalCenter

                            Repeater {
                                model: 11
                                delegate: Rectangle {
                                    required property int index
                                    width: 2.2
                                    radius: 1.1
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: (index % 3 === 0 && !root.listening && !root.thinking) ? "#facc15" : root.accentColor()
                                    height: 3

                                    SequentialAnimation on height {
                                        running: root.showing && (root.thinking || root.listening || root.voiceEnabled)
                                        loops: Animation.Infinite
                                        NumberAnimation {
                                            to: Math.max(4, (root.listening ? 15 : (root.thinking ? 11 : 14)) - Math.abs(index - 5) * 1.5)
                                            duration: 190 + (index % 4) * 65
                                            easing.type: Easing.InOutSine
                                        }
                                        NumberAnimation {
                                            to: 3
                                            duration: 210 + ((10 - index) % 3) * 70
                                            easing.type: Easing.InOutSine
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            text: root.statusText
                            color: "#64748b"
                            font.family: Theme.fontFamily
                            font.pixelSize: 8
                            font.letterSpacing: 0.8
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !controlsRow.showControls
                        }
                    }

                    // Hover-Reveal Minimalist Controls (clean & hidden until hovered!)
                    Row {
                        id: controlsRow
                        property bool showControls: dragArea.containsMouse || hoverWatcher.containsMouse || root.pinned
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        opacity: showControls ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: 160 } }

                        MiniIconBtn {
                            label: "↻"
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
                        MiniIconBtn {
                            label: root.voiceEnabled ? "VOL" : "MUTE"
                            activeState: root.voiceEnabled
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
                        MiniIconBtn {
                            label: "+NEW"
                            onClicked: {
                                Quickshell.execDetached([
                                    Quickshell.env("HOME") + "/jarvis/venv/bin/python",
                                    Quickshell.env("HOME") + "/jarvis/jarvis.py",
                                    "--new-chat"
                                ])
                                hideTimer.restart()
                            }
                        }
                        MiniIconBtn {
                            label: root.copied ? "✓" : "COPY"
                            activeState: root.copied
                            visible: !root.thinking
                            onClicked: {
                                Quickshell.execDetached(["wl-copy", root.subtitleText])
                                root.copied = true
                                copiedTimer.restart()
                            }
                        }
                        MiniIconBtn {
                            label: root.pinned ? "PIN" : "pin"
                            activeState: root.pinned
                            onClicked: root.pinned = !root.pinned
                        }
                        MiniIconBtn {
                            label: "✕"
                            onClicked: {
                                root.dismissCard()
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

                // Main Jarvis Spoken Subtitle Text
                Text {
                    id: subLabel
                    anchors.top: topBar.bottom
                    anchors.topMargin: 5
                    anchors.left: reactor.right
                    anchors.leftMargin: 12
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    text: root.subtitleText
                    color: root.thinking ? "#94a3b8" : "#f8fafc"
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    lineHeight: 1.25
                    wrapMode: Text.WordWrap
                    horizontalAlignment: Text.AlignLeft
                }
            }
        }
    }
}
