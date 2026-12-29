// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."

Item {
    id: notifTab

    required property var app

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: qsTr("Notification Center")
                color: Theme.textPrimary
                font.pixelSize: 14
                font.weight: Font.DemiBold
            }

            Rectangle {
                visible: (notifTab.app.notificationList || []).length > 0
                Layout.preferredHeight: 18
                Layout.preferredWidth: Math.max(20, cntTxt.implicitWidth + 10)
                radius: 9
                color: Theme.accentSoft

                Text {
                    id: cntTxt
                    anchors.centerIn: parent
                    text: (notifTab.app.notificationList || []).length
                    color: Theme.accentCyan
                    font.pixelSize: 10
                    font.weight: Font.Bold
                }
            }

            Item { Layout.fillWidth: true }

            // Non-intrusive notification daemon status pill
            Rectangle {
                visible: notifTab.app.notificationsOwner.length > 0 && !notifTab.app.notificationsDaemonActive
                Layout.preferredHeight: 24
                Layout.preferredWidth: ownerTxt.implicitWidth + 16
                radius: 12
                color: "#14ffffff"
                border.color: Theme.cardBorder
                border.width: 1

                Text {
                    id: ownerTxt
                    anchors.centerIn: parent
                    text: qsTr("Managed by %1").arg(notifTab.app.notificationsOwner)
                    color: Theme.textMuted
                    font.pixelSize: 10
                }
            }

            Rectangle {
                visible: (notifTab.app.notificationList || []).length > 0
                Layout.preferredHeight: 26
                Layout.preferredWidth: clrNotifLbl.implicitWidth + 22
                radius: 13
                color: clrNotifArea.containsMouse ? "#24ffffff" : "#14ffffff"
                border.color: Theme.cardBorder
                border.width: 1

                Text {
                    id: clrNotifLbl
                    anchors.centerIn: parent
                    text: qsTr("Clear All")
                    color: Theme.textPrimary
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }

                MouseArea {
                    id: clrNotifArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: notifTab.app.clearAllNotifications()
                }
            }
        }

        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 8
            model: notifTab.app.notificationList

            delegate: Rectangle {
                required property var modelData
                width: ListView.view.width
                height: 64
                radius: 16
                color: Theme.cardBg
                border.color: Theme.cardBorder
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    spacing: 10

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            text: (modelData.appName || qsTr("System")).toUpperCase()
                            color: Theme.textMuted
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            font.letterSpacing: 0.4
                        }

                        Text {
                            text: modelData.summary || qsTr("Notification")
                            color: Theme.textPrimary
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            text: modelData.body || ""
                            color: Theme.textSecondary
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 22
                        Layout.preferredHeight: 22
                        radius: 11
                        color: xArea.containsMouse ? "#28ffffff" : "transparent"

                        Text { anchors.centerIn: parent; text: "✕"; color: Theme.textMuted; font.pixelSize: 10 }
                        MouseArea {
                            id: xArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: notifTab.app.dismissNotification(modelData.id)
                        }
                    }
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                visible: (notifTab.app.notificationList || []).length === 0
                spacing: 6

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: notifTab.app.notificationsDaemonActive
                        ? qsTr("No notifications")
                        : (notifTab.app.notificationsOwner.length > 0
                            ? qsTr("Notifications are handled by your desktop (%1)").arg(notifTab.app.notificationsOwner)
                            : qsTr("Notification daemon is opt-in (disabled by default)"))
                    color: Theme.textMuted
                    font.pixelSize: 12
                }

                Text {
                    visible: !notifTab.app.notificationsDaemonActive
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Set [notifications] act_as_daemon = true in config.toml if no other daemon runs.")
                    color: Theme.textDim
                    font.pixelSize: 10
                }
            }
        }
    }
}
