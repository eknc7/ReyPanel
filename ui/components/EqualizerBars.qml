// SPDX-License-Identifier: MIT
import QtQuick

Item {
    id: eq

    property bool active: true
    property color barColor: "#ffffff"
    property int barCount: 4
    property real barWidth: 3
    property real barSpacing: 2.5
    property real phase: 0

    implicitWidth: barCount * barWidth + (barCount - 1) * barSpacing
    implicitHeight: 14

    NumberAnimation on phase {
        from: 0
        to: Math.PI * 2
        duration: 1150
        loops: Animation.Infinite
        running: eq.active && eq.visible
    }

    Row {
        anchors.centerIn: parent
        spacing: eq.barSpacing

        Repeater {
            model: eq.barCount

            delegate: Rectangle {
                required property int index
                readonly property real wave: eq.active
                    ? (0.32 + 0.68 * Math.abs(Math.sin(eq.phase + index * 1.15)))
                    : 0.25
                width: eq.barWidth
                height: Math.max(3, Math.round(eq.height * wave))
                radius: width / 2
                color: eq.barColor
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
