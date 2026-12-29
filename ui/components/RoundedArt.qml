// SPDX-License-Identifier: MIT
import QtQuick
import ".."

Item {
    id: artRoot

    property string source: ""
    property real radius: 16
    property string fallbackIcon: "music"
    property real fallbackIconSize: 28
    property color fallbackColor: Theme.accent
    property real borderWidth: 1
    property color borderColor: "#22ffffff"

    readonly property bool hasImage: roundedImg.status === Image.Ready
    readonly property int pixelScale: 2
    readonly property int targetPxW: Math.max(24, Math.min(256, Math.round(width * pixelScale)))
    readonly property int targetPxH: Math.max(24, Math.min(256, Math.round(height * pixelScale)))
    readonly property int targetRadiusPx: Math.max(0, Math.round(radius * pixelScale))

    // Fallback glass container shown ONLY when no artwork image is loaded
    Rectangle {
        anchors.fill: parent
        radius: artRoot.radius
        color: "#1affffff"
        border.color: artRoot.borderColor
        border.width: artRoot.borderWidth
        visible: !artRoot.hasImage

        ReyIcon {
            anchors.centerIn: parent
            width: artRoot.fallbackIconSize
            height: artRoot.fallbackIconSize
            name: artRoot.fallbackIcon
            color: artRoot.fallbackColor
        }
    }

    // Native C++ QPainterPath rounded & downscaled image (zero MultiEffect/GPU shaders, zero full-res RAM bloat!)
    Image {
        id: roundedImg
        anchors.fill: parent
        source: artRoot.source.length > 0
            ? ("image://rounded/" + artRoot.targetRadiusPx + "/" + encodeURIComponent(artRoot.source))
            : ""
        sourceSize.width: artRoot.targetPxW
        sourceSize.height: artRoot.targetPxH
        fillMode: Image.PreserveAspectCrop
        smooth: true
        asynchronous: true
        cache: false
        visible: artRoot.hasImage
    }

    // Ultra-subtle inner border rim on top of the rounded artwork (transparent fill, zero corner bleed!)
    Rectangle {
        anchors.fill: parent
        radius: artRoot.radius
        color: "transparent"
        border.color: artRoot.borderColor
        border.width: artRoot.borderWidth
        visible: artRoot.hasImage && artRoot.borderWidth > 0
    }
}
