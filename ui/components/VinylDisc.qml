// SPDX-License-Identifier: MIT
import QtQuick
import ".."

Item {
    id: vinyl

    property string artUrl: ""
    property color accentColor: Theme.accent
    property bool spinning: false

    implicitWidth: 162
    implicitHeight: 150

    // Vinyl disc
    Item {
        id: disc
        width: 138
        height: 138
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter

        RotationAnimator on rotation {
            from: 0
            to: 360
            duration: 9000
            loops: Animation.Infinite
            running: vinyl.spinning && vinyl.visible
        }

        Canvas {
            anchors.fill: parent
            antialiasing: true
            onPaint: {
                const ctx = getContext("2d");
                const cx = width / 2;
                const cy = height / 2;
                const r = Math.min(cx, cy) - 1;
                ctx.clearRect(0, 0, width, height);

                const bg = ctx.createRadialGradient(cx, cy, 18, cx, cy, r);
                bg.addColorStop(0.0, "#1d1e22");
                bg.addColorStop(0.55, "#111216");
                bg.addColorStop(1.0, "#090a0d");
                ctx.beginPath();
                ctx.arc(cx, cy, r, 0, Math.PI * 2);
                ctx.fillStyle = bg;
                ctx.fill();

                // Subtle sheen arcs
                ctx.save();
                ctx.beginPath();
                ctx.arc(cx, cy, r, 0, Math.PI * 2);
                ctx.clip();
                const sheen = ctx.createLinearGradient(0, 0, width, height);
                sheen.addColorStop(0.0, "rgba(255,255,255,0.09)");
                sheen.addColorStop(0.45, "rgba(255,255,255,0.0)");
                sheen.addColorStop(0.55, "rgba(255,255,255,0.0)");
                sheen.addColorStop(1.0, "rgba(255,255,255,0.07)");
                ctx.fillStyle = sheen;
                ctx.fillRect(0, 0, width, height);
                ctx.restore();

                // Concentric vinyl grooves
                ctx.strokeStyle = "rgba(255, 255, 255, 0.065)";
                ctx.lineWidth = 0.85;
                for (let gr = 30; gr < r - 3; gr += 5.5) {
                    ctx.beginPath();
                    ctx.arc(cx, cy, gr, 0, Math.PI * 2);
                    ctx.stroke();
                }

                // Outer edge highlight
                ctx.beginPath();
                ctx.arc(cx, cy, r - 0.5, 0, Math.PI * 2);
                ctx.strokeStyle = "rgba(255, 255, 255, 0.14)";
                ctx.lineWidth = 1.0;
                ctx.stroke();
            }
        }

        // Center art label (genuinely circular masked via RoundedArt, zero square corners)
        Item {
            anchors.centerIn: parent
            width: 50
            height: 50

            RoundedArt {
                anchors.fill: parent
                source: vinyl.artUrl
                radius: 25
                fallbackIcon: "music"
                fallbackIconSize: 18
                fallbackColor: vinyl.accentColor
                borderWidth: 2
                borderColor: "#33000000"
            }

            Rectangle {
                anchors.centerIn: parent
                width: 8
                height: 8
                radius: 4
                color: "#111216"
                border.color: "#33ffffff"
                border.width: 1
            }
        }
    }

    // Minimalist tonearm on right
    Item {
        width: 24
        height: 122
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter

        Rectangle {
            id: pivot
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            width: 14
            height: 14
            radius: 7
            color: "#32ffffff"
            border.color: "#44ffffff"
            border.width: 1
            Rectangle {
                anchors.centerIn: parent
                width: 6
                height: 6
                radius: 3
                color: "#e5e5ea"
            }
        }

        Rectangle {
            anchors.top: pivot.bottom
            anchors.topMargin: -2
            anchors.horizontalCenter: parent.horizontalCenter
            width: 2.6
            height: 84
            radius: 1.3
            color: "#ccffffff"
        }

        Rectangle {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 6
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.horizontalCenterOffset: -4
            width: 6
            height: 18
            radius: 3
            rotation: 18
            color: "#d8ffffff"
        }
    }
}
