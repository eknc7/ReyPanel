// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: toolsTab

    required property var app
    property string targetFormat: "webp"

    RowLayout {
        anchors.fill: parent
        spacing: 12

        // LEFT CARD: Wayland Screenshot Capture + Recent Screenshots Gallery (matches screenshot 7)
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 20
            color: Theme.cardBg
            border.color: Theme.cardBorder
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 11

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: qsTr("Screenshot")
                        color: Theme.textPrimary
                        font.pixelSize: 14
                        font.weight: Font.Bold
                    }

                    Text {
                        text: qsTr("XDG Portal")
                        color: Theme.textSecondary
                        font.pixelSize: 11
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        radius: 14
                        color: picDirArea.containsMouse ? "#28ffffff" : "transparent"

                        ReyIcon {
                            anchors.centerIn: parent
                            width: 16
                            height: 16
                            name: "folder"
                            color: Theme.textPrimary
                        }

                        MouseArea {
                            id: picDirArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                toolsTab.app.closePanel();
                                toolsTab.app.openSystemTool("pictures");
                            }
                        }
                    }
                }

                // Region / Screen / 3s Delay Capture Pills
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 38
                    spacing: 8

                    Repeater {
                        model: [
                            { label: qsTr("Region"), icon: "crop", mode: "region", delay: 0 },
                            { label: qsTr("Screen"), icon: "display", mode: "fullscreen", delay: 0 },
                            { label: qsTr("Window"), icon: "window", mode: "interactive", delay: 0 },
                            { label: qsTr("3s"), icon: "clock", mode: "region", delay: 3 }
                        ]

                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 19
                            color: capArea.containsMouse ? "#2cffffff" : "#1cffffff"
                            border.color: "#20ffffff"
                            border.width: 1

                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 5
                                ReyIcon { Layout.preferredWidth: 14; Layout.preferredHeight: 14; name: modelData.icon; color: "#ffffff" }
                                Text { text: modelData.label; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.DemiBold }
                            }

                            MouseArea {
                                id: capArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    toolsTab.app.closePanel();
                                    toolsTab.app.takeScreenshot(modelData.mode, modelData.delay);
                                }
                            }
                        }
                    }
                }

                // Recent Screenshots Thumbnail Gallery
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    RowLayout {
                        visible: (toolsTab.app.recentScreenshots || []).length > 0
                        anchors.fill: parent
                        spacing: 10

                        Repeater {
                            model: (toolsTab.app.recentScreenshots || []).slice(0, 2)

                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 14
                                color: "#18ffffff"
                                border.color: thumbArea.containsMouse ? Theme.withAlpha(Theme.accent, 0.65) : "#20ffffff"
                                border.width: 1
                                clip: true

                                Image {
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    source: modelData.url || ""
                                    sourceSize.width: 280
                                    sourceSize.height: 180
                                    asynchronous: true
                                    cache: false
                                    fillMode: Image.PreserveAspectCrop
                                }

                                MouseArea {
                                    id: thumbArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        toolsTab.app.closePanel();
                                        toolsTab.app.openPath(modelData.path);
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: (toolsTab.app.recentScreenshots || []).length === 0
                        anchors.fill: parent
                        radius: 14
                        color: "#10ffffff"
                        border.color: "#18ffffff"
                        border.width: 1

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 6
                            ReyIcon {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 24
                                Layout.preferredHeight: 24
                                name: "image"
                                color: Theme.textMuted
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: qsTr("Recent captures will appear here")
                                color: Theme.textSecondary
                                font.pixelSize: 11
                            }
                        }
                    }
                }
            }
        }

        // RIGHT CARD: Offline Local File Converter + Quick System Shortcuts (matches screenshot 7)
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 20
            color: convDrop.containsDrag ? Theme.accentSoft : Theme.cardBg
            border.color: convDrop.containsDrag ? Theme.accent : Theme.cardBorder
            border.width: 1

            DropArea {
                id: convDrop
                anchors.fill: parent
                onDropped: (drop) => {
                    if (drop.hasUrls && drop.urls.length > 0)
                        toolsTab.app.convertFile(drop.urls[0].toString(), toolsTab.targetFormat);
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: qsTr("Convert files")
                        color: Theme.textPrimary
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        Layout.fillWidth: true
                    }

                    // Target format chips
                    Row {
                        spacing: 4

                        Repeater {
                            model: ["png", "jpg", "webp", "mp3", "gif"]

                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool selected: toolsTab.targetFormat === modelData
                                height: 22
                                width: fmtTxt.implicitWidth + 12
                                radius: 11
                                color: selected ? Theme.accent : (fmtArea.containsMouse ? "#28ffffff" : "#16ffffff")

                                Text {
                                    id: fmtTxt
                                    anchors.centerIn: parent
                                    text: modelData.toUpperCase()
                                    color: selected ? "#0b0e12" : Theme.textSecondary
                                    font.pixelSize: 9
                                    font.weight: Font.Bold
                                }

                                MouseArea {
                                    id: fmtArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: toolsTab.targetFormat = modelData
                                }
                            }
                        }
                    }
                }

                // Drop Zone + Choose File Pill Button
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    Item { Layout.fillHeight: true }

                    ReyIcon {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        name: "download"
                        color: convDrop.containsDrag ? Theme.accent : Theme.textSecondary
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: toolsTab.app.converterStatus.length > 0
                            ? toolsTab.app.converterStatus
                            : qsTr("Drop images, audio, or video here")
                        color: toolsTab.app.converterStatus.length > 0 ? Theme.accentCyan : Theme.textSecondary
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredHeight: 36
                        Layout.preferredWidth: pickFileLbl.implicitWidth + 32
                        radius: 18
                        color: pickFileArea.containsMouse ? "#30ffffff" : "#20ffffff"
                        border.color: "#24ffffff"
                        border.width: 1

                        Text {
                            id: pickFileLbl
                            anchors.centerIn: parent
                            text: qsTr("Choose file")
                            color: "#ffffff"
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            id: pickFileArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: toolsTab.app.pickAndConvertFile(toolsTab.targetFormat)
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                // Compact Island Micro-Utilities Strip (Eyedropper | Mirror | Prompter | KeyWipe | Eye Break)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    spacing: 5

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 12
                        color: eyeDropArea.containsMouse ? Theme.accentSoft : "#18ffffff"
                        border.color: toolsTab.app.lastPickedColor.length > 0 ? toolsTab.app.lastPickedColor : "#24ffffff"
                        border.width: 1
                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 4
                            Rectangle {
                                visible: toolsTab.app.lastPickedColor.length > 0
                                Layout.preferredWidth: 8
                                Layout.preferredHeight: 8
                                radius: 4
                                color: toolsTab.app.lastPickedColor.length > 0 ? toolsTab.app.lastPickedColor : "transparent"
                            }
                            Text {
                                text: toolsTab.app.lastPickedColor.length > 0 ? toolsTab.app.lastPickedColor : qsTr("Color")
                                color: "#ffffff"
                                font.pixelSize: 9
                                font.weight: Font.DemiBold
                            }
                        }
                        MouseArea {
                            id: eyeDropArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: toolsTab.app.pickScreenColor()
                        }
                    }

                    Repeater {
                        model: [
                            { label: qsTr("Mirror"), icon: "camera", fn: "mirror" },
                            { label: qsTr("Prompter"), icon: "notes", fn: "prompter" },
                            { label: qsTr("KeyWipe"), icon: "lock", fn: "keywipe" },
                            { label: qsTr("Eye 20s"), icon: "clock", fn: "eyebreak" }
                        ]

                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 12
                            color: muArea.containsMouse ? Theme.accentSoft : "#16ffffff"
                            border.color: muArea.containsMouse ? Theme.withAlpha(Theme.accent, 0.5) : "#20ffffff"
                            border.width: 1
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 4
                                ReyIcon { Layout.preferredWidth: 11; Layout.preferredHeight: 11; name: modelData.icon; color: Theme.accentCyan }
                                Text { text: modelData.label; color: "#ffffff"; font.pixelSize: 9; font.weight: Font.DemiBold }
                            }
                            MouseArea {
                                id: muArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (modelData.fn === "mirror") toolsTab.app.openMirrorPrompter("mirror");
                                    else if (modelData.fn === "prompter") toolsTab.app.openMirrorPrompter("prompter");
                                    else if (modelData.fn === "keywipe") toolsTab.app.openKeyWipe();
                                    else if (modelData.fn === "eyebreak") toolsTab.app.triggerEyeBreakNow();
                                }
                            }
                        }
                    }
                }

                // Compact Quick System Shortcuts Strip
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    spacing: 6

                    Repeater {
                        model: [
                            { label: qsTr("Term"), icon: "terminal", action: "terminal" },
                            { label: qsTr("Files"), icon: "folder", action: "files" },
                            { label: qsTr("Display"), icon: "display", action: "display_settings" },
                            { label: qsTr("Monitor"), icon: "taskmgr", action: "system_monitor" },
                            { label: qsTr("Pics"), icon: "image", action: "pictures" },
                            { label: qsTr("Lock"), icon: "lock", action: "lock_session" }
                        ]

                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 12
                            color: uArea.containsMouse ? "#28ffffff" : "#14ffffff"

                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 4
                                ReyIcon { Layout.preferredWidth: 11; Layout.preferredHeight: 11; name: modelData.icon; color: Theme.textSecondary }
                                Text { text: modelData.label; color: Theme.textPrimary; font.pixelSize: 9; font.weight: Font.Medium }
                            }

                            MouseArea {
                                id: uArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    toolsTab.app.closePanel();
                                    toolsTab.app.openSystemTool(modelData.action);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
