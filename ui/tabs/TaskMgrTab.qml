// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."
import "../components"

Item {
    id: taskTab

    required property var app
    property string sortBy: "mem"
    property string searchFilter: ""

    readonly property var tel: app.telemetryData || ({})

    function filteredProcs() {
        const q = searchFilter.trim().toLowerCase();
        const raw = tel.procs || [];
        const arr = [];
        for (let i = 0; i < raw.length; ++i) {
            const p = raw[i];
            if (q.length > 0 && String(p.name || "").toLowerCase().indexOf(q) === -1)
                continue;
            arr.push(p);
        }
        arr.sort(function(a, b) {
            return taskTab.sortBy === "mem" ? (b.memMb - a.memMb) : (b.cpu - a.cpu);
        });
        return arr.slice(0, 6);
    }

    function formatMem(mb) {
        const v = Number(mb) || 0;
        if (v >= 1024)
            return qsTr("%1 GB").arg((v / 1024).toFixed(2));
        return qsTr("%1 MB").arg(Math.round(v));
    }

    function formatRate(bps) {
        const v = Number(bps) || 0;
        if (v >= 1024 * 1024)
            return qsTr("%1 MB/s").arg((v / (1024 * 1024)).toFixed(1));
        if (v >= 1024)
            return qsTr("%1 KB/s").arg(Math.round(v / 1024));
        return qsTr("%1 B/s").arg(Math.round(v));
    }

    function formatBytesShort(b) {
        const v = Number(b) || 0;
        if (v >= 1024 * 1024 * 1024)
            return qsTr("%1 GB").arg((v / (1024 * 1024 * 1024)).toFixed(1));
        return qsTr("%1 MB").arg(Math.round(v / (1024 * 1024)));
    }

    function formatUptime(sec) {
        const s = Math.max(0, Math.floor(Number(sec) || 0));
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        if (h > 0)
            return qsTr("%1h %2m").arg(h).arg(m);
        return qsTr("%1m").arg(m);
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 9

        // Top Row: 5 Spacious Full-Precision Telemetry Cards (CPU, Memory, GPU, Disk, Network)
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 106
            Layout.maximumHeight: 106
            spacing: 8

            SparklineCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: qsTr("CPU")
                valueText: qsTr("%1%").arg(taskTab.tel.cpu || 0)
                detail1: qsTr("%1 GHz").arg((Number(taskTab.tel.cpuFreqGhz) || 0).toFixed(2))
                detail2: (taskTab.tel.cpuTemp || 0) > 0
                    ? qsTr("%1C/%2T · %3°C").arg(taskTab.tel.cpuPhys || 0).arg(taskTab.tel.cpuLog || 0).arg(taskTab.tel.cpuTemp)
                    : qsTr("%1C/%2T").arg(taskTab.tel.cpuPhys || 0).arg(taskTab.tel.cpuLog || 0)
                lineColor: Theme.accent
                history: taskTab.app.cpuHistory
                maxValue: 100
            }

            SparklineCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: qsTr("MEMORY")
                valueText: qsTr("%1%").arg(taskTab.tel.ram || 0)
                detail1: qsTr("%1 / %2 GB").arg((Number(taskTab.tel.ramUsedGb) || 0).toFixed(1)).arg((Number(taskTab.tel.ramTotalGb) || 0).toFixed(1))
                detail2: (Number(taskTab.tel.swapUsedGb) || 0) > 0
                    ? qsTr("Free %1 GB · Swap %2G").arg((Number(taskTab.tel.ramAvailGb) || 0).toFixed(1)).arg((Number(taskTab.tel.swapUsedGb) || 0).toFixed(1))
                    : qsTr("Free %1 GB").arg((Number(taskTab.tel.ramAvailGb) || 0).toFixed(1))
                lineColor: Theme.purple
                history: taskTab.app.ramHistory
                maxValue: 100
            }

            SparklineCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: qsTr("GPU")
                valueText: taskTab.tel.gpuSleeping
                    ? qsTr("Sleep")
                    : (taskTab.tel.gpuAvailable
                        ? qsTr("%1% · %2°").arg(taskTab.tel.gpu || 0).arg(taskTab.tel.gpuTemp || 0)
                        : qsTr("N/A"))
                detail1: taskTab.tel.gpuSleeping
                    ? qsTr("dGPU Sleeping (0W)")
                    : (taskTab.tel.gpuAvailable
                        ? qsTr("VRAM %1/%2 GB").arg((Number(taskTab.tel.gpuVramUsedGb) || 0).toFixed(2)).arg((Number(taskTab.tel.gpuVramTotalGb) || 0).toFixed(1))
                        : qsTr("No GPU sensor"))
                detail2: taskTab.tel.gpuSleeping
                    ? qsTr("Battery protected")
                    : (taskTab.tel.gpuAvailable
                        ? qsTr("%1W · %2 MHz").arg(Math.round(Number(taskTab.tel.gpuPowerW) || 0)).arg(taskTab.tel.gpuClockMhz || 0)
                        : "")
                lineColor: Theme.success
                history: taskTab.app.gpuHistory
                maxValue: 100
            }

            SparklineCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: qsTr("NPU")
                valueText: taskTab.tel.npuAvailable ? qsTr("%1%").arg(taskTab.tel.npu || 0) : qsTr("N/A")
                detail1: taskTab.tel.npuAvailable ? (taskTab.tel.npuName || qsTr("AI NPU")) : qsTr("Not present")
                detail2: taskTab.tel.npuAvailable
                    ? (taskTab.tel.npuState === "active" ? qsTr("Active") : qsTr("Ready · 0W"))
                    : ""
                lineColor: "#2dd4bf"
                history: taskTab.app.npuHistory
                maxValue: 100
            }

            SparklineCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: qsTr("DISK")
                valueText: qsTr("%1 MB/s").arg((Number(taskTab.tel.diskMbs) || 0).toFixed(1))
                detail1: qsTr("R %1 · W %2 MB/s").arg((Number(taskTab.tel.diskReadMbs) || 0).toFixed(1)).arg((Number(taskTab.tel.diskWriteMbs) || 0).toFixed(1))
                detail2: (taskTab.tel.nvmeTemp || 0) > 0
                    ? qsTr("%1/%2 GB · %3°C").arg(taskTab.tel.diskUsedGb || 0).arg(taskTab.tel.diskTotalGb || 0).arg(taskTab.tel.nvmeTemp)
                    : qsTr("%1/%2 GB").arg(taskTab.tel.diskUsedGb || 0).arg(taskTab.tel.diskTotalGb || 0)
                lineColor: Theme.warning
                history: taskTab.app.diskHistory
                maxValue: 80
            }

            SparklineCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: qsTr("NETWORK")
                valueText: taskTab.formatRate((Number(taskTab.tel.netDownBps) || 0) + (Number(taskTab.tel.netUpBps) || 0))
                detail1: qsTr("↓ %1 · ↑ %2").arg(taskTab.formatRate(taskTab.tel.netDownBps)).arg(taskTab.formatRate(taskTab.tel.netUpBps))
                detail2: qsTr("Total ↓%1 ↑%2").arg(taskTab.formatBytesShort(taskTab.tel.netTotalDownBytes)).arg(taskTab.formatBytesShort(taskTab.tel.netTotalUpBytes))
                lineColor: Theme.accentCyan
                history: taskTab.app.netHistory
                maxValue: 40
            }
        }

        // Active Processes Header + Inline Process Search + Memory/CPU Segmented Pill
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 26
            spacing: 8

            Text {
                text: qsTr("Active Processes")
                color: Theme.textPrimary
                font.pixelSize: 12
                font.weight: Font.Bold
            }

            Text {
                text: qsTr("· %1 processes · Uptime: %2").arg(taskTab.tel.procCount || 0).arg(taskTab.formatUptime(taskTab.tel.uptimeSec))
                color: Theme.textSecondary
                font.pixelSize: 11
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Rectangle {
                Layout.preferredWidth: 138
                Layout.preferredHeight: 24
                radius: 12
                color: "#16ffffff"
                border.color: procSearchInput.activeFocus ? Theme.withAlpha(Theme.accent, 0.55) : "#20ffffff"
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 5

                    ReyIcon {
                        Layout.preferredWidth: 11
                        Layout.preferredHeight: 11
                        name: "search"
                        color: Theme.textSecondary
                    }

                    TextInput {
                        id: procSearchInput
                        Layout.fillWidth: true
                        color: Theme.textPrimary
                        font.pixelSize: 11
                        clip: true
                        onTextChanged: taskTab.searchFilter = text
                        onActiveFocusChanged: taskTab.app.inputFocused = activeFocus

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: qsTr("Find process…")
                            color: Theme.textMuted
                            font.pixelSize: 10
                            visible: procSearchInput.text.length === 0
                        }
                    }
                }
            }

            // Segmented Memory | CPU Pill Control
            Rectangle {
                Layout.preferredHeight: 24
                Layout.preferredWidth: 122
                radius: 12
                color: "#14ffffff"
                border.color: Theme.cardBorder
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 2
                    spacing: 2

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 10
                        color: taskTab.sortBy === "mem" ? "#2effffff" : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: qsTr("Memory")
                            color: taskTab.sortBy === "mem" ? "#ffffff" : Theme.textSecondary
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: taskTab.sortBy = "mem"
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 10
                        color: taskTab.sortBy === "cpu" ? "#2effffff" : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: qsTr("CPU")
                            color: taskTab.sortBy === "cpu" ? "#ffffff" : Theme.textSecondary
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: taskTab.sortBy = "cpu"
                        }
                    }
                }
            }

            Rectangle {
                Layout.preferredHeight: 24
                Layout.preferredWidth: 26
                radius: 12
                color: sysMonArea.containsMouse ? "#28ffffff" : "#14ffffff"
                border.color: Theme.cardBorder
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: "↗"
                    color: Theme.textPrimary
                    font.pixelSize: 12
                }
                MouseArea {
                    id: sysMonArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        taskTab.app.closePanel();
                        taskTab.app.openSystemTool("system_monitor");
                    }
                }
            }
        }

        // Filtered Process List
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 16
            color: "#10ffffff"
            border.color: "#18ffffff"
            border.width: 1
            clip: true

            ListView {
                anchors.fill: parent
                anchors.margins: 4
                clip: true
                spacing: 2
                model: taskTab.filteredProcs()

                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: 27
                    radius: 9
                    color: pArea.containsMouse ? "#1cffffff" : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 6
                        spacing: 10

                        Rectangle {
                            Layout.preferredWidth: 6
                            Layout.preferredHeight: 6
                            radius: 3
                            color: taskTab.sortBy === "mem" ? Theme.purple : Theme.accent
                        }

                        Text {
                            text: modelData.name || ""
                            color: Theme.textPrimary
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            text: qsTr("%1%").arg((Number(modelData.cpu) || 0).toFixed(1))
                            color: taskTab.sortBy === "cpu" ? Theme.accentCyan : Theme.textSecondary
                            font.pixelSize: 11
                            font.weight: taskTab.sortBy === "cpu" ? Font.DemiBold : Font.Normal
                            Layout.preferredWidth: 52
                            horizontalAlignment: Text.AlignRight
                        }

                        Text {
                            text: taskTab.formatMem(modelData.memMb)
                            color: taskTab.sortBy === "mem" ? Theme.purple : Theme.textSecondary
                            font.pixelSize: 11
                            font.weight: taskTab.sortBy === "mem" ? Font.DemiBold : Font.Normal
                            Layout.preferredWidth: 72
                            horizontalAlignment: Text.AlignRight
                        }

                        Rectangle {
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            radius: 10
                            color: killArea.containsMouse ? Theme.danger : "#16ffffff"

                            Text {
                                anchors.centerIn: parent
                                text: "✕"
                                color: killArea.containsMouse ? "#ffffff" : Theme.textSecondary
                                font.pixelSize: 9
                            }

                            MouseArea {
                                id: killArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: taskTab.app.killProcess(modelData.pid)
                            }
                        }
                    }

                    MouseArea {
                        id: pArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.NoButton
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: taskTab.filteredProcs().length === 0
                    text: qsTr("No matching processes")
                    color: Theme.textMuted
                    font.pixelSize: 12
                }
            }
        }
    }
}
