// SPDX-License-Identifier: MIT
import QtQuick
import ".."

Item {
    id: wavy

    property real fraction: 0.35
    property bool playing: false
    property color accentColor: Theme.textPrimary
    property color trackColor: "#2effffff"
    property real phase: 0

    signal seeked(real newFraction)

    implicitHeight: 20
    implicitWidth: 400

    NumberAnimation on phase {
        from: 0
        to: Math.PI * 2
        duration: 2100
        loops: Animation.Infinite
        running: wavy.playing && wavy.visible
    }

    onPhaseChanged: waveCanvas.requestPaint()
    onFractionChanged: waveCanvas.requestPaint()
    onPlayingChanged: waveCanvas.requestPaint()
    onWidthChanged: waveCanvas.requestPaint()

    Canvas {
        id: waveCanvas
        anchors.fill: parent
        antialiasing: true

        onPaint: {
            const ctx = getContext("2d");
            const w = width;
            const h = height;
            if (w <= 4 || h <= 4)
                return;

            ctx.clearRect(0, 0, w, h);

            const midY = h / 2;
            const pad = 4;
            const usable = Math.max(1, w - pad * 2);
            const frac = Math.max(0, Math.min(1, wavy.fraction));
            const splitX = pad + usable * frac;

            if (splitX < w - pad) {
                ctx.beginPath();
                ctx.moveTo(splitX + 4, midY);
                ctx.lineTo(w - pad, midY);
                ctx.strokeStyle = wavy.trackColor;
                ctx.lineWidth = 2.6;
                ctx.lineCap = "round";
                ctx.stroke();
            }

            if (splitX > pad + 2) {
                const amp = wavy.playing ? 2.4 : 0.0;
                const freq = 0.22;
                ctx.beginPath();
                for (let x = pad; x <= splitX - 3; x += 2) {
                    const y = midY + Math.sin((x - pad) * freq - wavy.phase) * amp;
                    if (x === pad)
                        ctx.moveTo(x, y);
                    else
                        ctx.lineTo(x, y);
                }
                ctx.strokeStyle = wavy.accentColor;
                ctx.lineWidth = 2.8;
                ctx.lineCap = "round";
                ctx.lineJoin = "round";
                ctx.stroke();
            }

            ctx.fillStyle = "#ffffff";
            ctx.beginPath();
            ctx.roundedRect(splitX - 2, midY - 6.5, 4, 13, 2, 2);
            ctx.fill();
        }
    }

    MouseArea {
        id: scrubArea
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        preventStealing: true

        function emitAt(x) {
            const pad = 4;
            const usable = Math.max(1, width - pad * 2);
            const f = Math.max(0, Math.min(1, (x - pad) / usable));
            wavy.fraction = f;
            wavy.seeked(f);
        }

        onPressed: (mouse) => {
            mouse.accepted = true;
            emitAt(mouse.x);
        }
        onPositionChanged: (mouse) => {
            if (pressed)
                emitAt(mouse.x);
        }
    }
}
