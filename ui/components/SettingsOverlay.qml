// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."

Item {
    id: settingsOverlay

    required property var app
    property string section: "general"

    component ToggleRow: Rectangle {
        id: trow
        property string title: ""
        property string subtitle: ""
        property bool checked: false
        signal clicked()

        Layout.fillWidth: true
        Layout.preferredHeight: subtitle.length > 0 ? 50 : 40
        radius: 14
        color: "#14ffffff"
        border.color: "#1cffffff"
        border.width: 1

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 10

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    text: trow.title
                    color: "#ffffff"
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                Text {
                    visible: trow.subtitle.length > 0
                    text: trow.subtitle
                    color: Theme.textSecondary
                    font.pixelSize: 10
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            Rectangle {
                Layout.preferredWidth: 40
                Layout.preferredHeight: 22
                radius: 11
                color: trow.checked ? Theme.accent : "#2cffffff"

                Behavior on color { ColorAnimation { duration: 140 } }

                Rectangle {
                    width: 18
                    height: 18
                    radius: 9
                    color: trow.checked ? "#0b0e12" : "#ffffff"
                    x: trow.checked ? 20 : 2
                    anchors.verticalCenter: parent.verticalCenter
                    Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: trow.clicked()
                }
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 12

        // Left Settings Sidebar
        Rectangle {
            Layout.fillWidth: false
            Layout.preferredWidth: 162
            Layout.minimumWidth: 162
            Layout.maximumWidth: 162
            Layout.fillHeight: true
            radius: 18
            color: Theme.cardBg
            border.color: Theme.cardBorder
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 5

                RowLayout {
                    Layout.fillWidth: true
                    Layout.bottomMargin: 4
                    spacing: 6

                    ReyIcon { Layout.preferredWidth: 15; Layout.preferredHeight: 15; name: "settings"; color: Theme.accent }
                    Text { text: qsTr("Settings"); color: "#ffffff"; font.pixelSize: 14; font.weight: Font.Bold; Layout.fillWidth: true }
                }

                Repeater {
                    model: [
                        { key: "general", icon: "controls", label: qsTr("General") },
                        { key: "appearance", icon: "sun", label: qsTr("Appearance") },
                        { key: "privacy", icon: "lock", label: qsTr("Privacy") }
                    ]

                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: settingsOverlay.section === modelData.key
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        radius: 11
                        color: active ? Theme.accentSoft : (navArea.containsMouse ? "#1affffff" : "transparent")
                        border.color: active ? Theme.withAlpha(Theme.accent, 0.5) : "transparent"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8

                            ReyIcon {
                                Layout.preferredWidth: 14
                                Layout.preferredHeight: 14
                                name: modelData.icon
                                color: active ? Theme.accent : Theme.textSecondary
                            }
                            Text {
                                text: modelData.label
                                color: active ? "#ffffff" : Theme.textSecondary
                                font.pixelSize: 12
                                font.weight: active ? Font.DemiBold : Font.Medium
                                Layout.fillWidth: true
                            }
                        }

                        MouseArea {
                            id: navArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: settingsOverlay.section = modelData.key
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                Text {
                    visible: settingsOverlay.app.readOnlyConfig
                    Layout.fillWidth: true
                    text: qsTr("Read-only config")
                    color: Theme.warning
                    font.pixelSize: 10
                    horizontalAlignment: Text.AlignHCenter
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 14
                        color: doneArea.containsMouse ? Theme.accentCyan : Theme.accent

                        Text {
                            anchors.centerIn: parent
                            text: qsTr("Done")
                            color: "#0b0e12"
                            font.pixelSize: 11
                            font.weight: Font.Bold
                        }
                        MouseArea {
                            id: doneArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: settingsOverlay.app.settingsOpen = false
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        radius: 14
                        color: quitBtnArea.containsMouse ? Theme.withAlpha(Theme.danger, 0.3) : "#16ffffff"

                        Text { anchors.centerIn: parent; text: "⏻"; color: quitBtnArea.containsMouse ? Theme.danger : Theme.textSecondary; font.pixelSize: 12 }
                        MouseArea {
                            id: quitBtnArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: settingsOverlay.app.quitReyPanel()
                        }
                    }
                }
            }
        }

        // Right Settings Content Area
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: Theme.cardBg
            border.color: Theme.cardBorder
            border.width: 1
            clip: true

            Flickable {
                anchors.fill: parent
                anchors.margins: 12
                contentWidth: width
                contentHeight: settingsCol.implicitHeight + 8
                clip: true

                ColumnLayout {
                    id: settingsCol
                    width: parent.width
                    spacing: 8

                    // SECTION 1: GENERAL
                    ColumnLayout {
                        visible: settingsOverlay.section === "general"
                        Layout.fillWidth: true
                        spacing: 8

                        // System Language / UI Language Selector (Live Instant Retranslate)
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: langCardCol.implicitHeight + 18
                            radius: 14
                            color: "#14ffffff"
                            border.color: "#1cffffff"
                            border.width: 1

                            ColumnLayout {
                                id: langCardCol
                                anchors.fill: parent
                                anchors.margins: 10
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text { text: qsTr("Language"); color: "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                        Text {
                                            text: qsTr("Automatically follows system language (%1) or switch live").arg((settingsOverlay.app.systemLanguage || "en").toUpperCase())
                                            color: Theme.textSecondary
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 5

                                    Repeater {
                                        model: [
                                            { code: "auto", label: qsTr("Auto (%1)").arg((settingsOverlay.app.systemLanguage || "en").toUpperCase()) },
                                            { code: "en", label: "EN" },
                                            { code: "tr", label: "TR" },
                                            { code: "de", label: "DE" },
                                            { code: "fr", label: "FR" },
                                            { code: "es", label: "ES" },
                                            { code: "pt", label: "PT" },
                                            { code: "it", label: "IT" },
                                            { code: "ru", label: "RU" },
                                            { code: "ja", label: "JA" },
                                            { code: "ko", label: "KO" },
                                            { code: "zh", label: "ZH" }
                                        ]

                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool sel: settingsOverlay.app.configuredLanguage === modelData.code
                                            height: 24
                                            width: langChipLbl.implicitWidth + 14
                                            radius: 12
                                            color: sel ? Theme.accent : (langChipArea.containsMouse ? "#28ffffff" : "#18ffffff")

                                            Text {
                                                id: langChipLbl
                                                anchors.centerIn: parent
                                                text: modelData.label
                                                color: sel ? "#0b0e12" : Theme.textPrimary
                                                font.pixelSize: 10
                                                font.weight: sel ? Font.Bold : Font.Medium
                                            }
                                            MouseArea {
                                                id: langChipArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: settingsOverlay.app.setLanguage(modelData.code)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ToggleRow {
                            title: qsTr("Show idle top pill")
                            subtitle: qsTr("Keep the Dynamic Island pill visible at the top edge")
                            checked: settingsOverlay.app.showIdlePill
                            onClicked: settingsOverlay.app.setSetting("general", "show_idle_pill", !settingsOverlay.app.showIdlePill)
                        }

                        ToggleRow {
                            title: qsTr("Hover to open")
                            subtitle: qsTr("Expand the island automatically when pointing at the top pill")
                            checked: settingsOverlay.app.hoverToOpen
                            onClicked: settingsOverlay.app.setSetting("general", "hover_to_open", !settingsOverlay.app.hoverToOpen)
                        }

                        // Over Maximized Windows Selector (Normal | Thin line | Hide)
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 54
                            radius: 14
                            color: "#14ffffff"
                            border.color: "#1cffffff"
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 8

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text { text: qsTr("Over maximized windows"); color: "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                    Text { text: qsTr("Shrink to a thin line so browser tabs stay uncovered"); color: Theme.textSecondary; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                }

                                Row {
                                    spacing: 4
                                    Repeater {
                                        model: [
                                            { key: "dodge", label: qsTr("Dodge") },
                                            { key: "normal", label: qsTr("Keep") },
                                            { key: "thin_line", label: qsTr("Thin line") },
                                            { key: "hide", label: qsTr("Hide") }
                                        ]
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool sel: settingsOverlay.app.overMaximizedMode === modelData.key
                                            height: 26
                                            width: omLbl.implicitWidth + 14
                                            radius: 13
                                            color: sel ? Theme.accent : "#1cffffff"

                                            Text {
                                                id: omLbl
                                                anchors.centerIn: parent
                                                text: modelData.label
                                                color: sel ? "#0b0e12" : Theme.textPrimary
                                                font.pixelSize: 10
                                                font.weight: sel ? Font.Bold : Font.Medium
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: settingsOverlay.app.setSetting("general", "over_maximized", modelData.key)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ToggleRow {
                            title: qsTr("Hide in fullscreen")
                            subtitle: qsTr("Hide the top island completely during fullscreen videos or games")
                            checked: settingsOverlay.app.hideInFullscreen
                            onClicked: settingsOverlay.app.setSetting("general", "hide_in_fullscreen", !settingsOverlay.app.hideInFullscreen)
                        }

                        ToggleRow {
                            title: qsTr("Mic & Camera privacy monitor")
                            subtitle: qsTr("Show active app privacy dots and compact call capsule in the pill")
                            checked: settingsOverlay.app.privacyMonitorEnabled
                            onClicked: settingsOverlay.app.setSetting("general", "privacy_monitor_enabled", !settingsOverlay.app.privacyMonitorEnabled)
                        }

                        ToggleRow {
                            title: qsTr("USB-C & Bluetooth live popups")
                            subtitle: qsTr("Show charging wattage and Bluetooth headset connect cards in the pill")
                            checked: settingsOverlay.app.hwPopupsEnabled
                            onClicked: settingsOverlay.app.setSetting("general", "hw_popups_enabled", !settingsOverlay.app.hwPopupsEnabled)
                        }

                        ToggleRow {
                            title: qsTr("Live build & coding agent tracker")
                            subtitle: qsTr("Track long builds (cmake/cargo/docker) and CLI agents in the pill")
                            checked: settingsOverlay.app.buildMonitorEnabled
                            onClicked: settingsOverlay.app.setSetting("general", "build_monitor_enabled", !settingsOverlay.app.buildMonitorEnabled)
                        }

                        ToggleRow {
                            title: qsTr("20-20-20 Eye break ring")
                            subtitle: qsTr("Gentle 20s break reminder every 20 min (paused during calls & fullscreen)")
                            checked: settingsOverlay.app.eyeBreakEnabled
                            onClicked: settingsOverlay.app.setSetting("general", "eye_break_enabled", !settingsOverlay.app.eyeBreakEnabled)
                        }
                    }

                    // SECTION 2: APPEARANCE
                    ColumnLayout {
                        visible: settingsOverlay.section === "appearance"
                        Layout.fillWidth: true
                        spacing: 8

                        ToggleRow {
                            title: qsTr("Wayland background blur")
                            subtitle: qsTr("Use ext-background-effect-v1 or compositor blur when supported")
                            checked: settingsOverlay.app.blurEnabled
                            onClicked: settingsOverlay.app.setSetting("appearance", "enable_blur", !settingsOverlay.app.blurEnabled)
                        }

                        // Accent Color Swatches
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 54
                            radius: 14
                            color: "#14ffffff"
                            border.color: "#1cffffff"
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text { text: qsTr("Accent color"); color: "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                    Text { text: qsTr("Saved to colors.toml (compatible with matugen & wallust)"); color: Theme.textSecondary; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                }

                                Row {
                                    spacing: 7
                                    Repeater {
                                        model: ["#19e3eb", "#0a84ff", "#bf5af2", "#30d158", "#ff9f0a", "#ff375f"]
                                        delegate: Rectangle {
                                            required property string modelData
                                            readonly property bool sel: String(Theme.accent).toLowerCase() === modelData.toLowerCase()
                                            width: 24
                                            height: 24
                                            radius: 12
                                            color: modelData
                                            border.color: sel ? "#ffffff" : "#44000000"
                                            border.width: sel ? 2.5 : 1

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: settingsOverlay.app.setAccentColor(modelData)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Signature Media Seek Bar Style Selector (Vernier | Neon | Glass)
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 54
                            radius: 14
                            color: "#14ffffff"
                            border.color: "#1cffffff"
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 8

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text { text: qsTr("Media seek bar"); color: "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                    Text { text: qsTr("Choose ReyPanel's original interactive progress bar style"); color: Theme.textSecondary; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                }

                                Row {
                                    spacing: 4
                                    Repeater {
                                        model: [
                                            { key: "vernier", label: qsTr("Vernier") },
                                            { key: "neon", label: qsTr("Neon") },
                                            { key: "glass", label: qsTr("Glass") }
                                        ]
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool sel: settingsOverlay.app.seekbarStyle === modelData.key
                                            height: 26
                                            width: sbLbl.implicitWidth + 14
                                            radius: 13
                                            color: sel ? Theme.accent : "#1cffffff"

                                            Text {
                                                id: sbLbl
                                                anchors.centerIn: parent
                                                text: modelData.label
                                                color: sel ? "#0b0e12" : Theme.textPrimary
                                                font.pixelSize: 10
                                                font.weight: sel ? Font.Bold : Font.Medium
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: settingsOverlay.app.setSetting("appearance", "seekbar_style", modelData.key)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Panel Opacity Presets
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 48
                            radius: 14
                            color: "#14ffffff"
                            border.color: "#1cffffff"
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 8

                                Text { text: qsTr("Surface opacity"); color: "#ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold; Layout.fillWidth: true }

                                Row {
                                    spacing: 5
                                    Repeater {
                                        model: [0.78, 0.86, 0.94, 1.0]
                                        delegate: Rectangle {
                                            required property real modelData
                                            readonly property bool sel: Math.abs(settingsOverlay.app.panelOpacity - modelData) < 0.03
                                            height: 26
                                            width: opLbl.implicitWidth + 14
                                            radius: 13
                                            color: sel ? Theme.accent : "#1cffffff"

                                            Text {
                                                id: opLbl
                                                anchors.centerIn: parent
                                                text: qsTr("%1%").arg(Math.round(modelData * 100))
                                                color: sel ? "#0b0e12" : Theme.textPrimary
                                                font.pixelSize: 10
                                                font.weight: sel ? Font.Bold : Font.Medium
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: settingsOverlay.app.setSetting("appearance", "opacity", modelData)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // SECTION 3: PRIVACY (OFFLINE-FIRST)
                    ColumnLayout {
                        visible: settingsOverlay.section === "privacy"
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            radius: 12
                            color: Theme.accentSoft
                            border.color: Theme.withAlpha(Theme.accent, 0.45)
                            border.width: 1

                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Offline-First: All online lookups stay disabled until you enable them below.")
                                color: Theme.accentCyan
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                        }

                        ToggleRow {
                            title: qsTr("Online Weather (Open-Meteo)")
                            subtitle: qsTr("Fetch local temperature and 3-day forecast in the Widgets tab")
                            checked: settingsOverlay.app.onlineWeatherEnabled
                            onClicked: settingsOverlay.app.setSetting("online", "weather_enabled", !settingsOverlay.app.onlineWeatherEnabled)
                        }

                        ToggleRow {
                            title: qsTr("Online Synced Lyrics (LRCLIB)")
                            subtitle: qsTr("Fetch time-synced lyrics for currently playing MPRIS2 tracks")
                            checked: settingsOverlay.app.onlineLyricsEnabled
                            onClicked: settingsOverlay.app.setSetting("online", "lyrics_enabled", !settingsOverlay.app.onlineLyricsEnabled)
                        }

                        ToggleRow {
                            title: qsTr("System-Language Translation")
                            subtitle: qsTr("Translate song lyrics and clipboard text into %1").arg((settingsOverlay.app.lyricsTargetLang || "en").toUpperCase())
                            checked: settingsOverlay.app.onlineLyricsTranslationEnabled
                            onClicked: settingsOverlay.app.setSetting("online", "lyrics_translation_enabled", !settingsOverlay.app.onlineLyricsTranslationEnabled)
                        }

                        ToggleRow {
                            title: qsTr("Notification Daemon (Opt-in)")
                            subtitle: qsTr("Only active if no other daemon (Dunst/Mako/Plasma) owns D-Bus")
                            checked: settingsOverlay.app.notificationsOptInSetting
                            onClicked: settingsOverlay.app.setSetting("notifications", "act_as_daemon", !settingsOverlay.app.notificationsOptInSetting)
                        }
                    }
                }
            }
        }
    }
}
