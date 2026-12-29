// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: shelfTab

    required property var app

    function isImageExt(ext) {
        const e = (ext || "").toLowerCase();
        return ["png", "jpg", "jpeg", "webp", "gif", "bmp", "svg"].indexOf(e) !== -1;
    }

    function fileIconName(item) {
        if (item.isDir) return "folder";
        const ext = (item.ext || "").toLowerCase();
        if (isImageExt(ext)) return "image";
        if (["mp3", "flac", "wav", "ogg", "m4a"].indexOf(ext) !== -1) return "music";
        return "file";
    }

    DropArea {
        id: shelfDrop
        anchors.fill: parent
        onDropped: (drop) => {
            if (drop.hasUrls) {
                for (let i = 0; i < drop.urls.length; ++i)
                    shelfTab.app.addShelfFile(drop.urls[i].toString());
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Top Bar: Item count + Copy / Move / Clear pills (matches reference video M0 #5)
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: qsTr("%n item(s) on shelf", "", (shelfTab.app.shelfFiles || []).length)
                color: Theme.textPrimary
                font.pixelSize: 13
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }

            // Copy | Move Transfer Mode Switcher for Drag-Out
            Row {
                spacing: 4
                visible: (shelfTab.app.shelfFiles || []).length > 0

                Rectangle {
                    height: 26
                    width: copyLbl.implicitWidth + 20
                    radius: 13
                    color: shelfTab.app.shelfTransferMode === "copy" ? Theme.accentSoft : "#16ffffff"
                    border.color: shelfTab.app.shelfTransferMode === "copy" ? Theme.withAlpha(Theme.accent, 0.55) : Theme.cardBorder
                    border.width: 1

                    Text {
                        id: copyLbl
                        anchors.centerIn: parent
                        text: qsTr("Copy")
                        color: shelfTab.app.shelfTransferMode === "copy" ? Theme.accentCyan : Theme.textSecondary
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: shelfTab.app.shelfTransferMode = "copy"
                    }
                }

                Rectangle {
                    height: 26
                    width: moveLbl.implicitWidth + 20
                    radius: 13
                    color: shelfTab.app.shelfTransferMode === "move" ? Theme.accentSoft : "#16ffffff"
                    border.color: shelfTab.app.shelfTransferMode === "move" ? Theme.withAlpha(Theme.accent, 0.55) : Theme.cardBorder
                    border.width: 1

                    Text {
                        id: moveLbl
                        anchors.centerIn: parent
                        text: qsTr("Move")
                        color: shelfTab.app.shelfTransferMode === "move" ? Theme.accentCyan : Theme.textSecondary
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: shelfTab.app.shelfTransferMode = "move"
                    }
                }
            }

            Rectangle {
                Layout.preferredHeight: 26
                Layout.preferredWidth: clearShelfLbl.implicitWidth + 22
                radius: 13
                color: clearShelfArea.containsMouse ? "#28ffffff" : "#16ffffff"
                border.color: Theme.cardBorder
                border.width: 1
                visible: (shelfTab.app.shelfFiles || []).length > 0

                Text {
                    id: clearShelfLbl
                    anchors.centerIn: parent
                    text: qsTr("Clear")
                    color: Theme.textPrimary
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }
                MouseArea {
                    id: clearShelfArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: shelfTab.app.clearShelf()
                }
            }
        }

        Rectangle {
            visible: (shelfTab.app.shelfFiles || []).length === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: shelfDrop.containsDrag ? Theme.accentSoft : "#10ffffff"
            border.color: shelfDrop.containsDrag ? Theme.accent : Theme.cardBorder
            border.width: 1

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 8
                ReyIcon {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    name: "shelf"
                    color: shelfDrop.containsDrag ? Theme.accent : Theme.textMuted
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Drag and drop files here")
                    color: Theme.textPrimary
                    font.pixelSize: 13
                    font.weight: Font.Medium
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Hold files here, then drag them out into any folder")
                    color: Theme.textSecondary
                    font.pixelSize: 11
                }
            }
        }

        // Shelf Cards with Real Image Thumbnails, Native External Drag-Out, and Quick Preview
        GridView {
            visible: (shelfTab.app.shelfFiles || []).length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            cellWidth: 144
            cellHeight: 112
            model: shelfTab.app.shelfFiles

            delegate: Item {
                id: shelfCell
                required property var modelData
                readonly property bool isImg: !modelData.isDir && shelfTab.isImageExt(modelData.ext)
                width: 144
                height: 112

                Rectangle {
                    id: cardBox
                    anchors.fill: parent
                    anchors.margins: 4
                    radius: 16
                    color: sfArea.containsMouse ? Theme.cardHover : Theme.cardBg
                    border.color: sfArea.containsMouse ? Theme.withAlpha(Theme.accent, 0.5) : Theme.cardBorder
                    border.width: 1
                    clip: true

                    // Native Wayland/XDG Drag-Out payload (text/uri-list)
                    Drag.dragType: Drag.Automatic
                    Drag.supportedActions: shelfTab.app.shelfTransferMode === "move" ? Qt.MoveAction : Qt.CopyAction
                    Drag.mimeData: ({
                        "text/uri-list": "file://" + (shelfCell.modelData.path || "") + "\r\n",
                        "text/plain": shelfCell.modelData.path || ""
                    })

                    // Top-left Quick Preview button
                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.margins: 6
                        width: 22
                        height: 22
                        radius: 11
                        z: 3
                        color: prevShelfArea.containsMouse ? Theme.accent : "#88101218"

                        ReyIcon {
                            anchors.centerIn: parent
                            width: 12
                            height: 12
                            name: "search"
                            color: prevShelfArea.containsMouse ? "#0b0e12" : "#ffffff"
                        }
                        MouseArea {
                            id: prevShelfArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: shelfTab.app.openQuickPreview(shelfCell.modelData.path)
                        }
                    }

                    // Top-right Remove button
                    Rectangle {
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: 6
                        width: 22
                        height: 22
                        radius: 11
                        z: 3
                        color: rmShelfArea.containsMouse ? Theme.danger : "#88101218"

                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            color: "#ffffff"
                            font.pixelSize: 9
                        }
                        MouseArea {
                            id: rmShelfArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: shelfTab.app.removeShelfFile(shelfCell.modelData.path)
                        }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 10
                            color: "#18ffffff"
                            clip: true

                            Image {
                                id: shelfThumb
                                visible: shelfCell.isImg && !shelfTab.app.demoMode && status === Image.Ready
                                anchors.fill: parent
                                source: (shelfCell.isImg && !shelfTab.app.demoMode) ? ("file://" + (shelfCell.modelData.path || "")) : ""
                                sourceSize.width: 192
                                sourceSize.height: 192
                                asynchronous: true
                                cache: false
                                fillMode: Image.PreserveAspectCrop
                            }

                            ReyIcon {
                                visible: !shelfThumb.visible
                                anchors.centerIn: parent
                                width: 24
                                height: 24
                                name: shelfTab.fileIconName(shelfCell.modelData)
                                color: shelfCell.modelData.isDir ? Theme.accent : Theme.textPrimary
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: shelfCell.modelData.name || ""
                            color: Theme.textPrimary
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            elide: Text.ElideMiddle
                        }
                    }

                    MouseArea {
                        id: sfArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.OpenHandCursor
                        drag.target: dragHandleProxy
                        onPressed: {
                            dragHandleProxy.x = 0;
                            dragHandleProxy.y = 0;
                        }
                        onPositionChanged: (mouse) => {
                            if (pressed && (Math.abs(dragHandleProxy.x) > 8 || Math.abs(dragHandleProxy.y) > 8)) {
                                cardBox.Drag.startDrag(shelfTab.app.shelfTransferMode === "move" ? Qt.MoveAction : Qt.CopyAction);
                            }
                        }
                        onClicked: shelfTab.app.openPath(shelfCell.modelData.path)
                    }

                    Item {
                        id: dragHandleProxy
                        width: 1
                        height: 1
                    }
                }
            }
        }
    }
}
