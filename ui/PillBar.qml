// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import "."
import "components"

Window {
    id: pillWin

    required property var app

    // Start strictly hidden so LayerShellQt attaches before the first Wayland surface is created
    visible: false
    transientParent: null
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint

    property bool pillHovered: false
    property bool musicHovered: false

    readonly property bool hasActiveMusic: app.hasPlayer && (app.mediaTitle.length > 0 || app.isPlaying)

    // Anti-overlap logic over maximized & fullscreen windows
    readonly property bool isHiddenForFullscreen: app.hideInFullscreen
        && app.activeWindowFullscreen
        && !app.pillHudActive
        && !app.reminderBannerActive

    // Smart cursor-dodge mode over open/maximized apps: island stays ALWAYS visible,
    // dodges out of the way when your cursor approaches browser tabs from below,
    // and immediately unlocks interactively when you touch the very top screen edge!
    readonly property bool dodgeActive: app.overMaximizedMode === "dodge"
        && app.activeWindowMaximized
        && app.pillModeOverride === ""

    readonly property bool isHiddenForMaximized: !pillHovered
        && !musicHovered
        && !app.pillEdgeRecalled
        && !app.pillHudActive
        && !app.reminderBannerActive
        && ((app.overMaximizedMode === "hide" && app.activeWindowMaximized && app.pillModeOverride === "")
            || (dodgeActive && app.pillDodged)
            || app.pillModeOverride === "hidden")

    readonly property bool isThinLine: !pillHovered
        && !musicHovered
        && !app.pillHudActive
        && !app.reminderBannerActive
        && ((app.overMaximizedMode === "thin_line" && app.activeWindowMaximized && app.pillModeOverride === "")
            || app.pillModeOverride === "thin")

    readonly property int notchShoulder: isThinLine ? 5 : 14

    readonly property bool hudBarMode: !isThinLine && !app.reminderBannerActive && app.pillHudActive && app.pillHudFraction >= 0
    readonly property bool toastTextMode: !isThinLine && !app.reminderBannerActive && app.pillHudActive && app.pillHudFraction < 0
    readonly property bool statusIslandMode: !isThinLine && !app.reminderBannerActive && !hudBarMode && !toastTextMode

    // Dynamic width computed purely from stable row contents — NEVER changes when hovering music controls!
    width: {
        if (isThinLine)
            return 108;
        if (app.reminderBannerActive)
            return 356;
        if (hudBarMode)
            return 318;
        if (toastTextMode)
            return Math.max(220, Math.min(370, toastLbl.implicitWidth + notchShoulder * 2 + 40));
        return Math.max(270, Math.min(680, islandRow.implicitWidth + notchShoulder * 2 + 28));
    }

    height: isThinLine ? 7 : (app.reminderBannerActive ? 46 : 36)

    property bool pillDesiredVisible: (app.showIdlePill || hasActiveMusic || pillHovered || app.pillHudActive || app.reminderBannerActive)
        && !app.panelOpen
        && !isHiddenForFullscreen
        && !isHiddenForMaximized

    function weatherEmoji(code) {
        if (code === "sun") return "☀️";
        if (code === "partly") return "⛅";
        if (code === "rain") return "🌧️";
        if (code === "snow") return "❄️";
        if (code === "storm") return "⛈️";
        return "☁️";
    }

    Timer {
        id: musicLeaveDebounce
        interval: 700
        repeat: false
        onTriggered: pillWin.musicHovered = false
    }

    Timer {
        id: pillLeaveDebounce
        interval: 700
        repeat: false
        onTriggered: {
            pillWin.pillHovered = false;
            pillWin.app.clearEdgeRecall();
        }
    }

    // Holding pointer hard against the top 3px screen bezel expands the full Apple Dynamic Island ONLY on desktop (never over open apps!)
    Timer {
        id: topBezelTimer
        interval: 380
        repeat: false
        onTriggered: {
            if (!pillWin.app.panelOpen && !pillWin.app.activeWindowMaximized)
                pillWin.app.openPanel();
        }
    }

    Component.onCompleted: {
        if (typeof waylandBridge !== "undefined")
            waylandBridge.configureWindow(pillWin, true, false);
        visible = pillDesiredVisible;
    }

    Component.onDestruction: {
        if (app)
            app.pillHovered = false;
    }

    onPillHoveredChanged: {
        if (app)
            app.pillHovered = pillHovered || musicHovered;
    }

    onMusicHoveredChanged: {
        if (app)
            app.pillHovered = pillHovered || musicHovered;
    }

    onPillDesiredVisibleChanged: {
        if (pillDesiredVisible && typeof waylandBridge !== "undefined") {
            waylandBridge.configureWindow(pillWin, true, false);
            // Pure Apple #000000 obsidian hardware island: zero clipped compositor blur seams!
            waylandBridge.updateBlurRegion(pillWin, false, 0, 0, 0, 0);
        }
        visible = pillDesiredVisible;
    }

    Connections {
        target: (typeof waylandBridge !== "undefined") ? waylandBridge : null
        function onWindowPointerEntered(win) {
            if (win === pillWin) {
                if (pillWin.dodgeActive && !pillWin.app.pillEdgeRecalled && !pillWin.app.pillHudActive && !pillWin.app.reminderBannerActive)
                    return;
                pillLeaveDebounce.stop();
                pillWin.app.cancelRecallGrace();
                pillWin.pillHovered = true;
            }
        }
        function onWindowPointerLeft(win) {
            if (win === pillWin) {
                topBezelTimer.stop();
                musicLeaveDebounce.restart();
                pillLeaveDebounce.restart();
            }
        }
    }

    // Smart cursor-dodge detector: when an app is open and NOT recalled from the top edge,
    // entering the island from below (y > 4px, e.g. reaching for browser tabs) immediately dodges/hides it!
    // Touching the very top edge (y <= 4px) unlocks the island interactively so you can pause music or click controls!
    Item {
        anchors.fill: parent
        z: 10
        visible: pillWin.dodgeActive && !pillWin.app.pillEdgeRecalled && !pillWin.app.pillHudActive && !pillWin.app.reminderBannerActive

        HoverHandler {
            onHoveredChanged: {
                if (!hovered)
                    return;
                if (point.position.y <= 4) {
                    pillWin.app.recallIslandFromTopEdge();
                    pillWin.pillHovered = true;
                } else {
                    pillWin.pillHovered = false;
                    pillWin.musicHovered = false;
                    pillWin.app.dodgeIslandForCursor();
                }
            }
        }
    }

    // Drag-drop files directly onto the top Apple Dynamic Island to open Quick Drop (Shelf / Convert)
    DropArea {
        anchors.fill: parent
        z: 0
        onEntered: (drag) => {
            if (drag.hasUrls) {
                pillWin.pillHovered = true;
                pillWin.app.openQuickDrop();
            }
        }
    }

    // Top 3px bezel push strip (excluding when actively pressing music controls) to expand the full Dynamic Island
    Item {
        visible: pillWin.statusIslandMode
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 3
        z: 6

        HoverHandler {
            onHoveredChanged: {
                if (hovered)
                    topBezelTimer.restart();
                else
                    topBezelTimer.stop();
            }
        }
    }

    // MODE 0: Ultra-slim Apple Thin-Line indicator over maximized windows (hover expands full top island)
    Rectangle {
        visible: pillWin.isThinLine
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: 92
        height: 5
        radius: 2.5
        color: pillWin.hasActiveMusic ? Theme.withAlpha(pillWin.app.activeMusicAccent, 0.92) : "#d9000000"
        border.color: pillWin.hasActiveMusic ? "#55ffffff" : "#44ffffff"
        border.width: 0.8

        HoverHandler {
            onHoveredChanged: {
                if (hovered) {
                    pillLeaveDebounce.stop();
                    pillWin.pillHovered = true;
                }
            }
        }
    }

    // Pure Apple Pitch-Black #000000 Top-Anchored Concave Dynamic Island Shell
    // Song color appears tastefully ONLY as a soft radial ambient halo & keyline rim — NEVER a muddy background flood!
    NotchBackground {
        visible: !pillWin.isThinLine
        anchors.fill: parent
        shoulderRadius: pillWin.notchShoulder
        bottomRadius: pillWin.app.reminderBannerActive ? 22 : 18
        surfaceOpacity: 0.99
        topFlush: true
        nativeBlurActive: false
        surfaceColor: "#000000"
        surfaceAltColor: "#050609"
        accentRimColor: (pillWin.statusIslandMode && pillWin.hasActiveMusic)
            ? Theme.withAlpha(pillWin.app.activeMusicAccent, 0.36)
            : "#24ffffff"
        ambientGlowColor: (pillWin.statusIslandMode && pillWin.hasActiveMusic)
            ? pillWin.app.activeMusicAccent
            : "transparent"
        ambientGlowOpacity: (pillWin.statusIslandMode && pillWin.hasActiveMusic) ? 0.17 : 0.0
        ambientCenterX: 0.44
    }

    // MODE 1: Apple Reminder / Timer Live Activity Alert Banner
    RowLayout {
        visible: !pillWin.isThinLine && pillWin.app.reminderBannerActive
        anchors.fill: parent
        anchors.leftMargin: pillWin.notchShoulder + 14
        anchors.rightMargin: pillWin.notchShoulder + 12
        spacing: 10
        z: 2

        Rectangle {
            Layout.preferredWidth: 28
            Layout.preferredHeight: 28
            radius: 10
            color: Theme.accentSoft
            border.color: Theme.withAlpha(Theme.accent, 0.55)
            border.width: 1

            ReyIcon {
                anchors.centerIn: parent
                width: 15
                height: 15
                name: "calendar"
                color: Theme.accent
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            Text {
                text: pillWin.app.reminderBannerTitle
                color: "#ffffff"
                font.pixelSize: 12
                font.weight: Font.Bold
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Text {
                text: pillWin.app.reminderBannerSubtitle
                color: Theme.accentCyan
                font.pixelSize: 10
                font.weight: Font.Medium
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }

        Rectangle {
            Layout.preferredWidth: 22
            Layout.preferredHeight: 22
            radius: 11
            color: dismissRemArea.containsMouse ? "#30ffffff" : "#18ffffff"

            Text {
                anchors.centerIn: parent
                text: "✕"
                color: "#ffffff"
                font.pixelSize: 9
            }

            MouseArea {
                id: dismissRemArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: pillWin.app.dismissReminderBanner()
            }
        }
    }

    // MODE 2: Apple Inline Volume / Brightness HUD (replaces KDE's center OSD completely!)
    RowLayout {
        visible: pillWin.hudBarMode
        anchors.fill: parent
        anchors.leftMargin: pillWin.notchShoulder + 16
        anchors.rightMargin: pillWin.notchShoulder + 16
        spacing: 12
        z: 2

        ReyIcon {
            Layout.preferredWidth: 15
            Layout.preferredHeight: 15
            name: pillWin.app.pillHudIcon || "sun"
            color: "#ffffff"
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 6
            radius: 3
            color: "#28ffffff"

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.max(6, parent.width * Math.max(0, Math.min(1, pillWin.app.pillHudFraction)))
                radius: 3
                color: "#ffffff"
                Behavior on width { NumberAnimation { duration: 85; easing.type: Easing.OutCubic } }
            }
        }

        Text {
            text: pillWin.app.pillHudText
            color: "#ffffff"
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }
    }

    // MODE 3: Compact Text Toast
    Text {
        id: toastLbl
        visible: pillWin.toastTextMode
        anchors.centerIn: parent
        text: pillWin.app.pillHudText
        color: "#ffffff"
        font.pixelSize: 12
        font.weight: Font.DemiBold
        z: 2
    }

    // MODE 4: AUTHENTIC APPLE DYNAMIC ISLAND TOP BAR (Clock · Live Music Activity · Clean System Indicators)
    RowLayout {
        id: islandRow
        visible: pillWin.statusIslandMode
        anchors.centerIn: parent
        spacing: 9
        z: 2

        // 1. LEFT WING: Crisp Apple Clock + Date (click opens Calendar, right-click opens Settings)
        Rectangle {
            Layout.preferredHeight: 26
            Layout.preferredWidth: clockRow.implicitWidth + 10
            radius: 13
            color: clockArea.containsMouse ? "#1affffff" : "transparent"

            RowLayout {
                id: clockRow
                anchors.centerIn: parent
                spacing: 6

                Text {
                    text: pillWin.app.currentTimeText
                    color: "#ffffff"
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }

                Text {
                    visible: pillWin.app.showDateInPill && !pillWin.hasActiveMusic
                    text: pillWin.app.currentDateShort
                    color: "#98989d"
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }
            }

            MouseArea {
                id: clockArea
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: (m) => {
                    if (m.button === Qt.RightButton)
                        pillWin.app.openSettings();
                    else
                        pillWin.app.openPanel("calendar");
                }
            }
        }

        // Hairline divider before Music Live Activity
        Rectangle {
            visible: pillWin.hasActiveMusic
            Layout.preferredWidth: 1
            Layout.preferredHeight: 14
            color: "#22ffffff"
        }

        // 2. CENTER LIVE MUSIC CAPSULE — LOCKED 224px WIDTH (zero resize jump on hover, rock-steady Pause/Play!)
        Item {
            id: musicZone
            visible: pillWin.hasActiveMusic
            Layout.preferredWidth: 224
            Layout.preferredHeight: 28

            HoverHandler {
                onHoveredChanged: {
                    if (hovered) {
                        musicLeaveDebounce.stop();
                        pillLeaveDebounce.stop();
                        pillWin.musicHovered = true;
                    } else {
                        musicLeaveDebounce.restart();
                    }
                }
            }

            // Rounded Album Art (click art -> opens full Music tab)
            Item {
                id: artHolder
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 22
                height: 22

                RoundedArt {
                    anchors.fill: parent
                    source: pillWin.app.mediaArtUrl || ""
                    radius: 5
                    fallbackIcon: "music"
                    fallbackIconSize: 11
                    fallbackColor: pillWin.app.activeMusicAccent
                    borderWidth: 0.8
                    borderColor: "#24ffffff"
                    opacity: pillWin.app.isPlaying ? 1.0 : 0.72
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pillWin.app.openPanel("music")
                }
            }

            // IDLE VIEW: Song Title + Animated Song-Tinted Equalizer (or calm Play pill when paused)
            Item {
                anchors.left: artHolder.right
                anchors.leftMargin: 8
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                opacity: pillWin.musicHovered ? 0.0 : 1.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                RowLayout {
                    anchors.fill: parent
                    spacing: 7

                    Text {
                        Layout.fillWidth: true
                        text: pillWin.app.mediaTitle || ""
                        color: pillWin.app.isPlaying ? "#f5f5f7" : "#98989d"
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }

                    EqualizerBars {
                        visible: pillWin.app.isPlaying
                        Layout.preferredWidth: 18
                        Layout.preferredHeight: 12
                        active: pillWin.app.isPlaying && pillWin.visible && !pillWin.musicHovered
                        barColor: pillWin.app.activeMusicAccent
                        barWidth: 2.4
                        barSpacing: 2.0
                    }

                    Rectangle {
                        visible: !pillWin.app.isPlaying
                        Layout.preferredWidth: 18
                        Layout.preferredHeight: 18
                        radius: 9
                        color: "#1effffff"

                        ReyIcon {
                            anchors.centerIn: parent
                            width: 9
                            height: 9
                            name: "play"
                            color: pillWin.app.activeMusicAccent
                        }
                    }
                }
            }

            // HOVER VIEW: In-place Prev / Play-Pause / Next inside EXACT SAME 224px box (zero jump!)
            Item {
                anchors.left: artHolder.right
                anchors.leftMargin: 8
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                opacity: pillWin.musicHovered ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                RowLayout {
                    anchors.fill: parent
                    spacing: 5

                    Text {
                        Layout.fillWidth: true
                        text: pillWin.app.mediaTitle || ""
                        color: "#ccffffff"
                        font.pixelSize: 11
                        font.weight: Font.Normal
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        radius: 12
                        color: prevMiniArea.containsMouse ? "#30ffffff" : "#16ffffff"

                        ReyIcon { anchors.centerIn: parent; width: 11; height: 11; name: "prev"; color: "#ffffff" }
                        MouseArea {
                            id: prevMiniArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                musicLeaveDebounce.stop();
                                pillWin.app.mediaPrevious();
                            }
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        radius: 13
                        color: playMiniArea.containsMouse
                            ? Qt.lighter(pillWin.app.activeMusicAccent, 1.12)
                            : pillWin.app.activeMusicAccent
                        Behavior on color { ColorAnimation { duration: 240 } }

                        ReyIcon {
                            anchors.centerIn: parent
                            width: 12
                            height: 12
                            name: pillWin.app.isPlaying ? "pause" : "play"
                            color: "#000000"
                        }
                        MouseArea {
                            id: playMiniArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                musicLeaveDebounce.stop();
                                pillWin.app.mediaPlayPause();
                            }
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        radius: 12
                        color: nextMiniArea.containsMouse ? "#30ffffff" : "#16ffffff"

                        ReyIcon { anchors.centerIn: parent; width: 11; height: 11; name: "next"; color: "#ffffff" }
                        MouseArea {
                            id: nextMiniArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                musicLeaveDebounce.stop();
                                pillWin.app.mediaNext();
                            }
                        }
                    }
                }
            }
        }

        // Hairline divider before Right Apple Status Icons
        Rectangle {
            Layout.preferredWidth: 1
            Layout.preferredHeight: 14
            color: "#22ffffff"
        }

        // 3. RIGHT WING: Minimal Monochrome Apple Status Icons (each deep-links straight to its real inspector!)
        RowLayout {
            spacing: 4

            // Notifications indicator (only bright with red badge when unread > 0)
            Rectangle {
                visible: (pillWin.app.notificationList || []).length > 0 || !pillWin.hasActiveMusic
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                radius: 12
                color: notifMiniArea.containsMouse ? "#1effffff" : "transparent"

                ReyIcon {
                    anchors.centerIn: parent
                    width: 13
                    height: 13
                    name: "notifications"
                    color: (pillWin.app.notificationList || []).length > 0 ? "#ffffff" : "#8e8e93"
                }

                Rectangle {
                    visible: (pillWin.app.notificationList || []).length > 0
                    width: 5.5
                    height: 5.5
                    radius: 3
                    color: "#ff453a"
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 4
                    anchors.rightMargin: 4
                }

                MouseArea {
                    id: notifMiniArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pillWin.app.openPanel("notifications")
                }
            }

            // Wi-Fi icon -> opens Wi-Fi Details / Speed / QR / Networks sub-panel directly!
            Rectangle {
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                radius: 12
                color: wifiMiniArea.containsMouse ? "#1effffff" : "transparent"

                ReyIcon {
                    anchors.centerIn: parent
                    width: 13.5
                    height: 13.5
                    name: "wifi"
                    color: (pillWin.app.wifiEnabled || pillWin.app.wiredConnected) ? "#ffffff" : "#636366"
                }

                MouseArea {
                    id: wifiMiniArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pillWin.app.openPanel("controls", "wifi")
                }
            }

            // Bluetooth icon -> opens Bluetooth sub-panel directly!
            Rectangle {
                visible: pillWin.app.btAvailable && (pillWin.app.btPowered || !pillWin.hasActiveMusic)
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                radius: 12
                color: btMiniArea.containsMouse ? "#1effffff" : "transparent"

                ReyIcon {
                    anchors.centerIn: parent
                    width: 13
                    height: 13
                    name: "bluetooth"
                    color: pillWin.app.btPowered ? "#ffffff" : "#636366"
                }

                MouseArea {
                    id: btMiniArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pillWin.app.openPanel("controls", "bluetooth")
                }
            }

            // Volume icon (scroll wheel adjusts live volume + Apple HUD; middle-click mutes; left-click opens Audio Mixer!)
            Rectangle {
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                radius: 12
                color: volMiniArea.containsMouse ? "#1effffff" : "transparent"

                ReyIcon {
                    anchors.centerIn: parent
                    width: 13.5
                    height: 13.5
                    name: pillWin.app.volumeMuted ? "mute" : "volume"
                    color: pillWin.app.volumeMuted ? "#ff453a" : "#ffffff"
                }

                MouseArea {
                    id: volMiniArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (m) => {
                        if (m.button === Qt.MiddleButton)
                            pillWin.app.toggleVolumeMute();
                        else
                            pillWin.app.openPanel("controls", "audio");
                    }
                    onWheel: (wheel) => {
                        const next = Math.max(0, Math.min(100, pillWin.app.volumePercent + (wheel.angleDelta.y > 0 ? 5 : -5)));
                        pillWin.app.setVolumePercent(next);
                        pillWin.app.showVolumeHud(next);
                        wheel.accepted = true;
                    }
                }
            }

            // Apple Horizontal Battery Glyph + % (auto-hidden on desktop PCs; click opens Battery & Power Inspector!)
            Rectangle {
                visible: pillWin.app.systemBatteryPercent >= 0
                Layout.preferredHeight: 24
                Layout.preferredWidth: batPillRow.implicitWidth + 8
                radius: 12
                color: batMiniArea.containsMouse ? "#1effffff" : "transparent"

                RowLayout {
                    id: batPillRow
                    anchors.centerIn: parent
                    spacing: 5

                    BatteryGlyph {
                        percentage: pillWin.app.systemBatteryPercent
                        charging: !!(pillWin.app.batteryDetails && pillWin.app.batteryDetails.charging)
                        glyphWidth: 20
                        glyphHeight: 10
                    }

                    Text {
                        text: qsTr("%1%").arg(pillWin.app.systemBatteryPercent)
                        color: (pillWin.app.batteryDetails && pillWin.app.batteryDetails.charging)
                            ? "#30d158"
                            : (pillWin.app.systemBatteryPercent <= 15 ? "#ff453a" : "#e5e5ea")
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                }

                MouseArea {
                    id: batMiniArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pillWin.app.openPanel("controls", "battery")
                }
            }

            // Optional Weather temperature (when enabled)
            Rectangle {
                visible: (pillWin.app.onlineWeatherEnabled || pillWin.app.demoMode) && pillWin.app.weatherData && pillWin.app.weatherData.temp !== undefined && pillWin.app.weatherData.temp !== "--" && !pillWin.hasActiveMusic
                Layout.preferredHeight: 24
                Layout.preferredWidth: wthMiniRow.implicitWidth + 8
                radius: 12
                color: wthMiniArea.containsMouse ? "#1effffff" : "transparent"

                RowLayout {
                    id: wthMiniRow
                    anchors.centerIn: parent
                    spacing: 3
                    Text { text: pillWin.weatherEmoji(pillWin.app.weatherData.icon || "partly"); font.pixelSize: 11 }
                    Text { text: qsTr("%1°").arg(pillWin.app.weatherData.temp); color: "#f5f5f7"; font.pixelSize: 11; font.weight: Font.Medium }
                }

                MouseArea {
                    id: wthMiniArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pillWin.app.openPanel("widgets")
                }
            }

            // Compact Control Center trigger button (right-click opens Settings)
            Rectangle {
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                radius: 12
                color: ccMiniArea.containsMouse ? "#28ffffff" : "#14ffffff"

                ReyIcon {
                    anchors.centerIn: parent
                    width: 12.5
                    height: 12.5
                    name: "controls"
                    color: "#ffffff"
                }

                MouseArea {
                    id: ccMiniArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (m) => {
                        if (m.button === Qt.RightButton)
                            pillWin.app.openSettings();
                        else
                            pillWin.app.togglePanel();
                    }
                }
            }
        }
    }
}
