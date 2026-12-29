import QtQuick
import Quickshell
import qs as Shell
import qs.sdk

// Draws the near part of the wallpaper once more, above the widgets. There is one on every screen.
// It lies exactly on the wallpaper, so you only see it where it covers a widget. Clicks go through.
PluginWindow {
    id: root

    readonly property var host: plugin ? plugin.main : null
    readonly property string screenName: screen ? screen.name : ""
    readonly property var engine: Shell.Wallpaper.engines[screenName] || null
    readonly property string picture: engine ? engine.currentWallpaperPath : ""
    readonly property var found: host ? host.maps[picture] : undefined
    readonly property var places: host ? host.behind(screenName) : []

    // The old foreground does not fit while the wallpaper changes
    readonly property bool still: engine !== null && !engine.isPreloading && !engine.capturingFrame && !engine.frozenActive && engine.transitionProgress >= 1
    readonly property bool wanted: host !== null && host.on && host.allowed && still && places.length > 0
        && found !== undefined && found.map !== undefined && host.editing[host.safe(screenName)] !== true

    visible: wanted && !host.lifting

    layer: "bottom"
    exclusiveZone: -1
    mask: Region {}
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Nothing stays in memory while there is nothing to draw
    Loader {
        anchors.fill: parent
        active: root.visible

        sourceComponent: Cutout {
            picture: Shell.Caching.fileUrl(root.picture)
            map: root.found ? Shell.Caching.fileUrl(root.found.map) : ""
            threshold: root.host.threshold(root.host.cutOf(root.picture))
            spread: root.host.spread
            places: root.places
            opacity: ready ? 1 : 0

            Behavior on opacity {
                NumberAnimation { duration: 300 }
            }
        }
    }
}
