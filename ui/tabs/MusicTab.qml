// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: musicTab

    required property var app

    function formatMicros(us) {
        const secs = Math.max(0, Math.floor((Number(us) || 0) / 1000000));
        const m = Math.floor(secs / 60);
        const s = secs % 60;
        return "%1:%2".arg(m).arg(s < 10 ? "0" + s : "" + s);
    }

    function formatKhz(hz) {
        const v = Number(hz) || 48000;
        if (v === 44100) return "44.1";
        if (v === 88200) return "88.2";
        if (v === 176400) return "176.4";
        return String(Math.round(v / 1000));
    }

    readonly property real progressFrac: {
        if (!app.hasPlayer || app.effectiveMediaLength <= 0)
            return 0;
        return Math.max(0, Math.min(1, app.effectiveMediaPosition / app.effectiveMediaLength));
    }

    readonly property var audio: app.audioInfo || ({})
    readonly property var codecsList: audio.codecs || []
    readonly property var ratesList: audio.rates || [48000]
    readonly property int forcedRate: Number(audio.forceRate) || 0
    readonly property int actualRate: Number(audio.actualRate) || 48000
    readonly property bool ldacActive: !!audio.ldacActive || String(audio.activeCodec || "").toUpperCase().indexOf("LDAC") !== -1
    readonly property string ldacQuality: String(audio.ldacQuality || "auto").toLowerCase()

    readonly property string currentLyricText: {
        if (app.lyricsLoading)
            return qsTr("Searching live lyrics…");
        if (app.lyricsInstrumental)
            return qsTr("♪ Instrumental");
        if (!app.lyricsFound || !app.lyricsLines || app.lyricsLines.length === 0)
            return "";
        if (app.lyricsSynced) {
            const idx = app.activeLyricIndex;
            if (idx >= 0 && idx < app.lyricsLines.length)
                return app.lyricsLines[idx].text || "";
            return "♪  " + (app.lyricsLines[0].text || "");
        }
        return app.lyricsLines[0].text || "";
    }

    readonly property string currentLyricTranslation: {
        if (!app.lyricsTranslateEnabled || app.lyricsAlreadyTargetLang || app.lyricsInstrumental)
            return "";
        if (app.lyricsTranslating)
            return qsTr("Translating lyrics…");
        if (!app.lyricsTranslations || app.lyricsTranslations.length === 0)
            return "";
        const idx = app.lyricsSynced ? app.activeLyricIndex : 0;
        if (idx >= 0 && idx < app.lyricsTranslations.length)
            return app.lyricsTranslations[idx] || "";
        return "";
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        // Multi-Source Switcher Bar (auto-hides when <= 1 player is active)
        RowLayout {
            visible: (musicTab.app.mediaPlayers || []).length > 1
            Layout.fillWidth: true
            Layout.preferredHeight: 24
            spacing: 6

            Text {
                text: qsTr("SOURCE")
                color: Theme.textMuted
                font.pixelSize: 9
                font.weight: Font.Bold
                font.letterSpacing: 0.6
            }

            Repeater {
                model: musicTab.app.mediaPlayers || []

                delegate: Rectangle {
                    id: srcPill
                    required property var modelData
                    readonly property bool isSel: musicTab.app.activeMediaPlayerId === modelData.id
                    readonly property bool isPly: !!modelData.isPlaying
                    readonly property string labelTxt: {
                        const nm = String(modelData.identity || qsTr("Player")).trim();
                        return nm.length > 16 ? nm.substring(0, 15) + "…" : nm;
                    }

                    Layout.preferredHeight: 22
                    Layout.preferredWidth: srcRow.implicitWidth + 14
                    radius: 11
                    color: isSel ? Theme.accent : (srcArea.containsMouse ? "#24ffffff" : "#14ffffff")
                    border.color: isSel ? Theme.accentCyan : (isPly ? Theme.withAlpha(Theme.success, 0.35) : Theme.cardBorder)
                    border.width: 1

                    RowLayout {
                        id: srcRow
                        anchors.centerIn: parent
                        spacing: 5

                        Rectangle {
                            visible: srcPill.isPly
                            Layout.preferredWidth: 5
                            Layout.preferredHeight: 5
                            radius: 2.5
                            color: srcPill.isSel ? "#0b0e12" : Theme.success
                        }

                        Text {
                            text: srcPill.labelTxt
                            color: srcPill.isSel ? "#0b0e12" : Theme.textPrimary
                            font.pixelSize: 10
                            font.weight: srcPill.isSel ? Font.Bold : Font.Medium
                        }
                    }

                    MouseArea {
                        id: srcArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: musicTab.app.selectMediaPlayer(srcPill.modelData.id)
                    }
                }
            }

            Item { Layout.fillWidth: true }
        }

        // MODE 0: VINYL IDLE TURNTABLE (matches reference screenshot 15 when no MPRIS2 player is active)
        Item {
            visible: !musicTab.app.hasPlayer && !musicTab.app.lyricsExpanded
            Layout.fillWidth: true
            Layout.fillHeight: true

            RowLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width - 28, 620)
                spacing: 28

                VinylDisc {
                    Layout.preferredWidth: 164
                    Layout.preferredHeight: 152
                    artUrl: (musicTab.app.lastPlayed && musicTab.app.lastPlayed.artUrl) ? musicTab.app.lastPlayed.artUrl : ""
                    accentColor: Theme.accent
                    spinning: false
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        text: qsTr("Nothing Playing")
                        color: "#ffffff"
                        font.pixelSize: 22
                        font.weight: Font.Bold
                        Layout.fillWidth: true
                    }

                    Text {
                        text: (musicTab.app.lastPlayed && musicTab.app.lastPlayed.title)
                            ? qsTr("Last played: %1").arg(
                                musicTab.app.lastPlayed.artist
                                    ? qsTr("%1 — %2").arg(musicTab.app.lastPlayed.title).arg(musicTab.app.lastPlayed.artist)
                                    : musicTab.app.lastPlayed.title)
                            : qsTr("Start playback in any MPRIS2 media player or browser")
                        color: Theme.textSecondary
                        font.pixelSize: 13
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    RowLayout {
                        Layout.topMargin: 4
                        spacing: 10

                        Rectangle {
                            Layout.preferredHeight: 36
                            Layout.preferredWidth: idleOutRow.implicitWidth + 24
                            radius: 18
                            color: idleOutArea.containsMouse ? "#2cffffff" : "#1cffffff"
                            border.color: "#24ffffff"
                            border.width: 1

                            RowLayout {
                                id: idleOutRow
                                anchors.centerIn: parent
                                spacing: 8
                                ReyIcon { Layout.preferredWidth: 15; Layout.preferredHeight: 15; name: "volume"; color: Theme.accent }
                                Text {
                                    text: musicTab.app.audioSinkName || qsTr("Audio Output")
                                    color: "#ffffff"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    Layout.maximumWidth: 170
                                }
                            }

                            MouseArea {
                                id: idleOutArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: musicTab.app.cycleAudioSink()
                            }
                        }

                        Rectangle {
                            Layout.preferredHeight: 36
                            Layout.preferredWidth: idleRefRow.implicitWidth + 24
                            radius: 18
                            color: idleRefArea.containsMouse ? "#2cffffff" : "#1cffffff"
                            border.color: "#24ffffff"
                            border.width: 1

                            RowLayout {
                                id: idleRefRow
                                anchors.centerIn: parent
                                spacing: 8
                                ReyIcon { Layout.preferredWidth: 15; Layout.preferredHeight: 15; name: "music"; color: Theme.accentCyan }
                                Text {
                                    text: qsTr("Refresh Players")
                                    color: "#ffffff"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                            }

                            MouseArea {
                                id: idleRefArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: musicTab.app.refreshMediaState()
                            }
                        }
                    }
                }
            }
        }

        // MODE 1: ACTIVE DYNAMIC ISLAND MEDIA PLAYER (matches reference screenshots 2 & 14)
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: musicTab.app.hasPlayer && !musicTab.app.lyricsExpanded
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 18

                // Clean Rounded Album Art (zero blue box/halo peeking behind) + Corner Adaptive Equalizer Badge
                Item {
                    Layout.preferredWidth: 108
                    Layout.preferredHeight: 108

                    RoundedArt {
                        anchors.centerIn: parent
                        width: 102
                        height: 102
                        source: musicTab.app.mediaArtUrl || ""
                        radius: 18
                        fallbackIcon: "music"
                        fallbackIconSize: 34
                        fallbackColor: musicTab.app.activeMusicAccent
                        borderWidth: 1
                        borderColor: "#24ffffff"
                    }

                    // Bottom-right adaptive accent equalizer badge
                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        width: 30
                        height: 30
                        radius: 10
                        color: musicTab.app.activeMusicAccent
                        border.color: "#0b0e12"
                        border.width: 2.5

                        Behavior on color { ColorAnimation { duration: 320 } }

                        EqualizerBars {
                            anchors.centerIn: parent
                            width: 15
                            height: 13
                            active: musicTab.app.isPlaying && musicTab.visible
                            barColor: "#0b0e12"
                            barCount: 3
                            barWidth: 3
                            barSpacing: 2.2
                        }
                    }
                }

                // Track Title, Adaptive Accent Artist, Source Badge & Quick Pills
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: musicTab.app.mediaTitle || qsTr("Nothing Playing")
                        color: "#ffffff"
                        font.pixelSize: 19
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: musicTab.app.mediaArtist || musicTab.app.mediaIdentity || ""
                        color: musicTab.app.activeMusicAccent
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        Behavior on color { ColorAnimation { duration: 320 } }
                    }

                    RowLayout {
                        Layout.topMargin: 2
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            visible: musicTab.app.mediaIdentity.length > 0
                            Layout.preferredHeight: 22
                            Layout.preferredWidth: idLbl.implicitWidth + 16
                            radius: 11
                            color: "#22ffffff"

                            Text {
                                id: idLbl
                                anchors.centerIn: parent
                                text: musicTab.app.mediaIdentity
                                color: "#e5e5ea"
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }
                        }

                        // Compact Signal Badge (PipeWire rate & Bluetooth codec)
                        Rectangle {
                            Layout.preferredHeight: 22
                            Layout.preferredWidth: Math.min(200, sigRow.implicitWidth + 14)
                            radius: 11
                            color: sigArea.containsMouse ? "#26ffffff" : "#16ffffff"
                            border.color: Theme.cardBorder
                            border.width: 1

                            RowLayout {
                                id: sigRow
                                anchors.centerIn: parent
                                spacing: 5

                                Rectangle {
                                    Layout.preferredWidth: 6
                                    Layout.preferredHeight: 6
                                    radius: 3
                                    color: musicTab.actualRate >= 96000
                                        || musicTab.ldacActive
                                        || (musicTab.audio.activeCodec || "").indexOf("HD") !== -1
                                        || (musicTab.audio.activeCodec || "").indexOf("Adap") !== -1
                                        || (musicTab.audio.activeCodec || "").indexOf("XQ") !== -1
                                        ? Theme.success : Theme.accent
                                }

                                Text {
                                    text: {
                                        const parts = [
                                            qsTr("%1 kHz").arg(musicTab.formatKhz(musicTab.actualRate)),
                                            musicTab.audio.activeCodec || "ALSA"
                                        ];
                                        const bat = musicTab.audio.headsetBattery;
                                        if (bat !== null && bat !== undefined)
                                            parts.push(qsTr("%1%").arg(bat));
                                        return parts.join(" · ");
                                    }
                                    color: Theme.textPrimary
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }

                            MouseArea {
                                id: sigArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: musicTab.app.cycleAudioSink()
                            }
                        }

                        // Lyrics Expand Pill
                        Rectangle {
                            Layout.preferredHeight: 22
                            Layout.preferredWidth: lyrBtnRow.implicitWidth + 14
                            radius: 11
                            color: musicTab.app.lyricsFound ? Theme.accentSoft : (lyrBtnArea.containsMouse ? "#24ffffff" : "#16ffffff")
                            border.color: musicTab.app.lyricsFound ? Theme.withAlpha(Theme.accent, 0.5) : Theme.cardBorder
                            border.width: 1

                            RowLayout {
                                id: lyrBtnRow
                                anchors.centerIn: parent
                                spacing: 4

                                ReyIcon {
                                    Layout.preferredWidth: 11
                                    Layout.preferredHeight: 11
                                    name: "lyrics"
                                    color: musicTab.app.lyricsFound ? Theme.accentCyan : Theme.textSecondary
                                }

                                Text {
                                    text: qsTr("Lyrics")
                                    color: musicTab.app.lyricsFound ? Theme.textPrimary : Theme.textSecondary
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }

                            MouseArea {
                                id: lyrBtnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    musicTab.app.lyricsExpanded = true;
                                    if (musicTab.app.onlineLyricsEnabled && !musicTab.app.lyricsFound && !musicTab.app.lyricsLoading)
                                        musicTab.app.fetchLyricsForCurrentTrack(true);
                                }
                            }
                        }

                        // System-Language Lyrics Translation Toggle Pill (Opt-In)
                        Rectangle {
                            visible: musicTab.app.lyricsFound && !musicTab.app.lyricsInstrumental && !musicTab.app.lyricsAlreadyTargetLang
                            Layout.preferredHeight: 22
                            Layout.preferredWidth: trBtnRow.implicitWidth + 12
                            radius: 11
                            color: musicTab.app.lyricsTranslateEnabled ? Theme.accentSoft : (trBtnArea.containsMouse ? "#24ffffff" : "#16ffffff")
                            border.color: musicTab.app.lyricsTranslateEnabled ? Theme.withAlpha(Theme.accent, 0.5) : Theme.cardBorder
                            border.width: 1

                            RowLayout {
                                id: trBtnRow
                                anchors.centerIn: parent
                                spacing: 4

                                ReyIcon {
                                    Layout.preferredWidth: 11
                                    Layout.preferredHeight: 11
                                    name: "translate"
                                    color: musicTab.app.lyricsTranslateEnabled ? Theme.accentCyan : Theme.textSecondary
                                }

                                Text {
                                    text: musicTab.app.lyricsTranslating
                                        ? "…"
                                        : (musicTab.app.lyricsTargetLang || "en").toUpperCase()
                                    color: musicTab.app.lyricsTranslateEnabled ? "#ffffff" : Theme.textSecondary
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                }
                            }

                            MouseArea {
                                id: trBtnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: musicTab.app.toggleLyricsTranslation()
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }
                }

                // Right Transport Controls (Accent Play/Pause Circle) + Slim Volume Bar
                ColumnLayout {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 194
                    Layout.minimumWidth: 194
                    Layout.maximumWidth: 194
                    spacing: 12

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 14

                        Rectangle {
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                            radius: 18
                            color: prevArea.containsMouse ? "#22ffffff" : "transparent"

                            ReyIcon {
                                anchors.centerIn: parent
                                width: 20
                                height: 20
                                name: "prev"
                                color: "#ffffff"
                            }
                            MouseArea {
                                id: prevArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: musicTab.app.mediaPrevious()
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 50
                            Layout.preferredHeight: 50
                            radius: 25
                            color: playArea.containsMouse ? Qt.lighter(musicTab.app.activeMusicAccent, 1.15) : musicTab.app.activeMusicAccent
                            Behavior on color { ColorAnimation { duration: 280 } }

                            ReyIcon {
                                anchors.centerIn: parent
                                width: 22
                                height: 22
                                name: musicTab.app.isPlaying ? "pause" : "play"
                                color: "#0b0e12"
                            }
                            MouseArea {
                                id: playArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: musicTab.app.mediaPlayPause()
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                            radius: 18
                            color: nextArea.containsMouse ? "#22ffffff" : "transparent"

                            ReyIcon {
                                anchors.centerIn: parent
                                width: 20
                                height: 20
                                name: "next"
                                color: "#ffffff"
                            }
                            MouseArea {
                                id: nextArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: musicTab.app.mediaNext()
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        ReyIcon {
                            Layout.preferredWidth: 15
                            Layout.preferredHeight: 15
                            name: musicTab.app.volumeMuted ? "mute" : "volume"
                            color: musicTab.app.volumeMuted ? Theme.danger : Theme.textSecondary

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: musicTab.app.toggleVolumeMute()
                            }
                        }

                        ReySlider {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 20
                            capsuleStyle: false
                            trackHeight: 4.5
                            thumbSize: 13
                            accentColor: musicTab.app.activeMusicAccent
                            trackColor: Theme.withAlpha(musicTab.app.activeMusicAccent, 0.28)
                            value: musicTab.app.volumePercent
                            minimumValue: 0
                            maximumValue: 100
                            onMoved: (val) => musicTab.app.setVolumePercent(val)
                        }
                    }
                }
            }

            // LIVE LYRIC TICKER STRIP
            Rectangle {
                visible: musicTab.currentLyricText.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: musicTab.currentLyricTranslation.length > 0 ? 42 : 26
                radius: 12
                color: tickerArea.containsMouse ? Theme.cardHover : Theme.cardBg
                border.color: tickerArea.containsMouse ? "#30ffffff" : Theme.cardBorder
                border.width: 1

                Behavior on Layout.preferredHeight {
                    NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 10

                    ReyIcon {
                        Layout.preferredWidth: 13
                        Layout.preferredHeight: 13
                        name: "lyrics"
                        color: musicTab.app.lyricsSynced ? Theme.accentCyan : Theme.textMuted
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        Text {
                            Layout.fillWidth: true
                            text: musicTab.currentLyricText
                            color: Theme.textPrimary
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: musicTab.currentLyricTranslation.length > 0
                            Layout.fillWidth: true
                            text: musicTab.currentLyricTranslation
                            color: Theme.accentCyan
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        text: qsTr("Expand ›")
                        color: Theme.textMuted
                        font.pixelSize: 10
                        font.weight: Font.Medium
                    }
                }

                MouseArea {
                    id: tickerArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: musicTab.app.lyricsExpanded = true
                }
            }

            // Signature ReyPanel Media Seek Bar + Timestamps
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                spacing: 2

                ReySeekBar {
                    Layout.fillWidth: true
                    fraction: musicTab.progressFrac
                    playing: musicTab.app.isPlaying
                    accentColor: musicTab.app.activeMusicAccent
                    styleMode: musicTab.app.seekbarStyle
                    trackSeed: musicTab.app.mediaTitle + "|" + musicTab.app.mediaArtist
                    durationUs: musicTab.app.effectiveMediaLength
                    compact: false
                    onSeeked: (f) => musicTab.app.mediaSeekFraction(f)
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    Text {
                        text: musicTab.formatMicros(musicTab.app.effectiveMediaPosition)
                        color: Theme.textSecondary
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: musicTab.app.effectiveMediaLength > 0
                            ? ("-" + musicTab.formatMicros(Math.max(0, musicTab.app.effectiveMediaLength - musicTab.app.effectiveMediaPosition)))
                            : "--:--"
                        color: Theme.textSecondary
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                }
            }

            // PipeWire Sample Rate, Dynamic Bluetooth Codecs & LDAC Quality Switcher
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 36
                radius: 14
                color: "#12ffffff"
                border.color: "#1cffffff"
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 11
                    anchors.rightMargin: 10
                    spacing: 8

                    RowLayout {
                        visible: musicTab.codecsList.length > 0
                        spacing: 5

                        Text {
                            text: qsTr("CODEC")
                            color: Theme.textMuted
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                        }

                        Repeater {
                            model: musicTab.codecsList

                            delegate: Rectangle {
                                id: codecPill
                                required property var modelData
                                readonly property bool isCur: !!modelData.active || (!!musicTab.audio.activeCodecKey && modelData.codecKey === musicTab.audio.activeCodecKey)
                                readonly property bool compactLabel: musicTab.codecsList.length > 3 && musicTab.ldacActive
                                Layout.preferredHeight: 24
                                Layout.preferredWidth: codecLbl.implicitWidth + (compactLabel ? 12 : 15)
                                radius: 12
                                color: isCur ? Theme.accent : (codecArea.containsMouse ? "#24ffffff" : "#14ffffff")

                                Text {
                                    id: codecLbl
                                    anchors.centerIn: parent
                                    text: (!codecPill.compactLabel && codecPill.modelData.sub)
                                        ? qsTr("%1 · %2").arg(codecPill.modelData.label).arg(codecPill.modelData.sub)
                                        : codecPill.modelData.label
                                    color: isCur ? "#0b0e12" : Theme.textSecondary
                                    font.pixelSize: 10
                                    font.weight: isCur ? Font.Bold : Font.Medium
                                }

                                MouseArea {
                                    id: codecArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: musicTab.app.setAudioCodec(musicTab.audio.cardName, codecPill.modelData.id, codecPill.modelData.codecKey)
                                }
                            }
                        }
                    }

                    // Compact LDAC Bitrate Quality Sub-Selector (shown whenever LDAC is active)
                    Rectangle {
                        visible: musicTab.ldacActive && musicTab.codecsList.length > 0
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 16
                        color: "#24ffffff"
                    }

                    RowLayout {
                        visible: musicTab.ldacActive && musicTab.codecsList.length > 0
                        spacing: 4

                        Repeater {
                            model: [
                                { key: "auto", label: qsTr("Auto") },
                                { key: "sq", label: "660k" },
                                { key: "hq", label: "990k" }
                            ]

                            delegate: Rectangle {
                                id: ldacQPill
                                required property var modelData
                                readonly property bool isSel: musicTab.ldacQuality === modelData.key
                                Layout.preferredHeight: 22
                                Layout.preferredWidth: ldacQLbl.implicitWidth + 12
                                radius: 11
                                color: isSel ? Theme.warning : (ldacQArea.containsMouse ? "#24ffffff" : "#12ffffff")
                                border.color: isSel ? "transparent" : "#22ffffff"
                                border.width: 1

                                Text {
                                    id: ldacQLbl
                                    anchors.centerIn: parent
                                    text: ldacQPill.modelData.label
                                    color: isSel ? "#0b0e12" : Theme.textSecondary
                                    font.pixelSize: 10
                                    font.weight: isSel ? Font.Bold : Font.Medium
                                }

                                MouseArea {
                                    id: ldacQArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: musicTab.app.setLdacQuality(ldacQPill.modelData.key)
                                }
                            }
                        }
                    }

                    RowLayout {
                        visible: musicTab.codecsList.length === 0
                        spacing: 6

                        Text {
                            text: qsTr("OUTPUT")
                            color: Theme.textMuted
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                        }

                        Rectangle {
                            Layout.preferredHeight: 24
                            Layout.preferredWidth: dacTxt.implicitWidth + 16
                            radius: 12
                            color: "#16ffffff"

                            Text {
                                id: dacTxt
                                anchors.centerIn: parent
                                text: qsTr("%1 · %2").arg(musicTab.audio.sampleFormat || "32-bit").arg(musicTab.audio.activeCodec || "ALSA")
                                color: Theme.textPrimary
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    RowLayout {
                        spacing: 5

                        Text {
                            text: qsTr("KHZ")
                            color: Theme.textMuted
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                        }

                        Rectangle {
                            id: autoRatePill
                            readonly property bool isAutoRate: musicTab.forcedRate === 0
                            Layout.preferredHeight: 24
                            Layout.preferredWidth: autoRateLbl.implicitWidth + 14
                            radius: 12
                            color: autoRatePill.isAutoRate ? "#2cffffff" : (autoRateArea.containsMouse ? "#20ffffff" : "#12ffffff")

                            Text {
                                id: autoRateLbl
                                anchors.centerIn: parent
                                text: qsTr("Auto")
                                color: autoRatePill.isAutoRate ? "#ffffff" : Theme.textMuted
                                font.pixelSize: 10
                                font.weight: autoRatePill.isAutoRate ? Font.DemiBold : Font.Normal
                            }
                            MouseArea {
                                id: autoRateArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: musicTab.app.setAudioRate(0)
                            }
                        }

                        Repeater {
                            model: musicTab.ratesList

                            delegate: Rectangle {
                                id: ratePill
                                required property int modelData
                                readonly property bool isForced: musicTab.forcedRate === modelData
                                readonly property bool isActual: musicTab.forcedRate === 0 && musicTab.actualRate === modelData
                                Layout.preferredHeight: 24
                                Layout.preferredWidth: rateLbl.implicitWidth + 14
                                radius: 12
                                color: isForced ? Theme.accent : (isActual ? "#22ffffff" : (rateArea.containsMouse ? "#1effffff" : "#10ffffff"))
                                border.color: isActual ? "#3cffffff" : "transparent"
                                border.width: 1

                                Text {
                                    id: rateLbl
                                    anchors.centerIn: parent
                                    text: musicTab.formatKhz(ratePill.modelData)
                                    color: isForced ? "#0b0e12" : (isActual ? "#ffffff" : Theme.textMuted)
                                    font.pixelSize: 10
                                    font.weight: isForced ? Font.Bold : (isActual ? Font.DemiBold : Font.Normal)
                                }

                                MouseArea {
                                    id: rateArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: musicTab.app.setAudioRate(ratePill.modelData)
                                }
                            }
                        }
                    }
                }
            }
        }

        // MODE 2: EXPANDED SYNCED LYRICS VIEW
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: musicTab.app.lyricsExpanded
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                spacing: 10

                RoundedArt {
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 38
                    source: musicTab.app.mediaArtUrl || ""
                    radius: 10
                    fallbackIcon: "music"
                    fallbackIconSize: 16
                    fallbackColor: musicTab.app.activeMusicAccent
                    borderWidth: 1
                    borderColor: "#22ffffff"
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                        text: musicTab.app.mediaTitle || qsTr("Nothing Playing")
                        color: Theme.textPrimary
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: musicTab.app.mediaArtist || musicTab.app.mediaIdentity || ""
                        color: Theme.accent
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }

                RowLayout {
                    spacing: 4

                    Rectangle {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        radius: 14
                        color: mPrevArea.containsMouse ? "#20ffffff" : "transparent"
                        ReyIcon { anchors.centerIn: parent; width: 14; height: 14; name: "prev"; color: Theme.textPrimary }
                        MouseArea { id: mPrevArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: musicTab.app.mediaPrevious() }
                    }

                    Rectangle {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 16
                        color: mPlayArea.containsMouse ? Qt.lighter(musicTab.app.activeMusicAccent, 1.15) : musicTab.app.activeMusicAccent
                        ReyIcon { anchors.centerIn: parent; width: 15; height: 15; name: musicTab.app.isPlaying ? "pause" : "play"; color: "#0b0e12" }
                        MouseArea { id: mPlayArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: musicTab.app.mediaPlayPause() }
                    }

                    Rectangle {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        radius: 14
                        color: mNextArea.containsMouse ? "#20ffffff" : "transparent"
                        ReyIcon { anchors.centerIn: parent; width: 14; height: 14; name: "next"; color: Theme.textPrimary }
                        MouseArea { id: mNextArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: musicTab.app.mediaNext() }
                    }
                }

                // Sync Offset Fine-Tuning Pill (-0.5s / 0.0s / +0.5s)
                Rectangle {
                    visible: musicTab.app.lyricsSynced && musicTab.app.lyricsFound
                    Layout.preferredHeight: 26
                    Layout.preferredWidth: syncRow.implicitWidth + 8
                    radius: 13
                    color: musicTab.app.lyricsOffsetMs !== 0 ? Theme.accentSoft : "#14ffffff"
                    border.color: musicTab.app.lyricsOffsetMs !== 0 ? Theme.withAlpha(Theme.accent, 0.45) : "#1effffff"
                    border.width: 1

                    RowLayout {
                        id: syncRow
                        anchors.centerIn: parent
                        spacing: 2

                        Rectangle {
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            radius: 10
                            color: minusArea.containsMouse ? "#28ffffff" : "transparent"
                            Text { anchors.centerIn: parent; text: "−"; color: Theme.textPrimary; font.pixelSize: 12; font.weight: Font.Bold }
                            MouseArea { id: minusArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: musicTab.app.adjustLyricsOffset(-500) }
                        }

                        Item {
                            Layout.preferredWidth: offLbl.implicitWidth + 6
                            Layout.preferredHeight: 20
                            Text {
                                id: offLbl
                                anchors.centerIn: parent
                                text: {
                                    const s = musicTab.app.lyricsOffsetMs / 1000.0;
                                    return (s > 0 ? "+" : "") + s.toFixed(1) + "s";
                                }
                                color: musicTab.app.lyricsOffsetMs !== 0 ? Theme.accentCyan : Theme.textSecondary
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: musicTab.app.resetLyricsOffset() }
                        }

                        Rectangle {
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            radius: 10
                            color: plusArea.containsMouse ? "#28ffffff" : "transparent"
                            Text { anchors.centerIn: parent; text: "+"; color: Theme.textPrimary; font.pixelSize: 12; font.weight: Font.Bold }
                            MouseArea { id: plusArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: musicTab.app.adjustLyricsOffset(500) }
                        }
                    }
                }

                // System-Language Lyrics Translation Pill inside Expanded Lyrics Header
                Rectangle {
                    visible: musicTab.app.lyricsFound && !musicTab.app.lyricsInstrumental && !musicTab.app.lyricsAlreadyTargetLang
                    Layout.preferredHeight: 26
                    Layout.preferredWidth: expTrRow.implicitWidth + 14
                    radius: 13
                    color: musicTab.app.lyricsTranslateEnabled ? Theme.accentSoft : (expTrArea.containsMouse ? "#28ffffff" : "#16ffffff")
                    border.color: musicTab.app.lyricsTranslateEnabled ? Theme.withAlpha(Theme.accent, 0.55) : "#24ffffff"
                    border.width: 1

                    RowLayout {
                        id: expTrRow
                        anchors.centerIn: parent
                        spacing: 5

                        ReyIcon {
                            Layout.preferredWidth: 12
                            Layout.preferredHeight: 12
                            name: "translate"
                            color: musicTab.app.lyricsTranslateEnabled ? Theme.accentCyan : Theme.textSecondary
                        }
                        Text {
                            text: musicTab.app.lyricsTranslating
                                ? "…"
                                : (musicTab.app.lyricsTargetLang || "en").toUpperCase()
                            color: musicTab.app.lyricsTranslateEnabled ? "#ffffff" : Theme.textPrimary
                            font.pixelSize: 10
                            font.weight: Font.Bold
                        }
                    }

                    MouseArea {
                        id: expTrArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: musicTab.app.toggleLyricsTranslation()
                    }
                }

                Rectangle {
                    Layout.preferredHeight: 26
                    Layout.preferredWidth: backRow.implicitWidth + 16
                    radius: 13
                    color: backArea.containsMouse ? "#28ffffff" : "#16ffffff"
                    border.color: "#24ffffff"
                    border.width: 1

                    RowLayout {
                        id: backRow
                        anchors.centerIn: parent
                        spacing: 5

                        ReyIcon { Layout.preferredWidth: 12; Layout.preferredHeight: 12; name: "lyrics"; color: Theme.accentCyan }
                        Text { text: qsTr("Player"); color: Theme.textPrimary; font.pixelSize: 10; font.weight: Font.DemiBold }
                    }

                    MouseArea {
                        id: backArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: musicTab.app.lyricsExpanded = false
                    }
                }
            }

            Rectangle {
                id: lyricsViewport
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 16
                color: "#0effffff"
                border.color: "#1affffff"
                border.width: 1
                clip: true

                property bool userScrolling: false

                Timer {
                    id: manualScrollCooldown
                    interval: 3500
                    repeat: false
                    onTriggered: lyricsViewport.userScrolling = false
                }

                // Opt-in Privacy Prompt / Empty / Loading / Instrumental State
                ColumnLayout {
                    anchors.centerIn: parent
                    visible: (!musicTab.app.onlineLyricsEnabled && !musicTab.app.demoMode)
                        || musicTab.app.lyricsLoading
                        || musicTab.app.lyricsInstrumental
                        || !musicTab.app.lyricsFound
                        || !musicTab.app.lyricsLines
                        || musicTab.app.lyricsLines.length === 0
                    spacing: 8

                    ReyIcon {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        name: musicTab.app.lyricsInstrumental ? "music" : "lyrics"
                        color: Theme.textDim
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: {
                            if (!musicTab.app.onlineLyricsEnabled && !musicTab.app.demoMode)
                                return qsTr("Online lyrics lookup is disabled (Offline-First)");
                            if (!musicTab.app.hasPlayer) return qsTr("Nothing playing");
                            if (musicTab.app.lyricsLoading) return qsTr("Searching live lyrics…");
                            if (musicTab.app.lyricsInstrumental) return qsTr("Instrumental track");
                            return qsTr("No lyrics found for this track");
                        }
                        color: Theme.textSecondary
                        font.pixelSize: 12
                        font.weight: Font.Medium
                    }

                    Rectangle {
                        visible: (!musicTab.app.onlineLyricsEnabled && !musicTab.app.demoMode)
                            || (musicTab.app.hasPlayer && !musicTab.app.lyricsLoading && !musicTab.app.lyricsInstrumental && !musicTab.app.lyricsFound)
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: retryLbl.implicitWidth + 22
                        radius: 13
                        color: retryArea.containsMouse ? Theme.accent : "#18ffffff"
                        border.color: "#28ffffff"
                        border.width: 1

                        Text {
                            id: retryLbl
                            anchors.centerIn: parent
                            text: (!musicTab.app.onlineLyricsEnabled && !musicTab.app.demoMode)
                                ? qsTr("Enable LRCLIB Lyrics")
                                : qsTr("Retry")
                            color: retryArea.containsMouse ? "#0b0e12" : Theme.textPrimary
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            id: retryArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!musicTab.app.onlineLyricsEnabled && !musicTab.app.demoMode)
                                    musicTab.app.enableOnlineFeature("lyrics_enabled");
                                else
                                    musicTab.app.fetchLyricsForCurrentTrack(true);
                            }
                        }
                    }
                }

                ListView {
                    id: lyricsList
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    visible: (musicTab.app.onlineLyricsEnabled || musicTab.app.demoMode)
                        && !musicTab.app.lyricsLoading
                        && !musicTab.app.lyricsInstrumental
                        && musicTab.app.lyricsFound
                        && musicTab.app.lyricsLines
                        && musicTab.app.lyricsLines.length > 0
                    model: musicTab.app.lyricsLines || []
                    spacing: 6
                    topMargin: 56
                    bottomMargin: 72
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    onMovementStarted: {
                        lyricsViewport.userScrolling = true;
                        manualScrollCooldown.restart();
                    }

                    WheelHandler {
                        onWheel: (ev) => {
                            lyricsViewport.userScrolling = true;
                            manualScrollCooldown.restart();
                            const minY = -lyricsList.topMargin;
                            const maxY = Math.max(minY, lyricsList.contentHeight - lyricsList.height + lyricsList.bottomMargin);
                            lyricsList.contentY = Math.max(minY, Math.min(maxY, lyricsList.contentY - ev.angleDelta.y * 0.55));
                        }
                    }

                    NumberAnimation {
                        id: smoothScrollAnim
                        target: lyricsList
                        property: "contentY"
                        duration: 320
                        easing.type: Easing.OutCubic
                    }

                    function scrollToActive(instant) {
                        if (!musicTab.app.lyricsSynced || lyricsViewport.userScrolling)
                            return;
                        const idx = musicTab.app.activeLyricIndex;
                        if (idx < 0 || idx >= count)
                            return;
                        const item = itemAtIndex(idx);
                        if (item) {
                            const targetY = Math.max(-topMargin, Math.min(contentHeight - height + bottomMargin, item.y - (height - item.height) / 2));
                            if (instant) {
                                smoothScrollAnim.stop();
                                contentY = targetY;
                            } else {
                                smoothScrollAnim.stop();
                                smoothScrollAnim.to = targetY;
                                smoothScrollAnim.start();
                            }
                        } else {
                            positionViewAtIndex(idx, ListView.Center);
                        }
                    }

                    Connections {
                        target: musicTab.app
                        function onActiveLyricIndexChanged() {
                            if (musicTab.app.lyricsExpanded)
                                Qt.callLater(function() { lyricsList.scrollToActive(false); });
                        }
                        function onLyricsExpandedChanged() {
                            if (musicTab.app.lyricsExpanded) {
                                lyricsViewport.userScrolling = false;
                                Qt.callLater(function() { lyricsList.scrollToActive(true); });
                            }
                        }
                        function onLyricsLinesChanged() {
                            lyricsViewport.userScrolling = false;
                            Qt.callLater(function() { lyricsList.scrollToActive(true); });
                        }
                    }

                    delegate: Rectangle {
                        id: lyricRow
                        required property int index
                        required property var modelData

                        readonly property bool isCur: musicTab.app.lyricsSynced && musicTab.app.activeLyricIndex === index
                        readonly property bool isNear: musicTab.app.lyricsSynced && Math.abs(musicTab.app.activeLyricIndex - index) === 1
                        readonly property string trText: {
                            if (!musicTab.app.lyricsTranslateEnabled || musicTab.app.lyricsAlreadyTargetLang)
                                return "";
                            const arr = musicTab.app.lyricsTranslations;
                            if (arr && index >= 0 && index < arr.length)
                                return arr[index] || "";
                            return "";
                        }

                        width: lyricsList.width
                        height: lineCol.implicitHeight + (isCur ? 14 : 8)
                        radius: 10
                        color: isCur ? "#18ffffff" : (lineArea.containsMouse ? "#10ffffff" : "transparent")

                        Behavior on color { ColorAnimation { duration: 180 } }

                        ColumnLayout {
                            id: lineCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                text: lyricRow.modelData.text || ""
                                wrapMode: Text.WordWrap
                                color: !musicTab.app.lyricsSynced ? "#e5e5ea" : (lyricRow.isCur ? "#ffffff" : (lyricRow.isNear ? "#99ffffff" : "#52ffffff"))
                                font.pixelSize: !musicTab.app.lyricsSynced ? 14 : (lyricRow.isCur ? 16 : (lyricRow.isNear ? 14 : 13))
                                font.weight: lyricRow.isCur ? Font.Bold : Font.Medium
                            }

                            Text {
                                visible: lyricRow.trText.length > 0
                                Layout.fillWidth: true
                                text: lyricRow.trText
                                wrapMode: Text.WordWrap
                                color: lyricRow.isCur ? Theme.accentCyan : Theme.withAlpha(Theme.accentCyan, 0.55)
                                font.pixelSize: lyricRow.isCur ? 12 : 11
                            }
                        }

                        MouseArea {
                            id: lineArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: musicTab.app.lyricsSynced ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (musicTab.app.lyricsSynced && lyricRow.modelData.timeMs >= 0) {
                                    lyricsViewport.userScrolling = false;
                                    musicTab.app.mediaSeekTimeMs(lyricRow.modelData.timeMs);
                                }
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 24
                spacing: 10

                Text {
                    text: musicTab.app.hasPlayer ? musicTab.formatMicros(musicTab.app.effectiveMediaPosition) : "0:00"
                    color: Theme.textMuted
                    font.pixelSize: 10
                    font.weight: Font.Medium
                }

                ReySeekBar {
                    Layout.fillWidth: true
                    fraction: musicTab.progressFrac
                    playing: musicTab.app.isPlaying
                    accentColor: musicTab.app.activeMusicAccent
                    styleMode: musicTab.app.seekbarStyle
                    trackSeed: musicTab.app.mediaTitle + "|" + musicTab.app.mediaArtist
                    durationUs: musicTab.app.effectiveMediaLength
                    compact: true
                    onSeeked: (f) => musicTab.app.mediaSeekFraction(f)
                }

                Text {
                    text: musicTab.app.hasPlayer && musicTab.app.effectiveMediaLength > 0
                        ? ("-" + musicTab.formatMicros(Math.max(0, musicTab.app.effectiveMediaLength - musicTab.app.effectiveMediaPosition)))
                        : "0:00"
                    color: Theme.textMuted
                    font.pixelSize: 10
                    font.weight: Font.Medium
                }
            }
        }
    }
}
