// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: aiTab

    required property var app

    // Strictly user-configured in config.toml [[ai.services]]; zero background network requests.
    readonly property var configuredServices: app.aiServices || []

    ColumnLayout {
        anchors.centerIn: parent
        visible: aiTab.configuredServices.length === 0
        spacing: 10
        width: parent.width - 80

        ReyIcon {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 32
            Layout.preferredHeight: 32
            name: "ai"
            color: Theme.textMuted
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("No AI endpoints configured (Offline-First)")
            color: Theme.textPrimary
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: qsTr("Add your preferred web or local AI links (e.g. Ollama WebUI) under [[ai.services]] in config.toml.")
            color: Theme.textMuted
            font.pixelSize: 11
        }
    }

    GridLayout {
        visible: aiTab.configuredServices.length > 0
        anchors.fill: parent
        columns: 5
        rowSpacing: 10
        columnSpacing: 10

        Repeater {
            model: aiTab.configuredServices

            delegate: Rectangle {
                id: aiTile
                required property var modelData
                readonly property color tileTint: modelData.tint || Theme.accent
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 18
                color: aiArea.containsMouse ? Theme.cardHover : Theme.cardBg
                border.color: aiArea.containsMouse ? "#38ffffff" : Theme.cardBorder
                border.width: 1

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 9

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 42
                        Layout.preferredHeight: 42
                        radius: 13
                        color: Theme.withAlpha(aiTile.tileTint, 0.18)
                        border.color: Theme.withAlpha(aiTile.tileTint, 0.35)
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: aiTile.modelData.badge || "✦"
                            color: aiTile.tileTint
                            font.pixelSize: 20
                            font.weight: Font.Medium
                        }
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: aiTile.modelData.name || ""
                        color: Theme.textPrimary
                        font.pixelSize: 12
                        font.weight: Font.Medium
                    }
                }

                MouseArea {
                    id: aiArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        aiTab.app.closePanel();
                        aiTab.app.openUrl(aiTile.modelData.url);
                    }
                }
            }
        }
    }
}
