// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Window

// Invisible top-center screen-edge hotspot (3px tall) right at y=0:
// - When the compact island dodged out of the way for browser tabs, touching y=0..2 IMMEDIATELY recalls
//   the compact island interactively so you can pause/skip music or click status icons!
// - Holding on the top edge (380ms) expands the full Dynamic Island.
Window {
    id: edgeWin

    required property var app

    // Start strictly hidden so LayerShellQt attaches before the first Wayland surface is created
    visible: false
    transientParent: null
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint

    width: 560
    height: 3

    readonly property bool blockedByFullscreen: app.hideInFullscreen && app.activeWindowFullscreen
    readonly property bool edgeDesiredVisible: !app.panelOpen && !blockedByFullscreen

    function handleTopEdgeEnter() {
        if (!edgeDesiredVisible)
            return;
        // When an app window is open at the top, NEVER auto-expand the large panel on hover —
        // ONLY recall the compact Apple Dynamic Island interactively (click an icon if you want the full panel).
        if (app.activeWindowMaximized) {
            dwellTimer.stop();
            app.recallIslandFromTopEdge();
            return;
        }
        dwellTimer.interval = 220;
        dwellTimer.restart();
    }

    Timer {
        id: dwellTimer
        interval: 220
        repeat: false
        onTriggered: {
            if (!edgeWin.app.panelOpen && !edgeWin.blockedByFullscreen && !edgeWin.app.activeWindowMaximized)
                edgeWin.app.openPanel();
        }
    }

    Component.onCompleted: {
        if (typeof waylandBridge !== "undefined")
            waylandBridge.configureWindow(edgeWin, true, false);
        visible = edgeDesiredVisible;
    }

    onEdgeDesiredVisibleChanged: {
        if (!edgeDesiredVisible)
            dwellTimer.stop();
        else if (typeof waylandBridge !== "undefined")
            waylandBridge.configureWindow(edgeWin, true, false);
        visible = edgeDesiredVisible;
    }

    Connections {
        target: (typeof waylandBridge !== "undefined") ? waylandBridge : null
        function onWindowPointerEntered(win) {
            if (win === edgeWin)
                edgeWin.handleTopEdgeEnter();
        }
        function onWindowPointerLeft(win) {
            if (win === edgeWin)
                dwellTimer.stop();
        }
    }

    Item {
        anchors.fill: parent

        HoverHandler {
            onHoveredChanged: {
                if (hovered)
                    edgeWin.handleTopEdgeEnter();
                else
                    dwellTimer.stop();
            }
        }
    }
}
