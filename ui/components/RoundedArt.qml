// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Effects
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

    readonly property bool hasImage: rawImg.status === Image.Ready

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

    Image {
        id: rawImg
        anchors.fill: parent
        source: artRoot.source
        fillMode: Image.PreserveAspectCrop
        smooth: true
        mipmap: true
        asynchronous: true
        visible: false
    }

    Rectangle {
        id: roundMask
        anchors.fill: parent
        radius: artRoot.radius
        color: "#ffffff"
        layer.enabled: true
        visible: false
    }

    MultiEffect {
        anchors.fill: rawImg
        source: rawImg
        visible: artRoot.hasImage
        maskEnabled: true
        maskSource: roundMask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
    }

    // Ultra-subtle inner border rim on top of the masked artwork (transparent fill, zero bleed behind!)
    Rectangle {
        anchors.fill: parent
        radius: artRoot.radius
        color: "transparent"
        border.color: artRoot.borderColor
        border.width: artRoot.borderWidth
        visible: artRoot.hasImage && artRoot.borderWidth > 0
    }
}
