// SPDX-License-Identifier: MIT
import QtQuick

Rectangle {
    id: qrBox

    property var matrix: []
    property int quietModules: 3

    radius: 14
    color: "#ffffff"

    onMatrixChanged: qrCanvas.requestPaint()

    Canvas {
        id: qrCanvas
        anchors.fill: parent
        anchors.margins: 8
        antialiasing: false

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            ctx.fillStyle = "#ffffff";
            ctx.fillRect(0, 0, width, height);

            const rows = qrBox.matrix;
            if (!rows || rows.length === 0)
                return;
            const n = rows.length;
            const q = qrBox.quietModules;
            const total = n + q * 2;
            const side = Math.min(width, height);
            const cell = Math.floor(side / total);
            if (cell < 1)
                return;
            const offsetX = Math.floor((width - cell * total) / 2);
            const offsetY = Math.floor((height - cell * total) / 2);

            ctx.fillStyle = "#000000";
            for (let r = 0; r < n; ++r) {
                const rowStr = String(rows[r] || "");
                for (let c = 0; c < n; ++c) {
                    if (rowStr.charAt(c) === "1") {
                        ctx.fillRect(offsetX + (c + q) * cell, offsetY + (r + q) * cell, cell, cell);
                    }
                }
            }
        }
    }
}
