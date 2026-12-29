import QtQuick
import QtQuick.Layouts
import Quickshell
import qs as Shell
import qs.widgets
import qs.sdk
import qs.reusables

SettingsTab {
    id: root

    readonly property var host: plugin ? plugin.main : null
    readonly property bool ready: host !== null && host.allowed && host.stage === "ready"

    function text(key) {
        return plugin ? plugin.t(key) : "";
    }

    // The sentence for an error, and what the program said when that helps to find the reason
    function reason(code, detail) {
        const known = plugin.t("err_" + code, "");
        const said = detail && ["missing", "unreadable", "no_python"].indexOf(code) < 0 ? " (" + detail + ")" : "";
        return (known !== "" ? known : plugin.t("err_failed")) + said;
    }

    function widgetName(type) {
        const known = WidgetRegistry.types[type];
        return known && known.name ? known.name : type;
    }

    spacing: plugin ? plugin.s(14) : 14

    // Before it can work

    SettingsBlob {
        visible: !root.ready && root.host !== null

        SettingsRow {
            readonly property string stage: root.host && root.host.allowed ? root.host.stage : "blocked"

            title: root.text(stage)
            description: {
                if (stage === "blocked" || stage === "model") return root.text(stage + "_desc");
                if (stage === "packages") {
                    if (root.host.problem !== "packages") return root.reason(root.host.problem, root.host.problemDetail);
                    return root.text("packages_desc").replace("{names}", root.host.problemDetail);
                }
                if (stage !== "downloading" || !root.host.progress) return "";
                const size = bytes => Math.round(bytes / 1e6);
                return root.text("downloading_desc").replace("{done}", size(root.host.progress.done)).replace("{total}", size(root.host.progress.total));
            }
            icon: stage === "packages" ? "󰏗" : "󰇚"
            wrapText: true

            PluginButton {
                visible: root.host !== null && root.host.allowed && (root.host.stage === "packages" || root.host.stage === "model")
                text: root.text(!root.host || root.host.stage === "packages" ? "check_again" : root.host.problem !== "" ? "retry" : "download")
                accentColor: root.plugin.theme.mauve
                textColor: root.plugin.theme.crust
                onClicked: root.host.stage === "packages" ? root.host.check() : root.host.download()
            }
        }

        Item {
            readonly property var progress: root.host ? root.host.progress : null

            visible: root.host !== null && root.host.stage === "downloading" && progress !== null
            Layout.fillWidth: true
            implicitHeight: root.plugin.s(20)

            Rectangle {
                x: root.plugin.s(14)
                width: parent.width - 2 * x
                height: root.plugin.s(6)
                radius: height / 2
                color: root.plugin.theme.surface1

                Rectangle {
                    width: parent.parent.visible ? parent.width * parent.parent.progress.done / parent.parent.progress.total : 0
                    height: parent.height
                    radius: height / 2
                    color: root.plugin.theme.mauve
                }
            }
        }

        SettingsRow {
            visible: root.host !== null && root.host.allowed && root.host.stage === "model" && root.host.problem !== ""
            searchable: false
            title: root.text("download_failed")
            description: visible ? root.reason(root.host.problem, root.host.problemDetail) : ""
            icon: "󰀦"
            wrapText: true
        }
    }

    SettingsBlob {
        visible: root.ready

        SettingsRow {
            title: root.text("on")
            description: root.text("on_desc")
            icon: "󰌨"

            PluginSwitch {
                settingKey: "on"
                defaultValue: true
            }
        }

        SettingsRow {
            title: root.text("softness")
            description: root.text("softness_desc")
            icon: "󰂵"

            PluginSlider {
                id: softness

                Layout.preferredWidth: root.plugin.s(180)
                settingKey: "softness"
                from: 0
                to: 50
                stepSize: 1
                defaultValue: 8
                onValueChanged: if (root.host && isDragging) root.host.movedSoftness = value
                onDragFinished: if (root.host) root.host.movedSoftness = -1
            }

            PluginText {
                Layout.preferredWidth: root.plugin.s(30)
                horizontalAlignment: Text.AlignRight
                text: Math.round(softness.value)
            }
        }
    }

    // One picture for every screen: what is in front has its colours, the rest is dark

    Repeater {
        model: root.ready ? Quickshell.screens : []

        PluginCard {
            id: card

            required property var modelData
            readonly property string path: String(Shell.Wallpaper.screenWallpaperPaths[modelData.name] || "")
            readonly property bool video: root.host.isVideo(path)
            readonly property var found: root.host.maps[path]
            readonly property bool failed: found !== undefined && found.error !== undefined
            readonly property bool cut: found !== undefined && found.map !== undefined

            Layout.fillWidth: true
            implicitHeight: inside.implicitHeight + root.plugin.s(28)

            ColumnLayout {
                id: inside

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: root.plugin.s(14)
                spacing: root.plugin.s(12)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.plugin.s(10)

                    PluginText {
                        text: card.modelData.name
                        textFormat: Text.PlainText
                        font.bold: true
                    }

                    PluginText {
                        Layout.fillWidth: true
                        text: card.path.split("/").pop()
                        textFormat: Text.PlainText
                        elide: Text.ElideMiddle
                        color: root.plugin.theme.subtext0
                    }
                }

                Item {
                    id: view

                    readonly property real factor: width / card.modelData.width

                    visible: card.path !== "" && !card.video && !card.failed
                    Layout.fillWidth: true
                    Layout.maximumWidth: root.plugin.s(640)
                    Layout.alignment: Qt.AlignHCenter
                    implicitHeight: width * card.modelData.height / card.modelData.width

                    Image {
                        anchors.fill: parent
                        source: view.visible ? Shell.Caching.fileUrl(card.path) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        sourceSize: Qt.size(Math.ceil(view.width * Screen.devicePixelRatio), Math.ceil(view.height * Screen.devicePixelRatio))
                    }

                    Rectangle {
                        anchors.fill: parent
                        visible: card.cut
                        color: root.plugin.theme.crust
                        opacity: 0.75
                    }

                    // Where the widgets are, below what covers them
                    Repeater {
                        model: card.cut ? root.host.widgets[card.modelData.name] || [] : []

                        Rectangle {
                            required property var modelData

                            // The space around it is only needed for the real one
                            x: (modelData.x + 24) * view.factor
                            y: (modelData.y + 24) * view.factor
                            z: root.host.inFront.indexOf(modelData.id) < 0 ? 0 : 2
                            width: (modelData.width - 48) * view.factor
                            height: (modelData.height - 48) * view.factor
                            radius: root.plugin.theme.borderRadius * view.factor
                            color: root.plugin.theme.text
                        }
                    }

                    Loader {
                        anchors.fill: parent
                        z: 1
                        active: card.cut

                        sourceComponent: Cutout {
                            picture: Shell.Caching.fileUrl(card.path)
                            map: Shell.Caching.fileUrl(card.found.map)
                            threshold: root.host.threshold(root.host.cutOf(card.path))
                            spread: root.host.spread
                        }
                    }
                }

                PluginText {
                    visible: !card.cut
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    color: root.plugin.theme.subtext0
                    text: {
                        if (card.path === "") return root.text("no_wallpaper");
                        if (card.video) return root.text("video");
                        if (card.failed) return root.reason(card.found.error, card.found.detail);
                        return root.text(root.host.on ? "working" : "is_off");
                    }
                }

                PluginButton {
                    visible: card.failed
                    text: root.text("retry")
                    onClicked: root.host.again(card.path)
                }

                RowLayout {
                    visible: card.cut
                    Layout.fillWidth: true
                    spacing: root.plugin.s(12)

                    PluginText {
                        text: root.text("in_front")
                    }

                    PluginSlider {
                        id: amount

                        readonly property real shown: 100 * (1 - root.host.cutOf(card.path))

                        Layout.fillWidth: true
                        from: 0
                        to: 100
                        stepSize: 1
                        onShownChanged: if (!isDragging) value = shown
                        Component.onCompleted: value = shown
                        onMoved: val => {
                            if (isDragging) root.host.moveCut(card.path, 1 - val / 100);
                            else root.host.setCut(card.path, 1 - val / 100);
                        }
                        onDragFinished: root.host.setCut(card.path, 1 - value / 100)
                    }

                    PluginText {
                        Layout.preferredWidth: root.plugin.s(40)
                        horizontalAlignment: Text.AlignRight
                        text: Math.round(amount.shown) + "%"
                    }

                    PluginButton {
                        text: root.text("auto")
                        enabled: root.host.hasOwnCut(card.path)
                        opacity: enabled ? 1 : 0.4
                        onClicked: root.host.setCut(card.path, null)
                    }
                }

                // Its widgets, each with a switch

                PluginText {
                    visible: card.cut && (root.host.widgets[card.modelData.name] || []).length === 0
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    color: root.plugin.theme.subtext0
                    text: root.text("no_widgets")
                }

                Repeater {
                    model: card.cut ? root.host.widgets[card.modelData.name] || [] : []

                    RowLayout {
                        id: line

                        required property var modelData

                        Layout.fillWidth: true

                        PluginText {
                            Layout.fillWidth: true
                            text: root.text("behind").replace("{name}", root.widgetName(line.modelData.type))
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                        }

                        PluginSwitch {
                            checked: root.host.inFront.indexOf(line.modelData.id) < 0
                            onToggled: value => root.host.keepInFront(line.modelData.id, !value)
                        }
                    }
                }
            }
        }
    }
}
