// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: notesTab

    required property var app

    property string currentNoteId: ""
    property bool dirty: false

    function selectNote(note) {
        if (!note)
            return;
        currentNoteId = note.id;
        titleInput.text = note.title || "";
        bodyEdit.text = note.body || "";
        dirty = false;
    }

    function ensureSelection() {
        const list = app.notes || [];
        if (list.length === 0) {
            currentNoteId = "";
            return;
        }
        for (let i = 0; i < list.length; ++i) {
            if (list[i].id === currentNoteId)
                return;
        }
        selectNote(list[0]);
    }

    Component.onCompleted: ensureSelection()
    Connections {
        target: notesTab.app
        function onNotesChanged() {
            if (!notesTab.dirty)
                notesTab.ensureSelection();
        }
    }

    Timer {
        id: saveDebounce
        interval: 600
        repeat: false
        onTriggered: {
            if (notesTab.currentNoteId.length > 0) {
                notesTab.app.saveNote(notesTab.currentNoteId, titleInput.text, bodyEdit.text);
                notesTab.dirty = false;
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 12

        ColumnLayout {
            Layout.fillWidth: false
            Layout.preferredWidth: 196
            Layout.minimumWidth: 196
            Layout.maximumWidth: 196
            Layout.fillHeight: true
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                radius: 18
                color: newBtnArea.containsMouse ? "#24ffffff" : "#16ffffff"
                border.color: "#1effffff"
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    spacing: 8

                    Text { text: "+"; color: Theme.notesAccent; font.pixelSize: 17; font.weight: Font.Bold }
                    Text { text: qsTr("New Note"); color: Theme.textPrimary; font.pixelSize: 12; font.weight: Font.DemiBold }
                }

                MouseArea {
                    id: newBtnArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const nid = "n_" + Date.now();
                        notesTab.currentNoteId = nid;
                        titleInput.text = qsTr("Untitled Note");
                        bodyEdit.text = "";
                        notesTab.app.saveNote(nid, qsTr("Untitled Note"), "");
                        bodyEdit.forceActiveFocus();
                    }
                }
            }

            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 4
                model: notesTab.app.notes

                delegate: Rectangle {
                    required property var modelData
                    readonly property bool selected: modelData.id === notesTab.currentNoteId
                    width: ListView.view.width
                    height: 36
                    radius: 11
                    color: selected ? Theme.withAlpha(Theme.notesAccent, 0.16) : (noteRowArea.containsMouse ? "#14ffffff" : "transparent")
                    border.color: selected ? Theme.withAlpha(Theme.notesAccent, 0.3) : "transparent"
                    border.width: 1

                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        verticalAlignment: Text.AlignVCenter
                        text: modelData.title || qsTr("Untitled")
                        color: selected ? "#ffffff" : Theme.textSecondary
                        font.pixelSize: 12
                        font.weight: selected ? Font.DemiBold : Font.Normal
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        id: noteRowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: notesTab.selectNote(modelData)
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: Theme.cardBg
            border.color: Theme.cardBorder
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 15
                spacing: 8

                TextInput {
                    id: titleInput
                    Layout.fillWidth: true
                    color: Theme.textPrimary
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    clip: true
                    onTextEdited: {
                        notesTab.dirty = true;
                        saveDebounce.restart();
                    }
                    onActiveFocusChanged: notesTab.app.inputFocused = activeFocus || bodyEdit.activeFocus
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: "#14ffffff" }

                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: Math.max(height, bodyEdit.contentHeight + 10)

                    TextEdit {
                        id: bodyEdit
                        width: parent.width
                        height: Math.max(parent.height, contentHeight)
                        color: Theme.textPrimary
                        font.pixelSize: 13
                        wrapMode: TextEdit.Wrap
                        selectByMouse: true
                        onTextChanged: {
                            if (activeFocus) {
                                notesTab.dirty = true;
                                saveDebounce.restart();
                            }
                        }
                        onActiveFocusChanged: notesTab.app.inputFocused = activeFocus || titleInput.activeFocus
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: notesTab.dirty ? qsTr("Saving…") : qsTr("Saved")
                        color: Theme.textMuted
                        font.pixelSize: 11
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        visible: notesTab.currentNoteId.length > 0
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        radius: 13
                        color: delArea.containsMouse ? Theme.withAlpha(Theme.danger, 0.25) : "transparent"

                        ReyIcon {
                            anchors.centerIn: parent
                            width: 14
                            height: 14
                            name: "trash"
                            color: delArea.containsMouse ? Theme.danger : Theme.textMuted
                        }

                        MouseArea {
                            id: delArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: notesTab.app.deleteNote(notesTab.currentNoteId)
                        }
                    }
                }
            }
        }
    }
}
