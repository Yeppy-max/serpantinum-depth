import QtQuick
import qs.sdk

// A click turns the effect on or off, a right click opens the settings
BarFace {
    id: root

    readonly property var host: plugin ? plugin.main : null
    readonly property bool ready: host !== null && host.allowed && host.stage === "ready"
    readonly property bool on: ready && host.on

    tooltip: plugin ? plugin.t(!ready ? "tip_setup" : on ? "tip_on" : "tip_off") : ""

    onClicked: {
        if (isPreview || !host) return;
        if (ready) plugin.setSetting("on", !host.on);
        else plugin.settingsTabs.open("depth");
    }
    onRightClicked: if (!isPreview) plugin.settingsTabs.open("depth")

    PluginIcon {
        text: root.on ? "󰌨" : "󰌩"
        font.pixelSize: root.s(16)
        opacity: root.on || root.isPreview ? 1 : 0.6
    }
}
