// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: clipTab

    required property var app
    property string filterKind: "all"
    property string searchText: ""
    property var devlyDecodedMap: ({})

    function detectColorHex(raw) {
        const s = String(raw || "").trim();
        if (!s || s.length > 36)
            return "";
        const mHex = s.match(/^#([0-9a-fA-F]{6}|[0-9a-fA-F]{3})$/);
        if (mHex) {
            let h = mHex[1];
            if (h.length === 3)
                h = h[0] + h[0] + h[1] + h[1] + h[2] + h[2];
            return "#" + h.toUpperCase();
        }
        const mRgb = s.match(/^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})/i);
        if (mRgb) {
            const r = Math.min(255, parseInt(mRgb[1], 10));
            const g = Math.min(255, parseInt(mRgb[2], 10));
            const b = Math.min(255, parseInt(mRgb[3], 10));
            function h2(n) { const x = n.toString(16).toUpperCase(); return x.length < 2 ? "0" + x : x; }
            return "#" + h2(r) + h2(g) + h2(b);
        }
        return "";
    }

    function detectDevlyBadge(raw) {
        const s = String(raw || "").trim();
        if (!s) return "";
        if (s.indexOf("eyJ") === 0 && s.split(".").length === 3 && s.length >= 24)
            return "JWT";
        if (/^1[4-9]\d{8}(\d{3})?$/.test(s))
            return "UNIX";
        if ((s.charAt(0) === "{" && s.charAt(s.length - 1) === "}") || (s.charAt(0) === "[" && s.charAt(s.length - 1) === "]"))
            return "JSON";
        if (s.length >= 16 && s.length % 4 === 0 && /^[A-Za-z0-9+/=_-]+$/.test(s) && !/^\d+$/.test(s))
            return "B64";
        return "";
    }

    function toggleDevlyDecode(rawText) {
        const txt = String(rawText || "");
        const cur = devlyDecodedMap || ({});
        if (cur[txt] !== undefined) {
            const next = Object.assign({}, cur);
            delete next[txt];
            devlyDecodedMap = next;
            return;
        }
        app.rpc("tools.devly_decode", { text: txt }, function(r) {
            if (r && r.ok && r.decoded && r.decoded.decoded) {
                const next = Object.assign({}, devlyDecodedMap || ({}));
                next[txt] = String(r.decoded.decoded);
                devlyDecodedMap = next;
            } else {
                app.showToast(qsTr("Nothing to decode"));
            }
        });
    }

    function filteredItems() {
        const list = app.clipboardItems || [];
        const q = searchText.trim().toLowerCase();
        const out = [];
        for (let i = 0; i < list.length; ++i) {
            const it = list[i];
            if (filterKind !== "all" && it.kind !== filterKind)
                continue;
            if (q.length > 0 && (it.text || "").toLowerCase().indexOf(q) === -1)
                continue;
            out.push(it);
        }
        return out;
    }

    function formatRelativeTime(ts) {
        const t = Number(ts) || 0;
        if (t <= 0)
            return qsTr("now");
        const diff = Math.max(0, Math.floor(Date.now() / 1000) - t);
        if (diff < 60)
            return qsTr("now");
        if (diff < 3600)
            return qsTr("%1m ago").arg(Math.floor(diff / 60));
        if (diff < 86400)
            return qsTr("%1h ago").arg(Math.floor(diff / 3600));
        return qsTr("%1d ago").arg(Math.floor(diff / 86400));
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        // Filter Pills (All | Text | Links | Images | Files) + Search + Pause + Clear (matches screenshot 10)
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Row {
                spacing: 4

                Repeater {
                    model: [
                        { key: "all", label: qsTr("All") },
                        { key: "text", label: qsTr("Text") },
                        { key: "link", label: qsTr("Links") },
                        { key: "image", label: qsTr("Images") },
                        { key: "file", label: qsTr("Files") }
                    ]

                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: clipTab.filterKind === modelData.key
                        height: 28
                        width: lbl.implicitWidth + 22
                        radius: 14
                        color: active ? "#30ffffff" : (fArea.containsMouse ? "#18ffffff" : "transparent")

                        Text {
                            id: lbl
                            anchors.centerIn: parent
                            text: modelData.label
                            color: active ? "#ffffff" : Theme.textSecondary
                            font.pixelSize: 12
                            font.weight: active ? Font.Bold : Font.Medium
                        }
                        MouseArea {
                            id: fArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: clipTab.filterKind = modelData.key
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                Layout.preferredWidth: 180
                Layout.preferredHeight: 30
                radius: 15
                color: "#1cffffff"
                border.color: clipSearch.activeFocus ? Theme.withAlpha(Theme.accent, 0.55) : "#22ffffff"
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 6

                    ReyIcon {
                        Layout.preferredWidth: 13
                        Layout.preferredHeight: 13
                        name: "search"
                        color: Theme.textSecondary
                    }

                    TextInput {
                        id: clipSearch
                        Layout.fillWidth: true
                        color: Theme.textPrimary
                        font.pixelSize: 12
                        clip: true
                        onTextChanged: clipTab.searchText = text
                        onActiveFocusChanged: clipTab.app.inputFocused = activeFocus

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: qsTr("Search…")
                            color: Theme.textSecondary
                            font.pixelSize: 11
                            visible: clipSearch.text.length === 0
                        }
                    }
                }
            }

            // Pause Recording Toggle Icon (for screen sharing)
            Rectangle {
                Layout.preferredWidth: 30
                Layout.preferredHeight: 30
                radius: 15
                color: clipTab.app.clipboardPaused
                    ? Theme.withAlpha(Theme.warning, 0.28)
                    : (pauseClipArea.containsMouse ? "#24ffffff" : "transparent")
                border.color: clipTab.app.clipboardPaused ? Theme.withAlpha(Theme.warning, 0.6) : "transparent"
                border.width: 1

                ReyIcon {
                    anchors.centerIn: parent
                    width: 15
                    height: 15
                    name: "pause-bars"
                    color: clipTab.app.clipboardPaused ? Theme.warning : Theme.textPrimary
                }
                MouseArea {
                    id: pauseClipArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: clipTab.app.toggleClipboardPaused()
                }
            }

            // Clear All Button
            Rectangle {
                Layout.preferredWidth: 30
                Layout.preferredHeight: 30
                radius: 15
                color: clrClipArea.containsMouse ? Theme.withAlpha(Theme.danger, 0.25) : "transparent"

                ReyIcon {
                    anchors.centerIn: parent
                    width: 15
                    height: 15
                    name: "trash"
                    color: clrClipArea.containsMouse ? Theme.danger : Theme.textPrimary
                }
                MouseArea {
                    id: clrClipArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: clipTab.app.clearClipboard()
                }
            }
        }

        // Horizontal Cards with Real Image Thumbnails + Relative Time + Pin + Per-Item Trash
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            orientation: ListView.Horizontal
            spacing: 12
            clip: true
            model: clipTab.filteredItems()

            delegate: Rectangle {
                id: clipCard
                required property var modelData
                readonly property bool isImage: modelData.kind === "image" && !!(modelData.imagePath && modelData.imagePath.length > 0)
                readonly property string translatedVal: {
                    const map = clipTab.app.clipboardTranslations || ({});
                    return map[modelData.text] || "";
                }
                readonly property string devlyVal: {
                    const map = clipTab.devlyDecodedMap || ({});
                    return map[modelData.text] || "";
                }
                readonly property string detectedColor: modelData.kind === "text" ? clipTab.detectColorHex(modelData.text) : ""
                readonly property string devlyBadge: modelData.kind === "text" ? clipTab.detectDevlyBadge(modelData.text) : ""
                readonly property bool isTranslating: clipTab.app.clipboardTranslatingKey === modelData.text
                width: 178
                height: ListView.view.height
                radius: 18
                color: cardArea.containsMouse ? Theme.cardHover : Theme.cardBg
                border.color: modelData.pinned ? Theme.withAlpha(Theme.accent, 0.65) : Theme.cardBorder
                border.width: 1
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8

                    // Content preview area (image thumbnail or formatted text)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 12
                        color: clipCard.isImage ? "#18000000" : "transparent"
                        clip: true

                        Image {
                            visible: clipCard.isImage
                            anchors.fill: parent
                            source: clipCard.modelData.imagePath || ""
                            sourceSize.width: 280
                            sourceSize.height: 180
                            asynchronous: true
                            cache: false
                            fillMode: Image.PreserveAspectCrop
                        }

                        // Live Color Swatch Banner (auto-detected for Hex / RGB clipboard items)
                        Rectangle {
                            visible: !clipCard.isImage && clipCard.detectedColor.length > 0
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.margins: 6
                            height: 28
                            radius: 9
                            color: clipCard.detectedColor.length > 0 ? clipCard.detectedColor : "transparent"
                            border.color: "#44ffffff"
                            border.width: 1
                            z: 2

                            Rectangle {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.rightMargin: 6
                                height: 18
                                width: swHexLbl.implicitWidth + 10
                                radius: 9
                                color: "#cc06070a"
                                Text { id: swHexLbl; anchors.centerIn: parent; text: clipCard.detectedColor; color: "#ffffff"; font.pixelSize: 9; font.weight: Font.Bold }
                            }
                        }

                        Text {
                            visible: !clipCard.isImage
                            anchors.fill: parent
                            anchors.margins: 6
                            anchors.topMargin: clipCard.detectedColor.length > 0 ? 40 : 6
                            text: clipCard.isTranslating
                                ? qsTr("Translating…")
                                : (clipCard.devlyVal.length > 0
                                    ? clipCard.devlyVal
                                    : (clipCard.translatedVal.length > 0 ? clipCard.translatedVal : (clipCard.modelData.preview || "")))
                            color: clipCard.devlyVal.length > 0
                                ? Theme.notesAccent
                                : (clipCard.translatedVal.length > 0
                                    ? Theme.accentCyan
                                    : (clipCard.modelData.kind === "link" ? Theme.accentCyan : Theme.textPrimary))
                            font.pixelSize: clipCard.devlyVal.length > 0 ? 11 : 12
                            wrapMode: Text.Wrap
                            elide: Text.ElideRight
                            maximumLineCount: 8
                        }

                        MouseArea {
                            id: cardArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const payload = clipCard.devlyVal.length > 0
                                    ? clipCard.devlyVal
                                    : (clipCard.translatedVal.length > 0 ? clipCard.translatedVal : clipCard.modelData.text);
                                clipTab.app.copyToClipboard(payload);
                                clipTab.app.showToast(qsTr("Copied"));
                            }
                        }
                    }

                    // Footer: Kind Icon + Relative Time + Pin + Per-Item Trash
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        Layout.rightMargin: 4
                        Layout.preferredHeight: 22
                        spacing: 6

                        ReyIcon {
                            Layout.preferredWidth: 13
                            Layout.preferredHeight: 13
                            name: clipCard.modelData.kind === "image"
                                ? "image"
                                : (clipCard.modelData.kind === "link"
                                    ? "link"
                                    : (clipCard.modelData.kind === "file" ? "folder" : "file"))
                            color: Theme.textSecondary
                        }

                        Text {
                            text: clipTab.formatRelativeTime(clipCard.modelData.timestamp)
                            color: Theme.textSecondary
                            font.pixelSize: 11
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }

                        // Offline Devly Auto-Decoder Chip (JWT / Base64 / Unix / JSON)
                        Rectangle {
                            visible: clipCard.devlyBadge.length > 0
                            Layout.preferredHeight: 20
                            Layout.preferredWidth: devLbl.implicitWidth + 10
                            radius: 10
                            color: clipCard.devlyVal.length > 0 ? Theme.notesAccent : (devArea.containsMouse ? "#2cffffff" : "#1cffffff")

                            Text {
                                id: devLbl
                                anchors.centerIn: parent
                                text: clipCard.devlyBadge
                                color: clipCard.devlyVal.length > 0 ? "#0b0e12" : Theme.notesAccent
                                font.pixelSize: 9
                                font.weight: Font.Bold
                            }
                            MouseArea {
                                id: devArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: clipTab.toggleDevlyDecode(clipCard.modelData.text)
                            }
                        }

                        Rectangle {
                            visible: clipCard.modelData.kind === "text"
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            radius: 11
                            color: clipCard.translatedVal.length > 0
                                ? Theme.accentSoft
                                : (trClipArea.containsMouse ? "#24ffffff" : "transparent")

                            ReyIcon {
                                anchors.centerIn: parent
                                width: 13
                                height: 13
                                name: "translate"
                                color: clipCard.translatedVal.length > 0 ? Theme.accentCyan : Theme.textSecondary
                            }
                            MouseArea {
                                id: trClipArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: clipTab.app.translateClipboardText(clipCard.modelData.text)
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            radius: 11
                            color: pinClipArea.containsMouse ? "#24ffffff" : "transparent"

                            ReyIcon {
                                anchors.centerIn: parent
                                width: 13
                                height: 13
                                name: "pin"
                                color: clipCard.modelData.pinned ? Theme.accent : Theme.textSecondary
                            }
                            MouseArea {
                                id: pinClipArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: clipTab.app.pinClipboard(clipCard.modelData.text)
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            radius: 11
                            color: delClipArea.containsMouse ? Theme.withAlpha(Theme.danger, 0.25) : "transparent"

                            ReyIcon {
                                anchors.centerIn: parent
                                width: 13
                                height: 13
                                name: "trash"
                                color: delClipArea.containsMouse ? Theme.danger : Theme.textSecondary
                            }
                            MouseArea {
                                id: delClipArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: clipTab.app.deleteClipboardItem(clipCard.modelData.text)
                            }
                        }
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                visible: clipTab.filteredItems().length === 0
                text: !clipTab.app.supportsClipboard
                    ? qsTr("Clipboard history is unavailable on this compositor (e.g. GNOME Mutter)")
                    : qsTr("Clipboard history is empty")
                color: Theme.textSecondary
                font.pixelSize: 12
            }
        }
    }
}
