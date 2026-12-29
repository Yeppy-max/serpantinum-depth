import QtQuick
import Quickshell
import Quickshell.Io
import qs as Shell
import qs.sdk

// Knows the wallpapers, how deep they are and where the widgets stand. The windows only draw it.
PluginMain {
    id: root

    // "checking", "packages" (some are missing), "model" (it is missing), "downloading" or "ready"
    property string stage: "checking"
    // What went wrong: the name of a text, and what the program said
    property string problem: ""
    property string problemDetail: ""
    // { done, total } while it downloads
    property var progress: null

    readonly property bool on: plugin ? plugin.setting("on") === true : false
    readonly property bool allowed: plugin ? plugin.permissions.has("exec") && plugin.permissions.has("wallpaper") : false

    onLoaded: {
        lift(1500);
        check();
    }
    onAllowedChanged: if (allowed && stage !== "downloading") check()

    // The model and the packages

    function run(argv, done) {
        const started = plugin.exec(["python3", plugin.path + "/depth.py"].concat(argv), (code, out, err) => {
            if (code === -1) {
                done({ error: "no_python" });
                return;
            }
            try {
                done(JSON.parse(out));
            } catch (e) {
                done({ error: "failed", detail: err.trim().split("\n").pop() });
            }
        });
        if (!started) done({ error: "no_permission" });
    }

    function check() {
        if (!allowed) return;
        stage = "checking";
        run(["status", "--data", plugin.dataDir], answer => {
            problem = answer.error || "";
            problemDetail = answer.detail || "";
            stage = answer.ready ? "ready" : answer.error ? "packages" : "model";
        });
    }

    function download() {
        if (stage !== "model") return;
        progress = null;
        problemDetail = "";
        problem = plugin.permissions.has("network") ? "" : "no_network";
        if (problem !== "") return;
        stage = "downloading";
        run(["model", "--data", plugin.dataDir], answer => {
            problem = answer.error || "";
            problemDetail = answer.detail || "";
            if (answer.error) plugin.log.error(answer.error + ": " + answer.detail);
            stage = answer.ready ? "ready" : "model";
        });
    }

    FileView {
        path: root.plugin && root.stage === "downloading" ? root.plugin.dataDir + "/progress.json" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.progress = JSON.parse(text());
            } catch (e) {
                // Read while it was being replaced. The next change comes soon.
            }
        }
    }

    // The depth of the wallpapers

    // path -> { map, cut } or { error, detail }, only for the wallpapers on the screens now
    property var maps: ({})
    property string working: ""

    readonly property var pictures: {
        if (!allowed) return [];
        const paths = Shell.Wallpaper.screenWallpaperPaths;
        const all = Quickshell.screens.map(screen => String(paths[screen.name] || ""));
        return all.filter((path, i) => path !== "" && !isVideo(path) && all.indexOf(path) === i);
    }

    onPicturesChanged: {
        const kept = {};
        for (const path of pictures) if (maps[path]) kept[path] = maps[path];
        maps = kept;
        next();
    }
    onStageChanged: next()
    onOnChanged: next()

    function isVideo(path) {
        return /\.(mp4|mkv|mov|webm)$/i.test(path);
    }

    function next() {
        if (!on || stage !== "ready" || working !== "") return;
        const path = pictures.find(other => maps[other] === undefined);
        if (path === undefined) return;
        working = path;
        run(["map", "--data", plugin.dataDir, "--cache", plugin.cacheDir, "--picture", path], answer => {
            working = "";
            if (answer.error === "packages" || answer.error === "no_model") {
                check();
                return;
            }
            if (answer.error) plugin.log.warn(path + ": " + answer.error + " " + (answer.detail || ""));
            if (pictures.indexOf(path) >= 0) remember(path, answer);
            next();
        });
    }

    function remember(path, answer) {
        const all = Object.assign({}, maps);
        if (answer) all[path] = answer;
        else delete all[path];
        maps = all;
    }

    function again(path) {
        remember(path, null);
        next();
    }

    // Where a wallpaper is cut in two: 0 puts all of it in front, 1 nothing.
    // Each has its own place, which depth.py finds and the user can move.

    readonly property var ownCuts: plugin ? plugin.setting("cuts", {}) : ({})
    // What a slider shows while it is being moved
    property string movedPath: ""
    property real movedCut: 0
    property real movedSoftness: -1

    readonly property real softness: movedSoftness >= 0 ? movedSoftness : Math.max(0, Math.min(50, Number(plugin ? plugin.setting("softness") : 8) || 0))

    function cutOf(path) {
        if (movedPath !== "" && movedPath === path) return movedCut;
        const own = Number(ownCuts[path]);
        if (!isNaN(own)) return Math.max(0, Math.min(1, own));
        return maps[path] && maps[path].cut !== undefined ? maps[path].cut : 0.5;
    }

    function hasOwnCut(path) {
        return ownCuts[path] !== undefined;
    }

    function moveCut(path, cut) {
        movedCut = cut;
        movedPath = path;
    }

    // null goes back to the place that was found
    function setCut(path, cut) {
        const all = {};
        for (const other of Object.keys(ownCuts).filter(known => known !== path).slice(-199)) all[other] = ownCuts[other];
        if (cut !== null) all[path] = Math.round(cut * 1000) / 1000;
        plugin.setSetting("cuts", all);
        movedPath = "";
    }

    // MultiEffect fades from (1 + spread) * threshold - spread to (1 + spread) * threshold
    readonly property real spread: Math.max(0.01, softness / 100)

    function threshold(cut) {
        return Math.max(0, Math.min(1, (cut + spread / 2) / (1 + spread)));
    }

    // The widgets

    // screen -> [{ id, type, x, y, width, height }], the last three with some space around
    property var widgets: ({})
    // screen -> true while its widgets are being edited
    property var editing: ({})

    readonly property var inFront: plugin ? plugin.setting("front", []) : []

    function safe(name) {
        return String(name).replace(/[^a-zA-Z0-9_-]/g, "_");
    }

    function behind(name) {
        return (widgets[name] || []).filter(widget => inFront.indexOf(widget.id) < 0);
    }

    function keepInFront(id, keep) {
        // Those of a screen that is not connected now stay as well
        const others = Array.from(inFront).filter(other => other !== id).slice(-199);
        plugin.setSetting("front", keep ? others.concat([id]) : others);
    }

    // The part of the screen a widget takes, as the shell places it
    function place(item, screen) {
        const width = item.stretchWidth ? screen.width : Number(item.wWidth) || 0;
        const height = item.stretchHeight ? screen.height : Number(item.wHeight) || 0;
        const degrees = Math.round(Number(item.wRotation) || 0);
        const upright = degrees % 180 === 0;
        const across = upright ? width : height;
        const down = upright ? height : width;
        const inside = (at, size, whole) => Math.max(Math.min(at, 0), Math.min(at, whole - size));
        const middleX = inside(Number(item.wX) || 0, across, screen.width) + across / 2;
        const middleY = inside(Number(item.wY) || 0, down, screen.height) + down / 2;
        const sin = Math.abs(Math.sin(degrees * Math.PI / 180));
        const cos = Math.abs(Math.cos(degrees * Math.PI / 180));
        const wide = width * cos + height * sin + 48;
        const high = width * sin + height * cos + 48;
        return {
            id: String(item.wId), type: String(item.wType || item.type),
            x: Math.floor(middleX - wide / 2), y: Math.floor(middleY - high / 2), width: Math.ceil(wide), height: Math.ceil(high)
        };
    }

    function readWidgets(screen, text) {
        let list = [];
        try {
            list = JSON.parse(text) || [];
        } catch (e) {
            // An empty file is a desktop without widgets
        }
        const all = Object.assign({}, widgets);
        all[screen.name] = Array.isArray(list) ? list.map(item => place(item, screen)) : [];
        widgets = all;
    }

    Instantiator {
        model: Quickshell.screens
        delegate: FileView {
            required property var modelData

            path: Shell.Caching.getStateDir("widgets/" + root.safe(modelData.name)) + "/layout.json"
            watchChanges: true
            printErrors: false
            onFileChanged: {
                // Changed by hand: the shell builds the widgets again
                if (Date.now() - root.lastSync > 3000) root.lift(500);
                reload();
            }
            onLoaded: root.readWidgets(modelData, text())
            onLoadFailed: root.readWidgets(modelData, "")
        }
    }

    // The foreground has to be above the widgets, and both are on the same layer, where the newest
    // window is on top. So whenever the shell opens the window of the widgets again, ours follow.
    property bool lifting: true
    property double lastSync: 0

    function lift(wait) {
        lifting = true;
        liftTimer.interval = wait;
        liftTimer.restart();
    }

    Timer {
        id: liftTimer
        onTriggered: root.lifting = false
    }

    Connections {
        target: Quickshell
        function onScreensChanged() { root.lift(1500); }
    }

    Connections {
        target: Shell.WidgetSync

        function onRedactModeChanged(monitor, active) {
            const all = Object.assign({}, root.editing);
            all[root.safe(monitor)] = active;
            root.editing = all;
            root.lastSync = Date.now();
            if (!active) root.lift(150);
        }

        function onPresetApplied() { root.changed(true); }
        function onWidgetAdded() { root.changed(true); }
        function onWidgetRemoved() { root.changed(true); }
        function onWidgetsCleared() { root.changed(true); }
        function onGeometryChanged() { root.changed(false); }
        function onPositionChanged() { root.changed(false); }
        function onRotationChanged() { root.changed(false); }
        function onOpacityChanged() { root.changed(false); }
        function onVariantChanged() { root.changed(false); }
        function onImagePathChanged() { root.changed(false); }
        function onPropertyChanged() { root.changed(false); }
        function onBringToFrontRequested() { root.changed(false); }
    }

    function changed(rebuilt) {
        lastSync = Date.now();
        if (rebuilt) lift(150);
    }

    Ipc {
        function toggle(): string {
            root.plugin.setSetting("on", !root.on);
            return root.on ? "on" : "off";
        }

        function status(): string {
            const lines = [(root.on ? "on" : "off") + ", " + root.stage + (root.problem !== "" ? " (" + root.problem + ")" : "")];
            for (const path of root.pictures) {
                const found = root.maps[path];
                lines.push(path + ": " + (root.working === path ? "working" : !found ? "waiting" : found.error ? found.error : "cut at " + root.cutOf(path)));
            }
            return lines.join("\n");
        }
    }
}
