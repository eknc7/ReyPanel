// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."

// 30-Second Keyboard Cleaning Lock (KeyWipe) with Exclusive Wayland Keyboard Capture
Item {
    id: keyWipeOverlay

    required property var app

    property int totalSeconds: 30
    property int remainingSeconds: 30

    function startLock(secs) {
        totalSeconds = secs || 30;
        remainingSeconds = totalSeconds;
        app.inputFocused = true;
        keyWipeFocus.forceActiveFocus();
        countdownTimer.restart();
    }

    function unlockNow() {
        countdownTimer.stop();
        app.inputFocused = false;
        app.keyWipeOpen = false;
    }

    Component.onCompleted: startLock(30)
    Component.onDestruction: {
        countdownTimer.stop();
        app.inputFocused = false;
    }

    Timer {
        id: countdownTimer
        interval: 1000
        repeat: true
        onTriggered: {
            if (keyWipeOverlay.remainingSeconds > 1) {
                keyWipeOverlay.remainingSeconds--;
                ringCanvas.requestPaint();
            } else {
                keyWipeOverlay.unlockNow();
                keyWipeOverlay.app.showToast(qsTr("Keyboard unlocked"));
            }
        }
    }

    // Absorb ALL keyboard presses harmlessly while wiping keys
    Item {
        id: keyWipeFocus
        anchors.fill: parent
        focus: true
        Keys.onPressed: (ev) => {
            ev.accepted = true;
        }
        Keys.onReleased: (ev) => {
            ev.accepted = true;
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: 22
        color: "#090b10"
        border.color: Theme.withAlpha(Theme.accent, 0.45)
        border.width: 1

        RowLayout {
            anchors.centerIn: parent
            spacing: 28

            // Animated Countdown Ring
            Item {
                Layout.preferredWidth: 136
                Layout.preferredHeight: 136

                Canvas {
                    id: ringCanvas
                    anchors.fill: parent
                    antialiasing: true
                    onVisibleChanged: if (visible) requestPaint()
                    onAvailableChanged: if (available) requestPaint()

                    onPaint: {
                        const ctx = getContext("2d");
                        const w = width;
                        const h = height;
                        ctx.clearRect(0, 0, w, h);
                        const cx = w / 2;
                        const cy = h / 2;
                        const r = Math.min(w, h) * 0.42;

                        ctx.strokeStyle = "rgba(255,255,255,0.12)";
                        ctx.lineWidth = 7;
                        ctx.beginPath();
                        ctx.arc(cx, cy, r, 0, Math.PI * 2);
                        ctx.stroke();

                        const frac = Math.max(0, Math.min(1, keyWipeOverlay.remainingSeconds / Math.max(1, keyWipeOverlay.totalSeconds)));
                        ctx.strokeStyle = Theme.accent;
                        ctx.lineWidth = 7;
                        ctx.lineCap = "round";
                        ctx.beginPath();
                        ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * frac);
                        ctx.stroke();
                    }
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 2
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("%1s").arg(keyWipeOverlay.remainingSeconds)
                        color: "#ffffff"
                        font.pixelSize: 28
                        font.weight: Font.Bold
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("LOCKED")
                        color: Theme.accentCyan
                        font.pixelSize: 10
                        font.weight: Font.Bold
                    }
                }
            }

            ColumnLayout {
                spacing: 10
                Layout.maximumWidth: 380

                RowLayout {
                    spacing: 8
                    ReyIcon { Layout.preferredWidth: 18; Layout.preferredHeight: 18; name: "lock"; color: Theme.accent }
                    Text { text: qsTr("KeyWipe Cleaning Lock"); color: "#ffffff"; font.pixelSize: 18; font.weight: Font.Bold }
                }

                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: qsTr("Keyboard input is safely captured so you can wipe your laptop keys without triggering shortcuts or typing into apps.")
                    color: Theme.textSecondary
                    font.pixelSize: 12
                }

                RowLayout {
                    Layout.topMargin: 4
                    spacing: 8

                    Rectangle {
                        Layout.preferredHeight: 32
                        Layout.preferredWidth: add15Lbl.implicitWidth + 22
                        radius: 16
                        color: add15Area.containsMouse ? "#28ffffff" : "#18ffffff"
                        border.color: "#28ffffff"
                        border.width: 1
                        Text { id: add15Lbl; anchors.centerIn: parent; text: "+15s"; color: "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold }
                        MouseArea {
                            id: add15Area
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                keyWipeOverlay.totalSeconds = Math.max(keyWipeOverlay.totalSeconds, keyWipeOverlay.remainingSeconds + 15);
                                keyWipeOverlay.remainingSeconds += 15;
                                ringCanvas.requestPaint();
                            }
                        }
                    }

                    Rectangle {
                        Layout.preferredHeight: 32
                        Layout.preferredWidth: unlLbl.implicitWidth + 26
                        radius: 16
                        color: unlArea.containsMouse ? Theme.accentCyan : Theme.accent
                        Text { id: unlLbl; anchors.centerIn: parent; text: qsTr("Unlock Now"); color: "#0b0e12"; font.pixelSize: 12; font.weight: Font.Bold }
                        MouseArea {
                            id: unlArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: keyWipeOverlay.unlockNow()
                        }
                    }
                }
            }
        }
    }
}
