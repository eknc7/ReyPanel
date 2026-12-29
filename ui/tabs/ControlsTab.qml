// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: controlsTab

    required property var app

    // "" = 2-page 3x2 quick toggles, "wifi" = Network Inspector, "bluetooth" = BT, "audio" = Audio Mixer, "battery" = Battery & Power
    property string subPanel: app.controlsSubPanel || ""
    property string passwordSsid: ""
    property string wifiSearchQuery: ""
    property string wifiViewTab: "networks" // "networks" | "details" | "speed" | "qr"
    property string audioViewTab: "output" // "output" | "apps" | "input"
    property int pageIndex: 0

    function formatSpeed(bps) {
        const v = Math.max(0, Number(bps) || 0);
        if (v >= 1024 * 1024)
            return qsTr("%1 MB/s").arg((v / (1024 * 1024)).toFixed(1));
        if (v >= 1024)
            return qsTr("%1 KB/s").arg((v / 1024).toFixed(1));
        return qsTr("%1 B/s").arg(Math.round(v));
    }

    function formatDurationSec(sec) {
        const s = Math.max(0, Math.floor(Number(sec) || 0));
        if (s <= 0)
            return "";
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        if (h > 0)
            return qsTr("%1h %2m").arg(h).arg(m);
        return qsTr("%1 min").arg(Math.max(1, m));
    }

    function batteryStateLabel(bat) {
        if (!bat || !bat.present)
            return qsTr("Desktop Power");
        const st = String(bat.state || "");
        if (st === "charging") {
            const rem = formatDurationSec(bat.timeToFullSec);
            return rem ? qsTr("Charging · %1 to full").arg(rem) : qsTr("Charging");
        }
        if (st === "fully-charged")
            return qsTr("Fully Charged");
        if (st === "discharging") {
            const rem = formatDurationSec(bat.timeToEmptySec);
            return rem ? qsTr("On Battery · %1 remaining").arg(rem) : qsTr("On Battery");
        }
        return qsTr("Plugged In");
    }

    readonly property var filteredWifiNetworks: {
        const list = app.wifiNetworks || [];
        const q = wifiSearchQuery.trim().toLowerCase();
        if (!q)
            return list;
        const out = [];
        for (let i = 0; i < list.length; ++i) {
            if (String(list[i].ssid || "").toLowerCase().indexOf(q) !== -1)
                out.push(list[i]);
        }
        return out;
    }

    Connections {
        target: controlsTab.app
        function onControlsSubPanelChanged() {
            const targetSub = controlsTab.app.controlsSubPanel || "";
            if (targetSub !== controlsTab.subPanel) {
                controlsTab.subPanel = targetSub;
                if (targetSub === "wifi") {
                    controlsTab.wifiViewTab = "networks";
                    controlsTab.app.refreshWifiDetails();
                    controlsTab.app.refreshWifiList(false);
                } else if (targetSub === "audio") {
                    controlsTab.app.refreshAudioMixer();
                } else if (targetSub === "bluetooth") {
                    controlsTab.app.refreshBtList();
                } else if (targetSub === "battery") {
                    controlsTab.app.refreshDisplayStatus();
                }
            }
        }
        function onPanelOpenChanged() {
            if (!controlsTab.app.panelOpen) {
                controlsTab.subPanel = "";
                controlsTab.passwordSsid = "";
                controlsTab.wifiSearchQuery = "";
                controlsTab.app.inputFocused = false;
            }
        }
    }

    // Live 1.5s network throughput & details poller ONLY while Wi-Fi inspector is open
    Timer {
        interval: 1500
        running: controlsTab.app.panelOpen && controlsTab.subPanel === "wifi"
        repeat: true
        onTriggered: controlsTab.app.refreshWifiDetails()
    }

    // Live 2s mixer poller ONLY while Audio Mixer sub-panel is open
    Timer {
        interval: 2000
        running: controlsTab.app.panelOpen && controlsTab.subPanel === "audio"
        repeat: true
        onTriggered: controlsTab.app.refreshAudioMixer()
    }

    function openWifiPanel() {
        subPanel = "wifi";
        app.controlsSubPanel = "wifi";
        passwordSsid = "";
        wifiSearchQuery = "";
        wifiViewTab = "networks";
        app.refreshWifiDetails();
        app.refreshWifiList(false);
    }

    function openBtPanel() {
        if (!app.btAvailable)
            return;
        subPanel = "bluetooth";
        app.controlsSubPanel = "bluetooth";
        passwordSsid = "";
        app.refreshBtList();
    }

    function openAudioMixer() {
        subPanel = "audio";
        app.controlsSubPanel = "audio";
        app.refreshAudioMixer();
    }

    function openBatteryPanel() {
        subPanel = "battery";
        app.controlsSubPanel = "battery";
        app.refreshDisplayStatus();
    }

    function closeSubPanel() {
        subPanel = "";
        app.controlsSubPanel = "";
        passwordSsid = "";
        wifiSearchQuery = "";
        app.inputFocused = false;
    }

    function powerProfileLabel(profile) {
        if (profile === "performance") return qsTr("Performance");
        if (profile === "power-saver") return qsTr("Power Saver");
        return qsTr("Balanced");
    }

    component QuickTile: ColumnLayout {
        id: tile
        property string iconName: "settings"
        property string label: ""
        property bool active: false
        property bool enabledTile: true
        property bool splitArrow: false
        signal toggled()
        signal arrowClicked()

        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 6
        opacity: enabledTile ? 1.0 : 0.46

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 54
            radius: 16
            color: tile.active
                ? (tileMainArea.containsMouse || tileArrowArea.containsMouse ? Theme.accentCyan : Theme.accent)
                : (tileMainArea.containsMouse || tileArrowArea.containsMouse ? "#28ffffff" : "#18ffffff")
            border.color: tile.active ? Theme.withAlpha(Theme.accentCyan, 0.55) : "#1cffffff"
            border.width: 1

            Behavior on color { ColorAnimation { duration: 140 } }

            RowLayout {
                anchors.fill: parent
                spacing: 0

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ReyIcon {
                        anchors.centerIn: parent
                        width: 20
                        height: 20
                        name: tile.iconName
                        color: tile.active ? "#0b0e12" : "#ffffff"
                        strokeWidth: 1.75
                    }

                    MouseArea {
                        id: tileMainArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: tile.enabledTile
                        cursorShape: tile.enabledTile ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: tile.toggled()
                    }
                }

                Rectangle {
                    visible: tile.splitArrow
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    Layout.topMargin: 12
                    Layout.bottomMargin: 12
                    color: tile.active ? "#2a0b0e12" : "#24ffffff"
                }

                Item {
                    visible: tile.splitArrow
                    Layout.preferredWidth: 40
                    Layout.fillHeight: true

                    Text {
                        anchors.centerIn: parent
                        text: "›"
                        color: tile.active ? "#0b0e12" : "#ffffff"
                        font.pixelSize: 18
                        font.weight: Font.Medium
                    }

                    MouseArea {
                        id: tileArrowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: tile.enabledTile
                        cursorShape: tile.enabledTile ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: tile.arrowClicked()
                    }
                }
            }
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: tile.label
            color: Theme.textPrimary
            font.pixelSize: 11
            font.weight: Font.Medium
            elide: Text.ElideRight
        }
    }

    component SpecRow: RowLayout {
        property string k: ""
        property string v: ""
        Layout.fillWidth: true
        spacing: 8
        visible: v.length > 0

        Text {
            text: k
            color: Theme.textMuted
            font.pixelSize: 11
            Layout.preferredWidth: 122
            elide: Text.ElideRight
        }

        Text {
            text: v
            color: "#f5f5f7"
            font.pixelSize: 11
            font.weight: Font.Medium
            elide: Text.ElideRight
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 14

        // LEFT COLUMN: Apple Volume + Brightness Cards + Interactive Battery & Settings Footer
        ColumnLayout {
            Layout.fillWidth: false
            Layout.fillHeight: true
            Layout.preferredWidth: 314
            Layout.minimumWidth: 314
            Layout.maximumWidth: 314
            spacing: 10

            // 1. Volume Card (+ 1-click Audio Mixer trigger)
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 130
                radius: 20
                color: Theme.cardBg
                border.color: Theme.cardBorder
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            Layout.preferredWidth: 30
                            Layout.preferredHeight: 30
                            radius: 15
                            color: muteBtnArea.containsMouse ? "#2cffffff" : "#1cffffff"

                            ReyIcon {
                                anchors.centerIn: parent
                                width: 15
                                height: 15
                                name: controlsTab.app.volumeMuted ? "mute" : "volume"
                                color: controlsTab.app.volumeMuted ? Theme.danger : "#ffffff"
                            }

                            MouseArea {
                                id: muteBtnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.app.toggleVolumeMute()
                            }
                        }

                        Text {
                            text: qsTr("Volume")
                            color: Theme.textPrimary
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                        }

                        Text {
                            text: controlsTab.app.volumeMuted ? qsTr("Muted") : qsTr("%1%").arg(Math.round(controlsTab.app.volumePercent))
                            color: controlsTab.app.volumeMuted ? Theme.danger : Theme.textSecondary
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                    }

                    ReySlider {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 22
                        capsuleStyle: false
                        trackHeight: 5
                        thumbSize: 16
                        accentColor: Theme.accent
                        trackColor: Theme.withAlpha(Theme.accent, 0.28)
                        value: controlsTab.app.volumePercent
                        minimumValue: 0
                        maximumValue: 100
                        onMoved: (val) => controlsTab.app.setVolumePercent(val)
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            radius: 14
                            color: sinkArea.containsMouse ? "#26ffffff" : "#16ffffff"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 7

                                ReyIcon {
                                    Layout.preferredWidth: 13
                                    Layout.preferredHeight: 13
                                    name: "volume"
                                    color: Theme.textSecondary
                                }

                                Text {
                                    text: controlsTab.app.audioSinkName || qsTr("Audio Output")
                                    color: Theme.textPrimary
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }

                            MouseArea {
                                id: sinkArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.openAudioMixer()
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                            radius: 14
                            color: controlsTab.subPanel === "audio"
                                ? Theme.accent
                                : (mixerBtnArea.containsMouse ? "#28ffffff" : "#18ffffff")

                            ReyIcon {
                                anchors.centerIn: parent
                                width: 14
                                height: 14
                                name: "controls"
                                color: controlsTab.subPanel === "audio" ? "#0b0e12" : Theme.textPrimary
                            }

                            MouseArea {
                                id: mixerBtnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.subPanel === "audio" ? controlsTab.closeSubPanel() : controlsTab.openAudioMixer()
                            }
                        }
                    }
                }
            }

            // 2. Display Brightness Card (Multi-Monitor + DDC/CI + HDR SDR nits)
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 20
                color: Theme.cardBg
                border.color: Theme.cardBorder
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            Layout.preferredWidth: 30
                            Layout.preferredHeight: 30
                            radius: 15
                            color: "#1cffffff"

                            ReyIcon {
                                anchors.centerIn: parent
                                width: 15
                                height: 15
                                name: "sun"
                                color: "#ffffff"
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            Text {
                                text: controlsTab.app.monitorLabel || qsTr("Brightness")
                                color: Theme.textPrimary
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: controlsTab.app.hdrEnabled
                                    ? qsTr("HDR Active · SDR %1 nit").arg(controlsTab.app.sdrNits)
                                    : (controlsTab.app.ddcAvailable ? qsTr("DDC/CI Hardware") : qsTr("Wayland Brightness"))
                                color: Theme.textSecondary
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        Rectangle {
                            visible: (controlsTab.app.monitors || []).length > 1
                            Layout.preferredHeight: 20
                            Layout.preferredWidth: monSwitchTxt.implicitWidth + 12
                            radius: 10
                            color: monSwitchArea.containsMouse ? "#2cffffff" : "#18ffffff"

                            Text {
                                id: monSwitchTxt
                                anchors.centerIn: parent
                                text: controlsTab.app.monitorOutput || qsTr("Switch")
                                color: Theme.accentCyan
                                font.pixelSize: 9
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: monSwitchArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.app.cycleMonitor()
                            }
                        }

                        Text {
                            text: qsTr("%1%").arg(Math.round(controlsTab.app.brightnessPercent))
                            color: Theme.textSecondary
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                    }

                    ReySlider {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 22
                        capsuleStyle: false
                        trackHeight: 5
                        thumbSize: 16
                        accentColor: Theme.accent
                        trackColor: Theme.withAlpha(Theme.accent, 0.28)
                        value: controlsTab.app.brightnessPercent
                        minimumValue: 5
                        maximumValue: 100
                        onMoved: (val) => controlsTab.app.setMonitorBrightness(val)
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        Repeater {
                            model: [25, 50, 75, 100]
                            delegate: Rectangle {
                                required property int modelData
                                readonly property bool activePreset: Math.abs(controlsTab.app.brightnessPercent - modelData) <= 3
                                Layout.fillWidth: true
                                Layout.preferredHeight: 22
                                radius: 11
                                color: activePreset ? Theme.accentSoft : (presetArea.containsMouse ? "#22ffffff" : "#12ffffff")
                                border.color: activePreset ? Theme.withAlpha(Theme.accent, 0.55) : "#14ffffff"
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    text: qsTr("%1%").arg(modelData)
                                    color: activePreset ? Theme.accentCyan : Theme.textSecondary
                                    font.pixelSize: 10
                                    font.weight: activePreset ? Font.DemiBold : Font.Normal
                                }

                                MouseArea {
                                    id: presetArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: controlsTab.app.setMonitorBrightness(modelData)
                                }
                            }
                        }

                        Rectangle {
                            visible: controlsTab.app.hdrEnabled && controlsTab.app.supportsSdrNits
                            Layout.preferredWidth: 64
                            Layout.preferredHeight: 22
                            radius: 11
                            color: sdrArea.containsMouse ? "#2affffff" : "#18ffffff"

                            Text {
                                anchors.centerIn: parent
                                text: qsTr("SDR %1").arg(controlsTab.app.sdrNits)
                                color: Theme.warning
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: sdrArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const steps = [150, 250, 350, 450];
                                    let next = steps[0];
                                    for (let i = 0; i < steps.length; ++i) {
                                        if (controlsTab.app.sdrNits < steps[i] - 15) {
                                            next = steps[i];
                                            break;
                                        }
                                    }
                                    controlsTab.app.setSdrNits(next);
                                }
                            }
                        }
                    }
                }
            }

            // 3. Footer Strip: Interactive Battery Inspector Pill + Display/Peripherals + Settings Gear
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 26
                spacing: 8

                Rectangle {
                    visible: controlsTab.app.systemBatteryPercent >= 0
                    Layout.preferredHeight: 24
                    Layout.preferredWidth: batFootRow.implicitWidth + 14
                    radius: 12
                    color: controlsTab.subPanel === "battery"
                        ? Theme.accentSoft
                        : (batFootArea.containsMouse ? "#24ffffff" : "#14ffffff")
                    border.color: controlsTab.subPanel === "battery" ? Theme.withAlpha(Theme.accent, 0.5) : "#1affffff"
                    border.width: 1

                    RowLayout {
                        id: batFootRow
                        anchors.centerIn: parent
                        spacing: 6

                        BatteryGlyph {
                            percentage: controlsTab.app.systemBatteryPercent
                            charging: !!(controlsTab.app.batteryDetails && controlsTab.app.batteryDetails.charging)
                            glyphWidth: 19
                            glyphHeight: 10
                        }

                        Text {
                            text: {
                                const w = controlsTab.app.batteryDetails && controlsTab.app.batteryDetails.powerWatts > 0
                                    ? qsTr("%1% · %2W").arg(controlsTab.app.systemBatteryPercent).arg(controlsTab.app.batteryDetails.powerWatts)
                                    : qsTr("%1%").arg(controlsTab.app.systemBatteryPercent);
                                return w;
                            }
                            color: "#f5f5f7"
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }

                    MouseArea {
                        id: batFootArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: controlsTab.subPanel === "battery" ? controlsTab.closeSubPanel() : controlsTab.openBatteryPanel()
                    }
                }

                Text {
                    text: {
                        const parts = [];
                        if (controlsTab.app.btBatteryFooter.length > 0)
                            parts.push(controlsTab.app.btBatteryFooter);
                        else if (controlsTab.app.monitorOutput)
                            parts.push(controlsTab.app.monitorOutput);
                        return parts.join(" · ");
                    }
                    color: Theme.textSecondary
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Rectangle {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    radius: 13
                    color: settingsBtnArea.containsMouse ? "#24ffffff" : "#12ffffff"

                    ReyIcon {
                        anchors.centerIn: parent
                        width: 14
                        height: 14
                        name: "settings"
                        color: Theme.textPrimary
                    }

                    MouseArea {
                        id: settingsBtnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: controlsTab.app.openSettings()
                    }
                }
            }
        }

        // RIGHT COLUMN: 2-Page Quick Tiles OR 4 Deep System Inspectors (Wi-Fi / Bluetooth / Audio Mixer / Battery & Power)
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // VIEW A: Paginated 3x2 Toggle Grid + Vertical Dot Pager
            RowLayout {
                visible: controlsTab.subPanel === ""
                anchors.fill: parent
                anchors.topMargin: 16
                anchors.bottomMargin: 16
                spacing: 10

                WheelHandler {
                    onWheel: (ev) => {
                        if (ev.angleDelta.y < 0)
                            controlsTab.pageIndex = 1;
                        else if (ev.angleDelta.y > 0)
                            controlsTab.pageIndex = 0;
                    }
                }

                // Page 0: Core Wayland & Hardware Controls
                GridLayout {
                    visible: controlsTab.pageIndex === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: 3
                    rowSpacing: 14
                    columnSpacing: 10

                    QuickTile {
                        iconName: "wifi"
                        label: {
                            if (!controlsTab.app.wifiAvailable)
                                return controlsTab.app.wiredConnected ? qsTr("Ethernet") : qsTr("Wi-Fi");
                            return controlsTab.app.wifiEnabled ? (controlsTab.app.wifiSsid || qsTr("Wi-Fi")) : qsTr("Wi-Fi");
                        }
                        active: controlsTab.app.wifiEnabled || controlsTab.app.wiredConnected
                        enabledTile: controlsTab.app.wifiAvailable || controlsTab.app.wiredConnected
                        splitArrow: true
                        onToggled: {
                            if (controlsTab.app.wifiAvailable)
                                controlsTab.app.toggleWifi();
                            else
                                controlsTab.openWifiPanel();
                        }
                        onArrowClicked: controlsTab.openWifiPanel()
                    }

                    QuickTile {
                        iconName: "bluetooth"
                        label: qsTr("Bluetooth")
                        active: controlsTab.app.btPowered
                        enabledTile: controlsTab.app.btAvailable
                        splitArrow: controlsTab.app.btAvailable
                        onToggled: controlsTab.app.toggleBluetooth()
                        onArrowClicked: controlsTab.openBtPanel()
                    }

                    QuickTile {
                        iconName: "airplane"
                        label: qsTr("Airplane")
                        active: controlsTab.app.airplaneMode
                        onToggled: controlsTab.app.toggleAirplane()
                    }

                    QuickTile {
                        iconName: "hdr"
                        label: controlsTab.app.hdrEnabled ? qsTr("HDR On") : qsTr("HDR Display")
                        active: controlsTab.app.hdrEnabled
                        enabledTile: controlsTab.app.supportsHdr
                        onToggled: controlsTab.app.toggleHdr()
                    }

                    QuickTile {
                        iconName: "leaf"
                        label: controlsTab.app.supportsPowerProfiles
                            ? controlsTab.powerProfileLabel(controlsTab.app.powerProfile)
                            : qsTr("Power Mode")
                        active: controlsTab.app.supportsPowerProfiles && controlsTab.app.powerProfile !== "balanced"
                        enabledTile: controlsTab.app.supportsPowerProfiles || controlsTab.app.systemBatteryPercent >= 0
                        splitArrow: controlsTab.app.systemBatteryPercent >= 0
                        onToggled: controlsTab.app.cyclePowerProfile()
                        onArrowClicked: controlsTab.openBatteryPanel()
                    }

                    QuickTile {
                        iconName: "moon"
                        label: qsTr("Night Shift")
                        active: controlsTab.app.nightLightActive
                        enabledTile: controlsTab.app.supportsNightLight
                        onToggled: controlsTab.app.toggleNightLight()
                    }
                }

                // Page 1: Extended Productivity & Privacy Controls
                GridLayout {
                    visible: controlsTab.pageIndex === 1
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: 3
                    rowSpacing: 14
                    columnSpacing: 10

                    QuickTile {
                        iconName: controlsTab.app.micMuted ? "mic-off" : "mic"
                        label: controlsTab.app.micMuted ? qsTr("Mic Muted") : qsTr("Microphone")
                        active: !controlsTab.app.micMuted
                        splitArrow: true
                        onToggled: controlsTab.app.toggleMicMute()
                        onArrowClicked: {
                            controlsTab.audioViewTab = "input";
                            controlsTab.openAudioMixer();
                        }
                    }

                    QuickTile {
                        iconName: "coffee"
                        label: qsTr("Keep Awake")
                        active: controlsTab.app.caffeineActive
                        onToggled: controlsTab.app.toggleCaffeine()
                    }

                    QuickTile {
                        iconName: "dnd"
                        label: qsTr("Do Not Disturb")
                        active: controlsTab.app.dndActive
                        onToggled: controlsTab.app.toggleDnd()
                    }

                    QuickTile {
                        iconName: "camera"
                        label: qsTr("Screenshot")
                        active: false
                        onToggled: {
                            controlsTab.app.closePanel();
                            controlsTab.app.takeScreenshot("region", 0);
                        }
                    }

                    QuickTile {
                        iconName: "pause-bars"
                        label: controlsTab.app.clipboardPaused ? qsTr("Clip Paused") : qsTr("Pause Clip")
                        active: controlsTab.app.clipboardPaused
                        onToggled: controlsTab.app.toggleClipboardPaused()
                    }

                    QuickTile {
                        iconName: "lock"
                        label: qsTr("Lock Screen")
                        active: false
                        onToggled: {
                            controlsTab.app.closePanel();
                            controlsTab.app.openSystemTool("lock_session");
                        }
                    }
                }

                // Vertical 2-Dot Pagination Indicator on right edge
                ColumnLayout {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 8

                    Repeater {
                        model: 2
                        delegate: Rectangle {
                            required property int index
                            Layout.preferredWidth: 7
                            Layout.preferredHeight: 7
                            radius: 3.5
                            color: controlsTab.pageIndex === index ? "#ffffff" : "#55ffffff"

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -5
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.pageIndex = index
                            }
                        }
                    }
                }
            }

            // =========================================================================
            // VIEW B: FULL NETWORK & WI-FI INSPECTOR (Details, Speed, QR Share, Hotspot, Networks)
            // =========================================================================
            Rectangle {
                visible: controlsTab.subPanel === "wifi"
                anchors.fill: parent
                radius: 20
                color: Theme.cardBg
                border.color: Theme.cardBorder
                border.width: 1
                clip: true

                readonly property var det: controlsTab.app.wifiDetails || ({})
                readonly property bool isConn: !!det.connected

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 11
                    spacing: 8

                    // Header Bar
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            radius: 13
                            color: backWifiArea.containsMouse ? "#28ffffff" : "#18ffffff"
                            Text { anchors.centerIn: parent; text: "‹"; color: Theme.textPrimary; font.pixelSize: 16 }
                            MouseArea {
                                id: backWifiArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.closeSubPanel()
                            }
                        }

                        Text {
                            text: qsTr("Networks")
                            color: "#ffffff"
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                        }

                        // Hotspot Toggle
                        Rectangle {
                            visible: controlsTab.app.wifiAvailable
                            Layout.preferredHeight: 24
                            Layout.preferredWidth: hsLbl.implicitWidth + 16
                            radius: 12
                            color: controlsTab.app.wifiDetails.hotspotActive
                                ? Theme.accent
                                : (hsArea.containsMouse ? "#28ffffff" : "#16ffffff")

                            Text {
                                id: hsLbl
                                anchors.centerIn: parent
                                text: qsTr("Hotspot")
                                color: controlsTab.app.wifiDetails.hotspotActive ? "#0b0e12" : Theme.textPrimary
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                            MouseArea {
                                id: hsArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.app.toggleHotspot()
                            }
                        }

                        // Open Native Network Settings (Configure…)
                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            radius: 12
                            color: netCfgArea.containsMouse ? "#28ffffff" : "#16ffffff"
                            ReyIcon { anchors.centerIn: parent; width: 13; height: 13; name: "settings"; color: Theme.textPrimary }
                            MouseArea {
                                id: netCfgArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    controlsTab.app.closePanel();
                                    controlsTab.app.openSystemTool("network_settings");
                                }
                            }
                        }

                        // Scan Networks
                        Rectangle {
                            visible: controlsTab.app.wifiEnabled
                            Layout.preferredHeight: 24
                            Layout.preferredWidth: scanWifiLbl.implicitWidth + 14
                            radius: 12
                            color: scanWifiArea.containsMouse ? "#28ffffff" : "#16ffffff"

                            Text {
                                id: scanWifiLbl
                                anchors.centerIn: parent
                                text: controlsTab.app.wifiBusy ? "…" : qsTr("Scan")
                                color: Theme.textPrimary
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }
                            MouseArea {
                                id: scanWifiArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    controlsTab.wifiViewTab = "networks";
                                    controlsTab.app.refreshWifiList(true);
                                }
                            }
                        }

                        // Master Wi-Fi Switch
                        Rectangle {
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 22
                            radius: 11
                            color: controlsTab.app.wifiEnabled ? Theme.accent : "#2affffff"

                            Rectangle {
                                width: 18
                                height: 18
                                radius: 9
                                color: "#ffffff"
                                x: controlsTab.app.wifiEnabled ? 18 : 2
                                anchors.verticalCenter: parent.verticalCenter
                                Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.app.toggleWifi()
                            }
                        }
                    }

                    // Active Connection Summary Strip + Segmented Sub-Tabs (Details | Speed | QR | Networks)
                    Rectangle {
                        visible: controlsTab.app.wifiDetails && controlsTab.app.wifiDetails.connected
                        Layout.fillWidth: true
                        Layout.preferredHeight: 46
                        radius: 13
                        color: "#14ffffff"
                        border.color: Theme.withAlpha(Theme.accent, 0.30)
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 8

                            Rectangle {
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 28
                                radius: 14
                                color: Theme.accent

                                ReyIcon { anchors.centerIn: parent; width: 14; height: 14; name: "wifi"; color: "#0b0e12" }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1

                                Text {
                                    text: {
                                        const d = controlsTab.app.wifiDetails;
                                        return d.interface ? qsTr("%1 (%2)").arg(d.ssid || d.connectionId || qsTr("Connected")).arg(d.interface) : (d.ssid || qsTr("Connected"));
                                    }
                                    color: "#ffffff"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: qsTr("↓ %1 · ↑ %2").arg(controlsTab.formatSpeed(controlsTab.app.wifiDetails.rxBps)).arg(controlsTab.formatSpeed(controlsTab.app.wifiDetails.txBps))
                                    color: Theme.accentCyan
                                    font.pixelSize: 10
                                    font.weight: Font.Medium
                                }
                            }

                            Rectangle {
                                Layout.preferredHeight: 24
                                Layout.preferredWidth: discBtnLbl.implicitWidth + 14
                                radius: 12
                                color: discWifiArea.containsMouse ? "#38ff453a" : "#22ff453a"

                                Text {
                                    id: discBtnLbl
                                    anchors.centerIn: parent
                                    text: qsTr("Disconnect")
                                    color: "#ff6961"
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                                MouseArea {
                                    id: discWifiArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: controlsTab.app.disconnectWifi(controlsTab.app.wifiDetails.connectionId || controlsTab.app.wifiDetails.ssid)
                                }
                            }
                        }
                    }

                    // Minimalist Apple Segmented Pill Bar: Details | Speed | QR Share | Networks
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        Layout.preferredHeight: 26
                        Layout.minimumHeight: 26
                        Layout.maximumHeight: 26
                        radius: 13
                        color: "#0cffffff"
                        border.color: "#16ffffff"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 2
                            spacing: 2

                            Repeater {
                                model: [
                                    { key: "networks", label: qsTr("Networks") },
                                    { key: "details", label: qsTr("Details") },
                                    { key: "speed", label: qsTr("Speed") },
                                    { key: "qr", label: qsTr("Share QR") }
                                ]
                                delegate: Rectangle {
                                    id: wTabSeg
                                    required property var modelData
                                    readonly property bool activeSeg: controlsTab.wifiViewTab === modelData.key
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 10
                                    color: activeSeg ? "#28ffffff" : (wTabArea.containsMouse ? "#14ffffff" : "transparent")

                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: wTabSeg.modelData.label
                                        color: wTabSeg.activeSeg ? "#ffffff" : Theme.textMuted
                                        font.pixelSize: 10
                                        font.weight: wTabSeg.activeSeg ? Font.DemiBold : Font.Medium
                                    }

                                    MouseArea {
                                        id: wTabArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            controlsTab.wifiViewTab = wTabSeg.modelData.key;
                                            if (wTabSeg.modelData.key === "qr")
                                                controlsTab.app.loadWifiQr();
                                            else if (wTabSeg.modelData.key === "networks")
                                                controlsTab.app.refreshWifiList(false);
                                            else
                                                controlsTab.app.refreshWifiDetails();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // SUB-TAB 1: FULL CONNECTION DETAILS (SSID, Signal, Security, Bitrate, Freq/Ch, BSSID, MAC, Device, IPv4, Gateway, DNS, IPv6)
                    Flickable {
                        visible: controlsTab.wifiViewTab === "details"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: detailsCol.implicitHeight + 6
                        clip: true

                        ColumnLayout {
                            id: detailsCol
                            width: parent.width
                            spacing: 4

                            Text {
                                visible: !(controlsTab.app.wifiDetails && controlsTab.app.wifiDetails.connected)
                                text: qsTr("Not connected to any network")
                                color: Theme.textMuted
                                font.pixelSize: 12
                                Layout.alignment: Qt.AlignHCenter
                                Layout.topMargin: 42
                            }

                            ColumnLayout {
                                visible: !!(controlsTab.app.wifiDetails && controlsTab.app.wifiDetails.connected)
                                Layout.fillWidth: true
                                spacing: 4

                                Text {
                                    text: controlsTab.app.wifiDetails.kind === "ethernet" ? qsTr("ETHERNET") : qsTr("WI-FI")
                                    color: Theme.accentCyan
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    font.letterSpacing: 0.8
                                }

                                SpecRow { k: qsTr("Access Point (SSID)"); v: controlsTab.app.wifiDetails.ssid || "" }
                                SpecRow { k: qsTr("Signal Strength"); v: controlsTab.app.wifiDetails.kind === "wifi" ? qsTr("%1%").arg(controlsTab.app.wifiDetails.signal || 0) : "" }
                                SpecRow { k: qsTr("Security"); v: controlsTab.app.wifiDetails.security || "" }
                                SpecRow { k: qsTr("Link Speed"); v: controlsTab.app.wifiDetails.bitrateMbps > 0 ? qsTr("%1 MBit/s").arg(controlsTab.app.wifiDetails.bitrateMbps) : "" }
                                SpecRow {
                                    k: qsTr("Frequency")
                                    v: controlsTab.app.wifiDetails.frequencyGhz
                                        ? (controlsTab.app.wifiDetails.channel > 0
                                            ? qsTr("%1 (Ch %2)").arg(controlsTab.app.wifiDetails.frequencyGhz).arg(controlsTab.app.wifiDetails.channel)
                                            : controlsTab.app.wifiDetails.frequencyGhz)
                                        : ""
                                }
                                SpecRow { k: qsTr("BSSID"); v: controlsTab.app.wifiDetails.bssid || "" }
                                SpecRow { k: qsTr("MAC Address"); v: controlsTab.app.wifiDetails.macAddress || "" }
                                SpecRow { k: qsTr("Interface"); v: controlsTab.app.wifiDetails.interface || "" }

                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; Layout.topMargin: 4; Layout.bottomMargin: 2; color: "#1affffff" }

                                Text {
                                    text: qsTr("IPv4 / IPv6")
                                    color: Theme.accentCyan
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    font.letterSpacing: 0.8
                                }

                                SpecRow {
                                    k: qsTr("IPv4 Address")
                                    v: controlsTab.app.wifiDetails.ipv4Address
                                        ? (controlsTab.app.wifiDetails.ipv4Prefix > 0
                                            ? "%1 /%2".arg(controlsTab.app.wifiDetails.ipv4Address).arg(controlsTab.app.wifiDetails.ipv4Prefix)
                                            : controlsTab.app.wifiDetails.ipv4Address)
                                        : ""
                                }
                                SpecRow { k: qsTr("Subnet Mask"); v: controlsTab.app.wifiDetails.ipv4Netmask || "" }
                                SpecRow { k: qsTr("Gateway"); v: controlsTab.app.wifiDetails.ipv4Gateway || "" }
                                SpecRow { k: qsTr("DNS Servers"); v: (controlsTab.app.wifiDetails.ipv4Dns || []).join(", ") }
                                SpecRow { k: qsTr("IPv6 Address"); v: controlsTab.app.wifiDetails.ipv6Address || "" }
                            }
                        }
                    }

                    // SUB-TAB 2: LIVE RX / TX SPEED MONITOR GRAPH
                    ColumnLayout {
                        visible: controlsTab.wifiViewTab === "speed"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 46
                                radius: 12
                                color: "#12ffffff"
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 1
                                    Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("DOWNLOAD"); color: Theme.textMuted; font.pixelSize: 9; font.weight: Font.Bold }
                                    Text { Layout.alignment: Qt.AlignHCenter; text: controlsTab.formatSpeed(controlsTab.app.wifiDetails.rxBps); color: "#30d158"; font.pixelSize: 13; font.weight: Font.Bold }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 46
                                radius: 12
                                color: "#12ffffff"
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 1
                                    Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("UPLOAD"); color: Theme.textMuted; font.pixelSize: 9; font.weight: Font.Bold }
                                    Text { Layout.alignment: Qt.AlignHCenter; text: controlsTab.formatSpeed(controlsTab.app.wifiDetails.txBps); color: Theme.accentCyan; font.pixelSize: 13; font.weight: Font.Bold }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 14
                            color: "#0effffff"
                            border.color: "#18ffffff"
                            border.width: 1

                            Canvas {
                                id: speedChart
                                anchors.fill: parent
                                anchors.margins: 10
                                antialiasing: true

                                Connections {
                                    target: controlsTab.app
                                    function onWifiRxHistoryChanged() { speedChart.requestPaint(); }
                                    function onWifiTxHistoryChanged() { speedChart.requestPaint(); }
                                }

                                onPaint: {
                                    const ctx = getContext("2d");
                                    ctx.clearRect(0, 0, width, height);
                                    const rx = controlsTab.app.wifiRxHistory || [];
                                    const tx = controlsTab.app.wifiTxHistory || [];
                                    let maxV = 4096;
                                    for (let i = 0; i < rx.length; ++i) maxV = Math.max(maxV, Number(rx[i]) || 0);
                                    for (let i = 0; i < tx.length; ++i) maxV = Math.max(maxV, Number(tx[i]) || 0);

                                    // Grid lines
                                    ctx.strokeStyle = "rgba(255,255,255,0.08)";
                                    ctx.lineWidth = 1;
                                    for (let g = 1; g <= 3; ++g) {
                                        const gy = (height / 4) * g;
                                        ctx.beginPath(); ctx.moveTo(0, gy); ctx.lineTo(width, gy); ctx.stroke();
                                    }

                                    function drawLine(arr, strokeCol, fillCol) {
                                        if (!arr || arr.length < 2) return;
                                        const step = width / (arr.length - 1);
                                        ctx.beginPath();
                                        for (let i = 0; i < arr.length; ++i) {
                                            const x = i * step;
                                            const y = height - ((Number(arr[i]) || 0) / maxV) * (height - 8) - 4;
                                            if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
                                        }
                                        ctx.strokeStyle = strokeCol;
                                        ctx.lineWidth = 2.0;
                                        ctx.stroke();

                                        ctx.lineTo(width, height);
                                        ctx.lineTo(0, height);
                                        ctx.closePath();
                                        ctx.fillStyle = fillCol;
                                        ctx.fill();
                                    }

                                    drawLine(rx, "#30d158", "rgba(48,209,88,0.16)");
                                    drawLine(tx, "#64e8f8", "rgba(100,232,248,0.12)");
                                }
                            }
                        }
                    }

                    // SUB-TAB 3: SCANNABLE WI-FI QR CODE SHARE
                    RowLayout {
                        visible: controlsTab.wifiViewTab === "qr"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 14

                        QrCodeCanvas {
                            visible: !!(controlsTab.app.wifiQrData && controlsTab.app.wifiQrData.ok)
                            Layout.preferredWidth: 164
                            Layout.preferredHeight: 164
                            Layout.alignment: Qt.AlignVCenter
                            matrix: (controlsTab.app.wifiQrData && controlsTab.app.wifiQrData.matrix) ? controlsTab.app.wifiQrData.matrix : []
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 6

                            Text {
                                text: (controlsTab.app.wifiQrData && controlsTab.app.wifiQrData.ok)
                                    ? (controlsTab.app.wifiQrData.ssid || qsTr("Wi-Fi"))
                                    : qsTr("No active Wi-Fi")
                                color: "#ffffff"
                                font.pixelSize: 15
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: (controlsTab.app.wifiQrData && controlsTab.app.wifiQrData.ok)
                                    ? (controlsTab.app.wifiQrData.hasPassword
                                        ? qsTr("Scan with your phone camera to join %1 automatically.").arg(controlsTab.app.wifiQrData.security || "WPA2")
                                        : qsTr("Network credentials are protected by the system keyring."))
                                    : qsTr("Connect to a Wi-Fi network to generate a shareable QR code.")
                                color: Theme.textSecondary
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // SUB-TAB 4: SEARCHABLE NEARBY WI-FI NETWORKS + SECURE D-BUS PASSWORD ENTRY
                    ColumnLayout {
                        visible: controlsTab.wifiViewTab === "networks"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 6

                        // Search box
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            radius: 10
                            color: "#14ffffff"
                            border.color: wifiSearchInp.activeFocus ? Theme.accent : "#1cffffff"
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 6

                                ReyIcon { Layout.preferredWidth: 12; Layout.preferredHeight: 12; name: "search"; color: Theme.textMuted }

                                TextInput {
                                    id: wifiSearchInp
                                    Layout.fillWidth: true
                                    color: "#ffffff"
                                    font.pixelSize: 11
                                    clip: true
                                    text: controlsTab.wifiSearchQuery
                                    onTextChanged: controlsTab.wifiSearchQuery = text
                                    onActiveFocusChanged: controlsTab.app.inputFocused = activeFocus

                                    Text {
                                        anchors.fill: parent
                                        verticalAlignment: Text.AlignVCenter
                                        text: qsTr("Filter networks…")
                                        color: Theme.textMuted
                                        font.pixelSize: 11
                                        visible: wifiSearchInp.text.length === 0
                                    }
                                }
                            }
                        }

                        // Inline Password Prompt (transmitted via NetworkManager D-Bus, never CLI args)
                        Rectangle {
                            visible: controlsTab.passwordSsid.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            radius: 10
                            color: "#1bffffff"
                            border.color: Theme.withAlpha(Theme.accent, 0.55)
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 6
                                spacing: 6

                                TextInput {
                                    id: wifiPassInput
                                    Layout.fillWidth: true
                                    color: "#ffffff"
                                    font.pixelSize: 12
                                    echoMode: TextInput.Password
                                    clip: true
                                    onActiveFocusChanged: controlsTab.app.inputFocused = activeFocus
                                    Keys.onReturnPressed: {
                                        if (text.length >= 8) {
                                            controlsTab.app.connectWifi(controlsTab.passwordSsid, text);
                                            controlsTab.passwordSsid = "";
                                            text = "";
                                            controlsTab.app.inputFocused = false;
                                        }
                                    }
                                    Text {
                                        anchors.fill: parent
                                        verticalAlignment: Text.AlignVCenter
                                        text: qsTr("Password for %1…").arg(controlsTab.passwordSsid)
                                        color: Theme.textMuted
                                        font.pixelSize: 11
                                        visible: wifiPassInput.text.length === 0
                                    }
                                }

                                Rectangle {
                                    Layout.preferredHeight: 22
                                    Layout.preferredWidth: joinWifiLbl.implicitWidth + 14
                                    radius: 9
                                    color: Theme.accent
                                    Text {
                                        id: joinWifiLbl
                                        anchors.centerIn: parent
                                        text: qsTr("Join")
                                        color: "#0b0e12"
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            controlsTab.app.connectWifi(controlsTab.passwordSsid, wifiPassInput.text);
                                            controlsTab.passwordSsid = "";
                                            wifiPassInput.text = "";
                                            controlsTab.app.inputFocused = false;
                                        }
                                    }
                                }
                            }
                        }

                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 4
                            model: controlsTab.filteredWifiNetworks

                            delegate: Rectangle {
                                id: wifiRow
                                required property var modelData
                                width: ListView.view.width
                                height: 32
                                radius: 10
                                color: modelData.connected ? Theme.accentSoft : (wRowArea.containsMouse ? Theme.cardHover : "#0effffff")

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 9
                                    spacing: 8

                                    Rectangle {
                                        Layout.preferredWidth: 22
                                        Layout.preferredHeight: 22
                                        radius: 11
                                        color: wifiRow.modelData.connected ? Theme.accent : "#1affffff"

                                        ReyIcon {
                                            anchors.centerIn: parent
                                            width: 12
                                            height: 12
                                            name: "wifi"
                                            color: wifiRow.modelData.connected ? "#0b0e12" : Theme.textSecondary
                                        }
                                    }

                                    Text {
                                        text: wifiRow.modelData.ssid || ""
                                        color: Theme.textPrimary
                                        font.pixelSize: 12
                                        font.weight: wifiRow.modelData.connected ? Font.DemiBold : Font.Normal
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    ReyIcon {
                                        visible: !!wifiRow.modelData.secured && !wifiRow.modelData.connected
                                        Layout.preferredWidth: 11
                                        Layout.preferredHeight: 11
                                        name: "lock"
                                        color: Theme.textMuted
                                    }

                                    Text {
                                        text: wifiRow.modelData.connected ? qsTr("Connected") : qsTr("%1%").arg(wifiRow.modelData.signal)
                                        color: wifiRow.modelData.connected ? Theme.accentCyan : Theme.textMuted
                                        font.pixelSize: 10
                                        font.weight: wifiRow.modelData.connected ? Font.DemiBold : Font.Normal
                                    }
                                }

                                MouseArea {
                                    id: wRowArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (wifiRow.modelData.connected) {
                                            controlsTab.wifiViewTab = "details";
                                            controlsTab.app.refreshWifiDetails();
                                        } else if (wifiRow.modelData.saved || !wifiRow.modelData.secured) {
                                            controlsTab.app.connectWifi(wifiRow.modelData.ssid, "");
                                        } else {
                                            controlsTab.passwordSsid = wifiRow.modelData.ssid;
                                            wifiPassInput.text = "";
                                            Qt.callLater(function() { wifiPassInput.forceActiveFocus(); });
                                        }
                                    }
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: controlsTab.filteredWifiNetworks.length === 0
                                text: controlsTab.app.wifiEnabled
                                    ? (controlsTab.app.wifiBusy ? qsTr("Scanning networks…") : qsTr("No networks found — click Scan"))
                                    : qsTr("Wi-Fi is off")
                                color: Theme.textMuted
                                font.pixelSize: 11
                            }
                        }
                    }
                }
            }

            // =========================================================================
            // VIEW C: BLUETOOTH DEVICES INSPECTOR
            // =========================================================================
            Rectangle {
                visible: controlsTab.subPanel === "bluetooth"
                anchors.fill: parent
                radius: 20
                color: Theme.cardBg
                border.color: Theme.cardBorder
                border.width: 1
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            radius: 13
                            color: backBtArea.containsMouse ? "#28ffffff" : "#18ffffff"
                            Text { anchors.centerIn: parent; text: "‹"; color: Theme.textPrimary; font.pixelSize: 16 }
                            MouseArea {
                                id: backBtArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.closeSubPanel()
                            }
                        }

                        Text {
                            text: qsTr("Bluetooth")
                            color: "#ffffff"
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            radius: 12
                            color: btCfgArea.containsMouse ? "#28ffffff" : "#16ffffff"
                            ReyIcon { anchors.centerIn: parent; width: 13; height: 13; name: "settings"; color: Theme.textPrimary }
                            MouseArea {
                                id: btCfgArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    controlsTab.app.closePanel();
                                    controlsTab.app.openSystemTool("bluetooth_settings");
                                }
                            }
                        }

                        Rectangle {
                            visible: controlsTab.app.btPowered
                            Layout.preferredHeight: 24
                            Layout.preferredWidth: scanBtLbl.implicitWidth + 18
                            radius: 12
                            color: scanBtArea.containsMouse ? "#28ffffff" : "#18ffffff"

                            Text {
                                id: scanBtLbl
                                anchors.centerIn: parent
                                text: controlsTab.app.btBusy ? "…" : qsTr("Scan")
                                color: Theme.textPrimary
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }
                            MouseArea {
                                id: scanBtArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.app.scanBluetooth()
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 22
                            radius: 11
                            color: controlsTab.app.btPowered ? Theme.accent : "#2affffff"

                            Rectangle {
                                width: 18
                                height: 18
                                radius: 9
                                color: "#ffffff"
                                x: controlsTab.app.btPowered ? 18 : 2
                                anchors.verticalCenter: parent.verticalCenter
                                Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.app.toggleBluetooth()
                            }
                        }
                    }

                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 5
                        model: controlsTab.app.btPairedDevices

                        delegate: Rectangle {
                            id: btRow
                            required property var modelData
                            readonly property bool busyThis: controlsTab.app.btConnectingMac === modelData.mac
                            width: ListView.view.width
                            height: 40
                            radius: 12
                            color: modelData.connected ? Theme.accentSoft : (bRowArea.containsMouse ? Theme.cardHover : "#0effffff")

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 9

                                Rectangle {
                                    Layout.preferredWidth: 26
                                    Layout.preferredHeight: 26
                                    radius: 13
                                    color: btRow.modelData.connected ? Theme.accent : "#1affffff"

                                    ReyIcon {
                                        anchors.centerIn: parent
                                        width: 13
                                        height: 13
                                        name: "bluetooth"
                                        color: btRow.modelData.connected ? "#0b0e12" : Theme.textSecondary
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0

                                    Text {
                                        text: btRow.modelData.name || btRow.modelData.mac
                                        color: Theme.textPrimary
                                        font.pixelSize: 12
                                        font.weight: btRow.modelData.connected ? Font.DemiBold : Font.Normal
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: btRow.busyThis
                                            ? qsTr("Working…")
                                            : (btRow.modelData.connected
                                                ? (btRow.modelData.battery !== null && btRow.modelData.battery !== undefined
                                                    ? qsTr("Connected · Battery %1%").arg(btRow.modelData.battery)
                                                    : qsTr("Connected"))
                                                : btRow.modelData.mac)
                                        color: btRow.modelData.connected ? Theme.accentCyan : Theme.textMuted
                                        font.pixelSize: 10
                                    }
                                }

                                Text {
                                    text: btRow.modelData.connected ? qsTr("Disconnect") : qsTr("Connect")
                                    color: btRow.modelData.connected ? Theme.warning : Theme.accent
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }

                            MouseArea {
                                id: bRowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.app.toggleBtDevice(btRow.modelData.mac, !btRow.modelData.connected)
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: (controlsTab.app.btPairedDevices || []).length === 0
                            text: controlsTab.app.btPowered ? qsTr("No paired devices") : qsTr("Bluetooth is off")
                            color: Theme.textMuted
                            font.pixelSize: 11
                        }
                    }
                }
            }

            // =========================================================================
            // VIEW D: FULL AUDIO MIXER (Output Devices, Per-App Streams, Input Microphones)
            // =========================================================================
            Rectangle {
                visible: controlsTab.subPanel === "audio"
                anchors.fill: parent
                radius: 20
                color: Theme.cardBg
                border.color: Theme.cardBorder
                border.width: 1
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            radius: 13
                            color: backAudArea.containsMouse ? "#28ffffff" : "#18ffffff"
                            Text { anchors.centerIn: parent; text: "‹"; color: Theme.textPrimary; font.pixelSize: 16 }
                            MouseArea {
                                id: backAudArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.closeSubPanel()
                            }
                        }

                        Text {
                            text: qsTr("Audio Mixer")
                            color: "#ffffff"
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            radius: 12
                            color: audCfgArea.containsMouse ? "#28ffffff" : "#16ffffff"
                            ReyIcon { anchors.centerIn: parent; width: 13; height: 13; name: "settings"; color: Theme.textPrimary }
                            MouseArea {
                                id: audCfgArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    controlsTab.app.closePanel();
                                    controlsTab.app.openSystemTool("audio_settings");
                                }
                            }
                        }
                    }

                    // Minimalist Apple Segmented Pill Bar: Output | Apps | Input
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        Layout.preferredHeight: 26
                        Layout.minimumHeight: 26
                        Layout.maximumHeight: 26
                        radius: 13
                        color: "#0cffffff"
                        border.color: "#16ffffff"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 2
                            spacing: 2

                            Repeater {
                                model: [
                                    { key: "output", label: qsTr("Output") },
                                    { key: "apps", label: qsTr("Apps") },
                                    { key: "input", label: qsTr("Input") }
                                ]
                                delegate: Rectangle {
                                    id: audSeg
                                    required property var modelData
                                    readonly property bool activeSeg: controlsTab.audioViewTab === modelData.key
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 10
                                    color: activeSeg ? "#28ffffff" : (audSegArea.containsMouse ? "#14ffffff" : "transparent")

                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: audSeg.modelData.label
                                        color: audSeg.activeSeg ? "#ffffff" : Theme.textMuted
                                        font.pixelSize: 10
                                        font.weight: audSeg.activeSeg ? Font.DemiBold : Font.Medium
                                    }
                                    MouseArea {
                                        id: audSegArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            controlsTab.audioViewTab = audSeg.modelData.key;
                                            controlsTab.app.refreshAudioMixer();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Output Sinks List
                    ListView {
                        visible: controlsTab.audioViewTab === "output"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 5
                        model: (controlsTab.app.audioMixer && controlsTab.app.audioMixer.sinks) ? controlsTab.app.audioMixer.sinks : []

                        delegate: Rectangle {
                            id: sinkRow
                            required property var modelData
                            width: ListView.view.width
                            height: 40
                            radius: 12
                            color: modelData.isDefault ? Theme.accentSoft : (sRowArea.containsMouse ? Theme.cardHover : "#0effffff")
                            border.color: modelData.isDefault ? Theme.withAlpha(Theme.accent, 0.45) : "transparent"
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 9

                                ReyIcon {
                                    Layout.preferredWidth: 15
                                    Layout.preferredHeight: 15
                                    name: sinkRow.modelData.isBluetooth ? "bluetooth" : "volume"
                                    color: sinkRow.modelData.isDefault ? Theme.accent : Theme.textSecondary
                                }

                                Text {
                                    text: sinkRow.modelData.desc || sinkRow.modelData.name
                                    color: "#ffffff"
                                    font.pixelSize: 12
                                    font.weight: sinkRow.modelData.isDefault ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: sinkRow.modelData.muted ? qsTr("Muted") : qsTr("%1%").arg(sinkRow.modelData.volume)
                                    color: sinkRow.modelData.isDefault ? Theme.accentCyan : Theme.textMuted
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                            }

                            MouseArea {
                                id: sRowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.app.setDefaultAudioSink(sinkRow.modelData.name)
                            }
                        }
                    }

                    // Per-Application Playback Streams
                    ListView {
                        visible: controlsTab.audioViewTab === "apps"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 6
                        model: (controlsTab.app.audioMixer && controlsTab.app.audioMixer.streams) ? controlsTab.app.audioMixer.streams : []

                        delegate: Rectangle {
                            id: stRow
                            required property var modelData
                            width: ListView.view.width
                            height: 54
                            radius: 12
                            color: "#10ffffff"

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                anchors.topMargin: 6
                                anchors.bottomMargin: 6
                                spacing: 3

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: stRow.modelData.appName || qsTr("Application")
                                        color: "#ffffff"
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: stRow.modelData.muted ? qsTr("Muted") : qsTr("%1%").arg(stRow.modelData.volume)
                                        color: stRow.modelData.muted ? Theme.danger : Theme.textSecondary
                                        font.pixelSize: 11
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: 22
                                        Layout.preferredHeight: 22
                                        radius: 11
                                        color: stMuteArea.containsMouse ? "#28ffffff" : "#16ffffff"
                                        ReyIcon {
                                            anchors.centerIn: parent
                                            width: 12
                                            height: 12
                                            name: stRow.modelData.muted ? "mute" : "volume"
                                            color: stRow.modelData.muted ? Theme.danger : "#ffffff"
                                        }
                                        MouseArea {
                                            id: stMuteArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: controlsTab.app.toggleStreamMute(stRow.modelData.id)
                                        }
                                    }
                                }

                                ReySlider {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 18
                                    capsuleStyle: false
                                    trackHeight: 4
                                    thumbSize: 13
                                    accentColor: Theme.accent
                                    trackColor: Theme.withAlpha(Theme.accent, 0.25)
                                    value: Math.min(100, Number(stRow.modelData.volume) || 0)
                                    minimumValue: 0
                                    maximumValue: 100
                                    onMoved: (val) => controlsTab.app.setStreamVolume(stRow.modelData.id, val)
                                }
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: !(controlsTab.app.audioMixer && controlsTab.app.audioMixer.streams && controlsTab.app.audioMixer.streams.length > 0)
                            text: qsTr("No applications are currently playing audio")
                            color: Theme.textMuted
                            font.pixelSize: 11
                        }
                    }

                    // Input Microphones List + Default Mic Slider
                    ColumnLayout {
                        visible: controlsTab.audioViewTab === "input"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 28
                                radius: 14
                                color: controlsTab.app.micMuted ? "#30ff453a" : "#1cffffff"
                                ReyIcon {
                                    anchors.centerIn: parent
                                    width: 14
                                    height: 14
                                    name: controlsTab.app.micMuted ? "mic-off" : "mic"
                                    color: controlsTab.app.micMuted ? Theme.danger : "#ffffff"
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: controlsTab.app.toggleMicMute()
                                }
                            }

                            ReySlider {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 20
                                capsuleStyle: false
                                trackHeight: 4.5
                                thumbSize: 14
                                accentColor: Theme.accent
                                trackColor: Theme.withAlpha(Theme.accent, 0.25)
                                value: {
                                    const list = (controlsTab.app.audioMixer && controlsTab.app.audioMixer.sources) ? controlsTab.app.audioMixer.sources : [];
                                    for (let i = 0; i < list.length; ++i)
                                        if (list[i].isDefault) return Math.min(100, Number(list[i].volume) || 0);
                                    return 80;
                                }
                                minimumValue: 0
                                maximumValue: 100
                                onMoved: (val) => controlsTab.app.setSourceVolume(val)
                            }
                        }

                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 5
                            model: (controlsTab.app.audioMixer && controlsTab.app.audioMixer.sources) ? controlsTab.app.audioMixer.sources : []

                            delegate: Rectangle {
                                id: srcRow
                                required property var modelData
                                width: ListView.view.width
                                height: 36
                                radius: 11
                                color: modelData.isDefault ? Theme.accentSoft : (srcRowArea.containsMouse ? Theme.cardHover : "#0effffff")

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 8

                                    ReyIcon { Layout.preferredWidth: 14; Layout.preferredHeight: 14; name: "mic"; color: srcRow.modelData.isDefault ? Theme.accent : Theme.textSecondary }
                                    Text {
                                        text: srcRow.modelData.desc || srcRow.modelData.name
                                        color: "#ffffff"
                                        font.pixelSize: 12
                                        font.weight: srcRow.modelData.isDefault ? Font.DemiBold : Font.Normal
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: qsTr("%1%").arg(srcRow.modelData.volume)
                                        color: srcRow.modelData.isDefault ? Theme.accentCyan : Theme.textMuted
                                        font.pixelSize: 11
                                    }
                                }

                                MouseArea {
                                    id: srcRowArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: controlsTab.app.setDefaultAudioSource(srcRow.modelData.name)
                                }
                            }
                        }
                    }
                }
            }

            // =========================================================================
            // VIEW E: FULL BATTERY, HEALTH & POWER PROFILE INSPECTOR
            // =========================================================================
            Rectangle {
                visible: controlsTab.subPanel === "battery"
                anchors.fill: parent
                radius: 20
                color: Theme.cardBg
                border.color: Theme.cardBorder
                border.width: 1
                clip: true

                readonly property var bat: controlsTab.app.batteryDetails || ({})

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 9

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            radius: 13
                            color: backBatArea.containsMouse ? "#28ffffff" : "#18ffffff"
                            Text { anchors.centerIn: parent; text: "‹"; color: Theme.textPrimary; font.pixelSize: 16 }
                            MouseArea {
                                id: backBatArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: controlsTab.closeSubPanel()
                            }
                        }

                        Text {
                            text: qsTr("Battery & Power")
                            color: "#ffffff"
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            radius: 12
                            color: pwrCfgArea.containsMouse ? "#28ffffff" : "#16ffffff"
                            ReyIcon { anchors.centerIn: parent; width: 13; height: 13; name: "settings"; color: Theme.textPrimary }
                            MouseArea {
                                id: pwrCfgArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    controlsTab.app.closePanel();
                                    controlsTab.app.openSystemTool("power_settings");
                                }
                            }
                        }
                    }

                    // Battery Hero Card
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 62
                        radius: 14
                        color: "#14ffffff"
                        border.color: "#1effffff"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 12

                            BatteryGlyph {
                                percentage: controlsTab.app.systemBatteryPercent >= 0 ? controlsTab.app.systemBatteryPercent : 100
                                charging: !!(controlsTab.app.batteryDetails && controlsTab.app.batteryDetails.charging)
                                glyphWidth: 34
                                glyphHeight: 17
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1

                                Text {
                                    text: controlsTab.app.systemBatteryPercent >= 0
                                        ? qsTr("%1%").arg(controlsTab.app.systemBatteryPercent)
                                        : qsTr("AC Power")
                                    color: "#ffffff"
                                    font.pixelSize: 20
                                    font.weight: Font.Bold
                                }

                                Text {
                                    text: controlsTab.batteryStateLabel(controlsTab.app.batteryDetails)
                                    color: (controlsTab.app.batteryDetails && controlsTab.app.batteryDetails.charging) ? "#30d158" : Theme.textSecondary
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }

                            ColumnLayout {
                                visible: !!(controlsTab.app.batteryDetails && controlsTab.app.batteryDetails.powerWatts > 0)
                                spacing: 0
                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: qsTr("%1 W").arg(controlsTab.app.batteryDetails.powerWatts)
                                    color: Theme.accentCyan
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                }
                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: qsTr("Power Draw")
                                    color: Theme.textMuted
                                    font.pixelSize: 10
                                }
                            }
                        }
                    }

                    // Minimalist Apple Segmented Power Profile Switcher
                    Rectangle {
                        visible: controlsTab.app.supportsPowerProfiles
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        Layout.preferredHeight: 26
                        Layout.minimumHeight: 26
                        Layout.maximumHeight: 26
                        radius: 13
                        color: "#0cffffff"
                        border.color: "#16ffffff"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 2
                            spacing: 2

                            Repeater {
                                model: [
                                    { id: "power-saver", label: qsTr("Power Saver") },
                                    { id: "balanced", label: qsTr("Balanced") },
                                    { id: "performance", label: qsTr("Performance") }
                                ]
                                delegate: Rectangle {
                                    id: pwrPill
                                    required property var modelData
                                    readonly property bool sel: controlsTab.app.powerProfile === modelData.id
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 10
                                    color: sel ? Theme.accent : (pArea.containsMouse ? "#16ffffff" : "transparent")

                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: pwrPill.modelData.label
                                        color: pwrPill.sel ? "#0b0e12" : Theme.textMuted
                                        font.pixelSize: 10
                                        font.weight: pwrPill.sel ? Font.Bold : Font.Medium
                                    }
                                    MouseArea {
                                        id: pArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: controlsTab.app.setPowerProfile(pwrPill.modelData.id)
                                    }
                                }
                            }
                        }
                    }

                    // Battery Health, Cycles, Energy, Voltage & Peripherals
                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: batSpecsCol.implicitHeight + 6
                        clip: true

                        ColumnLayout {
                            id: batSpecsCol
                            width: parent.width
                            spacing: 4

                            SpecRow {
                                k: qsTr("Energy")
                                v: (controlsTab.app.batteryDetails && controlsTab.app.batteryDetails.energyFullWh > 0)
                                    ? qsTr("%1 / %2 Wh").arg(controlsTab.app.batteryDetails.energyWh).arg(controlsTab.app.batteryDetails.energyFullWh)
                                    : ""
                            }
                            SpecRow {
                                k: qsTr("Battery Health")
                                v: (controlsTab.app.batteryDetails && controlsTab.app.batteryDetails.healthPercent > 0)
                                    ? qsTr("%1% (Design %2 Wh)").arg(controlsTab.app.batteryDetails.healthPercent).arg(controlsTab.app.batteryDetails.energyDesignWh)
                                    : ""
                            }
                            SpecRow {
                                k: qsTr("Charge Cycles")
                                v: (controlsTab.app.batteryDetails && controlsTab.app.batteryDetails.chargeCycles >= 0)
                                    ? String(controlsTab.app.batteryDetails.chargeCycles)
                                    : ""
                            }
                            SpecRow {
                                k: qsTr("Voltage")
                                v: (controlsTab.app.batteryDetails && controlsTab.app.batteryDetails.voltage > 0)
                                    ? qsTr("%1 V").arg(controlsTab.app.batteryDetails.voltage)
                                    : ""
                            }
                            SpecRow {
                                k: qsTr("Battery Model")
                                v: (controlsTab.app.batteryDetails && controlsTab.app.batteryDetails.model)
                                    ? ((controlsTab.app.batteryDetails.vendor ? controlsTab.app.batteryDetails.vendor + " " : "") + controlsTab.app.batteryDetails.model)
                                    : ""
                            }

                            Rectangle {
                                visible: (controlsTab.app.btDevices || []).length > 0
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.topMargin: 4
                                Layout.bottomMargin: 2
                                color: "#1affffff"
                            }

                            Text {
                                visible: (controlsTab.app.btDevices || []).length > 0
                                text: qsTr("CONNECTED DEVICES")
                                color: Theme.accentCyan
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.letterSpacing: 0.8
                            }

                            Repeater {
                                model: controlsTab.app.btDevices || []
                                delegate: SpecRow {
                                    required property var modelData
                                    k: modelData.name || qsTr("Device")
                                    v: qsTr("%1%").arg(modelData.percent)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
