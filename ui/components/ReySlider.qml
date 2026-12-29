// SPDX-License-Identifier: MIT
import QtQuick
import ".."

Item {
    id: slider

    property real value: 50
    property real minimumValue: 0
    property real maximumValue: 100
    property color accentColor: Theme.textPrimary
    property color trackColor: "#1dffffff"
    property real trackHeight: 5
    property real thumbSize: 14
    property bool capsuleStyle: false
    property string leadingIcon: ""
    property bool dragging: dragArea.pressed

    signal moved(real newValue)

    implicitHeight: capsuleStyle ? 30 : Math.max(22, thumbSize + 6)
    implicitWidth: 200

    readonly property real fraction: {
        const span = Math.max(0.0001, maximumValue - minimumValue);
        return Math.max(0, Math.min(1, (value - minimumValue) / span));
    }

    function updateFromX(mouseX) {
        if (capsuleStyle) {
            const clamped = Math.max(0, Math.min(width, mouseX));
            const nextVal = minimumValue + (clamped / Math.max(1, width)) * (maximumValue - minimumValue);
            value = nextVal;
            moved(nextVal);
        } else {
            const usable = Math.max(1, width - thumbSize);
            const clamped = Math.max(0, Math.min(usable, mouseX - thumbSize / 2));
            const nextVal = minimumValue + (clamped / usable) * (maximumValue - minimumValue);
            value = nextVal;
            moved(nextVal);
        }
    }

    // Full-height luminous capsule slider
    Rectangle {
        visible: slider.capsuleStyle
        anchors.fill: parent
        radius: height / 2
        color: "#1affffff"
        border.color: "#1effffff"
        border.width: 1
        clip: true

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.max(height, parent.width * slider.fraction)
            radius: height / 2
            color: slider.dragging ? "#ffffff" : "#ebffffff"

            Behavior on width {
                enabled: !slider.dragging
                NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
            }
        }

        ReyIcon {
            visible: slider.leadingIcon.length > 0
            anchors.left: parent.left
            anchors.leftMargin: 9
            anchors.verticalCenter: parent.verticalCenter
            width: 15
            height: 15
            name: slider.leadingIcon
            color: "#1c1c1e"
            strokeWidth: 1.85
        }
    }

    // Minimal slim slider
    Item {
        visible: !slider.capsuleStyle
        anchors.fill: parent

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: slider.trackHeight
            radius: height / 2
            color: slider.trackColor

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.max(height, (slider.width - slider.thumbSize) * slider.fraction + slider.thumbSize / 2)
                radius: height / 2
                color: slider.accentColor

                Behavior on width {
                    enabled: !slider.dragging
                    NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
                }
            }
        }

        Rectangle {
            width: slider.dragging ? slider.thumbSize + 2 : slider.thumbSize
            height: width
            radius: width / 2
            color: "#ffffff"
            x: (slider.width - slider.thumbSize) * slider.fraction - (width - slider.thumbSize) / 2
            anchors.verticalCenter: parent.verticalCenter
            opacity: dragArea.containsMouse || slider.dragging ? 1.0 : 0.85

            Behavior on x {
                enabled: !slider.dragging
                NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
            }
            Behavior on width {
                NumberAnimation { duration: 90; easing.type: Easing.OutCubic }
            }
        }
    }

    MouseArea {
        id: dragArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        preventStealing: true

        onPressed: (mouse) => {
            mouse.accepted = true;
            slider.updateFromX(mouse.x);
        }
        onPositionChanged: (mouse) => {
            if (pressed)
                slider.updateFromX(mouse.x);
        }
        onWheel: (wheel) => {
            const step = (slider.maximumValue - slider.minimumValue) * 0.05;
            const delta = wheel.angleDelta.y > 0 ? step : -step;
            const nextVal = Math.max(slider.minimumValue, Math.min(slider.maximumValue, slider.value + delta));
            slider.value = nextVal;
            slider.moved(nextVal);
            wheel.accepted = true;
        }
    }
}
