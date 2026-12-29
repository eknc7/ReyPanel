// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."

// Under-Camera Quick Webcam Mirror & Smooth Auto-Scrolling Mini Teleprompter
Item {
    id: mirrorOverlay

    required property var app

    property string mode: app.mirrorMode || "mirror"  // "mirror" | "prompter" | "split"
    property bool camActive: false
    property string camError: ""
    property string frameUrl: ""
    property bool showGrid: false

    // Teleprompter state
    property bool scrolling: false
    property real scrollSpeed: 1.0
    property int fontSize: 18
    property bool mirrorText: false
    property string scriptText: ""

    function ensureCamera(wantOn) {
        if (wantOn && !camActive) {
            app.rpc("mirror.start", {}, function(r) {
                if (r && r.ok) {
                    camActive = true;
                    camError = "";
                } else {
                    camActive = false;
                    camError = (r && r.error) ? String(r.error) : "no_camera";
                }
            });
        } else if (!wantOn && camActive) {
            camActive = false;
            frameUrl = "";
            app.rpc("mirror.stop", {}, null);
        }
    }

    function loadDefaultScript() {
        if (scriptText.length > 0)
            return;
        const notesList = app.notes || [];
        if (notesList.length > 0 && notesList[0].body)
            scriptText = String(notesList[0].body);
        else
            scriptText = qsTr("Paste or type your talking points here.\n\nPress Play to scroll smoothly directly beneath your laptop webcam so your gaze stays naturally aligned with the lens.");
    }

    Component.onCompleted: {
        loadDefaultScript();
        ensureCamera(mode === "mirror" || mode === "split");
    }

    Component.onDestruction: {
        ensureCamera(false);
    }

    onModeChanged: {
        ensureCamera(mode === "mirror" || mode === "split");
    }

    Timer {
        interval: 90
        running: mirrorOverlay.visible && mirrorOverlay.camActive && !mirrorOverlay.app.demoMode
        repeat: true
        onTriggered: {
            mirrorOverlay.app.rpc("mirror.frame", {}, function(r) {
                if (r && r.ready && r.url)
                    mirrorOverlay.frameUrl = r.url;
            });
        }
    }

    Timer {
        interval: 32
        running: mirrorOverlay.visible && mirrorOverlay.scrolling && (mirrorOverlay.mode === "prompter" || mirrorOverlay.mode === "split")
        repeat: true
        onTriggered: {
            const maxY = Math.max(0, prompterFlick.contentHeight - prompterFlick.height);
            if (prompterFlick.contentY >= maxY) {
                mirrorOverlay.scrolling = false;
                return;
            }
            prompterFlick.contentY = Math.min(maxY, prompterFlick.contentY + 0.9 * mirrorOverlay.scrollSpeed);
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Top Mode Bar: Mirror | Teleprompter | Split + Close
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            ReyIcon { Layout.preferredWidth: 16; Layout.preferredHeight: 16; name: "camera"; color: Theme.accent }
            Text {
                text: qsTr("Under-Camera Studio")
                color: "#ffffff"
                font.pixelSize: 14
                font.weight: Font.Bold
            }

            Row {
                spacing: 4
                Repeater {
                    model: [
                        { key: "mirror", label: qsTr("Mirror") },
                        { key: "prompter", label: qsTr("Teleprompter") },
                        { key: "split", label: qsTr("Split") }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool sel: mirrorOverlay.mode === modelData.key
                        height: 24
                        width: mLbl.implicitWidth + 16
                        radius: 12
                        color: sel ? Theme.accent : (mArea.containsMouse ? "#24ffffff" : "#14ffffff")
                        Text {
                            id: mLbl
                            anchors.centerIn: parent
                            text: modelData.label
                            color: sel ? "#0b0e12" : Theme.textSecondary
                            font.pixelSize: 11
                            font.weight: sel ? Font.Bold : Font.Medium
                        }
                        MouseArea {
                            id: mArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mirrorOverlay.mode = modelData.key
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Framing Grid Toggle (when camera visible)
            Rectangle {
                visible: mirrorOverlay.mode === "mirror" || mirrorOverlay.mode === "split"
                Layout.preferredHeight: 24
                Layout.preferredWidth: gridLbl.implicitWidth + 16
                radius: 12
                color: mirrorOverlay.showGrid ? Theme.accentSoft : "#16ffffff"
                border.color: mirrorOverlay.showGrid ? Theme.accent : "#22ffffff"
                border.width: 1
                Text { id: gridLbl; anchors.centerIn: parent; text: qsTr("Grid"); color: mirrorOverlay.showGrid ? Theme.accentCyan : Theme.textSecondary; font.pixelSize: 10; font.weight: Font.DemiBold }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: mirrorOverlay.showGrid = !mirrorOverlay.showGrid }
            }

            Rectangle {
                Layout.preferredHeight: 26
                Layout.preferredWidth: closeMirLbl.implicitWidth + 20
                radius: 13
                color: closeMirArea.containsMouse ? Theme.accentCyan : Theme.accent
                Text { id: closeMirLbl; anchors.centerIn: parent; text: qsTr("Done"); color: "#0b0e12"; font.pixelSize: 11; font.weight: Font.Bold }
                MouseArea {
                    id: closeMirArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mirrorOverlay.app.closeMirrorPrompter()
                }
            }
        }

        // Main Split Content
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12

            // CAMERA MIRROR CARD
            Rectangle {
                visible: mirrorOverlay.mode === "mirror" || mirrorOverlay.mode === "split"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: mirrorOverlay.mode === "split" ? 300 : 600
                radius: 18
                color: "#0b0d14"
                border.color: mirrorOverlay.camActive ? Theme.withAlpha(Theme.success, 0.45) : Theme.cardBorder
                border.width: 1
                clip: true

                Image {
                    anchors.fill: parent
                    source: mirrorOverlay.frameUrl
                    fillMode: Image.PreserveAspectCrop
                    cache: false
                    asynchronous: false
                    visible: mirrorOverlay.frameUrl.length > 0
                }

                // Rule-of-thirds framing guide
                Item {
                    anchors.fill: parent
                    visible: mirrorOverlay.showGrid && mirrorOverlay.frameUrl.length > 0
                    Rectangle { x: parent.width / 3; width: 1; height: parent.height; color: "#38ffffff" }
                    Rectangle { x: parent.width * 2 / 3; width: 1; height: parent.height; color: "#38ffffff" }
                    Rectangle { y: parent.height / 3; height: 1; width: parent.width; color: "#38ffffff" }
                    Rectangle { y: parent.height * 2 / 3; height: 1; width: parent.width; color: "#38ffffff" }
                }

                // Live Webcam Indicator Pill
                Rectangle {
                    visible: mirrorOverlay.camActive
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 10
                    height: 20
                    width: liveCamRow.implicitWidth + 14
                    radius: 10
                    color: "#aa06070a"
                    border.color: "#33ffffff"
                    border.width: 1
                    RowLayout {
                        id: liveCamRow
                        anchors.centerIn: parent
                        spacing: 5
                        Rectangle { Layout.preferredWidth: 6; Layout.preferredHeight: 6; radius: 3; color: Theme.success }
                        Text { text: qsTr("LIVE MIRROR"); color: "#ffffff"; font.pixelSize: 9; font.weight: Font.Bold }
                    }
                }

                // Empty / Loading / Error state
                ColumnLayout {
                    anchors.centerIn: parent
                    visible: mirrorOverlay.frameUrl.length === 0
                    spacing: 8
                    ReyIcon { Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: 28; Layout.preferredHeight: 28; name: "camera"; color: Theme.textMuted }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: mirrorOverlay.camError === "no_camera"
                            ? qsTr("No webcam detected (/dev/video*)")
                            : (mirrorOverlay.camError === "no_ffmpeg"
                                ? qsTr("Install ffmpeg for live webcam mirror")
                                : (mirrorOverlay.app.demoMode ? qsTr("Camera preview disabled in Demo Mode") : qsTr("Warming up camera…")))
                        color: Theme.textSecondary
                        font.pixelSize: 12
                    }
                }
            }

            // MINI TELEPROMPTER CARD
            Rectangle {
                visible: mirrorOverlay.mode === "prompter" || mirrorOverlay.mode === "split"
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 18
                color: Theme.cardBg
                border.color: mirrorOverlay.scrolling ? Theme.withAlpha(Theme.accent, 0.55) : Theme.cardBorder
                border.width: 1
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    // Prompter Controls Row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            Layout.preferredHeight: 26
                            Layout.preferredWidth: playPrRow.implicitWidth + 16
                            radius: 13
                            color: mirrorOverlay.scrolling ? Theme.warning : Theme.accent
                            RowLayout {
                                id: playPrRow
                                anchors.centerIn: parent
                                spacing: 5
                                ReyIcon { Layout.preferredWidth: 11; Layout.preferredHeight: 11; name: mirrorOverlay.scrolling ? "pause" : "play"; color: "#0b0e12" }
                                Text { text: mirrorOverlay.scrolling ? qsTr("Pause") : qsTr("Scroll"); color: "#0b0e12"; font.pixelSize: 11; font.weight: Font.Bold }
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: mirrorOverlay.scrolling = !mirrorOverlay.scrolling }
                        }

                        Rectangle {
                            Layout.preferredHeight: 26
                            Layout.preferredWidth: rstPrLbl.implicitWidth + 14
                            radius: 13
                            color: "#18ffffff"
                            Text { id: rstPrLbl; anchors.centerIn: parent; text: qsTr("Top"); color: Theme.textPrimary; font.pixelSize: 10; font.weight: Font.DemiBold }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { mirrorOverlay.scrolling = false; prompterFlick.contentY = 0; }
                            }
                        }

                        // Speed presets
                        Row {
                            spacing: 3
                            Repeater {
                                model: [0.6, 1.0, 1.6, 2.2]
                                delegate: Rectangle {
                                    required property real modelData
                                    readonly property bool sel: Math.abs(mirrorOverlay.scrollSpeed - modelData) < 0.1
                                    height: 24
                                    width: spLbl.implicitWidth + 10
                                    radius: 12
                                    color: sel ? Theme.accentSoft : "#12ffffff"
                                    border.color: sel ? Theme.accent : "transparent"
                                    border.width: 1
                                    Text { id: spLbl; anchors.centerIn: parent; text: modelData.toFixed(1) + "x"; color: sel ? Theme.accentCyan : Theme.textSecondary; font.pixelSize: 10; font.weight: Font.DemiBold }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: mirrorOverlay.scrollSpeed = modelData }
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Font size +/-
                        Rectangle {
                            Layout.preferredWidth: 24; Layout.preferredHeight: 24; radius: 12; color: "#16ffffff"
                            Text { anchors.centerIn: parent; text: "A-"; color: Theme.textPrimary; font.pixelSize: 10 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: mirrorOverlay.fontSize = Math.max(13, mirrorOverlay.fontSize - 2) }
                        }
                        Rectangle {
                            Layout.preferredWidth: 24; Layout.preferredHeight: 24; radius: 12; color: "#16ffffff"
                            Text { anchors.centerIn: parent; text: "A+"; color: Theme.textPrimary; font.pixelSize: 10 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: mirrorOverlay.fontSize = Math.min(28, mirrorOverlay.fontSize + 2) }
                        }
                    }

                    // Quick Note Selector Chips (load any saved Note straight into Teleprompter!)
                    Row {
                        visible: (mirrorOverlay.app.notes || []).length > 0
                        spacing: 5
                        Repeater {
                            model: (mirrorOverlay.app.notes || []).slice(0, 4)
                            delegate: Rectangle {
                                required property var modelData
                                height: 20
                                width: Math.min(120, nChipLbl.implicitWidth + 12)
                                radius: 10
                                color: nChipArea.containsMouse ? "#28ffffff" : "#14ffffff"
                                Text {
                                    id: nChipLbl
                                    anchors.centerIn: parent
                                    width: parent.width - 10
                                    elide: Text.ElideRight
                                    text: modelData.title || qsTr("Note")
                                    color: Theme.textSecondary
                                    font.pixelSize: 10
                                }
                                MouseArea {
                                    id: nChipArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        mirrorOverlay.scrolling = false;
                                        mirrorOverlay.scriptText = String(modelData.body || modelData.title || "");
                                        prompterFlick.contentY = 0;
                                    }
                                }
                            }
                        }
                    }

                    // Scrolling Teleprompter Viewport
                    Flickable {
                        id: prompterFlick
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: prompterEdit.implicitHeight + 80
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        TextEdit {
                            id: prompterEdit
                            width: prompterFlick.width
                            text: mirrorOverlay.scriptText
                            onTextChanged: mirrorOverlay.scriptText = text
                            color: "#f5f5f7"
                            font.pixelSize: mirrorOverlay.fontSize
                            font.weight: Font.Medium
                            wrapMode: TextEdit.WordWrap
                            selectByMouse: true
                            onActiveFocusChanged: mirrorOverlay.app.inputFocused = activeFocus
                        }
                    }
                }
            }
        }
    }
}
