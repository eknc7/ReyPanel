// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Window
import ".."

Item {
    id: notchBg

    property real shoulderRadius: 18
    property real bottomRadius: 24
    property real surfaceOpacity: 0.97
    property bool topFlush: true
    property bool nativeBlurActive: false
    property color surfaceColor: "#000000"
    property color surfaceAltColor: "#07080b"
    property color accentRimColor: "#24ffffff"
    property color ambientGlowColor: "transparent"
    property real ambientGlowOpacity: 0.0
    property real ambientCenterX: 0.25

    function repaint() {
        canvas.requestPaint();
    }

    Behavior on surfaceColor { ColorAnimation { duration: 360; easing.type: Easing.OutCubic } }
    Behavior on surfaceAltColor { ColorAnimation { duration: 360; easing.type: Easing.OutCubic } }
    Behavior on accentRimColor { ColorAnimation { duration: 360; easing.type: Easing.OutCubic } }
    Behavior on ambientGlowColor { ColorAnimation { duration: 420; easing.type: Easing.OutCubic } }
    Behavior on ambientGlowOpacity { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()
    onVisibleChanged: if (visible) canvas.requestPaint()
    onSurfaceOpacityChanged: canvas.requestPaint()
    onNativeBlurActiveChanged: canvas.requestPaint()
    onSurfaceColorChanged: canvas.requestPaint()
    onSurfaceAltColorChanged: canvas.requestPaint()
    onAccentRimColorChanged: canvas.requestPaint()
    onAmbientGlowColorChanged: canvas.requestPaint()
    onAmbientGlowOpacityChanged: canvas.requestPaint()

    Connections {
        target: notchBg.Window.window
        function onVisibleChanged() {
            if (notchBg.Window.window && notchBg.Window.window.visible && notchBg.visible)
                canvas.requestPaint();
        }
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        antialiasing: true
        renderStrategy: Canvas.Cooperative

        onAvailableChanged: if (available) requestPaint()
        onVisibleChanged: if (visible) requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            const w = width;
            const h = height;
            if (w <= 4 || h <= 4)
                return;

            ctx.clearRect(0, 0, w, h);

            const sr = notchBg.topFlush ? Math.min(notchBg.shoulderRadius, w * 0.14, h * 0.48) : 0;
            const br = Math.min(notchBg.bottomRadius, (w - sr * 2) * 0.48, h * 0.48);
            const leftX = sr;
            const rightX = w - sr;

            function traceNotchPath(inset) {
                const i = inset || 0;
                ctx.beginPath();
                if (notchBg.topFlush) {
                    ctx.moveTo(i, i);
                    ctx.quadraticCurveTo(leftX + i, i, leftX + i, sr);
                    ctx.lineTo(leftX + i, h - br - i);
                    ctx.quadraticCurveTo(leftX + i, h - i, leftX + br, h - i);
                    ctx.lineTo(rightX - br, h - i);
                    ctx.quadraticCurveTo(rightX - i, h - i, rightX - i, h - br - i);
                    ctx.lineTo(rightX - i, sr);
                    ctx.quadraticCurveTo(rightX - i, i, w - i, i);
                    ctx.closePath();
                } else {
                    const r = Math.min(br, (h - i * 2) / 2);
                    ctx.roundedRect(i, i, w - i * 2, h - i * 2, r, r);
                }
            }

            ctx.save();
            traceNotchPath(0);

            // Pure Apple Dynamic Island obsidian surface (zero muddy fills; crisp & unmistakable over any wallpaper)
            const op = notchBg.nativeBlurActive
                ? Math.max(0.76, Math.min(0.92, notchBg.surfaceOpacity * 0.88))
                : Math.max(0.92, Math.min(0.99, notchBg.surfaceOpacity));
            const c0 = Qt.color(notchBg.surfaceColor);
            const c1 = Qt.color(notchBg.surfaceAltColor);

            const baseGrad = ctx.createLinearGradient(0, 0, 0, h);
            baseGrad.addColorStop(0.0, Qt.rgba(c0.r, c0.g, c0.b, Math.min(1.0, op + 0.02)));
            baseGrad.addColorStop(0.65, Qt.rgba((c0.r + c1.r) * 0.5, (c0.g + c1.g) * 0.5, (c0.b + c1.b) * 0.5, op));
            baseGrad.addColorStop(1.0, Qt.rgba(c1.r, c1.g, c1.b, op));
            ctx.fillStyle = baseGrad;
            ctx.fill();

            ctx.clip();

            // Optional tasteful Apple ambient song halo (soft radial falloff <= 0.22 opacity — NEVER muddy!)
            if (notchBg.ambientGlowOpacity > 0.01) {
                const g = Qt.color(notchBg.ambientGlowColor);
                const cx = leftX + (rightX - leftX) * notchBg.ambientCenterX;
                const cy = h * 0.52;
                const rad = Math.max(h * 1.4, (rightX - leftX) * 0.42);
                const halo = ctx.createRadialGradient(cx, cy, 4, cx, cy, rad);
                halo.addColorStop(0.0, Qt.rgba(g.r, g.g, g.b, Math.min(0.24, notchBg.ambientGlowOpacity)));
                halo.addColorStop(0.55, Qt.rgba(g.r, g.g, g.b, Math.min(0.09, notchBg.ambientGlowOpacity * 0.35)));
                halo.addColorStop(1.0, Qt.rgba(g.r, g.g, g.b, 0.0));
                ctx.fillStyle = halo;
                ctx.fillRect(leftX, 0, rightX - leftX, h);
            }

            // Ultra-subtle top optical sheen
            const topSheen = ctx.createLinearGradient(0, 0, 0, Math.min(28, h * 0.45));
            topSheen.addColorStop(0.0, "rgba(255, 255, 255, 0.045)");
            topSheen.addColorStop(1.0, "rgba(255, 255, 255, 0.0)");
            ctx.fillStyle = topSheen;
            ctx.fillRect(leftX, 0, rightX - leftX, Math.min(28, h * 0.45));

            // Crisp 1px Apple Dark-Mode Keyline Rim separating #000000 cleanly from dark/light backgrounds
            const rimC = Qt.color(notchBg.accentRimColor);
            const rimGrad = ctx.createLinearGradient(0, 0, 0, h);
            rimGrad.addColorStop(0.0, Qt.rgba(rimC.r, rimC.g, rimC.b, Math.min(0.22, rimC.a * 0.75)));
            rimGrad.addColorStop(0.55, Qt.rgba(rimC.r, rimC.g, rimC.b, Math.min(0.28, rimC.a)));
            rimGrad.addColorStop(1.0, Qt.rgba(rimC.r, rimC.g, rimC.b, Math.min(0.42, rimC.a * 1.25)));

            ctx.beginPath();
            if (notchBg.topFlush) {
                ctx.moveTo(0.5, 0.5);
                ctx.quadraticCurveTo(leftX + 0.5, 0.5, leftX + 0.5, sr);
                ctx.lineTo(leftX + 0.5, h - br);
                ctx.quadraticCurveTo(leftX + 0.5, h - 0.5, leftX + br, h - 0.5);
                ctx.lineTo(rightX - br, h - 0.5);
                ctx.quadraticCurveTo(rightX - 0.5, h - 0.5, rightX - 0.5, h - br);
                ctx.lineTo(rightX - 0.5, sr);
                ctx.quadraticCurveTo(rightX - 0.5, 0.5, w - 0.5, 0.5);
            } else {
                const r = Math.min(br, h / 2);
                ctx.roundedRect(0.5, 0.5, w - 1, h - 1, r, r);
            }
            ctx.strokeStyle = rimGrad;
            ctx.lineWidth = 1.0;
            ctx.stroke();

            ctx.restore();
        }
    }
}
