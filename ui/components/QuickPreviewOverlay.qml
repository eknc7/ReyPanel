// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."

Item {
    id: previewOverlay

    required property var app
    readonly property var info: app.previewData || ({})

    focus: true
    Keys.onSpacePressed: app.previewOpen = false
    Keys.onEscapePressed: app.previewOpen = false

    Rectangle {
        anchors.fill: parent
        radius: 18
        color: "#18ffffff"
        border.color: Theme.cardBorder
        border.width: 1
        clip: true

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            // Top Preview Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    Layout.preferredWidth: 30
                    Layout.preferredHeight: 30
                    radius: 10
                    color: Theme.accentSoft

                    ReyIcon {
                        anchors.centerIn: parent
                        width: 16
                        height: 16
                        name: previewOverlay.info.kind === "image"
                            ? "image"
                            : (previewOverlay.info.kind === "dir" ? "folder" : "file")
                        color: Theme.accent
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                        text: previewOverlay.info.name || qsTr("Quick Preview")
                        color: "#ffffff"
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        elide: Text.ElideMiddle
                        Layout.fillWidth: true
                    }

                    Text {
                        text: [
                            previewOverlay.info.sizeLabel || "",
                            previewOverlay.info.mtimeLabel || "",
                            previewOverlay.info.mime || ""
                        ].filter(function(x) { return x.length > 0; }).join(" · ")
                        color: Theme.textSecondary
                        font.pixelSize: 10
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }

                Rectangle {
                    visible: !!(previewOverlay.info.parentDir && previewOverlay.info.parentDir.length > 0)
                    Layout.preferredHeight: 28
                    Layout.preferredWidth: showDirLbl.implicitWidth + 18
                    radius: 14
                    color: showDirArea.containsMouse ? "#2cffffff" : "#18ffffff"

                    Text {
                        id: showDirLbl
                        anchors.centerIn: parent
                        text: qsTr("Folder")
                        color: "#ffffff"
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                    MouseArea {
                        id: showDirArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            previewOverlay.app.closePanel();
                            previewOverlay.app.openPath(previewOverlay.info.parentDir);
                        }
                    }
                }

                Rectangle {
                    Layout.preferredHeight: 28
                    Layout.preferredWidth: openBtnLbl.implicitWidth + 20
                    radius: 14
                    color: openBtnArea.containsMouse ? Theme.accentCyan : Theme.accent

                    Text {
                        id: openBtnLbl
                        anchors.centerIn: parent
                        text: qsTr("Open")
                        color: "#0b0e12"
                        font.pixelSize: 11
                        font.weight: Font.Bold
                    }
                    MouseArea {
                        id: openBtnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            previewOverlay.app.closePanel();
                            previewOverlay.app.openPath(previewOverlay.info.path);
                        }
                    }
                }

                Rectangle {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    radius: 14
                    color: closePrevArea.containsMouse ? "#2cffffff" : "#16ffffff"

                    Text { anchors.centerIn: parent; text: "✕"; color: "#ffffff"; font.pixelSize: 10 }
                    MouseArea {
                        id: closePrevArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: previewOverlay.app.previewOpen = false
                    }
                }
            }

            // Content Viewport
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 14
                color: "#22000000"
                border.color: "#18ffffff"
                border.width: 1
                clip: true

                // Image Quick Look
                Image {
                    visible: previewOverlay.info.kind === "image"
                    anchors.fill: parent
                    anchors.margins: 8
                    source: previewOverlay.info.url || ""
                    sourceSize.width: 960
                    sourceSize.height: 600
                    asynchronous: true
                    cache: false
                    fillMode: Image.PreserveAspectFit
                }

                // UTF-8 Text / Code / Markdown Quick Look
                Flickable {
                    visible: previewOverlay.info.kind === "text"
                    anchors.fill: parent
                    anchors.margins: 10
                    clip: true
                    contentWidth: width
                    contentHeight: Math.max(height, codePreviewText.implicitHeight + 12)

                    TextEdit {
                        id: codePreviewText
                        width: parent.width
                        readOnly: true
                        selectByMouse: true
                        wrapMode: TextEdit.Wrap
                        color: "#f2f2f7"
                        font.family: "monospace"
                        font.pixelSize: 11
                        text: previewOverlay.info.textPreview || ""
                    }
                }

                // Directory Listing Quick Look
                ListView {
                    visible: previewOverlay.info.kind === "dir"
                    anchors.fill: parent
                    anchors.margins: 6
                    clip: true
                    spacing: 3
                    model: previewOverlay.info.dirItems || []

                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width
                        height: 28
                        radius: 8
                        color: dItemArea.containsMouse ? "#22ffffff" : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 8

                            ReyIcon {
                                Layout.preferredWidth: 14
                                Layout.preferredHeight: 14
                                name: modelData.isDir ? "folder" : "file"
                                color: modelData.isDir ? Theme.accent : Theme.textSecondary
                            }
                            Text {
                                text: modelData.name || ""
                                color: Theme.textPrimary
                                font.pixelSize: 12
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        MouseArea {
                            id: dItemArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: previewOverlay.app.openQuickPreview(modelData.path)
                        }
                    }
                }

                // Binary / Generic File Summary
                ColumnLayout {
                    visible: previewOverlay.info.kind === "binary"
                    anchors.centerIn: parent
                    spacing: 8

                    ReyIcon { Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: 36; Layout.preferredHeight: 36; name: "file"; color: Theme.accent }
                    Text { Layout.alignment: Qt.AlignHCenter; text: previewOverlay.info.name || ""; color: "#ffffff"; font.pixelSize: 14; font.weight: Font.Bold }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("%1 · Press Space or Esc to close").arg(previewOverlay.info.mime || "")
                        color: Theme.textSecondary
                        font.pixelSize: 11
                    }
                }
            }
        }
    }
}
