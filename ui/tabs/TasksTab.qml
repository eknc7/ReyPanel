// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: tasksTab

    required property var app

    function submitTask() {
        const raw = taskInput.text.trim();
        if (!raw)
            return;
        const m = raw.match(/(\d{1,2}[:.]\d{2})/);
        const due = m ? m[1].replace(".", ":") : "";
        const text = raw.replace(/(\d{1,2}[:.]\d{2})/, "").trim() || raw;
        app.addTask(text, due);
        taskInput.text = "";
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        // Rounded frosted pill input bar (matches reference screenshot 5)
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 44
            radius: 22
            color: "#1cffffff"
            border.color: taskInput.activeFocus ? Theme.withAlpha(Theme.accent, 0.65) : "#24ffffff"
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 14
                spacing: 10

                ReyIcon {
                    Layout.preferredWidth: 16
                    Layout.preferredHeight: 16
                    name: "plus"
                    color: Theme.accent
                    strokeWidth: 2.0
                }

                TextInput {
                    id: taskInput
                    Layout.fillWidth: true
                    color: Theme.textPrimary
                    font.pixelSize: 13
                    selectionColor: Theme.accent
                    clip: true

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: qsTr("Add task, e.g. Pay rent 18:00")
                        color: Theme.textSecondary
                        font.pixelSize: 13
                        visible: taskInput.text.length === 0
                    }

                    onActiveFocusChanged: tasksTab.app.inputFocused = activeFocus
                    Keys.onReturnPressed: tasksTab.submitTask()
                    Keys.onEscapePressed: tasksTab.app.closePanel()
                }

                Rectangle {
                    visible: taskInput.text.trim().length > 0
                    Layout.preferredHeight: 26
                    Layout.preferredWidth: addLbl.implicitWidth + 18
                    radius: 13
                    color: Theme.accent

                    Text {
                        id: addLbl
                        anchors.centerIn: parent
                        text: qsTr("Add")
                        color: "#0b0e12"
                        font.pixelSize: 11
                        font.weight: Font.Bold
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: tasksTab.submitTask()
                    }
                }
            }
        }

        // Checkable Tasks List
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: 28
                visible: (tasksTab.app.tasks || []).length === 0
                text: qsTr("Nothing to do")
                color: Theme.textSecondary
                font.pixelSize: 14
                font.weight: Font.Medium
            }

            ListView {
                anchors.fill: parent
                visible: (tasksTab.app.tasks || []).length > 0
                clip: true
                spacing: 6
                model: tasksTab.app.tasks || []

                delegate: Rectangle {
                    id: taskRow
                    required property var modelData
                    width: ListView.view.width
                    height: 40
                    radius: 14
                    color: rowArea.containsMouse ? "#22ffffff" : "#12ffffff"
                    border.color: modelData.done ? "#14ffffff" : "#1effffff"
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 11

                        Rectangle {
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            radius: 6
                            color: taskRow.modelData.done ? Theme.accent : "transparent"
                            border.color: taskRow.modelData.done ? Theme.accent : "#77ffffff"
                            border.width: 1.6

                            ReyIcon {
                                visible: !!taskRow.modelData.done
                                anchors.centerIn: parent
                                width: 12
                                height: 12
                                name: "check"
                                color: "#0b0e12"
                                strokeWidth: 2.3
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: tasksTab.app.toggleTask(taskRow.modelData.id)
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: taskRow.modelData.text || ""
                            color: taskRow.modelData.done ? Theme.textMuted : Theme.textPrimary
                            font.pixelSize: 13
                            font.weight: taskRow.modelData.done ? Font.Normal : Font.Medium
                            font.strikeout: !!taskRow.modelData.done
                            elide: Text.ElideRight

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: tasksTab.app.toggleTask(taskRow.modelData.id)
                            }
                        }

                        Rectangle {
                            visible: !!(taskRow.modelData.due && taskRow.modelData.due.length > 0)
                            Layout.preferredHeight: 20
                            Layout.preferredWidth: dueTxt.implicitWidth + 12
                            radius: 10
                            color: taskRow.modelData.done ? "#14ffffff" : Theme.accentSoft

                            Text {
                                id: dueTxt
                                anchors.centerIn: parent
                                text: taskRow.modelData.due || ""
                                color: taskRow.modelData.done ? Theme.textMuted : Theme.accentCyan
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            radius: 12
                            color: delTaskArea.containsMouse ? Theme.withAlpha(Theme.danger, 0.25) : "transparent"

                            ReyIcon {
                                anchors.centerIn: parent
                                width: 13
                                height: 13
                                name: "trash"
                                color: delTaskArea.containsMouse ? Theme.danger : Theme.textMuted
                            }

                            MouseArea {
                                id: delTaskArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: tasksTab.app.deleteTask(taskRow.modelData.id)
                            }
                        }
                    }

                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.NoButton
                    }
                }
            }
        }
    }
}
