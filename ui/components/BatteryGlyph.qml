// SPDX-License-Identifier: MIT
import QtQuick
import ".."

Item {
    id: batGlyph

    property int percentage: 100
    property bool charging: false
    property real glyphWidth: 23
    property real glyphHeight: 11

    implicitWidth: glyphWidth + 3
    implicitHeight: glyphHeight

    readonly property real clampedPct: Math.max(0, Math.min(100, percentage))
    readonly property color fillColor: {
        if (charging)
            return "#30d158";
        if (clampedPct <= 15)
            return "#ff453a";
        if (clampedPct <= 25)
            return "#ff9f0a";
        return "#ffffff";
    }

    // Battery outer shell
    Rectangle {
        id: bodyRect
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: batGlyph.glyphWidth
        height: batGlyph.glyphHeight
        radius: 3.2
        color: "transparent"
        border.color: batGlyph.charging ? "#cc30d158" : "#99ffffff"
        border.width: 1.1

        // Inner fill level
        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.margins: 2
            width: Math.max(2, (parent.width - 4) * (batGlyph.clampedPct / 100.0))
            radius: 1.4
            color: batGlyph.fillColor

            Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 240 } }
        }

        // Tiny charging lightning bolt indicator
        Canvas {
            visible: batGlyph.charging
            anchors.centerIn: parent
            width: 8
            height: 9
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                ctx.fillStyle = "#000000";
                ctx.beginPath();
                ctx.moveTo(4.8, 0.5);
                ctx.lineTo(1.5, 5.0);
                ctx.lineTo(4.0, 5.0);
                ctx.lineTo(3.2, 8.5);
                ctx.lineTo(6.5, 4.0);
                ctx.lineTo(4.0, 4.0);
                ctx.closePath();
                ctx.fill();
            }
        }
    }

    // Positive battery terminal cap on the right
    Rectangle {
        anchors.left: bodyRect.right
        anchors.leftMargin: 1
        anchors.verticalCenter: parent.verticalCenter
        width: 1.8
        height: Math.max(4, batGlyph.glyphHeight * 0.42)
        radius: 0.9
        color: batGlyph.charging ? "#cc30d158" : "#88ffffff"
    }
}
