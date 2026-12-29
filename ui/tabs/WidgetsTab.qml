// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: widgetsTab

    required property var app
    property bool cityPickerOpen: false

    function weatherEmoji(code) {
        if (code === "sun") return "☀️";
        if (code === "partly") return "⛅";
        if (code === "rain") return "🌧️";
        if (code === "snow") return "❄️";
        if (code === "storm") return "⛈️";
        return "☁️";
    }

    function wmoDescription(code) {
        const c = Number(code);
        if (c === 0) return qsTr("Clear");
        if (c === 1) return qsTr("Mostly Clear");
        if (c === 2) return qsTr("Partly Cloudy");
        if (c === 3) return qsTr("Overcast");
        if (c === 45 || c === 48) return qsTr("Foggy");
        if (c === 51 || c === 53 || c === 55) return qsTr("Drizzle");
        if (c === 61 || c === 63 || c === 65) return qsTr("Rain");
        if (c === 71 || c === 73 || c === 75) return qsTr("Snow");
        if (c === 80 || c === 81 || c === 82) return qsTr("Showers");
        if (c === 95 || c === 96 || c === 99) return qsTr("Thunderstorm");
        return qsTr("Offline");
    }

    function shortWeekday(isoDay) {
        const qtDay = ((Number(isoDay) || 0) + 1) % 7;
        return Qt.locale().dayName(qtDay, Locale.ShortFormat);
    }

    function formatTimer(secs) {
        const s = Math.max(0, Math.floor(secs));
        const m = Math.floor(s / 60);
        const r = s % 60;
        return "%1:%2".arg(m < 10 ? "0" + m : "" + m).arg(r < 10 ? "0" + r : "" + r);
    }

    RowLayout {
        anchors.fill: parent
        spacing: 12

        // CARD 1: Opt-In Weather Widget (matches screenshot 6, strictly offline by default)
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 320
            Layout.minimumWidth: 270
            radius: 20
            color: Theme.cardBg
            border.color: Theme.cardBorder
            border.width: 1
            clip: true

            // Strict Offline-First Gate
            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width - 36
                visible: !widgetsTab.app.onlineWeatherEnabled && !widgetsTab.app.demoMode
                spacing: 10

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "⛅"
                    font.pixelSize: 44
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: qsTr("Weather")
                    color: "#ffffff"
                    font.pixelSize: 16
                    font.weight: Font.Bold
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: qsTr("Offline by default. Enable Open-Meteo forecasts to fetch local weather.")
                    color: Theme.textSecondary
                    font.pixelSize: 11
                }

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 4
                    Layout.preferredHeight: 34
                    Layout.preferredWidth: enableWthLbl.implicitWidth + 28
                    radius: 17
                    color: enableWthArea.containsMouse ? Theme.accentCyan : Theme.accent

                    Text {
                        id: enableWthLbl
                        anchors.centerIn: parent
                        text: qsTr("Enable Weather")
                        color: "#0b0e12"
                        font.pixelSize: 12
                        font.weight: Font.Bold
                    }

                    MouseArea {
                        id: enableWthArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: widgetsTab.app.enableOnlineFeature("weather_enabled")
                    }
                }
            }

            ColumnLayout {
                visible: widgetsTab.app.onlineWeatherEnabled || widgetsTab.app.demoMode
                anchors.fill: parent
                anchors.margins: 14
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    ReyIcon {
                        visible: !!widgetsTab.app.weatherData.isAuto && !widgetsTab.cityPickerOpen
                        Layout.preferredWidth: 12
                        Layout.preferredHeight: 12
                        name: "location"
                        color: Theme.accent
                    }

                    Text {
                        text: widgetsTab.cityPickerOpen
                            ? qsTr("Select City")
                            : (widgetsTab.app.weatherData.city || qsTr("Select a city"))
                        color: Theme.textPrimary
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        radius: 12
                        color: widgetsTab.app.weatherData.isAuto ? Theme.accentSoft : (gpsArea.containsMouse ? "#24ffffff" : "#14ffffff")

                        ReyIcon {
                            anchors.centerIn: parent
                            width: 12
                            height: 12
                            name: "location"
                            color: widgetsTab.app.weatherData.isAuto ? Theme.accent : Theme.textSecondary
                        }

                        MouseArea {
                            id: gpsArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                widgetsTab.cityPickerOpen = false;
                                widgetsTab.app.useAutoWeatherLocation();
                            }
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        radius: 12
                        color: widgetsTab.cityPickerOpen ? "#2cffffff" : (pickArea.containsMouse ? "#24ffffff" : "#14ffffff")

                        Text {
                            anchors.centerIn: parent
                            text: widgetsTab.cityPickerOpen ? "✕" : "+"
                            color: Theme.textPrimary
                            font.pixelSize: widgetsTab.cityPickerOpen ? 10 : 15
                            font.weight: Font.Medium
                        }

                        MouseArea {
                            id: pickArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                widgetsTab.cityPickerOpen = !widgetsTab.cityPickerOpen;
                                if (widgetsTab.cityPickerOpen) {
                                    citySearchInput.text = "";
                                    widgetsTab.app.citySearchResults = [];
                                    Qt.callLater(function() { citySearchInput.forceActiveFocus(); });
                                } else {
                                    widgetsTab.app.inputFocused = false;
                                }
                            }
                        }
                    }
                }

                // City Picker Mode
                ColumnLayout {
                    visible: widgetsTab.cityPickerOpen
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 7

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        radius: 17
                        color: "#1cffffff"
                        border.color: citySearchInput.activeFocus ? Theme.withAlpha(Theme.accent, 0.55) : "#22ffffff"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 6

                            ReyIcon { Layout.preferredWidth: 12; Layout.preferredHeight: 12; name: "search"; color: Theme.textSecondary }

                            TextInput {
                                id: citySearchInput
                                Layout.fillWidth: true
                                color: Theme.textPrimary
                                font.pixelSize: 12
                                clip: true
                                onTextChanged: citySearchDebounce.restart()
                                onActiveFocusChanged: widgetsTab.app.inputFocused = activeFocus
                                Keys.onReturnPressed: {
                                    if (widgetsTab.app.citySearchResults.length > 0) {
                                        const c0 = widgetsTab.app.citySearchResults[0];
                                        widgetsTab.app.selectWeatherCity(c0.name, c0.lat, c0.lon);
                                        widgetsTab.cityPickerOpen = false;
                                        widgetsTab.app.inputFocused = false;
                                    }
                                }
                                Keys.onEscapePressed: {
                                    widgetsTab.cityPickerOpen = false;
                                    widgetsTab.app.inputFocused = false;
                                }

                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: qsTr("City or district…")
                                    color: Theme.textSecondary
                                    font.pixelSize: 11
                                    visible: citySearchInput.text.length === 0
                                }
                            }
                        }
                    }

                    Timer {
                        id: citySearchDebounce
                        interval: 220
                        repeat: false
                        onTriggered: {
                            if (citySearchInput.text.trim().length >= 2)
                                widgetsTab.app.searchWeatherCities(citySearchInput.text.trim());
                            else
                                widgetsTab.app.citySearchResults = [];
                        }
                    }

                    ListView {
                        visible: citySearchInput.text.trim().length >= 2
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 3
                        model: widgetsTab.app.citySearchResults

                        delegate: Rectangle {
                            required property var modelData
                            width: ListView.view.width
                            height: 30
                            radius: 9
                            color: resArea.containsMouse ? "#24ffffff" : "#10ffffff"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 6

                                Text { text: modelData.name || ""; color: Theme.textPrimary; font.pixelSize: 12; font.weight: Font.Medium }
                                Text { text: modelData.subtitle || ""; color: Theme.textMuted; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                            }

                            MouseArea {
                                id: resArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    widgetsTab.app.selectWeatherCity(modelData.name, modelData.lat, modelData.lon);
                                    widgetsTab.cityPickerOpen = false;
                                    widgetsTab.app.inputFocused = false;
                                }
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: (widgetsTab.app.citySearchResults || []).length === 0
                            text: qsTr("Searching…")
                            color: Theme.textMuted
                            font.pixelSize: 11
                        }
                    }

                    ColumnLayout {
                        visible: citySearchInput.text.trim().length < 2
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 4

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 30
                            radius: 10
                            color: widgetsTab.app.weatherData.isAuto ? Theme.accentSoft : (autoRowArea.containsMouse ? "#22ffffff" : "#10ffffff")

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 7

                                ReyIcon { Layout.preferredWidth: 12; Layout.preferredHeight: 12; name: "location"; color: Theme.accent }
                                Text { text: qsTr("Auto-detect location (IP)"); color: Theme.textPrimary; font.pixelSize: 11; font.weight: Font.DemiBold; Layout.fillWidth: true }
                            }

                            MouseArea {
                                id: autoRowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    widgetsTab.app.useAutoWeatherLocation();
                                    widgetsTab.cityPickerOpen = false;
                                    widgetsTab.app.inputFocused = false;
                                }
                            }
                        }

                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 4
                            model: widgetsTab.app.weatherData.savedCities || []

                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool isCur: !widgetsTab.app.weatherData.isAuto && widgetsTab.app.weatherData.city === modelData.name
                                width: ListView.view.width
                                height: 28
                                radius: 9
                                color: isCur ? "#28ffffff" : (scArea.containsMouse ? "#1cffffff" : "#0effffff")

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 8
                                    spacing: 6

                                    Text { text: modelData.name || ""; color: Theme.textPrimary; font.pixelSize: 11; font.weight: isCur ? Font.DemiBold : Font.Normal; Layout.fillWidth: true; elide: Text.ElideRight }
                                    Text {
                                        text: "✕"
                                        color: Theme.textMuted
                                        font.pixelSize: 10
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: widgetsTab.app.removeWeatherCity(modelData.name) }
                                    }
                                }

                                MouseArea {
                                    id: scArea
                                    anchors.fill: parent
                                    anchors.rightMargin: 24
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        widgetsTab.app.selectWeatherCity(modelData.name, modelData.lat, modelData.lon);
                                        widgetsTab.cityPickerOpen = false;
                                        widgetsTab.app.inputFocused = false;
                                    }
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: (widgetsTab.app.weatherData.savedCities || []).length === 0
                                text: qsTr("Search above to save cities")
                                color: Theme.textDim
                                font.pixelSize: 10
                            }
                        }
                    }
                }

                // Live Weather View
                ColumnLayout {
                    visible: !widgetsTab.cityPickerOpen
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 5

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Text {
                            text: qsTr("%1°").arg(widgetsTab.app.weatherData.temp !== undefined ? widgetsTab.app.weatherData.temp : "--")
                            color: "#ffffff"
                            font.pixelSize: 44
                            font.weight: Font.Light
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            text: widgetsTab.weatherEmoji(widgetsTab.app.weatherData.icon || "partly")
                            font.pixelSize: 36
                        }
                    }

                    Text {
                        text: qsTr("%1 · Feels like %2°")
                            .arg(widgetsTab.wmoDescription(widgetsTab.app.weatherData.wmoCode))
                            .arg(widgetsTab.app.weatherData.feelsLike !== undefined ? widgetsTab.app.weatherData.feelsLike : "--")
                        color: Theme.textPrimary
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: qsTr("H: %1°  L: %2°")
                            .arg(widgetsTab.app.weatherData.todayMax !== undefined ? widgetsTab.app.weatherData.todayMax : "--")
                            .arg(widgetsTab.app.weatherData.todayMin !== undefined ? widgetsTab.app.weatherData.todayMin : "--")
                        color: Theme.textSecondary
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }

                    Item { Layout.fillHeight: true }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: widgetsTab.app.weatherData.forecast || []
                            delegate: ColumnLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 2

                                Text { Layout.alignment: Qt.AlignHCenter; text: widgetsTab.shortWeekday(modelData.weekday); color: Theme.textSecondary; font.pixelSize: 10; font.weight: Font.DemiBold }
                                Text { Layout.alignment: Qt.AlignHCenter; text: widgetsTab.weatherEmoji(modelData.icon || "sun"); font.pixelSize: 18 }
                                Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("%1° / %2°").arg(modelData.min).arg(modelData.max); color: Theme.textPrimary; font.pixelSize: 10; font.weight: Font.Medium }
                            }
                        }
                    }
                }
            }
        }

        // CARD 2: Drives (matches reference screenshot 6)
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 230
            Layout.minimumWidth: 190
            radius: 20
            color: Theme.cardBg
            border.color: Theme.cardBorder
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                Text {
                    text: qsTr("Drives")
                    color: "#ffffff"
                    font.pixelSize: 15
                    font.weight: Font.Bold
                }

                Repeater {
                    model: widgetsTab.app.drivesList

                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 46
                        radius: 13
                        color: drvArea.containsMouse ? "#26ffffff" : "#18ffffff"

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 9
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: modelData.label === "/" ? qsTr("System (/)") : (modelData.label || "/")
                                    color: "#ffffff"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: qsTr("%1 GB free").arg(modelData.freeGb !== undefined ? modelData.freeGb : 0)
                                    color: Theme.textSecondary
                                    font.pixelSize: 11
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 5
                                radius: 2.5
                                color: Theme.withAlpha(Theme.accent, 0.25)

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: Math.max(8, parent.width * Math.min(1, (Number(modelData.percent) || 0) / 100))
                                    radius: 2.5
                                    color: (Number(modelData.percent) || 0) > 88 ? Theme.danger : Theme.accent
                                }
                            }
                        }

                        MouseArea {
                            id: drvArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                widgetsTab.app.closePanel();
                                widgetsTab.app.openPath(modelData.mount);
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }
            }
        }

        // CARD 3: Stacked Pill Timer (matches reference screenshot 6)
        Rectangle {
            Layout.fillWidth: false
            Layout.preferredWidth: 152
            Layout.minimumWidth: 142
            Layout.fillHeight: true
            radius: 20
            color: Theme.cardBg
            border.color: Theme.cardBorder
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                Text {
                    text: qsTr("Timer")
                    color: "#ffffff"
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                // Active Countdown State
                ColumnLayout {
                    visible: widgetsTab.app.timerRemainingSec > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 12

                    Item { Layout.fillHeight: true }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: widgetsTab.formatTimer(widgetsTab.app.timerRemainingSec)
                        color: Theme.accent
                        font.pixelSize: 32
                        font.weight: Font.Bold
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        radius: 17
                        color: widgetsTab.app.timerRunning ? "#26ffffff" : Theme.accent

                        Text {
                            anchors.centerIn: parent
                            text: widgetsTab.app.timerRunning ? qsTr("Pause") : qsTr("Resume")
                            color: widgetsTab.app.timerRunning ? "#ffffff" : "#0b0e12"
                            font.pixelSize: 12
                            font.weight: Font.Bold
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: widgetsTab.app.timerRunning = !widgetsTab.app.timerRunning
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        radius: 16
                        color: Theme.withAlpha(Theme.danger, 0.22)

                        Text {
                            anchors.centerIn: parent
                            text: qsTr("Reset")
                            color: Theme.danger
                            font.pixelSize: 12
                            font.weight: Font.Bold
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                widgetsTab.app.timerRunning = false;
                                widgetsTab.app.timerRemainingSec = 0;
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                // Idle Stacked Pills (5m, 15m, 25m, 60m)
                ColumnLayout {
                    visible: widgetsTab.app.timerRemainingSec <= 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 8

                    Repeater {
                        model: [5, 15, 25, 60]
                        delegate: Rectangle {
                            required property int modelData
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 18
                            color: tArea.containsMouse ? "#2effffff" : "#1cffffff"
                            border.color: "#1effffff"
                            border.width: 1

                            Text {
                                anchors.centerIn: parent
                                text: qsTr("%1 min").arg(modelData)
                                color: "#ffffff"
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: tArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: widgetsTab.app.startTimerMinutes(modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
