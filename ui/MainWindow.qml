// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import "."
import "components"

Window {
    id: root

    // -------------------------------------------------------------------------
    // Window & Geometry
    // -------------------------------------------------------------------------
    readonly property int notchInnerWidth: 850
    readonly property int notchShoulder: 22
    readonly property int panelWidth: notchInnerWidth + notchShoulder * 2
    readonly property int panelHeight: 396

    width: panelWidth
    height: panelHeight
    minimumWidth: panelWidth
    maximumWidth: panelWidth
    minimumHeight: panelHeight
    maximumHeight: panelHeight
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    title: "ReyPanel"
    visible: dialogVisible

    // -------------------------------------------------------------------------
    // Panel & Config State
    // -------------------------------------------------------------------------
    property bool dialogVisible: false
    property bool panelOpen: false
    property bool pinned: false
    property bool inputFocused: false
    property bool pointerInDialog: false
    property string activeTab: "controls"
    property string controlsSubPanel: ""
    property bool tabsLoaded: false

    property bool demoMode: (typeof backendBridge !== "undefined") ? backendBridge.demoMode : false
    property bool showIdlePill: (typeof backendBridge !== "undefined") ? backendBridge.pillMode : false
    property bool hoverToOpen: false
    property string overMaximizedMode: "dodge"
    property bool hideInFullscreen: true
    property string pillModeOverride: ""
    property bool activeWindowMaximized: false
    property bool activeWindowFullscreen: false
    property bool pillDodged: false
    property bool pillEdgeRecalled: false
    property bool readOnlyConfig: false

    // Dynamic Island Overlays (Settings, Quick Preview, Drag Quick Drop, Mirror/Prompter, KeyWipe)
    property bool settingsOpen: false
    property bool previewOpen: false
    property var previewData: ({})
    property bool quickDropOpen: false
    property bool mirrorPrompterOpen: false
    property string mirrorMode: "mirror"
    property bool keyWipeOpen: false
    property string shelfTransferMode: "copy"

    // New Island Smart Modules State
    property bool privacyMonitorEnabled: true
    property bool hwPopupsEnabled: true
    property bool buildMonitorEnabled: true
    property bool eyeBreakEnabled: false
    property int eyeBreakIntervalMin: 20
    property int eyeBreakElapsedSec: 0
    property bool eyeBreakBannerActive: false
    property int eyeBreakCountdownSec: 20
    property var privacyState: ({ micActive: false, micApps: [], camActive: false, camApps: [], inCall: false, callApp: "", callDurationSec: 0, pulse: null })
    property bool privacyPulseActive: false
    property string privacyPulseKind: ""
    property string privacyPulseApp: ""
    property bool hwPopupActive: false
    property var hwPopupData: ({})
    property var liveActivities: []
    property var beamState: ({ running: false, ip: "", port: 0, receiveUrl: "", qrSize: 0, qrMatrix: [], peers: [], transfers: [] })
    property string lastPickedColor: ""
    property var nextUpcomingReminder: null

    property real panelOpacity: 0.94
    property bool blurEnabled: true
    property string seekbarStyle: "vernier"
    property bool showDateInPill: true
    property bool showBrightnessInPill: true
    property int unloadTabsAfterSec: 20

    // Live UI Language & System Locale State
    property string configuredLanguage: (typeof backendBridge !== "undefined") ? backendBridge.configuredLanguage : "auto"
    property string activeLanguage: (typeof backendBridge !== "undefined") ? backendBridge.activeLanguage : "en"
    property string systemLanguage: (typeof backendBridge !== "undefined") ? backendBridge.systemLanguage : "en"
    readonly property var uiLocale: (configuredLanguage === "auto" || !activeLanguage) ? Qt.locale() : Qt.locale(activeLanguage)
    property var clipboardTranslations: ({})
    property string clipboardTranslatingKey: ""

    // Live Reminder Notification Banner state
    property bool reminderBannerActive: false
    property string reminderBannerTitle: ""
    property string reminderBannerSubtitle: ""
    property bool pillHovered: false
    property real lastObservedVolume: -1
    property bool lastObservedMuted: false

    // Strict Offline-First [online] flags (all false by default)
    property bool onlineWeatherEnabled: false
    property bool onlineAutoIpEnabled: false
    property bool onlineLyricsEnabled: false
    property bool onlineLyricsTranslationEnabled: false
    property bool onlineTrackDurationEnabled: false
    property string lyricsTargetLang: (typeof backendBridge !== "undefined" && backendBridge.systemLanguage) ? backendBridge.systemLanguage : Qt.locale().name.substring(0, 2).toLowerCase()
    property string lyricsTargetConfig: "auto"
    property var aiServices: []

    // HUD toast state
    property string pillHudText: ""
    property string pillHudIcon: "sun"
    property real pillHudFraction: -1
    property bool pillHudActive: false

    // Live locale-aware clock
    property string currentTimeText: ""
    property string currentDateShort: ""
    property string currentDayNumber: ""

    function updateClock() {
        const now = new Date();
        const loc = uiLocale;
        currentTimeText = loc.toString(now, "HH:mm");
        currentDateShort = loc.toString(now, "ddd d MMM");
        currentDayNumber = "" + now.getDate();
        computeNextReminder(now);
    }

    function computeNextReminder(nowObj) {
        const now = nowObj || new Date();
        const rems = reminders || [];
        const y = now.getFullYear();
        const mo = now.getMonth() + 1;
        const dy = now.getDate();
        const todayIso = "%1-%2-%3".arg(y).arg(mo < 10 ? "0" + mo : "" + mo).arg(dy < 10 ? "0" + dy : "" + dy);
        const nowMins = now.getHours() * 60 + now.getMinutes();
        let best = null;
        for (let i = 0; i < rems.length; ++i) {
            const r = rems[i];
            if (!r || r.fired || r.date !== todayIso || !r.time)
                continue;
            const m = String(r.time).match(/^(\d{1,2}):(\d{2})$/);
            if (!m)
                continue;
            const rMins = parseInt(m[1], 10) * 60 + parseInt(m[2], 10);
            const diff = rMins - nowMins;
            if (diff >= 1 && diff <= 60) {
                if (!best || diff < best.minutes)
                    best = { title: String(r.text || ""), minutes: diff, time: String(r.time) };
            }
        }
        nextUpcomingReminder = best;
    }

    // -------------------------------------------------------------------------
    // Hardware / Display / Network / BT / Audio State (from async Python D-Bus)
    // -------------------------------------------------------------------------
    property var monitors: []
    property string monitorDisplayId: ""
    property string monitorLabel: qsTr("Display")
    property string monitorOutput: ""
    property real brightnessPercent: 100
    property bool brightnessDragging: false
    property bool supportsHdr: false
    property bool supportsSdrNits: false
    property bool hdrEnabled: false
    property int sdrNits: 250
    property bool ddcAvailable: false
    property bool supportsNightLight: false
    property bool nightLightActive: false
    property bool supportsPowerProfiles: false
    property string powerProfile: "balanced"
    property bool micMuted: false
    property bool caffeineActive: false
    property bool airplaneMode: false
    property bool dndActive: false

    property bool wifiAvailable: false
    property bool wifiEnabled: false
    property string wifiSsid: ""
    property bool wiredConnected: false
    property var wifiNetworks: []
    property bool wifiBusy: false
    property var wifiDetails: ({ connected: false, kind: "none", ssid: "", interface: "", connectionId: "", signal: 0, security: "", bitrateMbps: 0, frequencyMhz: 0, frequencyGhz: "", channel: 0, bssid: "", macAddress: "", ipv4Address: "", ipv4Prefix: 0, ipv4Netmask: "", ipv4Gateway: "", ipv4Dns: [], ipv6Address: "", rxBps: 0, txBps: 0, hotspotActive: false })
    property var wifiRxHistory: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property var wifiTxHistory: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property var wifiQrData: ({ ok: false, ssid: "", security: "", hasPassword: false, size: 0, matrix: [] })

    property bool btAvailable: false
    property bool btPowered: false
    property string btSubtitle: ""
    property var btDevices: []
    property var btPairedDevices: []
    property bool btBusy: false
    property string btConnectingMac: ""
    property int systemBatteryPercent: -1
    property var batteryDetails: ({ present: false, percentage: -1, state: "unknown", charging: false, powerWatts: 0, energyWh: 0, energyFullWh: 0, energyDesignWh: 0, healthPercent: 0, voltage: 0, chargeCycles: -1, timeToEmptySec: 0, timeToFullSec: 0, vendor: "", model: "" })
    property var audioMixer: ({ sinks: [], sources: [], streams: [] })

    readonly property string btBatteryFooter: {
        const list = btDevices || [];
        if (list.length === 0)
            return "";
        const parts = [];
        for (let i = 0; i < Math.min(2, list.length); ++i) {
            const nm = (list[i].name || "").split(" ")[0];
            parts.push(qsTr("%1 %2%").arg(nm).arg(list[i].percent));
        }
        return parts.join(" · ");
    }

    property var audioInfo: ({ sinkDesc: "", volume: 0, muted: false, micMuted: false, isBluetooth: false, cardName: "", activeProfile: "", activeCodec: "ALSA", activeCodecKey: "", codecs: [], ldacActive: false, ldacSupported: false, ldacQuality: "auto", actualRate: 48000, forceRate: 0, rates: [44100, 48000], sampleFormat: "", headsetBattery: null })
    readonly property real volumePercent: Number(audioInfo.volume) || 0
    readonly property bool volumeMuted: !!audioInfo.muted
    readonly property string audioSinkName: audioInfo.sinkDesc || qsTr("Audio Output")

    // Media & Synced Lyrics + Adaptive Album-Art Theme
    property bool hasPlayer: false
    property bool isPlaying: false
    property string mediaTitle: ""
    property string mediaArtist: ""
    property string mediaAlbum: ""
    property string mediaArtUrl: ""
    property string mediaArtAccent: ""
    property string mediaArtSurface: ""
    property string mediaArtSurfaceAlt: ""
    property string mediaIdentity: ""
    property double mediaActionLockUntilMs: 0

    readonly property color activeMusicAccent: (hasPlayer && mediaArtAccent.length > 0) ? mediaArtAccent : Theme.accent
    readonly property color activeIslandSurface: "#050609"
    readonly property color activeIslandSurfaceAlt: "#0b0d13"
    readonly property color activeIslandRim: (hasPlayer && mediaArtAccent.length > 0) ? Theme.withAlpha(mediaArtAccent, 0.34) : "#26ffffff"
    property real mediaLength: 0
    property bool mediaBogusLength: false
    property real mediaPosition: 0
    property real lastAnchorPosUs: 0
    property real lastAnchorWallMs: 0
    property real mseTrackOffsetUs: 0
    property bool mseModeActive: false
    property real localTrackElapsedUs: 0
    property real lookedUpDurationUs: 0
    property string lastMediaTrackKey: ""
    property var mediaPlayers: []
    property string activeMediaPlayerId: ""
    property var lastPlayed: null

    property bool lyricsLoading: false
    property bool lyricsFound: false
    property bool lyricsSynced: false
    property bool lyricsInstrumental: false
    property string lyricsTrackKey: ""
    property var lyricsLines: []
    property bool lyricsTranslateEnabled: false
    property bool lyricsTranslating: false
    property bool lyricsAlreadyTargetLang: false
    property var lyricsTranslations: []
    property bool lyricsExpanded: false
    property int lyricsOffsetMs: 0

    readonly property bool isBrowserMseBug: mseModeActive || mediaBogusLength
    readonly property real effectiveMediaLength: {
        if (!mediaBogusLength && mediaLength > 10000000 && mediaLength <= 43200000000)
            return mediaLength;
        if (lookedUpDurationUs > 10000000 && lookedUpDurationUs <= 43200000000)
            return lookedUpDurationUs;
        return 0;
    }
    readonly property real effectiveMediaPosition: {
        if (isBrowserMseBug && mseTrackOffsetUs > 0 && mediaPosition >= mseTrackOffsetUs)
            return Math.max(0, mediaPosition - mseTrackOffsetUs);
        return Math.max(0, mediaPosition);
    }

    readonly property int activeLyricIndex: {
        if (!lyricsSynced || !lyricsLines || lyricsLines.length === 0)
            return -1;
        const targetMs = (effectiveMediaPosition / 1000.0) + 120 + lyricsOffsetMs;
        let idx = -1;
        for (let i = 0; i < lyricsLines.length; ++i) {
            if (lyricsLines[i].timeMs <= targetMs)
                idx = i;
            else
                break;
        }
        return idx;
    }

    // Tabs Data
    property var searchResults: []
    property var notes: []
    property var reminders: []
    property var tasks: []
    property var shelfFiles: []
    property var recentScreenshots: []
    property string converterStatus: ""
    property var screenTimeData: ({ range: "today", totalSeconds: 0, daily: [], apps: [] })
    property var weatherData: ({ enabled: false, city: "", isAuto: false, savedCities: [], temp: "--", feelsLike: "--", wmoCode: -1, icon: "partly", todayMin: "--", todayMax: "--", forecast: [] })
    property var citySearchResults: []
    property var drivesList: []
    property var telemetryData: ({ cpu: 0, ram: 0, gpu: 0, gpuTemp: 0, gpuSleeping: false, gpuAvailable: false, npuAvailable: false, npu: 0, diskMbs: 0, netMbs: 0, procs: [] })
    property var cpuHistory: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property var ramHistory: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property var gpuHistory: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property var npuHistory: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property var diskHistory: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property var netHistory: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

    property bool supportsClipboard: true
    property bool clipboardPaused: false
    property var clipboardItems: []

    property bool notificationsDaemonActive: false
    property string notificationsOwner: ""
    property var notificationList: []

    property int timerRemainingSec: 0
    property bool timerRunning: false

    // 14-Module Dynamic Island Navigation Dock (matching reference visual architecture)
    readonly property var tabsModel: [
        { key: "music", icon: "music", label: qsTr("Media"), source: "tabs/MusicTab.qml" },
        { key: "search", icon: "search", label: qsTr("Quick Search"), source: "tabs/SearchTab.qml" },
        { key: "ai", icon: "robot", label: qsTr("AI Hub"), source: "tabs/AiTab.qml" },
        { key: "calendar", icon: "calendar", label: qsTr("Calendar"), source: "tabs/CalendarTab.qml" },
        { key: "tasks", icon: "tasks", label: qsTr("Tasks"), source: "tabs/TasksTab.qml" },
        { key: "notes", icon: "notes", label: qsTr("Notes"), source: "tabs/NotesTab.qml" },
        { key: "widgets", icon: "widgets", label: qsTr("Widgets"), source: "tabs/WidgetsTab.qml" },
        { key: "shelf", icon: "shelf", label: qsTr("File Shelf"), source: "tabs/ShelfTab.qml" },
        { key: "tools", icon: "tools", label: qsTr("Tools"), source: "tabs/ToolsTab.qml" },
        { key: "taskmgr", icon: "taskmgr", label: qsTr("Activity Monitor"), source: "tabs/TaskMgrTab.qml" },
        { key: "screentime", icon: "screentime", label: qsTr("Screen Time"), source: "tabs/ScreenTimeTab.qml" },
        { key: "clipboard", icon: "clipboard", label: qsTr("Clipboard"), source: "tabs/ClipboardTab.qml" },
        { key: "notifications", icon: "notifications", label: qsTr("Notifications"), source: "tabs/NotificationsTab.qml" },
        { key: "controls", icon: "settings", label: qsTr("Control Center"), source: "tabs/ControlsTab.qml" }
    ]

    readonly property string activeTabLabel: {
        for (let i = 0; i < tabsModel.length; ++i)
            if (tabsModel[i].key === activeTab)
                return tabsModel[i].label;
        return "ReyPanel";
    }

    readonly property string activeTabSource: {
        for (let i = 0; i < tabsModel.length; ++i)
            if (tabsModel[i].key === activeTab)
                return tabsModel[i].source;
        return "tabs/ControlsTab.qml";
    }

    // -------------------------------------------------------------------------
    // Dynamic Top-Center Island Pill (auto-appears on music, volume/brightness HUD, reminders, or optional idle pill)
    // -------------------------------------------------------------------------
    Loader {
        id: topEdgeLoader
        active: !root.panelOpen && !(root.hideInFullscreen && root.activeWindowFullscreen)
        onActiveChanged: {
            if (active)
                setSource("TopEdgeTrigger.qml", { app: root });
            else
                setSource("");
        }
        Component.onCompleted: {
            if (active)
                setSource("TopEdgeTrigger.qml", { app: root });
        }
    }

    Loader {
        id: pillLoader
        active: root.showIdlePill || root.hasPlayer || root.pillHovered || root.pillHudActive || root.reminderBannerActive
            || root.hwPopupActive || root.privacyPulseActive || root.eyeBreakBannerActive
            || !!(root.privacyState && (root.privacyState.micActive || root.privacyState.camActive || root.privacyState.inCall))
            || (root.liveActivities && root.liveActivities.length > 0)
        onActiveChanged: {
            if (active)
                setSource("PillBar.qml", { app: root });
            else
                setSource("");
        }
        Component.onCompleted: {
            if (active)
                setSource("PillBar.qml", { app: root });
        }
    }

    // -------------------------------------------------------------------------
    // Backend JSON-RPC Wiring
    // -------------------------------------------------------------------------
    property var pendingCallbacks: ({})

    function rpc(method, params, cb) {
        if (typeof backendBridge === "undefined")
            return;
        const reqId = backendBridge.call(method, params || ({}));
        if (reqId > 0 && cb)
            pendingCallbacks[reqId] = cb;
    }

    function applyConfigPayload(payload) {
        if (!payload)
            return;
        if (payload.colors)
            Theme.applyColors(payload.colors);
        const cfg = payload.config || ({});
        const gen = cfg.general || ({});
        const appCfg = cfg.appearance || ({});
        const onl = cfg.online || ({});
        const aiCfg = cfg.ai || ({});
        const notifCfg = cfg.notifications || ({});

        readOnlyConfig = !!payload.readOnlyConfig;

        if (gen.language && typeof backendBridge !== "undefined") {
            const cfgLang = String(gen.language).trim().toLowerCase();
            if (cfgLang !== configuredLanguage)
                backendBridge.applyLanguage(cfgLang);
        }
        if (gen.default_tab && !dialogVisible)
            activeTab = gen.default_tab;
        if (!backendBridge.pillMode && gen.show_idle_pill !== undefined)
            showIdlePill = !!gen.show_idle_pill;
        hoverToOpen = !!gen.hover_to_open;
        if (gen.over_maximized)
            overMaximizedMode = String(gen.over_maximized);
        hideInFullscreen = gen.hide_in_fullscreen !== false;
        showDateInPill = gen.show_date_in_pill !== false;
        showBrightnessInPill = gen.show_brightness_in_pill !== false;
        unloadTabsAfterSec = Math.max(5, Number(gen.unload_tabs_after_sec) || 20);
        privacyMonitorEnabled = gen.privacy_monitor_enabled !== false;
        hwPopupsEnabled = gen.hw_popups_enabled !== false;
        buildMonitorEnabled = gen.build_monitor_enabled !== false;
        eyeBreakEnabled = !!gen.eye_break_enabled;
        eyeBreakIntervalMin = Math.max(5, Number(gen.eye_break_interval_min) || 20);

        panelOpacity = Number(appCfg.opacity) || 0.94;
        blurEnabled = appCfg.enable_blur !== false;
        if (appCfg.seekbar_style)
            seekbarStyle = String(appCfg.seekbar_style);

        onlineWeatherEnabled = !!onl.weather_enabled;
        onlineAutoIpEnabled = !!onl.auto_ip_location;
        onlineLyricsEnabled = !!onl.lyrics_enabled;
        onlineLyricsTranslationEnabled = !!onl.lyrics_translation_enabled;
        onlineTrackDurationEnabled = !!onl.track_duration_lookup;
        lyricsTargetConfig = (onl.lyrics_translation_target && String(onl.lyrics_translation_target).trim().length > 0)
            ? String(onl.lyrics_translation_target).trim().toLowerCase()
            : "auto";
        if (lyricsTargetConfig !== "auto")
            lyricsTargetLang = lyricsTargetConfig;
        else
            lyricsTargetLang = activeLanguage || systemLanguage || Qt.locale().name.substring(0, 2).toLowerCase();

        aiServices = aiCfg.services || [];
        notificationsOptInSetting = !!notifCfg.act_as_daemon;
    }
    property bool notificationsOptInSetting: false

    Connections {
        target: backendBridge

        function onLanguageChanged() {
            root.configuredLanguage = backendBridge.configuredLanguage;
            root.activeLanguage = backendBridge.activeLanguage;
            if (root.lyricsTargetConfig === "auto") {
                const nextTarget = root.activeLanguage || root.systemLanguage;
                if (nextTarget !== root.lyricsTargetLang) {
                    root.lyricsTargetLang = nextTarget;
                    root.lyricsTranslations = [];
                    root.lyricsAlreadyTargetLang = false;
                    root.clipboardTranslations = ({});
                    if (root.lyricsTranslateEnabled && root.lyricsFound && !root.lyricsInstrumental)
                        root.translateCurrentLyrics();
                }
            }
            root.updateClock();
        }

        function onResponseReceived(reqId, method, res) {
            const cb = root.pendingCallbacks[reqId];
            if (cb) {
                delete root.pendingCallbacks[reqId];
                cb(res);
            }
        }

        function onEventReceived(eventName, data) {
            if (eventName === "ready") {
                root.applyConfigPayload(data);
                root.refreshDisplayStatus();
                root.refreshAudioInfo();
                root.refreshMediaState();
                root.refreshLocalState();
                root.refreshNotifications();
                if (root.onlineWeatherEnabled || root.demoMode)
                    root.refreshWeather(false);
                if (typeof initialAction !== "undefined" && (initialAction === "toggle" || initialAction === "open" || initialAction === "tab")) {
                    root.openPanel(initialAction === "tab" ? initialArg : "");
                } else if (typeof initialAction !== "undefined" && initialAction === "settings") {
                    root.openSettings();
                } else if (typeof initialAction !== "undefined" && initialAction === "preview" && initialArg) {
                    root.openQuickPreview(initialArg);
                } else if (typeof initialAction !== "undefined" && (initialAction === "mirror" || initialAction === "prompter")) {
                    root.openMirrorPrompter(initialAction);
                } else if (typeof initialAction !== "undefined" && initialAction === "keywipe") {
                    root.openKeyWipe();
                } else if (typeof initialAction !== "undefined" && initialAction === "eyedropper") {
                    root.pickScreenColor();
                } else if (root.demoMode) {
                    root.openPanel("controls");
                }
                root.refreshBeamState();
                root.refreshActivities();
            } else if (eventName === "config") {
                root.applyConfigPayload(data);
            } else if (eventName === "audio_volume") {
                const newVol = Number(data && data.volume !== undefined ? data.volume : root.volumePercent);
                const newMut = !!(data && data.muted);
                const changed = root.lastObservedVolume >= 0 && (Math.round(newVol) !== Math.round(root.lastObservedVolume) || newMut !== root.lastObservedMuted);
                root.lastObservedVolume = newVol;
                root.lastObservedMuted = newMut;
                const merged = Object.assign({}, root.audioInfo);
                merged.volume = newVol;
                merged.muted = newMut;
                root.audioInfo = merged;
                if (changed && !root.panelOpen)
                    root.showVolumeHud(newVol, newMut);
            } else if (eventName === "audio") {
                const newVol = Number(data && data.volume !== undefined ? data.volume : root.volumePercent);
                const newMut = !!(data && data.muted);
                const changed = root.lastObservedVolume >= 0 && (Math.round(newVol) !== Math.round(root.lastObservedVolume) || newMut !== root.lastObservedMuted);
                root.lastObservedVolume = newVol;
                root.lastObservedMuted = newMut;
                root.audioInfo = data;
                if (data && data.micMuted !== undefined)
                    root.micMuted = !!data.micMuted;
                if (changed && !root.panelOpen)
                    root.showVolumeHud(newVol, newMut);
            } else if (eventName === "window_state") {
                root.activeWindowMaximized = !!(data && data.maximized);
                root.activeWindowFullscreen = !!(data && data.fullscreen);
                if (!root.activeWindowMaximized) {
                    root.pillDodged = false;
                    dodgeRestoreTimer.stop();
                }
            } else if (eventName === "notifications") {
                root.applyNotifications(data);
            } else if (eventName === "privacy") {
                root.privacyState = data || ({ micActive: false, micApps: [], camActive: false, camApps: [], inCall: false, callApp: "", callDurationSec: 0, pulse: null });
                if (data && data.pulse && data.pulse.app) {
                    root.privacyPulseKind = String(data.pulse.kind || "mic");
                    root.privacyPulseApp = String(data.pulse.app || "");
                    root.privacyPulseActive = true;
                    privacyPulseTimer.restart();
                }
            } else if (eventName === "hw_popup") {
                if (data && data.title) {
                    root.hwPopupData = data;
                    root.hwPopupActive = true;
                    hwPopupTimer.restart();
                }
            } else if (eventName === "activities") {
                root.liveActivities = (data && data.items) ? data.items : [];
            } else if (eventName === "build_finished") {
                const bTitle = (data && data.title) ? String(data.title) : qsTr("Build");
                const bSec = (data && data.elapsedSec) ? Number(data.elapsedSec) : 0;
                const bMsg = bSec >= 60
                    ? qsTr("%1 finished (%2m %3s)").arg(bTitle).arg(Math.floor(bSec / 60)).arg(bSec % 60)
                    : qsTr("%1 finished (%2s)").arg(bTitle).arg(bSec);
                root.showToast(bMsg);
                root.sendDesktopNotification(bTitle, bMsg);
            } else if (eventName === "beam_received") {
                if (data && data.shelf)
                    root.shelfFiles = data.shelf;
                const fname = (data && data.name) ? String(data.name) : qsTr("File");
                root.showToast(qsTr("Beam ↓ %1").arg(fname));
                root.sendDesktopNotification(qsTr("LAN Beam Received"), fname);
                root.refreshBeamState();
            }
        }

        function onIpcCommand(action, arg) {
            if (action === "toggle")
                root.togglePanel();
            else if (action === "open")
                root.openPanel(arg || "");
            else if (action === "close")
                root.closePanel();
            else if (action === "tab" && arg)
                root.openPanel(arg);
            else if (action === "settings")
                root.openSettings();
            else if (action === "preview" && arg)
                root.openQuickPreview(arg);
            else if (action === "mirror" || action === "prompter")
                root.openMirrorPrompter(action);
            else if (action === "keywipe")
                root.openKeyWipe();
            else if (action === "eyedropper")
                root.pickScreenColor();
            else if (action === "activity")
                root.handleActivityIpc(arg || "");
            else if (action === "pill-mode")
                root.pillModeOverride = (arg === "normal" ? "" : (arg || ""));
            else if (action === "pin")
                root.pinned = !root.pinned;
            else if (action === "quit")
                backendBridge.quitApp();
        }
    }

    // -------------------------------------------------------------------------
    // Core Panel Open / Close / Blur / Keyboard Interactivity
    // -------------------------------------------------------------------------
    onInputFocusedChanged: {
        if (typeof waylandBridge !== "undefined")
            waylandBridge.setKeyboardExclusive(root, inputFocused);
    }

    onVisibleChanged: {
        if (visible && typeof waylandBridge !== "undefined")
            waylandBridge.updateBlurRegion(root, blurEnabled && panelOpacity < 0.90, notchShoulder, 0, notchInnerWidth, panelHeight);
    }

    onWidthChanged: {
        if (visible && typeof waylandBridge !== "undefined")
            waylandBridge.updateBlurRegion(root, blurEnabled && panelOpacity < 0.90, notchShoulder, 0, notchInnerWidth, panelHeight);
    }

    onHeightChanged: {
        if (visible && typeof waylandBridge !== "undefined")
            waylandBridge.updateBlurRegion(root, blurEnabled && panelOpacity < 0.90, notchShoulder, 0, notchInnerWidth, panelHeight);
    }

    function togglePanel() {
        if (panelOpen)
            closePanel();
        else
            openPanel();
    }

    function openPanel(tabKey, subKey) {
        hoverCloseTimer.stop();
        closeHideTimer.stop();
        unloadTabsTimer.stop();
        if (tabKey && tabKey.length > 0)
            activeTab = tabKey;
        controlsSubPanel = (activeTab === "controls" && subKey) ? String(subKey) : "";
        tabsLoaded = true;
        if (typeof waylandBridge !== "undefined")
            waylandBridge.configureWindow(root, true, inputFocused);
        dialogVisible = true;
        Qt.callLater(function() {
            panelOpen = true;
            if (typeof waylandBridge !== "undefined")
                waylandBridge.updateBlurRegion(root, blurEnabled && panelOpacity < 0.90, notchShoulder, 0, notchInnerWidth, panelHeight);
        });
        openGraceTimer.restart();
        selectTab(activeTab);
        if (controlsSubPanel === "wifi") {
            refreshWifiList(false);
            refreshWifiDetails();
        } else if (controlsSubPanel === "audio") {
            refreshAudioMixer();
        } else if (controlsSubPanel === "bluetooth") {
            refreshBtList();
        } else if (controlsSubPanel === "battery") {
            refreshDisplayStatus();
        }
    }

    function closePanel() {
        hoverCloseTimer.stop();
        openGraceTimer.stop();
        inputFocused = false;
        pointerInDialog = false;
        settingsOpen = false;
        previewOpen = false;
        quickDropOpen = false;
        mirrorPrompterOpen = false;
        keyWipeOpen = false;
        controlsSubPanel = "";
        panelOpen = false;
        closeHideTimer.restart();
        unloadTabsTimer.restart();
    }

    function scheduleAutoClose() {
        if (!pinned && !pointerInDialog && !quickDropOpen && !keyWipeOpen && !mirrorPrompterOpen)
            hoverCloseTimer.restart();
    }

    function dodgeIslandForCursor() {
        if (panelOpen || pillEdgeRecalled || pillHudActive || reminderBannerActive)
            return;
        pillDodged = true;
        dodgeRestoreTimer.restart();
    }

    function recallIslandFromTopEdge() {
        dodgeRestoreTimer.stop();
        pillDodged = false;
        pillEdgeRecalled = true;
        recallGraceTimer.restart();
    }

    function cancelRecallGrace() {
        recallGraceTimer.stop();
    }

    function clearEdgeRecall() {
        recallGraceTimer.stop();
        pillEdgeRecalled = false;
    }

    function openMirrorPrompter(modeName) {
        settingsOpen = false;
        previewOpen = false;
        quickDropOpen = false;
        keyWipeOpen = false;
        mirrorMode = modeName || "mirror";
        mirrorPrompterOpen = true;
        refreshLocalState();
        if (!panelOpen)
            openPanel();
    }

    function closeMirrorPrompter() {
        mirrorPrompterOpen = false;
        rpc("mirror.stop", {}, null);
    }

    function openKeyWipe() {
        settingsOpen = false;
        previewOpen = false;
        quickDropOpen = false;
        mirrorPrompterOpen = false;
        keyWipeOpen = true;
        if (!panelOpen)
            openPanel();
    }

    function pickScreenColor() {
        closePanel();
        rpc("tools.pick_color", {}, function(r) {
            if (r && r.ok && r.hex) {
                lastPickedColor = String(r.hex);
                showToast(qsTr("%1 · Copied").arg(lastPickedColor));
            } else if (!r || !r.cancelled) {
                showToast(qsTr("Color picker unavailable"));
            }
        });
    }

    function refreshBeamState() {
        rpc("beam.state", {}, function(s) { if (s) beamState = s; });
    }
    function startLanBeam() {
        rpc("beam.start", {}, function(s) {
            if (s) beamState = s;
            showToast(qsTr("LAN Beam active"));
        });
    }
    function stopLanBeam() {
        rpc("beam.stop", {}, function(s) { if (s) beamState = s; });
    }
    function shareFileViaLanBeam(filePath, cb) {
        rpc("beam.share_file", { path: filePath }, function(r) {
            if (r && r.state) beamState = r.state;
            if (cb) cb(r);
        });
    }
    function refreshActivities() {
        rpc("activity.list", {}, function(r) { if (r && r.items) liveActivities = r.items; });
    }
    function handleActivityIpc(rawJson) {
        try {
            const req = JSON.parse(rawJson || "{}");
            if (req.op === "set") {
                rpc("activity.set", {
                    id: req.id || "custom",
                    title: req.title || "Activity",
                    subtitle: req.subtitle || "",
                    progress: req.progress !== undefined ? Number(req.progress) : -1,
                    icon: req.icon || "sparkle",
                    accent: req.accent || "#19e3eb"
                }, null);
            } else if (req.op === "clear") {
                rpc("activity.clear", { id: req.id || "" }, null);
            }
        } catch (e) {}
    }
    function dismissHwPopup() {
        hwPopupActive = false;
        hwPopupTimer.stop();
    }
    function triggerEyeBreakNow() {
        closePanel();
        eyeBreakCountdownSec = 20;
        eyeBreakElapsedSec = 0;
        eyeBreakBannerActive = true;
    }
    function dismissEyeBreak(snoozeMin) {
        eyeBreakBannerActive = false;
        eyeBreakCountdownSec = 20;
        eyeBreakElapsedSec = snoozeMin > 0 ? Math.max(0, (eyeBreakIntervalMin - snoozeMin) * 60) : 0;
    }

    function openSettings() {
        quickDropOpen = false;
        previewOpen = false;
        settingsOpen = true;
        if (!panelOpen)
            openPanel();
    }

    function openQuickDrop() {
        settingsOpen = false;
        previewOpen = false;
        quickDropOpen = true;
        if (!panelOpen)
            openPanel("shelf");
    }

    function openQuickPreview(pathOrUrl) {
        if (!pathOrUrl)
            return;
        settingsOpen = false;
        quickDropOpen = false;
        rpc("preview.inspect", { path: pathOrUrl }, function(r) {
            if (r && r.ok) {
                previewData = r;
                previewOpen = true;
                if (!panelOpen)
                    openPanel();
            } else {
                showToast(qsTr("Preview unavailable"));
            }
        });
    }

    function triggerReminderAlert(title, timeStr) {
        reminderBannerTitle = title || qsTr("Reminder");
        reminderBannerSubtitle = qsTr("Today, %1").arg(timeStr || currentTimeText);
        reminderBannerActive = true;
        reminderBannerTimer.restart();
        sendDesktopNotification(reminderBannerTitle, reminderBannerSubtitle);
    }

    function sendDesktopNotification(title, body) {
        rpc("tools.notify", { title: title || "ReyPanel", body: body || "" }, null);
    }

    function dismissReminderBanner() {
        reminderBannerActive = false;
        reminderBannerTimer.stop();
    }

    function setLanguage(code) {
        const clean = String(code || "auto").trim().toLowerCase();
        if (typeof backendBridge !== "undefined")
            backendBridge.applyLanguage(clean);
        rpc("config.set_setting", { section: "general", key: "language", value: clean }, null);
    }

    function setSetting(section, key, val) {
        if (section === "general") {
            if (key === "language") {
                setLanguage(val);
                return;
            }
            if (key === "show_idle_pill") showIdlePill = !!val;
            else if (key === "hover_to_open") hoverToOpen = !!val;
            else if (key === "over_maximized") { overMaximizedMode = String(val); pillModeOverride = ""; }
            else if (key === "hide_in_fullscreen") hideInFullscreen = !!val;
            else if (key === "unload_tabs_after_sec") unloadTabsAfterSec = Math.max(5, Number(val) || 20);
            else if (key === "privacy_monitor_enabled") privacyMonitorEnabled = !!val;
            else if (key === "hw_popups_enabled") hwPopupsEnabled = !!val;
            else if (key === "build_monitor_enabled") buildMonitorEnabled = !!val;
            else if (key === "eye_break_enabled") { eyeBreakEnabled = !!val; eyeBreakElapsedSec = 0; if (!val) eyeBreakBannerActive = false; }
        } else if (section === "appearance") {
            if (key === "opacity") panelOpacity = Number(val) || 0.94;
            else if (key === "seekbar_style") seekbarStyle = String(val) || "vernier";
            else if (key === "enable_blur") {
                blurEnabled = !!val;
                if (typeof waylandBridge !== "undefined")
                    waylandBridge.updateBlurRegion(root, blurEnabled, notchShoulder, 0, notchInnerWidth, panelHeight);
            }
        } else if (section === "online") {
            if (key === "weather_enabled") onlineWeatherEnabled = !!val;
            else if (key === "lyrics_enabled") onlineLyricsEnabled = !!val;
            else if (key === "lyrics_translation_enabled") {
                onlineLyricsTranslationEnabled = !!val;
                if (!val)
                    lyricsTranslateEnabled = false;
            }
        } else if (section === "notifications") {
            if (key === "act_as_daemon") notificationsOptInSetting = !!val;
        }
        rpc("config.set_setting", { section: section, key: key, value: val }, null);
    }

    function setAccentColor(hexColor) {
        rpc("config.set_accent", { accent: hexColor }, function(r) {
            if (r && r.colors)
                Theme.applyColors(r.colors);
        });
    }

    function quitReyPanel() {
        if (typeof backendBridge !== "undefined")
            backendBridge.quitApp();
    }

    function selectTab(tabKey) {
        settingsOpen = false;
        previewOpen = false;
        quickDropOpen = false;
        activeTab = tabKey;
        if (tabKey === "controls") {
            refreshDisplayStatus();
            refreshAudioInfo();
        } else if (tabKey === "music") {
            refreshMediaState();
            refreshAudioInfo();
            refreshLocalState();
        } else if (tabKey === "search") {
            runSearch("");
        } else if (tabKey === "widgets") {
            refreshDrives();
            if (onlineWeatherEnabled || demoMode)
                refreshWeather(false);
        } else if (tabKey === "taskmgr") {
            refreshTelemetry();
        } else if (tabKey === "screentime") {
            refreshScreenTime(screenTimeData.range || "today");
        } else if (tabKey === "tools") {
            refreshRecentScreenshots();
        } else if (tabKey === "clipboard") {
            refreshClipboard();
        } else if (tabKey === "notifications") {
            refreshNotifications();
        } else if (tabKey === "notes" || tabKey === "calendar" || tabKey === "shelf" || tabKey === "tasks") {
            refreshLocalState();
        }
    }

    // -------------------------------------------------------------------------
    // Actions Wired to Async D-Bus Backend
    // -------------------------------------------------------------------------
    function showToast(msg) {
        pillHudText = msg;
        pillHudFraction = -1;
        pillHudActive = true;
        hudResetTimer.restart();
    }

    function showBrightnessHud(pct) {
        pillHudIcon = "sun";
        pillHudText = qsTr("%1%").arg(Math.round(pct));
        pillHudFraction = Math.max(0, Math.min(1, pct / 100.0));
        pillHudActive = true;
        hudResetTimer.restart();
    }

    function showVolumeHud(pct, mutedOverride) {
        const isMut = (mutedOverride !== undefined) ? !!mutedOverride : volumeMuted;
        pillHudIcon = isMut ? "mute" : "volume";
        pillHudText = qsTr("%1%").arg(Math.round(pct));
        pillHudFraction = isMut ? 0.0 : Math.max(0, Math.min(1, pct / 100.0));
        pillHudActive = true;
        hudResetTimer.restart();
    }

    function applyDisplayStatus(d) {
        if (!d || d.error)
            return;
        monitors = d.monitors || [];
        if (d.label) monitorLabel = d.label;
        if (d.output) monitorOutput = d.output;
        if (d.displayId) monitorDisplayId = d.displayId;
        if (!brightnessDragging && d.brightness !== undefined)
            brightnessPercent = Number(d.brightness);
        supportsHdr = !!d.hdrCapable;
        supportsSdrNits = !!d.hdrCapable;
        hdrEnabled = !!d.hdr;
        if (d.sdrNits) sdrNits = Number(d.sdrNits);
        ddcAvailable = !!d.ddcAvailable;
        supportsNightLight = d.supportsNightLight !== undefined ? !!d.supportsNightLight : true;
        nightLightActive = !!d.nightLight;
        supportsPowerProfiles = d.supportsPowerProfiles !== undefined ? !!d.supportsPowerProfiles : true;
        if (d.powerProfile) powerProfile = d.powerProfile;
        if (d.micMuted !== undefined) micMuted = !!d.micMuted;
        if (d.caffeine !== undefined) caffeineActive = !!d.caffeine;
        if (d.airplane !== undefined) airplaneMode = !!d.airplane;
        if (d.dnd !== undefined) dndActive = !!d.dnd;
        wifiAvailable = !!d.wifiAvailable;
        wifiEnabled = !!d.wifiEnabled;
        wifiSsid = d.wifiSsid || "";
        wiredConnected = !!d.wiredConnected;
        btAvailable = !!d.btAvailable;
        btPowered = !!d.btPowered;
        btDevices = d.btDevices || [];
        systemBatteryPercent = (d.systemBattery !== null && d.systemBattery !== undefined) ? Number(d.systemBattery) : -1;
        if (d.batteryDetails)
            batteryDetails = d.batteryDetails;
        if (btDevices.length > 0) {
            const first = btDevices[0];
            const nm = String(first.name || "").substring(0, 16);
            btSubtitle = (first.percent !== null && first.percent !== undefined) ? qsTr("%1 · %2%").arg(nm).arg(first.percent) : nm;
        } else {
            btSubtitle = "";
        }
    }

    function refreshDisplayStatus() { rpc("display.status", {}, applyDisplayStatus); }

    function cycleMonitor() {
        const list = monitors || [];
        if (list.length <= 1) return;
        let idx = 0;
        for (let i = 0; i < list.length; ++i) {
            if (list[i].output === monitorOutput || list[i].id === monitorDisplayId) {
                idx = (i + 1) % list.length;
                break;
            }
        }
        rpc("display.select_monitor", { id: list[idx].id }, applyDisplayStatus);
    }

    function setMonitorBrightness(percent) {
        const pct = Math.max(5, Math.min(100, Math.round(percent)));
        brightnessPercent = pct;
        brightnessDragging = true;
        brightnessDragSettle.restart();
        rpc("display.set_brightness", { percent: pct, displayId: monitorDisplayId }, null);
        showBrightnessHud(pct);
    }

    function adjustMonitorBrightness(deltaPct) { setMonitorBrightness(brightnessPercent + deltaPct); }
    function setSdrNits(nits) { sdrNits = nits; rpc("display.set_sdr_nits", { nits: nits, output: monitorOutput }, function() { refreshDisplayStatus(); }); }
    function toggleHdr() {
        if (!supportsHdr) return;
        const target = !hdrEnabled;
        hdrEnabled = target;
        rpc("display.toggle_hdr", { enabled: target, output: monitorOutput }, function() { refreshDisplayStatus(); });
    }
    function toggleNightLight() {
        if (!supportsNightLight) return;
        nightLightActive = !nightLightActive;
        rpc("display.toggle_nightlight", {}, function(r) { if (r && r.nightLight !== undefined) nightLightActive = !!r.nightLight; });
    }
    function cyclePowerProfile() {
        if (!supportsPowerProfiles) return;
        rpc("power.cycle", {}, function(r) { if (r && r.powerProfile) powerProfile = r.powerProfile; });
    }
    function setPowerProfile(prof) {
        if (!supportsPowerProfiles || !prof) return;
        powerProfile = prof;
        rpc("power.set", { profile: prof }, function(r) { if (r && r.powerProfile) powerProfile = r.powerProfile; });
    }
    function toggleMicMute() {
        micMuted = !micMuted;
        rpc("audio.toggle_mic", {}, function(r) { if (r && r.micMuted !== undefined) micMuted = !!r.micMuted; });
    }
    function toggleCaffeine() {
        caffeineActive = !caffeineActive;
        rpc("system.toggle_caffeine", {}, function(r) { if (r && r.caffeine !== undefined) caffeineActive = !!r.caffeine; });
    }
    function toggleAirplane() {
        airplaneMode = !airplaneMode;
        rpc("system.toggle_airplane", {}, function(r) {
            if (r && r.airplane !== undefined) airplaneMode = !!r.airplane;
            refreshDisplayStatus();
        });
    }
    function toggleDnd() {
        dndActive = !dndActive;
        rpc("system.toggle_dnd", {}, function(r) { if (r && r.dnd !== undefined) dndActive = !!r.dnd; });
    }

    function toggleWifi() {
        const next = !wifiEnabled;
        wifiEnabled = next;
        rpc("wifi.toggle", { enabled: next }, function() {
            refreshDisplayStatus();
            wifiReloadAfterToggle.restart();
        });
    }
    function refreshWifiList(rescan) {
        wifiBusy = true;
        rpc("wifi.list", { rescan: !!rescan }, function(r) {
            wifiBusy = false;
            if (r) { wifiAvailable = !!r.available; wifiEnabled = !!r.enabled; wifiNetworks = r.networks || []; }
        });
    }
    function connectWifi(ssid, password) {
        wifiBusy = true;
        showToast(qsTr("Connecting to %1…").arg(ssid));
        rpc("wifi.connect", { ssid: ssid, password: password || "" }, function(r) {
            wifiBusy = false;
            if (r && r.networks) wifiNetworks = r.networks;
            refreshDisplayStatus();
        });
    }
    function disconnectWifi(ssid) {
        wifiBusy = true;
        rpc("wifi.disconnect", { ssid: ssid }, function(r) {
            wifiBusy = false;
            if (r && r.networks) wifiNetworks = r.networks;
            refreshDisplayStatus();
            refreshWifiDetails();
        });
    }
    function refreshWifiDetails() {
        rpc("wifi.details", {}, function(d) {
            if (!d) return;
            wifiDetails = d;
            const rx = wifiRxHistory.slice(1);
            rx.push(Number(d.rxBps) || 0);
            wifiRxHistory = rx;
            const tx = wifiTxHistory.slice(1);
            tx.push(Number(d.txBps) || 0);
            wifiTxHistory = tx;
        });
    }
    function loadWifiQr() {
        rpc("wifi.qr", {}, function(q) {
            if (q) wifiQrData = q;
        });
    }
    function toggleHotspot() {
        wifiBusy = true;
        rpc("wifi.hotspot", {}, function(r) {
            wifiBusy = false;
            if (r && r.ok) {
                showToast(r.details && r.details.hotspotActive ? qsTr("Hotspot started") : qsTr("Hotspot updated"));
            } else {
                showToast(qsTr("Hotspot unavailable"));
            }
            refreshDisplayStatus();
            refreshWifiDetails();
        });
    }
    function refreshAudioMixer() {
        rpc("audio.mixer", {}, function(m) {
            if (m) audioMixer = m;
        });
    }
    function setDefaultAudioSink(name) {
        rpc("audio.set_default_sink", { name: name }, function(r) {
            if (r && r.mixer) audioMixer = r.mixer;
            if (r && r.info) audioInfo = r.info;
        });
    }
    function setDefaultAudioSource(name) {
        rpc("audio.set_default_source", { name: name }, function(r) {
            if (r && r.mixer) audioMixer = r.mixer;
        });
    }
    function setSourceVolume(pct) {
        rpc("audio.set_source_volume", { percent: Math.max(0, Math.min(100, Math.round(pct))) }, null);
    }
    function setStreamVolume(streamId, pct) {
        rpc("audio.set_stream_volume", { streamId: streamId, percent: Math.max(0, Math.min(100, Math.round(pct))) }, null);
    }
    function toggleStreamMute(streamId) {
        rpc("audio.toggle_stream_mute", { streamId: streamId }, function(r) {
            if (r && r.mixer) audioMixer = r.mixer;
        });
    }

    function toggleBluetooth() {
        const next = !btPowered;
        btPowered = next;
        rpc("bt.toggle", { powered: next }, function() {
            refreshDisplayStatus();
            btReloadAfterToggle.restart();
        });
    }
    function refreshBtList() {
        btBusy = true;
        rpc("bt.list", {}, function(r) {
            btBusy = false;
            if (r) { btAvailable = !!r.available; btPowered = !!r.powered; btPairedDevices = r.devices || []; }
        });
    }
    function toggleBtDevice(mac, connect) {
        btConnectingMac = mac;
        rpc("bt.toggle_device", { mac: mac, connect: !!connect }, function(r) {
            btConnectingMac = "";
            if (r && r.devices) btPairedDevices = r.devices;
            refreshDisplayStatus();
            refreshAudioInfo();
        });
    }
    function scanBluetooth() {
        btBusy = true;
        rpc("bt.scan", {}, function(r) { btBusy = false; if (r && r.devices) btPairedDevices = r.devices; });
    }

    function refreshAudioInfo() {
        rpc("audio.info", {}, function(info) {
            if (info && !info.error) {
                audioInfo = info;
                if (lastObservedVolume < 0 && info.volume !== undefined) {
                    lastObservedVolume = Number(info.volume);
                    lastObservedMuted = !!info.muted;
                }
                if (info.micMuted !== undefined) micMuted = !!info.micMuted;
            }
        });
    }
    function setVolumePercent(pct) {
        const clamped = Math.max(0, Math.min(100, Math.round(pct)));
        const copy = Object.assign({}, audioInfo);
        copy.volume = clamped;
        copy.muted = false;
        audioInfo = copy;
        rpc("audio.set_volume", { percent: clamped }, null);
    }
    function toggleVolumeMute() { rpc("audio.toggle_mute", {}, function(info) { if (info) audioInfo = info; }); }
    function cycleAudioSink() { rpc("audio.cycle_sink", {}, function(info) { if (info) audioInfo = info; }); }
    function setAudioCodec(cardName, profileId, codecKey) {
        rpc("audio.set_codec", { cardName: cardName || "", profileId: profileId || "", codecKey: codecKey || "" }, function(info) {
            if (info && !info.error) {
                audioInfo = info;
                if (info.switched === false) {
                    const req = info.requestedCodec || profileId;
                    const cur = info.activeCodec || "";
                    showToast(cur ? (req + " ✕ → " + cur) : (req + " ✕"));
                } else {
                    showToast(qsTr("Codec: %1").arg(info.activeCodec || profileId));
                }
            }
        });
    }
    function setLdacQuality(quality) {
        const q = String(quality || "auto").toLowerCase();
        const label = q === "hq" ? "990k (HQ)" : (q === "sq" ? "660k (SQ)" : qsTr("Auto"));
        showToast(qsTr("LDAC: %1…").arg(label));
        rpc("audio.set_ldac_quality", { quality: q, cardName: (audioInfo && audioInfo.cardName) ? audioInfo.cardName : "" }, function(info) {
            if (info && !info.error && info.ok) {
                audioInfo = info;
                showToast(qsTr("LDAC: %1").arg(label));
            } else {
                showToast(qsTr("LDAC update failed"));
            }
        });
    }
    function setAudioRate(rateHz) {
        rpc("audio.set_rate", { rateHz: rateHz }, function(info) {
            if (info && !info.error) {
                audioInfo = info;
                const lbl = rateHz === 0 ? qsTr("Auto") : qsTr("%1 kHz").arg(Math.round(rateHz / 100) / 10);
                showToast(qsTr("Sample rate: %1").arg(lbl));
            }
        });
    }

    function applyMediaState(m, fromControlAction) {
        if (!m) return;
        const nowMs = Date.now();
        hasPlayer = !!m.hasPlayer;
        if (fromControlAction || nowMs >= mediaActionLockUntilMs)
            isPlaying = !!m.isPlaying;
        mediaTitle = m.title || "";
        mediaArtist = m.artist || "";
        mediaAlbum = m.album || "";
        mediaArtUrl = m.artUrl || "";
        mediaArtAccent = m.artAccent || "";
        mediaArtSurface = m.artSurface || "";
        mediaArtSurfaceAlt = m.artSurfaceAlt || "";
        mediaIdentity = m.identity || "";
        const rawLen = Number(m.lengthUs) || 0;
        mediaBogusLength = !!m.bogusLength || rawLen > 43200000000 || rawLen < 0;
        mediaLength = mediaBogusLength ? 0 : rawLen;
        const rawPos = Number(m.positionUs) || 0;
        mediaPosition = (rawPos > 0 && rawPos <= 43200000000) ? rawPos : 0;
        if (mseTrackOffsetUs > 0 && mediaPosition < mseTrackOffsetUs)
            mseTrackOffsetUs = 0;
        lastAnchorPosUs = mediaPosition;
        lastAnchorWallMs = Date.now();
        mediaPlayers = m.players || [];
        activeMediaPlayerId = m.activePlayerId || "";

        const tk = mediaTitle + "|" + mediaArtist;
        if (mediaTitle && tk !== lastMediaTrackKey) {
            const hadPrev = lastMediaTrackKey.length > 0;
            lastMediaTrackKey = tk;
            lookedUpDurationUs = 0;
            const idLow = mediaIdentity.toLowerCase();
            const isBrowser = idLow.indexOf("brave") !== -1 || idLow.indexOf("chrom") !== -1 || idLow.indexOf("edge") !== -1;
            if (isBrowser && (mediaBogusLength || mediaLength > 450000000 || (hadPrev && mediaPosition > 8000000))) {
                mseModeActive = true;
                mseTrackOffsetUs = (hadPrev && mediaPosition > 8000000) ? mediaPosition : 0;
                localTrackElapsedUs = 0;
            } else {
                mseModeActive = false;
                mseTrackOffsetUs = 0;
                localTrackElapsedUs = 0;
            }
            if (onlineTrackDurationEnabled && (mediaBogusLength || mediaLength <= 0 || mediaLength > 450000000)) {
                rpc("lyrics.track_duration", { title: mediaTitle, artist: mediaArtist }, function(r) {
                    if (r && r.durationUs > 10000000) lookedUpDurationUs = Number(r.durationUs);
                });
            }
            if (onlineLyricsEnabled || demoMode) fetchLyricsForCurrentTrack(false);
        }
    }

    function refreshMediaState() { rpc("media.state", {}, function(m) { applyMediaState(m, false); }); }
    function selectMediaPlayer(pid) { rpc("media.select_player", { playerId: pid }, function(m) { applyMediaState(m, true); }); }
    function mediaPlayPause() {
        isPlaying = !isPlaying;
        mediaActionLockUntilMs = Date.now() + 650;
        rpc("media.control", { action: "play_pause" }, function(m) { applyMediaState(m, true); });
    }
    function mediaNext() {
        mediaActionLockUntilMs = Date.now() + 500;
        rpc("media.control", { action: "next" }, function(m) { applyMediaState(m, true); });
    }
    function mediaPrevious() {
        mediaActionLockUntilMs = Date.now() + 500;
        rpc("media.control", { action: "previous" }, function(m) { applyMediaState(m, true); });
    }
    function mediaSeekFraction(f) {
        if (effectiveMediaLength <= 0) return;
        const targetUs = Math.round(effectiveMediaLength * Math.max(0, Math.min(1, f)));
        mediaPosition = targetUs;
        lastAnchorPosUs = targetUs;
        lastAnchorWallMs = Date.now();
        rpc("media.control", { action: "seek_us", value: targetUs }, applyMediaState);
    }
    function mediaSeekTimeMs(ms) {
        const targetUs = Math.max(0, Math.round(Number(ms) * 1000));
        mediaPosition = targetUs;
        lastAnchorPosUs = targetUs;
        lastAnchorWallMs = Date.now();
        rpc("media.control", { action: "seek_us", value: targetUs }, applyMediaState);
    }

    function fetchLyricsForCurrentTrack(force) {
        if (!mediaTitle || (!onlineLyricsEnabled && !demoMode)) return;
        const key = mediaTitle.trim().toLowerCase() + "|" + mediaArtist.trim().toLowerCase();
        if (!force && key === lyricsTrackKey && (lyricsFound || lyricsLoading)) return;
        lyricsTrackKey = key;
        lyricsLoading = true;
        lyricsFound = false;
        lyricsLines = [];
        lyricsTranslations = [];
        lyricsAlreadyTargetLang = false;
        const durSec = effectiveMediaLength > 10000000 ? Math.round(effectiveMediaLength / 1000000) : 0;
        rpc("lyrics.get", { title: mediaTitle, artist: mediaArtist, album: mediaAlbum, durationSec: durSec }, function(r) {
            if (lyricsTrackKey !== key) return;
            lyricsLoading = false;
            if (!r || !r.found) return;
            lyricsFound = true;
            lyricsSynced = !!r.synced;
            lyricsInstrumental = !!r.instrumental;
            lyricsLines = r.lines || [];
            lyricsOffsetMs = Number(r.offsetMs) || 0;
            const srcLang = String(r.srcLang || "").toLowerCase();
            lyricsAlreadyTargetLang = (srcLang.length > 0 && srcLang === lyricsTargetLang);
            if (r.durationUs && Number(r.durationUs) > 10000000 && lookedUpDurationUs <= 0)
                lookedUpDurationUs = Number(r.durationUs);
            if (lyricsTranslateEnabled && (onlineLyricsTranslationEnabled || demoMode) && !lyricsInstrumental && !lyricsAlreadyTargetLang)
                translateCurrentLyrics();
        });
    }
    function translateCurrentLyrics() {
        if (!lyricsFound || lyricsInstrumental)
            return;
        const key = lyricsTrackKey;
        lyricsTranslating = true;
        rpc("lyrics.translate", { title: mediaTitle, artist: mediaArtist, targetLang: lyricsTargetLang }, function(r) {
            if (lyricsTrackKey !== key)
                return;
            lyricsTranslating = false;
            if (r && r.ok) {
                lyricsAlreadyTargetLang = !!r.alreadyTargetLang;
                lyricsTranslations = r.translatedLines || [];
                if (lyricsAlreadyTargetLang)
                    showToast(qsTr("Already in %1").arg(lyricsTargetLang.toUpperCase()));
            } else {
                lyricsTranslateEnabled = false;
                showToast(qsTr("Translation unavailable"));
            }
        });
    }
    function toggleLyricsTranslation() {
        if (!lyricsTranslateEnabled && !onlineLyricsTranslationEnabled && !demoMode) {
            lyricsTranslateEnabled = true;
            enableOnlineFeature("lyrics_translation_enabled");
            return;
        }
        lyricsTranslateEnabled = !lyricsTranslateEnabled;
        if (lyricsTranslateEnabled && (onlineLyricsTranslationEnabled || demoMode) && lyricsFound && lyricsTranslations.length === 0)
            translateCurrentLyrics();
    }
    function translateClipboardText(rawText) {
        const txt = String(rawText || "");
        if (!txt)
            return;
        const existing = clipboardTranslations || ({});
        if (existing[txt] !== undefined) {
            const next = Object.assign({}, existing);
            delete next[txt];
            clipboardTranslations = next;
            return;
        }
        function runTranslate() {
            clipboardTranslatingKey = txt;
            rpc("translate.text", { text: txt, targetLang: lyricsTargetLang }, function(r) {
                clipboardTranslatingKey = "";
                if (r && r.ok && r.translatedText) {
                    if (r.alreadyTargetLang) {
                        showToast(qsTr("Already in %1").arg(lyricsTargetLang.toUpperCase()));
                        return;
                    }
                    const next = Object.assign({}, clipboardTranslations || ({}));
                    next[txt] = r.translatedText;
                    clipboardTranslations = next;
                } else {
                    showToast(qsTr("Translation unavailable"));
                }
            });
        }
        if (!onlineLyricsTranslationEnabled && !demoMode) {
            rpc("config.enable_online", { key: "lyrics_translation_enabled" }, function(r) {
                if (r && r.ok) {
                    onlineLyricsTranslationEnabled = true;
                    runTranslate();
                }
            });
            return;
        }
        runTranslate();
    }
    function adjustLyricsOffset(deltaMs) {
        lyricsOffsetMs = Math.max(-15000, Math.min(15000, lyricsOffsetMs + deltaMs));
        rpc("lyrics.set_offset", { title: mediaTitle, artist: mediaArtist, offsetMs: lyricsOffsetMs }, null);
    }
    function resetLyricsOffset() {
        lyricsOffsetMs = 0;
        rpc("lyrics.set_offset", { title: mediaTitle, artist: mediaArtist, offsetMs: 0 }, null);
    }

    function enableOnlineFeature(key) {
        rpc("config.enable_online", { key: key }, function(r) {
            if (r && r.ok) {
                if (key === "weather_enabled") { onlineWeatherEnabled = true; refreshWeather(true); }
                else if (key === "lyrics_enabled") { onlineLyricsEnabled = true; fetchLyricsForCurrentTrack(true); }
                else if (key === "lyrics_translation_enabled") { onlineLyricsTranslationEnabled = true; translateCurrentLyrics(); }
            }
        });
    }

    function refreshTelemetry() {
        rpc("telemetry.get", { includeGpu: true }, function(t) {
            if (!t || t.error) return;
            telemetryData = t;
            function pushHist(arr, v) { const c = arr.slice(1); c.push(Number(v) || 0); return c; }
            cpuHistory = pushHist(cpuHistory, t.cpu);
            ramHistory = pushHist(ramHistory, t.ram);
            gpuHistory = pushHist(gpuHistory, t.gpu);
            npuHistory = pushHist(npuHistory, t.npu || 0);
            diskHistory = pushHist(diskHistory, t.diskMbs);
            netHistory = pushHist(netHistory, t.netMbs);
        });
    }
    function killProcess(pid) { rpc("proc.kill", { pid: pid }, function() { refreshTelemetry(); }); }
    function refreshDrives() { rpc("drives.list", {}, function(d) { if (d && d.drives) drivesList = d.drives; }); }
    function refreshWeather(force) { rpc("weather.get", { force: !!force }, function(w) { if (w) weatherData = w; }); }
    function useAutoWeatherLocation() { rpc("weather.auto_location", {}, function(w) { if (w) weatherData = w; }); }
    function searchWeatherCities(q) { rpc("weather.search_cities", { query: q, lang: lyricsTargetLang }, function(r) { if (r && r.cities) citySearchResults = r.cities; }); }
    function selectWeatherCity(name, lat, lon) { rpc("weather.select_city", { name: name, lat: lat, lon: lon }, function(w) { if (w) weatherData = w; }); }
    function removeWeatherCity(name) {
        rpc("weather.remove_city", { name: name }, function(r) {
            if (r && r.savedCities) { const copy = Object.assign({}, weatherData); copy.savedCities = r.savedCities; weatherData = copy; }
        });
    }

    function runSearch(q) { rpc("search.query", { query: q || "" }, function(r) { if (r && r.items) searchResults = r.items; }); }
    function launchSearchResult(item) {
        if (!item) return;
        closePanel();
        rpc("search.launch", { type: item.type, target: item.target, name: item.name || "", icon: item.icon || "" }, null);
    }
    function openSearchResultFolder(item) {
        if (!item || !item.target) return;
        const p = String(item.target);
        const slash = p.lastIndexOf("/");
        if (slash > 0) {
            closePanel();
            openPath(p.substring(0, slash));
        }
    }

    function refreshClipboard() {
        rpc("clipboard.list", {}, function(c) {
            if (!c) return;
            supportsClipboard = !!c.available;
            clipboardPaused = !!c.paused;
            clipboardItems = c.items || [];
        });
    }
    function copyToClipboard(txt) { rpc("clipboard.copy", { text: txt }, null); }
    function clearClipboard() { rpc("clipboard.clear", {}, function() { clipboardItems = []; }); }
    function pinClipboard(txt) { rpc("clipboard.pin", { text: txt }, function() { refreshClipboard(); }); }
    function deleteClipboardItem(txt) { rpc("clipboard.delete", { text: txt }, function() { refreshClipboard(); }); }
    function toggleClipboardPaused() { rpc("clipboard.toggle_pause", {}, function(r) { if (r) clipboardPaused = !!r.paused; }); }

    function applyNotifications(n) {
        if (!n) return;
        notificationsDaemonActive = !!n.daemonActive;
        notificationsOwner = n.owner || "";
        notificationList = n.items || [];
    }
    function refreshNotifications() { rpc("notifications.list", {}, applyNotifications); }
    function dismissNotification(id) { rpc("notifications.dismiss", { id: id }, applyNotifications); }
    function clearAllNotifications() { rpc("notifications.clear", {}, applyNotifications); }

    function refreshLocalState() {
        rpc("state.get", {}, function(s) {
            if (!s) return;
            notes = s.notes || [];
            reminders = s.reminders || [];
            tasks = s.tasks || [];
            shelfFiles = s.shelf || [];
            lastPlayed = s.lastPlayed || null;
        });
    }
    function saveNote(id, title, body) { rpc("state.save_note", { id: id, title: title, body: body }, function(r) { if (r && r.notes) notes = r.notes; }); }
    function deleteNote(id) { rpc("state.delete_note", { id: id }, function(r) { if (r && r.notes) notes = r.notes; }); }
    function addReminder(dateStr, timeStr, text) { rpc("state.add_reminder", { date: dateStr, time: timeStr, text: text }, function(r) { if (r && r.reminders) reminders = r.reminders; }); }
    function deleteReminder(id) { rpc("state.delete_reminder", { id: id }, function(r) { if (r && r.reminders) reminders = r.reminders; }); }
    function addTask(text, due) { rpc("state.add_task", { text: text, due: due || "" }, function(r) { if (r && r.tasks) tasks = r.tasks; }); }
    function toggleTask(id) { rpc("state.toggle_task", { id: id }, function(r) { if (r && r.tasks) tasks = r.tasks; }); }
    function deleteTask(id) { rpc("state.delete_task", { id: id }, function(r) { if (r && r.tasks) tasks = r.tasks; }); }
    function addShelfFile(url) { rpc("state.add_shelf", { url: url }, function(r) { if (r && r.shelf) shelfFiles = r.shelf; }); }
    function removeShelfFile(path) { rpc("state.remove_shelf", { path: path }, function(r) { if (r && r.shelf) shelfFiles = r.shelf; }); }
    function clearShelf() { rpc("state.clear_shelf", {}, function() { shelfFiles = []; }); }

    function refreshScreenTime(rangeMode) {
        rpc("screentime.get", { range: rangeMode || "today" }, function(r) { if (r) screenTimeData = r; });
    }
    function clearScreenTime() {
        rpc("screentime.clear", {}, function(r) { if (r) screenTimeData = r; });
    }
    function refreshRecentScreenshots() {
        rpc("tools.recent_screenshots", {}, function(r) { if (r && r.items) recentScreenshots = r.items; });
    }
    function convertFile(pathOrUrl, fmt) {
        converterStatus = qsTr("Converting…");
        rpc("tools.convert_file", { path: pathOrUrl, format: fmt }, function(r) {
            if (r && r.ok)
                converterStatus = qsTr("Saved: %1").arg(r.outputName || fmt);
            else
                converterStatus = qsTr("Conversion failed (%1)").arg((r && r.error) ? r.error : "error");
        });
    }
    function pickAndConvertFile(fmt) {
        converterStatus = qsTr("Select a file…");
        rpc("tools.pick_and_convert", { format: fmt }, function(r) {
            if (r && r.ok)
                converterStatus = qsTr("Saved: %1").arg(r.outputName || fmt);
            else if (r && r.cancelled)
                converterStatus = "";
            else
                converterStatus = qsTr("Conversion failed (%1)").arg((r && r.error) ? r.error : "error");
        });
    }

    function startTimerMinutes(mins) { timerRemainingSec = mins * 60; timerRunning = true; }
    function takeScreenshot(mode, delay) { rpc("screenshot.capture", { mode: mode, delay: delay }, null); }
    function openPath(path) { rpc("tools.open_path", { path: path }, null); }
    function openUrl(url) { rpc("tools.open_url", { url: url }, null); }
    function openSystemTool(action) { rpc("tools.run", { action: action }, null); }

    // -------------------------------------------------------------------------
    // Timers (dGPU-safe: telemetryTimer runs ONLY when TaskMgrTab is visible!)
    // -------------------------------------------------------------------------
    Timer {
        interval: 1000
        running: root.dialogVisible || root.showIdlePill || root.timerRunning
        repeat: true
        onTriggered: {
            root.updateClock();
            // Check due natural-language reminders once per second
            const now = new Date();
            const y = now.getFullYear();
            const mo = now.getMonth() + 1;
            const dy = now.getDate();
            const todayIso = "%1-%2-%3".arg(y).arg(mo < 10 ? "0" + mo : "" + mo).arg(dy < 10 ? "0" + dy : "" + dy);
            const hm = "%1:%2".arg(now.getHours() < 10 ? "0" + now.getHours() : "" + now.getHours())
                               .arg(now.getMinutes() < 10 ? "0" + now.getMinutes() : "" + now.getMinutes());
            const rems = root.reminders || [];
            for (let i = 0; i < rems.length; ++i) {
                const r = rems[i];
                if (!r.fired && r.date === todayIso && r.time === hm) {
                    r.fired = true;
                    root.rpc("state.mark_reminder_fired", { id: r.id }, null);
                    root.triggerReminderAlert(r.text, r.time);
                }
            }
            if (root.dialogVisible && root.activeTab === "music" && root.isPlaying && !lyricsSyncTimer.running)
                root.mediaPosition += 1000000;
            if (root.timerRunning && root.timerRemainingSec > 0) {
                root.timerRemainingSec--;
                if (root.timerRemainingSec === 0) {
                    root.timerRunning = false;
                    root.showToast(qsTr("Timer finished!"));
                    root.sendDesktopNotification(qsTr("Timer finished!"), qsTr("Your countdown timer has completed."));
                }
            }
            // Live active call duration tick
            if (root.privacyState && root.privacyState.inCall) {
                const ps = Object.assign({}, root.privacyState);
                ps.callDurationSec = (Number(ps.callDurationSec) || 0) + 1;
                root.privacyState = ps;
            }
            // Call-aware 20-20-20 Eye Break timer (pauses automatically in calls & fullscreen media)
            if (root.eyeBreakBannerActive) {
                if (root.eyeBreakCountdownSec > 1) {
                    root.eyeBreakCountdownSec--;
                } else {
                    root.eyeBreakBannerActive = false;
                    root.eyeBreakCountdownSec = 20;
                    root.eyeBreakElapsedSec = 0;
                    root.showToast(qsTr("Eye break complete"));
                }
            } else if (root.eyeBreakEnabled && !root.activeWindowFullscreen && !(root.privacyState && root.privacyState.inCall)) {
                root.eyeBreakElapsedSec++;
                if (root.eyeBreakElapsedSec >= Math.max(5, root.eyeBreakIntervalMin) * 60) {
                    root.eyeBreakElapsedSec = 0;
                    root.eyeBreakCountdownSec = 20;
                    root.eyeBreakBannerActive = true;
                }
            }
        }
    }

    // Smooth 150ms live lyrics & seek position synchronizer when MusicTab is visible and playing
    Timer {
        id: lyricsSyncTimer
        interval: 150
        running: root.dialogVisible && root.activeTab === "music" && root.isPlaying
        repeat: true
        onTriggered: {
            if (root.lastAnchorWallMs > 0) {
                const est = root.lastAnchorPosUs + (Date.now() - root.lastAnchorWallMs) * 1000;
                root.mediaPosition = (root.effectiveMediaLength > 0 && root.mseTrackOffsetUs === 0)
                    ? Math.min(root.effectiveMediaLength, est)
                    : est;
            } else {
                root.mediaPosition += 150000;
            }
        }
    }

    // Lightweight periodic display/status sync for top Dynamic Island status strip (zero dGPU wake)
    Timer {
        id: statusSyncTimer
        interval: 10000
        running: root.showIdlePill && !root.dialogVisible
        repeat: true
        onTriggered: {
            root.refreshDisplayStatus();
            root.refreshAudioInfo();
        }
    }

    // Lightweight MPRIS2 poller so playing/paused music stays synced in the top Dynamic Island
    Timer {
        id: mediaPollTimer
        interval: 1800
        running: true
        repeat: true
        onTriggered: root.refreshMediaState()
    }

    onActiveChanged: {
        if (!active && panelOpen && !pinned && !quickDropOpen) {
            inputFocused = false;
            pointerInDialog = false;
            hoverCloseTimer.restart();
        }
    }

    Connections {
        target: (typeof waylandBridge !== "undefined") ? waylandBridge : null
        function onWindowPointerEntered(win) {
            if (win === root) {
                root.pointerInDialog = true;
                hoverCloseTimer.stop();
                openGraceTimer.stop();
            }
        }
        function onWindowPointerLeft(win) {
            if (win === root) {
                root.pointerInDialog = false;
                root.scheduleAutoClose();
            }
        }
    }

    Timer {
        id: hoverCloseTimer
        interval: 700
        repeat: false
        onTriggered: {
            if (root.panelOpen && !root.pinned && !root.pointerInDialog && !root.quickDropOpen)
                root.closePanel();
        }
    }

    Timer {
        id: openGraceTimer
        interval: 700
        repeat: false
        onTriggered: {
            if (root.panelOpen && !root.pinned && !root.pointerInDialog && !root.quickDropOpen)
                root.closePanel();
        }
    }

    Timer { id: wifiReloadAfterToggle; interval: 1100; repeat: false; onTriggered: root.refreshWifiList(false) }
    Timer { id: btReloadAfterToggle; interval: 1100; repeat: false; onTriggered: root.refreshBtList() }

    Timer {
        interval: 2000
        running: root.dialogVisible && root.activeTab === "taskmgr"
        repeat: true
        onTriggered: root.refreshTelemetry()
    }

    Timer {
        id: closeHideTimer
        interval: 210
        repeat: false
        onTriggered: { if (!root.panelOpen) root.dialogVisible = false; }
    }

    Timer {
        id: unloadTabsTimer
        interval: Math.min(8, Math.max(3, root.unloadTabsAfterSec)) * 1000
        repeat: false
        onTriggered: {
            if (!root.dialogVisible) {
                root.tabsLoaded = false;
                Qt.callLater(function() {
                    gc();
                    if (typeof backendBridge !== "undefined")
                        backendBridge.reclaimMemory(root);
                });
            }
        }
    }

    Timer { id: hudResetTimer; interval: 1800; repeat: false; onTriggered: root.pillHudActive = false }
    Timer { id: privacyPulseTimer; interval: 3200; repeat: false; onTriggered: root.privacyPulseActive = false }
    Timer { id: hwPopupTimer; interval: 4200; repeat: false; onTriggered: root.hwPopupActive = false }
    Timer { id: reminderBannerTimer; interval: 9000; repeat: false; onTriggered: root.reminderBannerActive = false }
    Timer { id: brightnessDragSettle; interval: 750; repeat: false; onTriggered: root.brightnessDragging = false }
    Timer { id: dodgeRestoreTimer; interval: 2800; repeat: false; onTriggered: root.pillDodged = false }
    Timer { id: recallGraceTimer; interval: 1100; repeat: false; onTriggered: { if (!root.pillHovered) root.pillEdgeRecalled = false; } }

    Component.onCompleted: updateClock()

    // -------------------------------------------------------------------------
    // MAIN DYNAMIC ISLAND CONCAVE GLASS NOTCH
    // -------------------------------------------------------------------------
    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: {
            if (root.keyWipeOpen)
                return;
            if (root.mirrorPrompterOpen)
                root.closeMirrorPrompter();
            else if (root.previewOpen)
                root.previewOpen = false;
            else if (root.settingsOpen)
                root.settingsOpen = false;
            else if (root.quickDropOpen)
                root.quickDropOpen = false;
            else
                root.closePanel();
        }

        Item {
            anchors.fill: parent
            opacity: root.panelOpen ? 1.0 : 0.0
            scale: root.panelOpen ? 1.0 : 0.93
            transformOrigin: Item.Top

            // Non-stealing pointer tracker for smooth mouse-leave auto-close when unpinned
            HoverHandler {
                onHoveredChanged: {
                    root.pointerInDialog = hovered;
                    if (hovered) {
                        hoverCloseTimer.stop();
                        openGraceTimer.stop();
                    } else {
                        root.scheduleAutoClose();
                    }
                }
            }

            // Asymmetric Apple spring physics: gentle overshoot on open, critically damped zero-bounce on close
            Behavior on opacity { NumberAnimation { duration: root.panelOpen ? 170 : 140; easing.type: Easing.OutCubic } }
            Behavior on scale {
                NumberAnimation {
                    duration: root.panelOpen ? 260 : 175
                    easing.type: root.panelOpen ? Easing.OutBack : Easing.OutCubic
                    easing.overshoot: 0.55
                }
            }

            NotchBackground {
                anchors.fill: parent
                shoulderRadius: root.notchShoulder
                bottomRadius: 28
                surfaceOpacity: Math.max(0.95, root.panelOpacity)
                topFlush: true
                nativeBlurActive: false
                surfaceColor: root.activeIslandSurface
                surfaceAltColor: root.activeIslandSurfaceAlt
                accentRimColor: root.activeIslandRim
                ambientGlowColor: (root.activeTab === "music" && root.hasPlayer) ? root.activeMusicAccent : "transparent"
                ambientGlowOpacity: (root.activeTab === "music" && root.hasPlayer) ? 0.16 : 0.0
                ambientCenterX: 0.18
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: root.notchShoulder + 20
                anchors.rightMargin: root.notchShoulder + 20
                anchors.topMargin: 12
                anchors.bottomMargin: 16
                spacing: 12

                // Top Header: Clean Centered 14-Module Icon Strip + Active Dot + Vibrant Accent Pin/Dock Circle
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.preferredHeight: 38
                    spacing: 6

                    Item { Layout.fillWidth: true }

                    Row {
                        id: navRow
                        spacing: 6

                        Repeater {
                            model: root.tabsModel

                            delegate: Item {
                                id: tabBtn
                                required property var modelData
                                readonly property bool isActive: root.activeTab === modelData.key
                                width: 38
                                height: 36

                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.top: parent.top
                                    width: 34
                                    height: 30
                                    radius: 10
                                    color: tabBtn.isActive ? "#2effffff" : (tabArea.containsMouse ? "#1affffff" : "transparent")
                                    Behavior on color { ColorAnimation { duration: 140 } }
                                }

                                ReyIcon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.top: parent.top
                                    anchors.topMargin: 6
                                    width: 18
                                    height: 18
                                    name: tabBtn.modelData.icon
                                    color: tabBtn.isActive ? "#ffffff" : (tabArea.containsMouse ? Theme.textPrimary : "#d1d1d6")
                                    strokeWidth: 1.55
                                }

                                // Crisp active dot indicator beneath the active tab icon
                                Rectangle {
                                    visible: tabBtn.isActive
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    width: 4
                                    height: 4
                                    radius: 2
                                    color: "#ffffff"
                                }

                                // Unread notifications badge
                                Rectangle {
                                    visible: tabBtn.modelData.key === "notifications" && (root.notificationList || []).length > 0
                                    width: 6
                                    height: 6
                                    radius: 3
                                    color: Theme.danger
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.topMargin: 3
                                    anchors.rightMargin: 5
                                }

                                MouseArea {
                                    id: tabArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.selectTab(tabBtn.modelData.key)
                                }
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Vibrant Accent Circular Pin / Collapse Dock Button (right corner)
                    Rectangle {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 16
                        color: root.pinned ? Theme.accent : (pinArea.containsMouse ? Theme.accent : Theme.withAlpha(Theme.accent, 0.88))

                        ReyIcon {
                            anchors.centerIn: parent
                            width: 16
                            height: 16
                            name: root.pinned ? "pin" : "dock"
                            color: "#0b0e12"
                            strokeWidth: 1.9
                        }

                        MouseArea {
                            id: pinArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.pinned = !root.pinned
                        }
                    }
                }

                // Active Tab Content OR Contextual Overlays (Quick Drop / Quick Preview / In-App Settings)
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Loader {
                        id: tabLoader
                        anchors.fill: parent
                        visible: !root.quickDropOpen && !root.settingsOpen && !root.previewOpen && !root.mirrorPrompterOpen && !root.keyWipeOpen
                        active: root.tabsLoaded

                        function loadCurrentTab() {
                            if (!root.tabsLoaded) {
                                setSource("");
                                return;
                            }
                            setSource(root.activeTabSource, { app: root });
                        }

                        onActiveChanged: loadCurrentTab()
                        Connections {
                            target: root
                            function onActiveTabSourceChanged() {
                                if (root.tabsLoaded)
                                    tabLoader.loadCurrentTab();
                            }
                        }
                        onLoaded: {
                            if (item && root.activeTab === "search" && item.focusInput)
                                Qt.callLater(item.focusInput);
                        }
                    }

                    // 3-Zone Quick Drop Overlay (Shelf | LAN Beam to Phone | Offline Converter)
                    RowLayout {
                        visible: root.quickDropOpen
                        anchors.fill: parent
                        spacing: 12

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 20
                            color: dropShelfZone.containsDrag ? Theme.accentSoft : "#18ffffff"
                            border.color: dropShelfZone.containsDrag ? Theme.accent : "#28ffffff"
                            border.width: dropShelfZone.containsDrag ? 2 : 1

                            DropArea {
                                id: dropShelfZone
                                anchors.fill: parent
                                onDropped: (drop) => {
                                    if (drop.hasUrls) {
                                        for (let i = 0; i < drop.urls.length; ++i)
                                            root.addShelfFile(drop.urls[i].toString());
                                    }
                                    root.quickDropOpen = false;
                                    root.selectTab("shelf");
                                }
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 8
                                ReyIcon { Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: 30; Layout.preferredHeight: 30; name: "shelf"; color: Theme.accent }
                                Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Drop to Shelf"); color: "#ffffff"; font.pixelSize: 14; font.weight: Font.Bold }
                                Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Hold files here to drag into another folder"); color: Theme.textSecondary; font.pixelSize: 10 }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 20
                            color: dropBeamZone.containsDrag ? Theme.accentSoft : "#18ffffff"
                            border.color: dropBeamZone.containsDrag ? Theme.success : "#28ffffff"
                            border.width: dropBeamZone.containsDrag ? 2 : 1

                            DropArea {
                                id: dropBeamZone
                                anchors.fill: parent
                                onDropped: (drop) => {
                                    if (drop.hasUrls && drop.urls.length > 0) {
                                        const u = drop.urls[0].toString();
                                        root.addShelfFile(u);
                                        root.shareFileViaLanBeam(u, function(r) {
                                            if (r && r.ok)
                                                root.showToast(qsTr("Beam ready: %1").arg(r.name));
                                        });
                                    }
                                    root.quickDropOpen = false;
                                    root.selectTab("shelf");
                                }
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 8
                                ReyIcon { Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: 30; Layout.preferredHeight: 30; name: "wifi"; color: Theme.success }
                                Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("LAN Beam"); color: "#ffffff"; font.pixelSize: 14; font.weight: Font.Bold }
                                Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Share over local Wi-Fi QR (zero cloud)"); color: Theme.textSecondary; font.pixelSize: 10 }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 20
                            color: dropConvZone.containsDrag ? Theme.accentSoft : "#18ffffff"
                            border.color: dropConvZone.containsDrag ? Theme.accent : "#28ffffff"
                            border.width: dropConvZone.containsDrag ? 2 : 1

                            DropArea {
                                id: dropConvZone
                                anchors.fill: parent
                                onDropped: (drop) => {
                                    if (drop.hasUrls && drop.urls.length > 0)
                                        root.convertFile(drop.urls[0].toString(), "webp");
                                    root.quickDropOpen = false;
                                    root.selectTab("tools");
                                }
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 8
                                ReyIcon { Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: 30; Layout.preferredHeight: 30; name: "download"; color: Theme.accentCyan }
                                Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Convert File"); color: "#ffffff"; font.pixelSize: 14; font.weight: Font.Bold }
                                Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Instant offline local conversion (WebP / PNG / MP3)"); color: Theme.textSecondary; font.pixelSize: 10 }
                            }
                        }
                    }

                    // Lazy-Loaded Under-Camera Mirror & Mini Teleprompter Overlay
                    Loader {
                        anchors.fill: parent
                        active: root.mirrorPrompterOpen
                        onActiveChanged: {
                            if (active)
                                setSource("components/MirrorPrompterOverlay.qml", { app: root });
                            else
                                setSource("");
                        }
                    }

                    // Lazy-Loaded 30s KeyWipe Cleaning Lock Overlay
                    Loader {
                        anchors.fill: parent
                        active: root.keyWipeOpen
                        onActiveChanged: {
                            if (active)
                                setSource("components/KeyWipeOverlay.qml", { app: root });
                            else
                                setSource("");
                        }
                    }

                    // Lazy-Loaded In-App Settings Overlay
                    Loader {
                        anchors.fill: parent
                        active: root.settingsOpen
                        onActiveChanged: {
                            if (active)
                                setSource("components/SettingsOverlay.qml", { app: root });
                            else
                                setSource("");
                        }
                    }

                    // Lazy-Loaded Quick File Preview Overlay (Space / Quick Look)
                    Loader {
                        anchors.fill: parent
                        active: root.previewOpen
                        onActiveChanged: {
                            if (active)
                                setSource("components/QuickPreviewOverlay.qml", { app: root });
                            else
                                setSource("");
                        }
                    }
                }
            }
        }
    }
}
