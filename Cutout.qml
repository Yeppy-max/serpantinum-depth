import QtQuick
import QtQuick.Effects

// The near part of a picture, cut out along its depth map
Item {
    id: root

    property string picture: ""
    property string map: ""
    property real threshold: 0.5
    property real spread: 0.08
    // Where to draw: a list of { x, y, width, height }
    property var places: [{ x: 0, y: 0, width: width, height: height }]
    // Both pictures are loaded for this many pixels, like the shell does with the wallpaper,
    // so that every pixel lies exactly on its twin
    property size pixels: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))

    readonly property bool ready: whole.status === Image.Ready && depth.status === Image.Ready

    component Picture: Image {
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        sourceSize: root.pixels
    }

    Picture {
        id: whole
        anchors.fill: parent
        source: root.picture
        cache: false
        visible: false
    }

    Picture {
        id: depth
        anchors.fill: parent
        source: root.map
        visible: false
    }

    Item {
        id: mask
        anchors.fill: parent
        visible: false
        layer.enabled: true

        Repeater {
            model: root.places

            Item {
                required property var modelData

                x: modelData.x
                y: modelData.y
                width: modelData.width
                height: modelData.height
                clip: true

                Picture {
                    x: -parent.x
                    y: -parent.y
                    width: root.width
                    height: root.height
                    source: root.map
                }
            }
        }
    }

    MultiEffect {
        anchors.fill: parent
        visible: root.ready
        source: whole
        autoPaddingEnabled: false
        maskEnabled: true
        maskSource: mask
        maskThresholdMin: root.threshold
        maskSpreadAtMin: root.spread
    }
}
