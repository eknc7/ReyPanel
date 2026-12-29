// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: calTab

    required property var app

    property int viewYear: new Date().getFullYear()
    property int viewMonth: new Date().getMonth()
    property string selectedDateKey: formatDateKey(new Date())

    function pad2(n) {
        return n < 10 ? ("0" + n) : ("" + n);
    }

    function formatDateKey(d) {
        return "%1-%2-%3".arg(d.getFullYear()).arg(pad2(d.getMonth() + 1)).arg(pad2(d.getDate()));
    }

    function isoWeekNumber(dateObj) {
        const d = new Date(Date.UTC(dateObj.getFullYear(), dateObj.getMonth(), dateObj.getDate()));
        const dayNum = d.getUTCDay() || 7;
        d.setUTCDate(d.getUTCDate() + 4 - dayNum);
        const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
        return Math.ceil((((d - yearStart) / 86400000) + 1) / 7);
    }

    function monthYearHeader() {
        const dt = new Date(viewYear, viewMonth, 1);
        return app.uiLocale.toString(dt, "MMMM yyyy");
    }

    function todayWeekdayTitle() {
        const raw = app.uiLocale.dayName(new Date().getDay(), Locale.LongFormat);
        return raw.length > 0 ? (raw.charAt(0).toUpperCase() + raw.slice(1)) : "";
    }

    function shortWeekdayNames() {
        const loc = app.uiLocale;
        return [
            loc.dayName(1, Locale.ShortFormat),
            loc.dayName(2, Locale.ShortFormat),
            loc.dayName(3, Locale.ShortFormat),
            loc.dayName(4, Locale.ShortFormat),
            loc.dayName(5, Locale.ShortFormat),
            loc.dayName(6, Locale.ShortFormat),
            loc.dayName(0, Locale.ShortFormat)
        ];
    }

    function calendarCells() {
        const first = new Date(viewYear, viewMonth, 1);
        const startDow = (first.getDay() + 6) % 7;
        const daysInMonth = new Date(viewYear, viewMonth + 1, 0).getDate();
        const prevDays = new Date(viewYear, viewMonth, 0).getDate();
        const todayKey = formatDateKey(new Date());
        const cells = [];

        for (let i = startDow - 1; i >= 0; --i) {
            const d = new Date(viewYear, viewMonth - 1, prevDays - i);
            cells.push({ day: prevDays - i, inMonth: false, key: formatDateKey(d), isToday: false });
        }
        for (let d = 1; d <= daysInMonth; ++d) {
            const dt = new Date(viewYear, viewMonth, d);
            const k = formatDateKey(dt);
            cells.push({ day: d, inMonth: true, key: k, isToday: k === todayKey });
        }
        while (cells.length < 42) {
            const nextDay = cells.length - startDow - daysInMonth + 1;
            const dt = new Date(viewYear, viewMonth + 1, nextDay);
            cells.push({ day: nextDay, inMonth: false, key: formatDateKey(dt), isToday: false });
        }
        return cells;
    }

    function hasReminderOn(dateKey) {
        const list = app.reminders || [];
        for (let i = 0; i < list.length; ++i)
            if (list[i].date === dateKey)
                return true;
        return false;
    }

    // Live EN + TR Natural-Language Reminder Parser (e.g. "tea in 5 min", "5 dk sonra çay", "tomorrow 10:00 dentist")
    function parseNaturalDraft(rawText) {
        const raw = String(rawText || "").trim();
        if (!raw)
            return null;

        const now = new Date();
        let target = new Date(now.getTime());
        let cleaned = raw;
        let hasTime = false;
        let explicitDate = false;

        const relEn = cleaned.match(/\bin\s+(\d+)\s*(m|min|mins|minute|minutes|h|hr|hrs|hour|hours)\b/i);
        const relTr = cleaned.match(/\b(\d+)\s*(dk|dakika|sa|saat)\s+sonra\b/i);

        if (relEn) {
            const qty = parseInt(relEn[1], 10);
            const isHr = relEn[2].toLowerCase().charAt(0) === "h";
            target = new Date(now.getTime() + qty * (isHr ? 3600000 : 60000));
            cleaned = (cleaned.slice(0, relEn.index) + " " + cleaned.slice(relEn.index + relEn[0].length)).trim();
            hasTime = true;
            explicitDate = true;
        } else if (relTr) {
            const qty = parseInt(relTr[1], 10);
            const isHr = relTr[2].toLowerCase().indexOf("sa") === 0;
            target = new Date(now.getTime() + qty * (isHr ? 3600000 : 60000));
            cleaned = (cleaned.slice(0, relTr.index) + " " + cleaned.slice(relTr.index + relTr[0].length)).trim();
            hasTime = true;
            explicitDate = true;
        } else {
            if (/\b(tomorrow|yarın|yarin)\b/i.test(cleaned)) {
                target.setDate(target.getDate() + 1);
                cleaned = cleaned.replace(/\b(tomorrow|yarın|yarin)\b/ig, "").trim();
                explicitDate = true;
            } else if (/\b(today|bugün|bugun)\b/i.test(cleaned)) {
                cleaned = cleaned.replace(/\b(today|bugün|bugun)\b/ig, "").trim();
                explicitDate = true;
            }

            const hm = cleaned.match(/\b(\d{1,2})[:.](\d{2})\s*(am|pm)?\b/i);
            const ampm = !hm ? cleaned.match(/\b(\d{1,2})\s*(am|pm)\b/i) : null;
            if (hm) {
                let hh = parseInt(hm[1], 10);
                const mm = parseInt(hm[2], 10);
                const mer = (hm[3] || "").toLowerCase();
                if (mer === "pm" && hh < 12) hh += 12;
                else if (mer === "am" && hh === 12) hh = 0;
                if (hh >= 0 && hh <= 23 && mm >= 0 && mm <= 59) {
                    target.setHours(hh, mm, 0, 0);
                    cleaned = (cleaned.slice(0, hm.index) + " " + cleaned.slice(hm.index + hm[0].length)).trim();
                    hasTime = true;
                }
            } else if (ampm) {
                let hh = parseInt(ampm[1], 10);
                const mer = ampm[2].toLowerCase();
                if (mer === "pm" && hh < 12) hh += 12;
                else if (mer === "am" && hh === 12) hh = 0;
                if (hh >= 0 && hh <= 23) {
                    target.setHours(hh, 0, 0, 0);
                    cleaned = (cleaned.slice(0, ampm.index) + " " + cleaned.slice(ampm.index + ampm[0].length)).trim();
                    hasTime = true;
                }
            }
        }

        cleaned = cleaned.replace(/\s{2,}/g, " ").replace(/^[\s,.:-]+|[\s,.:-]+$/g, "");
        if (!cleaned)
            cleaned = raw;

        const dateKey = explicitDate ? formatDateKey(target) : selectedDateKey;
        const todayKey = formatDateKey(now);
        const tom = new Date(now.getTime());
        tom.setDate(tom.getDate() + 1);
        const tomKey = formatDateKey(tom);

        let dayLbl = dateKey;
        if (dateKey === todayKey) dayLbl = qsTr("Today");
        else if (dateKey === tomKey) dayLbl = qsTr("Tomorrow");

        const timeStr = hasTime ? ("%1:%2".arg(pad2(target.getHours())).arg(pad2(target.getMinutes()))) : "";
        return {
            date: dateKey,
            time: timeStr,
            text: cleaned,
            hasTime: hasTime,
            previewLabel: timeStr.length > 0
                ? qsTr("%1, %2 · %3").arg(dayLbl).arg(timeStr).arg(cleaned)
                : qsTr("%1 · %2").arg(dayLbl).arg(cleaned)
        };
    }

    readonly property var parsedDraft: parseNaturalDraft(remInput.text)

    function addQuickReminder() {
        const parsed = parseNaturalDraft(remInput.text);
        if (!parsed)
            return;
        app.addReminder(parsed.date, parsed.time || qsTr("Note"), parsed.text);
        remInput.text = "";
    }

    RowLayout {
        anchors.fill: parent
        spacing: 24

        // LEFT COLUMN: Big Day Number, Accent Weekday, Today · W## ISO Week, Clock & Natural Reminders
        ColumnLayout {
            Layout.fillWidth: false
            Layout.preferredWidth: 296
            Layout.minimumWidth: 296
            Layout.maximumWidth: 296
            Layout.fillHeight: true
            spacing: 10

            RowLayout {
                spacing: 14

                Text {
                    text: calTab.app.currentDayNumber
                    color: "#ffffff"
                    font.pixelSize: 54
                    font.weight: Font.Medium
                }

                ColumnLayout {
                    spacing: 2
                    Text {
                        text: calTab.todayWeekdayTitle()
                        color: Theme.accent
                        font.pixelSize: 15
                        font.weight: Font.Bold
                    }
                    Text {
                        text: qsTr("Today · W%1").arg(calTab.isoWeekNumber(new Date()))
                        color: Theme.textSecondary
                        font.pixelSize: 13
                    }
                    Text {
                        text: calTab.app.currentTimeText
                        color: "#ffffff"
                        font.pixelSize: 15
                        font.weight: Font.Bold
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                ListView {
                    anchors.fill: parent
                    clip: true
                    spacing: 5
                    model: calTab.app.reminders

                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width
                        height: 32
                        radius: 11
                        color: "#18ffffff"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 8

                            Rectangle { Layout.preferredWidth: 6; Layout.preferredHeight: 6; radius: 3; color: modelData.fired ? Theme.textMuted : Theme.accent }
                            Text { text: modelData.time || ""; color: Theme.accentCyan; font.pixelSize: 11; font.weight: Font.DemiBold }
                            Text {
                                text: modelData.text || ""
                                color: modelData.fired ? Theme.textMuted : Theme.textPrimary
                                font.pixelSize: 12
                                font.strikeout: !!modelData.fired
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: "✕"
                                color: Theme.textMuted
                                font.pixelSize: 10
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: calTab.app.deleteReminder(modelData.id) }
                            }
                        }
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.topMargin: 6
                        visible: (calTab.app.reminders || []).length === 0
                        text: qsTr("Nothing scheduled for this day")
                        color: Theme.textSecondary
                        font.pixelSize: 13
                    }
                }
            }

            // Live Natural-Language Parsed Preview Chip (matches reference video M8: "Today, 19:36 · Tea")
            Rectangle {
                visible: !!calTab.parsedDraft && remInput.text.trim().length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: 24
                radius: 12
                color: Theme.accentSoft
                border.color: Theme.withAlpha(Theme.accent, 0.5)
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 6

                    ReyIcon { Layout.preferredWidth: 12; Layout.preferredHeight: 12; name: "clock"; color: Theme.accent }
                    Text {
                        text: calTab.parsedDraft ? calTab.parsedDraft.previewLabel : ""
                        color: Theme.accentCyan
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                radius: 20
                color: "#1cffffff"
                border.color: remInput.activeFocus ? Theme.withAlpha(Theme.accent, 0.6) : "#22ffffff"
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    spacing: 8

                    Text { text: "+"; color: Theme.accent; font.pixelSize: 18; font.weight: Font.Medium }

                    TextInput {
                        id: remInput
                        Layout.fillWidth: true
                        color: Theme.textPrimary
                        font.pixelSize: 12
                        clip: true

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: qsTr("Add reminder, e.g. Tea in 5 min")
                            color: Theme.textSecondary
                            font.pixelSize: 12
                            visible: remInput.text.length === 0
                        }

                        onActiveFocusChanged: calTab.app.inputFocused = activeFocus
                        Keys.onReturnPressed: calTab.addQuickReminder()
                    }
                }
            }
        }

        // RIGHT COLUMN: Clean Month Calendar with Solid Accent Circle on Today
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true

                Text {
                    text: calTab.monthYearHeader()
                    color: "#ffffff"
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    Layout.fillWidth: true
                }

                Rectangle {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    radius: 13
                    color: prevMonArea.containsMouse ? "#24ffffff" : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "‹"
                        color: Theme.textPrimary
                        font.pixelSize: 20
                    }
                    MouseArea {
                        id: prevMonArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (calTab.viewMonth === 0) {
                                calTab.viewMonth = 11;
                                calTab.viewYear--;
                            } else {
                                calTab.viewMonth--;
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    radius: 13
                    color: nextMonArea.containsMouse ? "#24ffffff" : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "›"
                        color: Theme.textPrimary
                        font.pixelSize: 20
                    }
                    MouseArea {
                        id: nextMonArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (calTab.viewMonth === 11) {
                                calTab.viewMonth = 0;
                                calTab.viewYear++;
                            } else {
                                calTab.viewMonth++;
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Repeater {
                    model: calTab.shortWeekdayNames()
                    delegate: Text {
                        required property string modelData
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData
                        color: Theme.textSecondary
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: 7
                rowSpacing: 2
                columnSpacing: 2

                Repeater {
                    model: calTab.calendarCells()

                    delegate: Item {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        Rectangle {
                            anchors.centerIn: parent
                            width: 30
                            height: 30
                            radius: 15
                            color: modelData.isToday
                                ? Theme.accent
                                : (modelData.key === calTab.selectedDateKey ? "#2cffffff" : "transparent")

                            Text {
                                anchors.centerIn: parent
                                text: modelData.day
                                color: modelData.isToday ? "#0b0e12" : (modelData.inMonth ? "#ffffff" : "#6a6a70")
                                font.pixelSize: 13
                                font.weight: modelData.isToday ? Font.Bold : Font.Medium
                            }

                            Rectangle {
                                visible: calTab.hasReminderOn(modelData.key)
                                width: 4
                                height: 4
                                radius: 2
                                color: modelData.isToday ? "#0b0e12" : Theme.accent
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 2
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: calTab.selectedDateKey = modelData.key
                        }
                    }
                }
            }
        }
    }
}
