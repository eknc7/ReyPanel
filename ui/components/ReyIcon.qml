// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Window

Canvas {
    id: iconCanvas

    property string name: "controls"
    property color color: "#f5f5f7"
    property real strokeWidth: 1.65

    implicitWidth: 18
    implicitHeight: 18
    antialiasing: true

    onNameChanged: requestPaint()
    onColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onAvailableChanged: if (available) requestPaint()

    Connections {
        target: iconCanvas.Window.window
        function onVisibleChanged() {
            if (iconCanvas.Window.window && iconCanvas.Window.window.visible && iconCanvas.visible)
                iconCanvas.requestPaint();
        }
    }

    onPaint: {
        const ctx = getContext("2d");
        const w = width;
        const h = height;
        ctx.clearRect(0, 0, w, h);
        ctx.save();
        ctx.scale(w / 24.0, h / 24.0);
        ctx.strokeStyle = color;
        ctx.fillStyle = color;
        ctx.lineWidth = strokeWidth;
        ctx.lineCap = "round";
        ctx.lineJoin = "round";

        if (name === "music") {
            ctx.beginPath();
            ctx.moveTo(9, 17.5);
            ctx.lineTo(9, 6);
            ctx.lineTo(19.5, 4.2);
            ctx.lineTo(19.5, 15.5);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(6.5, 17.5, 2.5, 0, Math.PI * 2);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(17, 15.5, 2.5, 0, Math.PI * 2);
            ctx.stroke();
        } else if (name === "search") {
            ctx.beginPath();
            ctx.arc(10.5, 10.5, 6.4, 0, Math.PI * 2);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(15.4, 15.4);
            ctx.lineTo(20.2, 20.2);
            ctx.stroke();
        } else if (name === "ai" || name === "sparkle") {
            // Four-point sparkle 4-point star + tiny accent star
            ctx.beginPath();
            ctx.moveTo(11, 3.5);
            ctx.quadraticCurveTo(11.4, 10.6, 18.5, 11);
            ctx.quadraticCurveTo(11.4, 11.4, 11, 18.5);
            ctx.quadraticCurveTo(10.6, 11.4, 3.5, 11);
            ctx.quadraticCurveTo(10.6, 10.6, 11, 3.5);
            ctx.closePath();
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(18.5, 15.5);
            ctx.lineTo(18.5, 20.5);
            ctx.moveTo(16, 18);
            ctx.lineTo(21, 18);
            ctx.stroke();
        } else if (name === "calendar") {
            ctx.beginPath();
            ctx.roundedRect(4, 5, 16, 15, 3, 3);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(4, 10);
            ctx.lineTo(20, 10);
            ctx.moveTo(8.5, 3.2);
            ctx.lineTo(8.5, 6.5);
            ctx.moveTo(15.5, 3.2);
            ctx.lineTo(15.5, 6.5);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(8.8, 14.5, 1, 0, Math.PI * 2);
            ctx.arc(12, 14.5, 1, 0, Math.PI * 2);
            ctx.arc(15.2, 14.5, 1, 0, Math.PI * 2);
            ctx.fill();
        } else if (name === "notes") {
            ctx.beginPath();
            ctx.roundedRect(5, 4, 14, 16, 2.8, 2.8);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(8.5, 9);
            ctx.lineTo(15.5, 9);
            ctx.moveTo(8.5, 12.5);
            ctx.lineTo(15.5, 12.5);
            ctx.moveTo(8.5, 16);
            ctx.lineTo(12.8, 16);
            ctx.stroke();
        } else if (name === "widgets") {
            ctx.beginPath();
            ctx.roundedRect(4, 4, 6.8, 6.8, 2, 2);
            ctx.roundedRect(13.2, 4, 6.8, 6.8, 2, 2);
            ctx.roundedRect(4, 13.2, 6.8, 6.8, 2, 2);
            ctx.roundedRect(13.2, 13.2, 6.8, 6.8, 2, 2);
            ctx.stroke();
        } else if (name === "tools") {
            ctx.beginPath();
            ctx.moveTo(14.5, 6.5);
            ctx.lineTo(17.5, 9.5);
            ctx.moveTo(4.8, 19.2);
            ctx.lineTo(13.8, 10.2);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(16.8, 7.2, 3.6, 0.65, Math.PI * 1.85);
            ctx.stroke();
        } else if (name === "shelf" || name === "tray") {
            ctx.beginPath();
            ctx.roundedRect(4, 5, 16, 14, 3, 3);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(4, 13);
            ctx.lineTo(8.8, 13);
            ctx.quadraticCurveTo(10, 15.8, 12, 15.8);
            ctx.quadraticCurveTo(14, 15.8, 15.2, 13);
            ctx.lineTo(20, 13);
            ctx.stroke();
        } else if (name === "taskmgr") {
            ctx.beginPath();
            ctx.roundedRect(3.5, 4.5, 17, 15, 3, 3);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(6.2, 12.8);
            ctx.lineTo(9, 12.8);
            ctx.lineTo(11, 8.2);
            ctx.lineTo(13.5, 15.8);
            ctx.lineTo(15.5, 11.8);
            ctx.lineTo(17.8, 11.8);
            ctx.stroke();
        } else if (name === "clipboard") {
            ctx.beginPath();
            ctx.roundedRect(5.5, 6, 10, 14, 2.2, 2.2);
            ctx.stroke();
            ctx.beginPath();
            ctx.roundedRect(9, 4, 9.5, 14, 2.2, 2.2);
            ctx.stroke();
        } else if (name === "notifications") {
            ctx.beginPath();
            ctx.moveTo(6, 16.5);
            ctx.lineTo(18, 16.5);
            ctx.lineTo(16.8, 14.5);
            ctx.lineTo(16.8, 10);
            ctx.arc(12, 10, 4.8, 0, Math.PI, true);
            ctx.lineTo(7.2, 14.5);
            ctx.closePath();
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 19, 1.5, 0, Math.PI);
            ctx.stroke();
        } else if (name === "controls") {
            // Control Center double toggle pills icon!
            ctx.beginPath();
            ctx.roundedRect(4, 5.2, 16, 5.6, 2.8, 2.8);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(16.8, 8, 1.7, 0, Math.PI * 2);
            ctx.fill();
            ctx.beginPath();
            ctx.roundedRect(4, 13.2, 16, 5.6, 2.8, 2.8);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(7.2, 16, 1.7, 0, Math.PI * 2);
            ctx.fill();
        } else if (name === "settings") {
            ctx.beginPath();
            ctx.arc(12, 12, 3.2, 0, Math.PI * 2);
            ctx.stroke();
            for (let i = 0; i < 8; ++i) {
                const a = i * Math.PI / 4;
                ctx.beginPath();
                ctx.moveTo(12 + Math.cos(a) * 5.6, 12 + Math.sin(a) * 5.6);
                ctx.lineTo(12 + Math.cos(a) * 8.4, 12 + Math.sin(a) * 8.4);
                ctx.stroke();
            }
        } else if (name === "sun") {
            ctx.beginPath();
            ctx.arc(12, 12, 4.0, 0, Math.PI * 2);
            ctx.stroke();
            for (let i = 0; i < 8; ++i) {
                const a = i * Math.PI / 4;
                ctx.beginPath();
                ctx.moveTo(12 + Math.cos(a) * 6.5, 12 + Math.sin(a) * 6.5);
                ctx.lineTo(12 + Math.cos(a) * 9.0, 12 + Math.sin(a) * 9.0);
                ctx.stroke();
            }
        } else if (name === "volume") {
            ctx.beginPath();
            ctx.moveTo(4.5, 9.5);
            ctx.lineTo(8.5, 9.5);
            ctx.lineTo(13, 5.5);
            ctx.lineTo(13, 18.5);
            ctx.lineTo(8.5, 14.5);
            ctx.lineTo(4.5, 14.5);
            ctx.closePath();
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(14.5, 12, 3.1, -0.72, 0.72);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(14.5, 12, 5.6, -0.72, 0.72);
            ctx.stroke();
        } else if (name === "mute") {
            ctx.beginPath();
            ctx.moveTo(4.5, 9.5);
            ctx.lineTo(8.5, 9.5);
            ctx.lineTo(13, 5.5);
            ctx.lineTo(13, 18.5);
            ctx.lineTo(8.5, 14.5);
            ctx.lineTo(4.5, 14.5);
            ctx.closePath();
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(16, 9);
            ctx.lineTo(20.5, 15);
            ctx.moveTo(20.5, 9);
            ctx.lineTo(16, 15);
            ctx.stroke();
        } else if (name === "wifi") {
            ctx.beginPath();
            ctx.arc(12, 18, 1.3, 0, Math.PI * 2);
            ctx.fill();
            ctx.beginPath();
            ctx.arc(12, 18, 4.8, -Math.PI * 0.78, -Math.PI * 0.22);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 18, 8.6, -Math.PI * 0.78, -Math.PI * 0.22);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 18, 12.2, -Math.PI * 0.75, -Math.PI * 0.25);
            ctx.stroke();
        } else if (name === "bluetooth") {
            ctx.beginPath();
            ctx.moveTo(7.5, 8);
            ctx.lineTo(16.5, 16);
            ctx.lineTo(12, 20.5);
            ctx.lineTo(12, 3.5);
            ctx.lineTo(16.5, 8);
            ctx.lineTo(7.5, 16);
            ctx.stroke();
        } else if (name === "moon") {
            ctx.beginPath();
            ctx.arc(13, 12, 6.8, 0.6, Math.PI * 1.65);
            ctx.quadraticCurveTo(10, 12, 18.4, 15.7);
            ctx.stroke();
        } else if (name === "hdr") {
            ctx.beginPath();
            ctx.roundedRect(3, 6.5, 18, 11, 3, 3);
            ctx.stroke();
            ctx.font = "bold 7.2px sans-serif";
            ctx.textAlign = "center";
            ctx.textBaseline = "middle";
            ctx.fillText("HDR", 12, 12.4);
        } else if (name === "leaf") {
            ctx.beginPath();
            ctx.moveTo(6, 19);
            ctx.quadraticCurveTo(6, 7, 19, 5);
            ctx.quadraticCurveTo(18, 17, 6, 19);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(6, 19);
            ctx.lineTo(13, 12);
            ctx.stroke();
        } else if (name === "camera") {
            ctx.beginPath();
            ctx.roundedRect(3.5, 6.5, 17, 12.5, 3, 3);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 12.8, 3.2, 0, Math.PI * 2);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(8, 6.5);
            ctx.lineTo(9.5, 4.5);
            ctx.lineTo(14.5, 4.5);
            ctx.lineTo(16, 6.5);
            ctx.stroke();
        } else if (name === "play") {
            ctx.beginPath();
            ctx.moveTo(7.5, 4.8);
            ctx.lineTo(19.2, 12);
            ctx.lineTo(7.5, 19.2);
            ctx.closePath();
            ctx.fill();
        } else if (name === "pause") {
            ctx.beginPath();
            ctx.roundedRect(6.5, 4.8, 3.8, 14.4, 1.4, 1.4);
            ctx.roundedRect(13.7, 4.8, 3.8, 14.4, 1.4, 1.4);
            ctx.fill();
        } else if (name === "prev") {
            ctx.beginPath();
            ctx.moveTo(11.5, 6.5);
            ctx.lineTo(4.5, 12);
            ctx.lineTo(11.5, 17.5);
            ctx.closePath();
            ctx.fill();
            ctx.beginPath();
            ctx.moveTo(19.5, 6.5);
            ctx.lineTo(12.5, 12);
            ctx.lineTo(19.5, 17.5);
            ctx.closePath();
            ctx.fill();
        } else if (name === "next") {
            ctx.beginPath();
            ctx.moveTo(4.5, 6.5);
            ctx.lineTo(11.5, 12);
            ctx.lineTo(4.5, 17.5);
            ctx.closePath();
            ctx.fill();
            ctx.beginPath();
            ctx.moveTo(12.5, 6.5);
            ctx.lineTo(19.5, 12);
            ctx.lineTo(12.5, 17.5);
            ctx.closePath();
            ctx.fill();
        } else if (name === "pin") {
            ctx.beginPath();
            ctx.moveTo(12, 17);
            ctx.lineTo(12, 21);
            ctx.moveTo(7, 14);
            ctx.lineTo(17, 14);
            ctx.lineTo(15, 11);
            ctx.lineTo(15, 5);
            ctx.lineTo(16.5, 4);
            ctx.lineTo(7.5, 4);
            ctx.lineTo(9, 5);
            ctx.lineTo(9, 11);
            ctx.closePath();
            ctx.stroke();
        } else if (name === "folder") {
            ctx.beginPath();
            ctx.moveTo(3.5, 7.5);
            ctx.quadraticCurveTo(3.5, 5.5, 5.5, 5.5);
            ctx.lineTo(9.5, 5.5);
            ctx.lineTo(11.5, 7.5);
            ctx.lineTo(18.5, 7.5);
            ctx.quadraticCurveTo(20.5, 7.5, 20.5, 9.5);
            ctx.lineTo(20.5, 17.5);
            ctx.quadraticCurveTo(20.5, 19.5, 18.5, 19.5);
            ctx.lineTo(5.5, 19.5);
            ctx.quadraticCurveTo(3.5, 19.5, 3.5, 17.5);
            ctx.closePath();
            ctx.stroke();
        } else if (name === "file") {
            ctx.beginPath();
            ctx.moveTo(6, 4);
            ctx.lineTo(14, 4);
            ctx.lineTo(18.5, 8.5);
            ctx.lineTo(18.5, 19.5);
            ctx.lineTo(6, 19.5);
            ctx.closePath();
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(14, 4);
            ctx.lineTo(14, 8.5);
            ctx.lineTo(18.5, 8.5);
            ctx.stroke();
        } else if (name === "terminal") {
            ctx.beginPath();
            ctx.roundedRect(3.5, 5, 17, 14, 3, 3);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(7.5, 9.5);
            ctx.lineTo(10.5, 12);
            ctx.lineTo(7.5, 14.5);
            ctx.moveTo(12.5, 14.5);
            ctx.lineTo(16.5, 14.5);
            ctx.stroke();
        } else if (name === "display") {
            ctx.beginPath();
            ctx.roundedRect(3.5, 4.5, 17, 11.5, 2.2, 2.2);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(9, 19.5);
            ctx.lineTo(15, 19.5);
            ctx.moveTo(12, 16);
            ctx.lineTo(12, 19.5);
            ctx.stroke();
        } else if (name === "lock") {
            ctx.beginPath();
            ctx.roundedRect(5.5, 10.5, 13, 9, 2.5, 2.5);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 10.5, 3.6, Math.PI, 0);
            ctx.stroke();
        } else if (name === "trash") {
            ctx.beginPath();
            ctx.moveTo(4.5, 6.5);
            ctx.lineTo(19.5, 6.5);
            ctx.moveTo(9.5, 6.5);
            ctx.lineTo(9.5, 4.5);
            ctx.lineTo(14.5, 4.5);
            ctx.lineTo(14.5, 6.5);
            ctx.moveTo(6.5, 6.5);
            ctx.lineTo(7.5, 19.5);
            ctx.lineTo(16.5, 19.5);
            ctx.lineTo(17.5, 6.5);
            ctx.stroke();
        } else if (name === "link") {
            ctx.beginPath();
            ctx.roundedRect(3.5, 9, 8.5, 6, 3, 3);
            ctx.roundedRect(12, 9, 8.5, 6, 3, 3);
            ctx.stroke();
        } else if (name === "crop") {
            ctx.beginPath();
            ctx.moveTo(7, 4);
            ctx.lineTo(7, 17);
            ctx.lineTo(20, 17);
            ctx.moveTo(4, 7);
            ctx.lineTo(17, 7);
            ctx.lineTo(17, 20);
            ctx.stroke();
        } else if (name === "clock") {
            ctx.beginPath();
            ctx.arc(12, 12, 8, 0, Math.PI * 2);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(12, 7.5);
            ctx.lineTo(12, 12);
            ctx.lineTo(15.2, 13.8);
            ctx.stroke();
        } else if (name === "window") {
            ctx.beginPath();
            ctx.roundedRect(3.5, 5, 17, 14, 2.8, 2.8);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(3.5, 9.2);
            ctx.lineTo(20.5, 9.2);
            ctx.stroke();
        } else if (name === "image") {
            ctx.beginPath();
            ctx.roundedRect(3.5, 5, 17, 14, 2.8, 2.8);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(8.5, 9.5, 1.5, 0, Math.PI * 2);
            ctx.fill();
            ctx.beginPath();
            ctx.moveTo(4.5, 17);
            ctx.lineTo(10, 12);
            ctx.lineTo(13.5, 15);
            ctx.lineTo(16.5, 12.5);
            ctx.lineTo(19.8, 16.5);
            ctx.stroke();
        } else if (name === "app") {
            ctx.beginPath();
            ctx.roundedRect(4.5, 4.5, 15, 15, 4, 4);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 12, 2.6, 0, Math.PI * 2);
            ctx.stroke();
        } else if (name === "location") {
            // Navigation location navigation arrow
            ctx.beginPath();
            ctx.moveTo(4, 11.2);
            ctx.lineTo(19.5, 4.5);
            ctx.lineTo(12.8, 20);
            ctx.lineTo(11, 13);
            ctx.closePath();
            ctx.stroke();
        } else if (name === "lyrics") {
            // Speech-bubble quote speech-bubble quote icon
            ctx.beginPath();
            ctx.roundedRect(3.5, 4.5, 17, 12.5, 3.2, 3.2);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(8, 17);
            ctx.lineTo(6.5, 20.5);
            ctx.lineTo(11.5, 17);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(7.5, 9.2);
            ctx.lineTo(16.5, 9.2);
            ctx.moveTo(7.5, 12.6);
            ctx.lineTo(13.5, 12.6);
            ctx.stroke();
        } else if (name === "translate") {
            // Clean globe/language icon
            ctx.beginPath();
            ctx.arc(12, 12, 8.2, 0, Math.PI * 2);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(4.2, 12);
            ctx.lineTo(19.8, 12);
            ctx.moveTo(12, 3.8);
            ctx.quadraticCurveTo(15.8, 12, 12, 20.2);
            ctx.moveTo(12, 3.8);
            ctx.quadraticCurveTo(8.2, 12, 12, 20.2);
            ctx.stroke();
        } else if (name === "plus") {
            ctx.beginPath();
            ctx.moveTo(12, 5.5);
            ctx.lineTo(12, 18.5);
            ctx.moveTo(5.5, 12);
            ctx.lineTo(18.5, 12);
            ctx.stroke();
        } else if (name === "tasks") {
            ctx.beginPath();
            ctx.roundedRect(4.5, 4.5, 15, 15, 3.2, 3.2);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(8.5, 12.2);
            ctx.lineTo(11, 14.8);
            ctx.lineTo(16, 9.2);
            ctx.stroke();
        } else if (name === "screentime") {
            ctx.beginPath();
            ctx.arc(12, 12, 8, 0, Math.PI * 2);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(12, 7.5);
            ctx.lineTo(12, 12);
            ctx.lineTo(15.8, 12);
            ctx.stroke();
        } else if (name === "robot") {
            ctx.beginPath();
            ctx.roundedRect(5, 7, 14, 11, 4, 4);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(12, 4);
            ctx.lineTo(12, 7);
            ctx.moveTo(9, 15);
            ctx.lineTo(15, 15);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(9.5, 11.5, 1.1, 0, Math.PI * 2);
            ctx.arc(14.5, 11.5, 1.1, 0, Math.PI * 2);
            ctx.fill();
        } else if (name === "download" || name === "dock") {
            ctx.beginPath();
            ctx.moveTo(12, 5.5);
            ctx.lineTo(12, 15);
            ctx.moveTo(8.2, 11.5);
            ctx.lineTo(12, 15.3);
            ctx.lineTo(15.8, 11.5);
            ctx.moveTo(6.5, 18.5);
            ctx.lineTo(17.5, 18.5);
            ctx.stroke();
        } else if (name === "mic") {
            ctx.beginPath();
            ctx.roundedRect(9, 4, 6, 10, 3, 3);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 11, 6, 0.15, Math.PI - 0.15);
            ctx.moveTo(12, 17);
            ctx.lineTo(12, 20.5);
            ctx.moveTo(9, 20.5);
            ctx.lineTo(15, 20.5);
            ctx.stroke();
        } else if (name === "mic-off") {
            ctx.beginPath();
            ctx.roundedRect(9, 4, 6, 10, 3, 3);
            ctx.moveTo(4.5, 4.5);
            ctx.lineTo(19.5, 19.5);
            ctx.stroke();
        } else if (name === "airplane") {
            ctx.beginPath();
            ctx.moveTo(12, 3.5);
            ctx.lineTo(12, 20.5);
            ctx.moveTo(4.5, 12.5);
            ctx.lineTo(12, 9.5);
            ctx.lineTo(19.5, 12.5);
            ctx.moveTo(9, 18.5);
            ctx.lineTo(12, 17.2);
            ctx.lineTo(15, 18.5);
            ctx.stroke();
        } else if (name === "coffee") {
            ctx.beginPath();
            ctx.roundedRect(5, 8, 11, 10, 2.5, 2.5);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(16, 12.5, 2.8, -Math.PI * 0.45, Math.PI * 0.45);
            ctx.moveTo(8, 4.5);
            ctx.lineTo(8, 6.2);
            ctx.moveTo(11.5, 4.5);
            ctx.lineTo(11.5, 6.2);
            ctx.stroke();
        } else if (name === "dnd") {
            ctx.beginPath();
            ctx.arc(12, 12, 7.8, 0, Math.PI * 2);
            ctx.moveTo(8, 12);
            ctx.lineTo(16, 12);
            ctx.stroke();
        } else if (name === "check") {
            ctx.beginPath();
            ctx.moveTo(5.5, 12.5);
            ctx.lineTo(10, 17);
            ctx.lineTo(18.5, 7.5);
            ctx.stroke();
        } else if (name === "pause-bars") {
            ctx.beginPath();
            ctx.moveTo(9, 6);
            ctx.lineTo(9, 18);
            ctx.moveTo(15, 6);
            ctx.lineTo(15, 18);
            ctx.stroke();
        }

        ctx.restore();
    }
}
