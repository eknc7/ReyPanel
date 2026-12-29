// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: searchTab

    required property var app

    function focusInput() {
        searchField.forceActiveFocus();
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        // Rounded Frosted Pill Search Bar (matches reference screenshot 3)
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 44
            radius: 22
            color: "#1cffffff"
            border.color: searchField.activeFocus ? Theme.withAlpha(Theme.accent, 0.6) : "#24ffffff"
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 14
                spacing: 10

                ReyIcon { Layout.preferredWidth: 16; Layout.preferredHeight: 16; name: "search"; color: Theme.textSecondary }

                TextInput {
                    id: searchField
                    Layout.fillWidth: true
                    color: Theme.textPrimary
                    font.pixelSize: 14
                    selectionColor: Theme.accent
                    clip: true

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: qsTr("Search apps, settings, or files…")
                        color: Theme.textSecondary
                        font.pixelSize: 13
                        visible: searchField.text.length === 0
                    }

                    onTextChanged: searchDebounce.restart()
                    onActiveFocusChanged: searchTab.app.inputFocused = activeFocus
                    Keys.onReturnPressed: (event) => {
                        if ((searchTab.app.searchResults || []).length > 0) {
                            const first = searchTab.app.searchResults[0];
                            if (event.modifiers & Qt.ControlModifier)
                                searchTab.app.openSearchResultFolder(first);
                            else
                                searchTab.app.launchSearchResult(first);
                        }
                    }
                    Keys.onEscapePressed: searchTab.app.closePanel()
                }

                Rectangle {
                    visible: searchField.text.length > 0
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20
                    radius: 10
                    color: "#28ffffff"
                    Text { anchors.centerIn: parent; text: "✕"; color: Theme.textPrimary; font.pixelSize: 9 }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            searchField.text = "";
                            searchTab.app.runSearch("");
                        }
                    }
                }
            }
        }

        Timer {
            id: searchDebounce
            interval: 150
            repeat: false
            onTriggered: searchTab.app.runSearch(searchField.text)
        }

        // Centered Shortcut Hint (visible when search input is empty, matches screenshot 3)
        ColumnLayout {
            visible: searchField.text.trim().length === 0
            Layout.fillWidth: true
            Layout.topMargin: 6
            spacing: 5

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("Applications, settings, and your files by name")
                color: Theme.textPrimary
                font.pixelSize: 13
                font.weight: Font.Medium
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("Enter opens · Ctrl+Enter shows folder · Esc closes")
                color: Theme.textSecondary
                font.pixelSize: 11
            }
        }

        RowLayout {
            visible: (searchTab.app.searchResults || []).length > 0
            Layout.fillWidth: true
            Text {
                text: searchField.text.length > 0 ? qsTr("Top Matches") : qsTr("Recent Items")
                color: Theme.textSecondary
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }
            Item { Layout.fillWidth: true }
            Text {
                text: qsTr("%n result(s)", "", (searchTab.app.searchResults || []).length)
                color: Theme.textMuted
                font.pixelSize: 11
            }
        }

        GridView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            cellWidth: width / 2
            cellHeight: 38
            model: searchTab.app.searchResults

            delegate: Item {
                required property var modelData
                width: GridView.view.cellWidth
                height: 38

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    radius: 12
                    color: itemArea.containsMouse ? "#24ffffff" : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            radius: 7
                            color: modelData.type === "app" ? Theme.accentSoft : "#1cffffff"

                            ReyIcon {
                                anchors.centerIn: parent
                                width: 13
                                height: 13
                                name: modelData.type === "app" ? "app" : (modelData.icon === "folder" ? "folder" : "file")
                                color: modelData.type === "app" ? Theme.accentCyan : Theme.textPrimary
                            }
                        }

                        Text {
                            text: modelData.name || ""
                            color: Theme.textPrimary
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            text: modelData.type === "app" ? qsTr("App") : (modelData.subtitle || "")
                            color: Theme.textSecondary
                            font.pixelSize: 10
                            elide: Text.ElideRight
                            Layout.maximumWidth: 74
                        }

                        Rectangle {
                            visible: modelData.type === "file"
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            radius: 11
                            color: prevHitArea.containsMouse ? Theme.accent : "#18ffffff"

                            ReyIcon {
                                anchors.centerIn: parent
                                width: 11
                                height: 11
                                name: "search"
                                color: prevHitArea.containsMouse ? "#0b0e12" : Theme.textSecondary
                            }

                            MouseArea {
                                id: prevHitArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: searchTab.app.openQuickPreview(modelData.target)
                            }
                        }
                    }

                    MouseArea {
                        id: itemArea
                        anchors.fill: parent
                        anchors.rightMargin: modelData.type === "file" ? 32 : 0
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: searchTab.app.launchSearchResult(modelData)
                    }
                }
            }
        }
    }
}
