// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import ".."

Rectangle {
    id: card

    property string title: "CPU"
    property string valueText: "0%"
    property string detail1: ""
    property string detail2: ""
    property color lineColor: Theme.accent
    property var history: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property real maxValue: 100

    radius: 16
    color: Theme.cardBg
    border.color: Theme.cardBorder
    border.width: 1

    onHistoryChanged: sparkCanvas.requestPaint()
    onLineColorChanged: sparkCanvas.requestPaint()

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 9
        anchors.rightMargin: 9
        anchors.topMargin: 8
        anchors.bottomMargin: 7
        spacing: 2

        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            Text {
                text: card.title
                color: Theme.textMuted
                font.pixelSize: 10
                font.weight: Font.DemiBold
                font.letterSpacing: 0.4
            }

            Item { Layout.fillWidth: true }

            Text {
                text: card.valueText
                color: Theme.textPrimary
                font.pixelSize: 12
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
        }

        Text {
            visible: card.detail1.length > 0
            Layout.fillWidth: true
            text: card.detail1
            color: card.lineColor
            font.pixelSize: 10
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }

        Text {
            visible: card.detail2.length > 0
            Layout.fillWidth: true
            text: card.detail2
            color: Theme.textSecondary
            font.pixelSize: 10
            elide: Text.ElideRight
        }

        Canvas {
            id: sparkCanvas
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 24
            antialiasing: true

            onPaint: {
                const ctx = getContext("2d");
                const w = width;
                const h = height;
                ctx.clearRect(0, 0, w, h);
                const pts = card.history || [];
                if (pts.length < 2 || w <= 4 || h <= 4)
                    return;

                const maxV = Math.max(1, card.maxValue);
                const stepX = (w - 8) / (pts.length - 1);
                const coords = [];
                for (let i = 0; i < pts.length; ++i) {
                    const v = Math.max(0, Math.min(maxV, Number(pts[i]) || 0));
                    coords.push({
                        x: 4 + i * stepX,
                        y: h - 4 - (v / maxV) * (h - 8)
                    });
                }

                function traceSmoothCurve() {
                    ctx.moveTo(coords[0].x, coords[0].y);
                    for (let i = 0; i < coords.length - 1; ++i) {
                        const midX = (coords[i].x + coords[i + 1].x) / 2;
                        const midY = (coords[i].y + coords[i + 1].y) / 2;
                        ctx.quadraticCurveTo(coords[i].x, coords[i].y, midX, midY);
                    }
                    const last = coords[coords.length - 1];
                    ctx.lineTo(last.x, last.y);
                }

                ctx.beginPath();
                traceSmoothCurve();
                ctx.lineTo(coords[coords.length - 1].x, h - 1);
                ctx.lineTo(coords[0].x, h - 1);
                ctx.closePath();

                const fillGrad = ctx.createLinearGradient(0, 0, 0, h);
                fillGrad.addColorStop(0.0, Qt.rgba(card.lineColor.r, card.lineColor.g, card.lineColor.b, 0.24));
                fillGrad.addColorStop(1.0, Qt.rgba(card.lineColor.r, card.lineColor.g, card.lineColor.b, 0.0));
                ctx.fillStyle = fillGrad;
                ctx.fill();

                ctx.beginPath();
                traceSmoothCurve();
                ctx.strokeStyle = card.lineColor;
                ctx.lineWidth = 1.9;
                ctx.lineCap = "round";
                ctx.lineJoin = "round";
                ctx.stroke();

                const end = coords[coords.length - 1];
                ctx.beginPath();
                ctx.arc(end.x, end.y, 2.7, 0, Math.PI * 2);
                ctx.fillStyle = card.lineColor;
                ctx.fill();
            }
        }
    }
}
