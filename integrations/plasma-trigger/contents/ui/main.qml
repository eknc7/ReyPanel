// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.plasma5support as Plasma5Support

PlasmoidItem {
    id: trigger

    Plasmoid.title: "ReyPanel"
    compactRepresentation: pillComponent
    fullRepresentation: Item { visible: false; implicitWidth: 1; implicitHeight: 1 }
    preferredRepresentation: compactRepresentation
    hideOnWindowDeactivate: true
    onExpandedChanged: {
        if (expanded)
            expanded = false;
    }

    property string timeText: ""
    property string dateText: ""

    function updateClock() {
        const now = new Date();
        const loc = Qt.locale();
        timeText = loc.toString(now, "HH:mm");
        dateText = loc.toString(now, "ddd d MMM");
    }

    Component.onCompleted: updateClock()

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: trigger.updateClock()
    }

    Plasma5Support.DataSource {
        id: runner
        engine: "executable"
        onNewData: (src) => disconnectSource(src)
    }

    Timer {
        id: hoverOpenTimer
        interval: 120
        repeat: false
        onTriggered: runner.connectSource("reypanel open")
    }

    Component {
        id: pillComponent

        Item {
            id: pillRoot

            readonly property int pillHeight: Math.max(26, Math.min(34, parent ? parent.height - 2 : 30))
            readonly property int pillWidth: Math.max(156, contentRow.implicitWidth + 28)

            implicitWidth: pillWidth
            implicitHeight: pillHeight
            Layout.preferredWidth: pillWidth
            Layout.preferredHeight: pillHeight
            Layout.minimumWidth: 148
            Layout.maximumWidth: 280

            Behavior on implicitWidth {
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: Qt.rgba(0.04, 0.045, 0.055, 0.94)
                border.color: area.containsMouse ? "#8819e3eb" : "#28ffffff"
                border.width: 1

                Behavior on border.color {
                    ColorAnimation { duration: 150 }
                }

                RowLayout {
                    id: contentRow
                    anchors.centerIn: parent
                    spacing: 9

                    Rectangle {
                        Layout.preferredWidth: 7
                        Layout.preferredHeight: 7
                        radius: 3.5
                        color: "#19e3eb"
                    }

                    Text {
                        text: trigger.timeText
                        color: "#f5f5f7"
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }

                    Rectangle {
                        Layout.preferredWidth: 3
                        Layout.preferredHeight: 3
                        radius: 1.5
                        color: "#55ffffff"
                    }

                    Text {
                        text: trigger.dateText
                        color: "#a1a1a6"
                        font.pixelSize: 12
                    }
                }
            }

            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onEntered: hoverOpenTimer.restart()
                onExited: hoverOpenTimer.stop()
                onClicked: (mouse) => {
                    hoverOpenTimer.stop();
                    if (mouse.button === Qt.RightButton)
                        runner.connectSource("reypanel settings");
                    else
                        runner.connectSource("reypanel toggle");
                }
            }
        }
    }
}
