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
    // 0 = Top-Center, 1 = Top-Right, 2 = Bottom-Right, 3 = Bottom-Left
    property int dockPosition: 0

    function dismissCard() {
        root.pinned = false
        root.showing = false
        root.thinking = false
        root.listening = false
        hideTimer.stop()
    }

    function cycleDock() {
        root.dockPosition = (root.dockPosition + 1) % 4
        hideTimer.restart()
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
        function move(): void {
            root.cycleDock()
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
                root.statusText = String(data.status || (root.listening ? "LISTENING..." : (root.thinking ? "ANALYZING..." : (root.voiceEnabled ? "VOICE + HUD" : "TEXT ONLY"))))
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

    component HudBtn: Rectangle {
        id: btn
        property string label: ""
        property bool activeState: false
        signal clicked()
        width: btnTxt.implicitWidth + 12
        height: 21
        radius: 6
        color: activeState
            ? Theme.alpha(Theme.accent, 0.28)
            : (btnArea.containsMouse ? Theme.alpha(Theme.text, 0.16) : Theme.alpha(Theme.text, 0.07))
        border.width: 1
        border.color: activeState ? Theme.accent : Theme.alpha(Theme.text, 0.15)

        Text {
            id: btnTxt
            anchors.centerIn: parent
            text: btn.label
            color: btn.activeState ? Theme.accent : Theme.text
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

        // Keep visible during fade-out animation so opacity eases cleanly to 0!
        visible: card.opacity > 0.01 && root.subtitleText !== ""
        implicitWidth: 740
        implicitHeight: 250
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "jarvis-subtitles"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors {
            top: root.dockPosition === 0 || root.dockPosition === 1
            bottom: root.dockPosition === 2 || root.dockPosition === 3
            right: root.dockPosition === 1 || root.dockPosition === 2
            left: root.dockPosition === 3
        }
        margins {
            top: 12
            bottom: 16
            right: 16
            left: 16
        }

        mask: Region { item: root.showing ? card : null }

        Item {
            anchors.fill: parent

            Rectangle {
                id: card
                anchors.top: (root.dockPosition === 0 || root.dockPosition === 1) ? parent.top : undefined
                anchors.bottom: (root.dockPosition === 2 || root.dockPosition === 3) ? parent.bottom : undefined
                anchors.horizontalCenter: root.dockPosition === 0 ? parent.horizontalCenter : undefined
                anchors.right: (root.dockPosition === 1 || root.dockPosition === 2) ? parent.right : undefined
                anchors.left: root.dockPosition === 3 ? parent.left : undefined

                width: Math.min(710, Math.max(480, subLabel.implicitWidth + 44))
                height: headerRow.height + subLabel.implicitHeight + 34
                radius: Theme.radius + 6
                color: Qt.rgba(Theme._bgBase.r, Theme._bgBase.g, Theme._bgBase.b, 0.94)
                border.width: 1
                border.color: root.listening ? "#10b981" : (root.thinking ? Theme.ok : Theme.accent)

                // Smooth Fade-In / Fade-Out & Subtle Scale!
                opacity: root.showing ? 1.0 : 0.0
                scale: root.showing ? 1.0 : 0.96
                Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                // Top accent glow bar
                Rectangle {
                    anchors.top: parent.top
                    anchors.topMargin: 1
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width - 28
                    height: 2
                    radius: 1
                    color: root.listening ? "#10b981" : (root.thinking ? Theme.ok : Theme.accent)
                    opacity: 0.8

                    SequentialAnimation on opacity {
                        running: root.thinking || root.listening
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.2; duration: 420 }
                        NumberAnimation { to: 0.98; duration: 420 }
                    }
                }

                Item {
                    id: headerRow
                    anchors.top: parent.top
                    anchors.topMargin: 10
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    height: 24

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 7

                        Text {
                            text: "⚡ J.A.R.V.I.S."
                            color: root.listening ? "#10b981" : Theme.accent
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.bold: true
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        // Live Animated 9-Bar Sound-Wave Equalizer!
                        Row {
                            spacing: 2
                            anchors.verticalCenter: parent.verticalCenter
                            height: 16

                            Repeater {
                                model: 9
                                delegate: Rectangle {
                                    required property int index
                                    width: 2.5
                                    radius: 1.5
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: root.listening ? "#10b981" : (root.thinking ? "#f59e0b" : Theme.accent)
                                    height: 4

                                    SequentialAnimation on height {
                                        running: root.showing && (root.thinking || root.listening || root.voiceEnabled)
                                        loops: Animation.Infinite
                                        NumberAnimation {
                                            to: (root.listening ? 15 : (root.thinking ? 12 : 14)) - Math.abs(index - 4) * 1.6
                                            duration: 210 + (index % 4) * 75
                                            easing.type: Easing.InOutSine
                                        }
                                        NumberAnimation {
                                            to: 3 + (index % 2)
                                            duration: 220 + ((8 - index) % 3) * 80
                                            easing.type: Easing.InOutSine
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            width: statusLbl.implicitWidth + 10
                            height: 17
                            radius: 4
                            color: Theme.alpha(Theme.text, 0.08)
                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                id: statusLbl
                                anchors.centerIn: parent
                                text: root.statusText
                                color: Theme.textDim
                                font.family: Theme.fontFamily
                                font.pixelSize: 9
                            }
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5

                        HudBtn {
                            label: "🔊"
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
                            label: root.voiceEnabled ? "🎙️ON" : "🔇OFF"
                            activeState: root.voiceEnabled
                            onClicked: {
                                root.voiceEnabled = !root.voiceEnabled
                                root.statusText = root.voiceEnabled ? "VOICE + HUD" : "TEXT ONLY"
                                Quickshell.execDetached([
                                    Quickshell.env("HOME") + "/jarvis/venv/bin/python",
                                    Quickshell.env("HOME") + "/jarvis/jarvis.py",
                                    "--toggle-voice"
                                ])
                                hideTimer.restart()
                            }
                        }

                        HudBtn {
                            label: "+New"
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
                            label: "⊞ Move"
                            onClicked: root.cycleDock()
                        }

                        HudBtn {
                            label: root.copied ? "✓" : "📋"
                            activeState: root.copied
                            visible: !root.thinking
                            onClicked: {
                                Quickshell.execDetached(["wl-copy", root.subtitleText])
                                root.copied = true
                                copiedTimer.restart()
                            }
                        }

                        HudBtn {
                            label: root.pinned ? "📍" : "📌"
                            activeState: root.pinned
                            onClicked: root.pinned = !root.pinned
                        }

                        HudBtn {
                            label: "✕"
                            onClicked: {
                                root.dismissCard()
                                Quickshell.execDetached(["pkill", "-f", "mpv.*jarvis_speech"])
                            }
                        }
                    }
                }

                Rectangle {
                    id: divider
                    anchors.top: headerRow.bottom
                    anchors.topMargin: 6
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    height: 1
                    color: Theme.alpha(Theme.text, 0.1)
                }

                Text {
                    id: subLabel
                    anchors.top: divider.bottom
                    anchors.topMargin: 8
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    text: root.subtitleText
                    color: root.thinking ? Theme.textDim : Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    wrapMode: Text.WordWrap
                    horizontalAlignment: Text.AlignLeft
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }
}
