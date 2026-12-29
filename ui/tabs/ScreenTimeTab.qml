// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: stTab

    required property var app

    readonly property var stData: app.screenTimeData || ({ range: "today", totalSeconds: 0, daily: [], apps: [] })
    readonly property string rangeMode: stData.range || "today"

    readonly property int maxDaySeconds: {
        const arr = stData.daily || [];
        let m = 60;
        for (let i = 0; i < arr.length; ++i) {
            const s = Number(arr[i].seconds) || 0;
            if (s > m)
                m = s;
        }
        return m;
    }

    function formatDuration(sec) {
        const s = Math.max(0, Math.floor(Number(sec) || 0));
        if (s < 60)
            return qsTr("Less than 1 min");
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        if (h > 0)
            return qsTr("%1h %2m").arg(h).arg(m);
        return qsTr("%1 min").arg(m);
    }

    function shortDay(pyWeekday) {
        // Python weekday: 0=Mon..6=Sun -> Qt.locale dayName: 0=Sun..6=Sat
        const qtDay = ((Number(pyWeekday) || 0) + 1) % 7;
        return app.uiLocale.dayName(qtDay, Locale.ShortFormat);
    }

    function localizedFullDate() {
        return app.uiLocale.toString(new Date(), "dddd d MMMM");
    }

    RowLayout {
        anchors.fill: parent
        spacing: 24

        // LEFT COLUMN: Today / 7-day Toggle, Total Usage, 7-Day Vertical Bar Chart
        ColumnLayout {
            Layout.fillWidth: false
            Layout.preferredWidth: 274
            Layout.minimumWidth: 274
            Layout.maximumWidth: 274
            Layout.fillHeight: true
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.preferredHeight: 30
                    Layout.preferredWidth: todayLbl.implicitWidth + 24
                    radius: 15
                    color: stTab.rangeMode === "today" ? "#30ffffff" : (todayArea.containsMouse ? "#1affffff" : "transparent")

                    Text {
                        id: todayLbl
                        anchors.centerIn: parent
                        text: qsTr("Today")
                        color: stTab.rangeMode === "today" ? "#ffffff" : Theme.textSecondary
                        font.pixelSize: 12
                        font.weight: stTab.rangeMode === "today" ? Font.Bold : Font.Medium
                    }

                    MouseArea {
                        id: todayArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: stTab.app.refreshScreenTime("today")
                    }
                }

                Rectangle {
                    Layout.preferredHeight: 30
                    Layout.preferredWidth: weekLbl.implicitWidth + 24
                    radius: 15
                    color: stTab.rangeMode === "7d" ? "#30ffffff" : (weekArea.containsMouse ? "#1affffff" : "transparent")

                    Text {
                        id: weekLbl
                        anchors.centerIn: parent
                        text: qsTr("7 days")
                        color: stTab.rangeMode === "7d" ? "#ffffff" : Theme.textSecondary
                        font.pixelSize: 12
                        font.weight: stTab.rangeMode === "7d" ? Font.Bold : Font.Medium
                    }

                    MouseArea {
                        id: weekArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: stTab.app.refreshScreenTime("7d")
                    }
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    radius: 14
                    color: clrStArea.containsMouse ? Theme.withAlpha(Theme.danger, 0.25) : "transparent"

                    ReyIcon {
                        anchors.centerIn: parent
                        width: 14
                        height: 14
                        name: "trash"
                        color: clrStArea.containsMouse ? Theme.danger : Theme.textSecondary
                    }

                    MouseArea {
                        id: clrStArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: stTab.app.clearScreenTime()
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: stTab.formatDuration(stTab.stData.totalSeconds)
                    color: "#ffffff"
                    font.pixelSize: 28
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Text {
                    text: stTab.rangeMode === "7d" ? qsTr("Last 7 days") : stTab.localizedFullDate()
                    color: Theme.textSecondary
                    font.pixelSize: 12
                }
            }

            Item { Layout.fillHeight: true }

            // 7-Day Vertical Bar Chart (matches reference screenshot 9)
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 132
                spacing: 10

                Repeater {
                    model: stTab.stData.daily || []

                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 7

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                width: 22
                                height: {
                                    const s = Number(modelData.seconds) || 0;
                                    if (s <= 0)
                                        return 4;
                                    return Math.max(8, Math.round((s / stTab.maxDaySeconds) * (parent.height - 4)));
                                }
                                radius: height <= 6 ? 2 : 6
                                color: modelData.isToday
                                    ? Theme.accent
                                    : ((Number(modelData.seconds) || 0) > 0 ? "#48ffffff" : "#24ffffff")

                                Behavior on height {
                                    NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                                }
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: stTab.shortDay(modelData.weekday)
                            color: modelData.isToday ? "#ffffff" : Theme.textSecondary
                            font.pixelSize: 11
                            font.weight: modelData.isToday ? Font.Bold : Font.Normal
                        }
                    }
                }
            }
        }

        // RIGHT COLUMN: Per-App Local Usage Breakdown
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Text {
                anchors.centerIn: parent
                visible: (stTab.stData.apps || []).length === 0
                text: qsTr("No app activity recorded yet")
                color: Theme.textMuted
                font.pixelSize: 13
            }

            ListView {
                anchors.fill: parent
                visible: (stTab.stData.apps || []).length > 0
                clip: true
                spacing: 12
                model: stTab.stData.apps || []

                delegate: RowLayout {
                    required property var modelData
                    width: ListView.view.width
                    height: 36
                    spacing: 12

                    Rectangle {
                        Layout.preferredWidth: 30
                        Layout.preferredHeight: 30
                        radius: 8
                        color: "#22ffffff"
                        border.color: "#28ffffff"
                        border.width: 1

                        ReyIcon {
                            anchors.centerIn: parent
                            width: 15
                            height: 15
                            name: "app"
                            color: Theme.accentCyan
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        Text {
                            text: modelData.name || qsTr("Application")
                            color: Theme.textPrimary
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 4
                            radius: 2
                            color: "#20ffffff"

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: Math.max(8, parent.width * Math.max(0.05, Math.min(1, Number(modelData.fraction) || 0)))
                                radius: 2
                                color: Theme.accent

                                Behavior on width {
                                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                                }
                            }
                        }
                    }

                    Text {
                        text: stTab.formatDuration(modelData.seconds)
                        color: Theme.textSecondary
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        Layout.alignment: Qt.AlignVCenter
                    }
                }
            }
        }
    }
}
