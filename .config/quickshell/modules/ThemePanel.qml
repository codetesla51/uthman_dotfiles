import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Shapes
import Qt5Compat.GraphicalEffects
import "../components/Bloom.js" as Bloom

// Theme Selector — Blades.
// Slanted wallpaper blades on a dark themed stage. The chosen blade opens flat
// into the full 16:9 picture; applying floods the screen with its colours.
PanelWindow {
    id: root
    property var colors
    property bool open: false
    property string currentWall: ""
    property var walls: []
    // Wallpaper shown by the open picture; updated on landing so the
    // sketch-then-colour transition runs over the settled picture.
    property string previewSource: ""

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: root.open || closeAnim.running
    focusable: true
    WlrLayershell.namespace: "qs-theme"
    // NOTE: no IpcHandler here — Bar.qml owns target "theme" and lazy-loads this.

    readonly property string fontMono: colors ? colors.fontSans : "FiraCode Nerd Font"

    // ── motion state ──
    property real p: 0          // fractional blade position
    property real target: 0
    property real vel: 0        // spring velocity
    property real t: 0          // seconds, idle motion
    property real intro: 0      // 0 → 1 slam-in progress
    property real flood: 0      // 0 → 1 apply flood
    property bool flooding: false
    property real lean: 0       // signed motion energy, -1..1
    property real lastP: 0
    property real streakShift: 0
    property int streakDir: 1
    property int appliedIdx: -1
    property bool _needSnap: false
    property bool currentReady: false
    property int settledOn: -1
    property bool landed: false

    readonly property int count: walls.length
    readonly property int current: mod(Math.round(p), count)
    readonly property real fxSpeed: Math.abs(lean)

    // ── layout ──
    readonly property real restW: Math.min(width * (width < 700 ? 0.82 : 0.68), (height - 150) * 16 / 9)
    readonly property real restH: restW * 9 / 16
    readonly property real sliver: Math.max(26, width * 0.045)
    readonly property real gap: 8
    readonly property real topY: (height - restH) / 2 - 6
    readonly property real stepW: (restW + sliver) / 2 + gap

    // ── blade pool (rolling window of 15 for large wallpaper lists) ──
    readonly property int slotCount: 15
    readonly property int halfWin: 7
    property int _slotBase: -999
    property int _slotMode: -1

    function mod(a, n) { return n > 0 ? ((a % n) + n) % n : 0 }
    function baseName(p) { var s = String(p || ""); return s.substring(s.lastIndexOf("/") + 1) }
    function samePath(a, b) {
        if (a === b) return true
        var na = baseName(a), nb = baseName(b)
        return na !== "" && na === nb
    }
    function fileUrl(path) {
        if (!path) return ""
        return "file://" + String(path).split("/").map(function (s) { return encodeURIComponent(s) }).join("/")
    }
    function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
    function lerp(a, b, k) { return a + (b - a) * k }
    function smooth(k) { k = clamp(k, 0, 1); return k * k * (3 - 2 * k) }
    function wrapDelta(d, n) { return n <= 1 ? 0 : ((d + n / 2) % n + n) % n - n / 2 }
    function rnd(x, y) { var s = Math.sin(x * 127.1 + y * 311.7) * 43758.5453; return s - Math.floor(s) }

    // ── wall list ──
    property double lastScan: 0
    readonly property string cachePath: Quickshell.env("HOME") + "/.cache/quickshell/theme-walls.cache"
    function sameWalls(a, b) {
        if (a.length !== b.length) return false
        for (var i = 0; i < a.length; i++) if (a[i].path !== b[i].path) return false
        return true
    }
    function parseList(text) {
        var lines = text.trim().split("\n")
        var arr = []
        for (var i = 0; i < lines.length; i++) {
            var parts = lines[i].trim().split("|")
            var p = (parts.length > 1 ? parts[1] : parts[0]).trim()
            if (!p) continue
            arr.push({ name: p.split("/").pop(), path: p, thumb: (parts.length > 2 && parts[2]) ? parts[2] : p })
        }
        if (arr.length === 0) return
        if (sameWalls(arr, root.walls)) return
        root.walls = arr
        root.syncApplied(false)
        root.syncSlots(true)
    }
    function refresh() {
        currentProc.running = true
        var now = Date.now()
        if (walls.length === 0 || now - root.lastScan > 30000) { root.lastScan = now; listProc.running = true }
    }
    function syncApplied(snap) {
        var n = root.walls.length
        if (n === 0) return
        var found = -1
        for (var i = 0; i < n; i++) {
            if (samePath(root.walls[i].path, root.currentWall)) { found = i; break }
        }
        if (found >= 0) root.appliedIdx = found
        else if (root.appliedIdx >= n) root.appliedIdx = -1
        if ((snap || root._needSnap) && (found >= 0 || root.currentReady)) {
            root._needSnap = false
            root.p = root.target = Math.max(0, found)
            root.vel = 0
        }
    }
    function slotSet(row, idxVal) {
        var n = root.walls.length
        if (row < 0 || n === 0) return
        var wi = root.mod(idxVal, n)
        var w = root.walls[wi]
        slotModel.setProperty(row, "idx", wi)
        slotModel.setProperty(row, "imgSrc", w ? root.fileUrl(w.path) : "")
    }
    function slotFind(idxVal) {
        var n = root.walls.length
        var want = root.mod(idxVal, n)
        for (var j = 0; j < slotModel.count; j++) if (slotModel.get(j).idx === want) return j
        return -1
    }
    function syncSlots(force) {
        var n = root.walls.length
        if (!slotModel || n === 0) {
            if (slotModel && slotModel.count > 0) slotModel.clear()
            root._slotMode = 0
            return
        }
        if (n <= root.slotCount) {
            if (root._slotMode !== 1 || force) {
                slotModel.clear()
                for (var j = 0; j < n; j++) {
                    var w0 = root.walls[j]
                    slotModel.append({ idx: j, imgSrc: root.fileUrl(w0.path) })
                }
                root._slotMode = 1
            }
            return
        }
        if (root._slotMode !== 2 || force) {
            slotModel.clear()
            var c = Math.round(root.p)
            for (var k = -root.halfWin; k <= root.halfWin; k++) {
                var wi = root.mod(c + k, n)
                var w = root.walls[wi]
                slotModel.append({ idx: wi, imgSrc: root.fileUrl(w.path) })
            }
            root._slotBase = c
            root._slotMode = 2
            return
        }
        var tb = Math.round(root.p)
        var guard = 0
        while (root._slotBase < tb && guard < 64) {
            var ob = root._slotBase
            var row = slotFind(ob - root.halfWin)
            if (row >= 0) slotSet(row, ob + root.halfWin + 1)
            root._slotBase = ob + 1
            guard++
        }
        while (root._slotBase > tb && guard < 64) {
            var ob2 = root._slotBase
            var row2 = slotFind(ob2 + root.halfWin)
            if (row2 >= 0) slotSet(row2, ob2 - root.halfWin - 1)
            root._slotBase = ob2 - 1
            guard++
        }
    }
    function setWall(path) {
        Quickshell.execDetached(["sh", "-c", "$HOME/.local/bin/set-wallpaper '" + path.replace(/'/g, "'\\''") + "' & disown"])
        root.currentWall = path
        for (var i = 0; i < root.walls.length; i++) if (samePath(root.walls[i].path, path)) {
            root.appliedIdx = i; break
        }
    }
    // ── navigation ──
    function spin(s) { if (!root.flooding && count > 1) target = Math.round(target) + s }
    function go(i) {
        if (root.flooding || count === 0) return
        target = Math.round(target) + Math.round(mod(i - target + count / 2, count) - count / 2)
    }
    function applySelected() {
        if (count === 0 || flooding) return
        p = target = Math.round(target)
        vel = 0
        lastP = p
        flood = 0
        flooding = true
        var i = mod(target, count)
        if (!samePath(walls[i].path, currentWall)) setWall(walls[i].path)
        // colour slashes sweep across the flood
        slash0.x = -root.width * 0.45
        slash1.x = -root.width * 0.45
        slash2.x = -root.width * 0.45
        slashA.restart()
        slashB.restart()
        slashC.restart()
    }

    // ── theme colours for the wallpaper in front ──
    property color cA: colors.primary
    property color cB: colors.secondary
    property color cC: colors.tertiary
    property color cBg: colors.surface
    Behavior on cA { ColorAnimation { duration: 450 } }
    Behavior on cB { ColorAnimation { duration: 450 } }
    Behavior on cC { ColorAnimation { duration: 450 } }
    Behavior on cBg { ColorAnimation { duration: 450 } }

    function updateScheme() {
        // the applied wallpaper shows the shell's real (Matugen) colours
        if ((current === appliedIdx && !root.flooding) || quantizer.colors.length === 0) {
            cA = colors.primary; cB = colors.secondary; cC = colors.tertiary; cBg = colors.surface
            return
        }
        // everything else is an estimate taken from the picture itself
        var list = [], r = 0, g = 0, b = 0
        for (var i = 0; i < quantizer.colors.length; i++) {
            var c = quantizer.colors[i]
            list.push(c); r += c.r; g += c.g; b += c.b
        }
        var n = list.length
        function vivid(c) { return c.hslSaturation * (1 - Math.abs(c.hslLightness - 0.55)) }
        list.sort(function (x, y) { return vivid(y) - vivid(x) })
        var picks = []
        for (var j = 0; j < n && picks.length < 3; j++) {
            var v = list[j]
            if (picks.every(function (q) { return Math.abs(q.r - v.r) + Math.abs(q.g - v.g) + Math.abs(q.b - v.b) > 0.3 }))
                picks.push(v)
        }
        while (picks.length < 3) picks.push(list[picks.length % n])
        function lift(c) { return Qt.hsla(Math.max(0, c.hslHue), c.hslSaturation, Math.max(0.68, c.hslLightness), 1) }
        cA = lift(picks[0]); cB = lift(picks[1]); cC = lift(picks[2])
        cBg = Qt.rgba(0.027 + 0.14 * r / n, 0.027 + 0.14 * g / n, 0.035 + 0.14 * b / n, 1)
    }
    ColorQuantizer {
        id: quantizer
        depth: 4
        rescaleSize: 64
        onColorsChanged: root.updateScheme()
    }
    Timer {
        id: schemeTimer
        interval: 120
        onTriggered: {
            var n = root.count
            if (n === 0) return
            var w = root.walls[root.current]
            if (!w) return
            quantizer.source = root.fileUrl(w.thumb || w.path)
            root.updateScheme()
        }
    }
    onCurrentChanged: schemeTimer.restart()
    onWallsChanged: schemeTimer.restart()
    onAppliedIdxChanged: schemeTimer.restart()
    Connections {
        target: root.colors
        ignoreUnknownSignals: true
        function onPrimaryChanged() { schemeTimer.restart() }
        function onSecondaryChanged() { schemeTimer.restart() }
        function onTertiaryChanged() { schemeTimer.restart() }
        function onSurfaceChanged() { schemeTimer.restart() }
    }

    // ── frame loop ──
    FrameAnimation {
        running: root.open || root.flooding || closeAnim.running
        onTriggered: {
            var dt = Math.min(0.033, frameTime)
            root.t += dt
            if (root.intro < 1) root.intro = Math.min(1, root.intro + dt * 1.3)
            var v = (root.p - root.lastP) / Math.max(0.001, dt)
            root.lastP = root.p
            root.lean += (clamp(v / 6, -1, 1) - root.lean) * Math.min(1, dt * 14)
            var spd = Math.abs(root.lean)
            if (spd > 0.02) {
                root.streakDir = root.lean > 0 ? 1 : -1
                root.streakShift += root.streakDir * dt * spd
            }
            if (!pointer.moved && !root.flooding && root.flood === 0 && (root.p !== root.target || root.vel !== 0)) {
                var nv = (root.vel + (root.target - root.p) * 220 * dt) * Math.exp(-20 * dt)
                var np = root.p + nv * dt
                if (Math.abs(root.target - np) < 0.001 && Math.abs(nv) < 0.01) { np = root.target; nv = 0 }
                root.p = np
                root.vel = nv
            }
            if (root.count > root.slotCount && Math.round(root.p) !== root._slotBase) root.syncSlots(false)
            if (root.flooding) {
                root.flood = Math.min(1, root.flood + dt * 1.45)
                if (root.flood >= 1) {
                    root.flooding = false
                    root.flood = 1
                    root.open = false
                }
            }
            var rest = (!root.flooding && root.flood === 0 && root.intro > 0.9
                        && Math.abs(root.p - Math.round(root.p)) < 0.04 && !pointer.moved)
            var restIdx = rest ? root.current : -1
            if (restIdx !== root.settledOn) {
                root.settledOn = restIdx
                root.landed = restIdx >= 0
                if (root.landed) {
                    glintAnim.restart()
                    if (root.count > 0)
                        root.previewSource = root.fileUrl(root.walls[root.current].path)
                }
            }
        }
    }

    onOpenChanged: {
        if (open) {
            root.flooding = false
            root.flood = 0
            root.intro = 0
            root.lean = 0
            root.streakShift = 0
            root.streakDir = 1
            root.settledOn = -1
            root.landed = false
            root._needSnap = true
            root.refresh()
            root.syncApplied(false)
            root.lastP = root.p
            root.syncSlots(true)
            schemeTimer.restart()
            openAnim.restart()
            pop.forceActiveFocus()
        } else {
            root.flooding = false
            root.landed = false
            root.settledOn = -1
            pointer.moved = false
            pointer.down = false
            pointer.acc = 0
            closeAnim.restart()
        }
    }
    onCurrentWallChanged: {
        root.syncApplied(false)
        root.syncSlots(true)
    }
    Component.onCompleted: { cacheProc.running = true; currentProc.running = true }

    // ── wallpaper list processes (same cache as before) ──
    Process {
        id: currentProc
        command: ["sh", "-c", "readlink -f ~/.config/theme/current/background 2>/dev/null || readlink -f ~/.config/omarchy/current/background 2>/dev/null | tr -d '\\n'"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                root.currentWall = text.trim()
                root.currentReady = true
                root.syncApplied(false)
            }
        }
    }
    Process {
        id: cacheProc
        command: ["sh", "-c", "cat \"$HOME/.cache/quickshell/theme-walls.cache\" 2>/dev/null"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                if (text.trim() !== "") root.parseList(text)
                root.lastScan = Date.now(); listProc.running = true
            }
        }
    }
    Process {
        id: listProc
        command: ["sh", "-c", "mkdir -p \"$HOME/.cache/quickshell\"; (find ~/dotfiles/wallpapers \\( -type f -o -type l \\) \\( -name '*.jpg' -o -name '*.png' -o -name '*.jpeg' -o -name '*.gif' \\) 2>/dev/null; find ~/.config/theme/current -maxdepth 1 -type f \\( -name '*.jpg' -o -name '*.png' -o -name '*.jpeg' -o -name '*.gif' \\) 2>/dev/null; find ~/.config/theme/themes/snow_black/backgrounds -type f \\( -name '*.jpg' -o -name '*.png' -o -name '*.jpeg' -o -name '*.gif' \\) 2>/dev/null; find ~/.config/omarchy/themes/snow_black/backgrounds -type f \\( -name '*.jpg' -o -name '*.png' -o -name '*.jpeg' -o -name '*.gif' \\) 2>/dev/null; find ~/.config/omarchy/backgrounds -maxdepth 1 -type f \\( -name '*.jpg' -o -name '*.png' -o -name '*.gif' \\) 2>/dev/null) | head -n 300 | $HOME/.local/bin/mkthumbs | tee \"$HOME/.cache/quickshell/theme-walls.cache\""]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.parseList(text)
        }
    }

    // ── full-screen overlay ──
    Item {
        id: pop
        anchors.fill: parent
        opacity: 0
        focus: root.open
        Keys.onEscapePressed: root.open = false
        Keys.onLeftPressed: root.spin(-1)
        Keys.onRightPressed: root.spin(1)
        Keys.onReturnPressed: root.applySelected()
        Keys.onEnterPressed: root.applySelected()
        Keys.onSpacePressed: root.applySelected()

        ParallelAnimation {
            id: openAnim
            NumberAnimation { target: pop; property: "opacity"; from: 0; to: 1; duration: 300; easing.type: Easing.Bezier; easing.bezierCurve: Bloom.out }
        }
        ParallelAnimation {
            id: closeAnim
            NumberAnimation { target: pop; property: "opacity"; to: 0; duration: 340; easing.type: Easing.Bezier; easing.bezierCurve: Bloom.out }
        }

        // backdrop
        Rectangle {
            anchors.fill: parent
            z: 0
            color: colors.alpha(root.cBg, 0.95)
        }

        // slanted colour bands
        Repeater {
            model: 3
            Rectangle {
                z: 1
                readonly property real bandW: root.width * (0.1 + index * 0.05)
                readonly property real bx: root.mod(root.width * (0.12 + index * 0.37) - root.p * (70 + index * 45) + root.t * 8 * (index + 1), root.width * 1.4) - root.width * 0.2
                y: -root.height * 0.1
                width: bandW
                height: root.height * 1.2
                x: bx
                opacity: 0.09
                color: index === 0 ? root.cA : index === 1 ? root.cB : root.cC
                transform: Shear { xFactor: Math.tan(-14 * Math.PI / 180) }
            }
        }

        // speed streaks (visible while the blades move)
        Repeater {
            model: 90
            Rectangle {
                z: 2
                readonly property real ql: 0.3 + 0.7 * root.rnd(index, 2)
                readonly property int qk: Math.floor(root.rnd(index, 3) * 3)
                readonly property real qx: root.mod(root.rnd(index, 1) - root.streakShift * (0.6 + ql * 1.4), 1)
                readonly property real sx: qx * (root.width + 300) - 150
                readonly property real sw: ql * 170 * root.fxSpeed
                visible: root.fxSpeed > 0.02
                y: root.rnd(index, 4) * root.height
                x: root.streakDir > 0 ? sx : sx - sw
                width: sw
                height: 1 + ql * 2
                color: qk === 0 ? root.cA : qk === 1 ? root.cB : root.cC
                opacity: root.fxSpeed * 0.7
            }
        }

        // aura glow behind the open blade
        Item {
            id: auraBox
            z: 2
            x: (root.width - root.restW) / 2
            y: root.topY
            width: root.restW
            height: root.restH
            opacity: root.flood > 0 ? 0 : root.intro * (0.35 + 0.65 * Math.max(0, 1 - Math.abs(root.p - Math.round(root.p)) * 3))
            RectangularGlow {
                anchors.fill: parent
                color: colors.alpha(root.cA, 0.55)
                glowRadius: 80
                spread: 0.12
                cornerRadius: 0
                cached: false
            }
        }

        // hint
        Text {
            z: 2
            visible: root.flood === 0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 14
            text: "← → choose · enter applies · esc closes"
            color: colors.foreground
            opacity: 0.45
            font.family: root.fontMono
            font.pixelSize: 11
        }

        // ── blades ──
        Item {
            id: bladesLayer
            anchors.fill: parent
            z: 3

            ListModel { id: slotModel }

            Repeater {
                id: bladeRepeater
                model: slotModel
                delegate: Item {
                    id: blade
                    readonly property int wi: model.idx
                    readonly property int n: root.count
                    readonly property real d: n > 0 ? root.wrapDelta(wi - root.p, n) : 99
                    readonly property real ad: Math.abs(d)
                    readonly property real eOpen: root.smooth(Math.max(0, 1 - ad))
                    readonly property real wBase: root.sliver + (root.restW - root.sliver) * Math.max(0, 1 - ad)
                    readonly property real off: (d >= 0 ? 1 : -1) * (Math.min(ad, 1) * root.stepW + Math.max(0, ad - 1) * (root.sliver + root.gap))
                    readonly property real skewRaw: root.restH * 0.2 * Math.min(1, ad) + root.lean * root.restH * 0.16
                    readonly property bool chosen: n > 0 && wi === root.current
                    readonly property real kIntro: Math.max(0, Math.min(1, root.intro * 1.8 - Math.min(ad, 5) * 0.14))
                    readonly property real slamY: Math.pow(1 - kIntro, 4) * ((wi % 2 === 1) ? root.height : -root.height)
                    readonly property real fEase: root.smooth(root.flood)
                    readonly property real x0: root.width / 2 + off - wBase / 2 - Math.abs(skewRaw) / 2
                    readonly property real y0: root.topY + slamY
                    readonly property bool isFlood: root.flood > 0
                    readonly property real rawW: (isFlood && chosen) ? root.lerp(wBase, root.width, fEase) : wBase
                    readonly property real bh: (isFlood && chosen) ? root.lerp(root.restH, root.height, fEase) : root.restH
                    readonly property real skew: (isFlood && chosen) ? skewRaw * (1 - fEase) : skewRaw
                    readonly property real sk: Math.abs(skew)
                    readonly property real totalW: rawW + sk
                    readonly property real bx: (isFlood && chosen) ? root.lerp(x0, 0, fEase) : x0
                    readonly property real by: !isFlood ? y0 : (chosen ? root.lerp(y0, 0, fEase) : y0 + fEase * ((wi % 2 === 1) ? root.height : -root.height))
                    readonly property real bright: 0.42 + 0.58 * eOpen
                    readonly property real sat: 0.55 + 0.45 * eOpen
                    readonly property real imgShift: -root.clamp(d, -1.5, 1.5) * 34
                    readonly property real imgScale: 1 + Math.min(1, ad) * 0.16 + Math.min(0.05, Math.abs(root.lean) * 0.05)

                    x: bx
                    y: by
                    width: totalW
                    height: bh
                    z: chosen ? 3 : 1
                    visible: n > 0 && ad < 5.2

                    Item {
                        anchors.fill: parent
                        layer.enabled: true
                        layer.smooth: true
                        layer.mipmap: true
                        layer.effect: OpacityMask {
                            maskSource: Shape {
                                width: blade.totalW
                                height: blade.bh
                                ShapePath {
                                    fillColor: "#ffffff"
                                    strokeColor: "transparent"
                                    startX: blade.skew >= 0 ? blade.sk : 0
                                    startY: 0
                                    PathLine { x: blade.skew >= 0 ? blade.totalW : blade.rawW; y: 0 }
                                    PathLine { x: blade.skew >= 0 ? blade.rawW : blade.totalW; y: blade.bh }
                                    PathLine { x: blade.skew >= 0 ? 0 : blade.sk; y: blade.bh }
                                    PathLine { x: blade.skew >= 0 ? blade.sk : 0; y: 0 }
                                }
                            }
                        }

                        Item {
                            id: content
                            anchors.fill: parent
                            layer.enabled: blade.eOpen < 0.999
                            layer.smooth: true
                            layer.effect: Desaturate { desaturation: 1 - blade.sat }

                            Image {
                                width: parent.width
                                height: parent.height
                                x: blade.imgShift
                                y: 0
                                source: model.imgSrc
                                sourceSize: Qt.size(1464, 824)
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: true
                                smooth: true
                                mipmap: true
                                scale: blade.imgScale
                                transformOrigin: Item.Center
                            }
                            Rectangle {
                                anchors.fill: parent
                                color: "black"
                                opacity: 1 - blade.bright
                            }
                            Rectangle {
                                visible: blade.wi === root.appliedIdx && root.flood === 0
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 6
                                color: colors.foreground
                            }
                        }
                    }
                }
            }
        }

        // ── open picture transition (sketch, then colour) ──
        SketchTransition {
            id: openSketch
            z: 4
            visible: root.landed && root.flood === 0
            x: (root.width - root.restW) / 2
            y: root.topY
            width: root.restW
            height: root.restH
            source: root.previewSource
            inkColor: colors.foreground
            paperColor: colors.background
        }

        // ── corner brackets around the open blade ──
        Item {
            id: frame
            z: 5
            x: (root.width - root.restW) / 2 - 14
            y: root.topY - 14
            width: root.restW + 28
            height: root.restH + 28
            opacity: root.landed ? 1 : 0
            scale: root.landed ? 1 : 1.07
            transformOrigin: Item.Center
            readonly property real l: 34
            readonly property real t: 3
            Behavior on opacity { NumberAnimation { duration: root.landed ? 250 : 120; easing.type: Easing.Bezier; easing.bezierCurve: Bloom.out } }
            Behavior on scale { NumberAnimation { duration: root.landed ? 400 : 200; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 1.8, 0.3, 1] } }

            Rectangle { x: 0; y: 0; width: frame.l; height: frame.t; color: root.cA }
            Rectangle { x: 0; y: 0; width: frame.t; height: frame.l; color: root.cA }
            Rectangle { x: frame.width - frame.l; y: 0; width: frame.l; height: frame.t; color: root.cA }
            Rectangle { x: frame.width - frame.t; y: 0; width: frame.t; height: frame.l; color: root.cA }
            Rectangle { x: 0; y: frame.height - frame.t; width: frame.l; height: frame.t; color: root.cA }
            Rectangle { x: 0; y: frame.height - frame.l; width: frame.t; height: frame.l; color: root.cA }
            Rectangle { x: frame.width - frame.l; y: frame.height - frame.t; width: frame.l; height: frame.t; color: root.cA }
            Rectangle { x: frame.width - frame.t; y: frame.height - frame.l; width: frame.t; height: frame.l; color: root.cA }
        }

        // ── palette bars under the open blade ──
        Row {
            id: keyBars
            z: 5
            x: (root.width - root.restW) / 2
            y: root.topY + root.restH + 28
            width: root.restW
            height: 12
            spacing: 6
            opacity: root.flood > 0 ? 0 : 1

            Repeater {
                model: 4
                delegate: Item {
                    id: barSlot
                    readonly property int di: index
                    width: (root.restW - 18) / 4
                    height: 12
                    property real grow: 0

                    Connections {
                        target: root
                        function onLandedChanged() {
                            if (root.landed) { growOff.stop(); growOn.restart() }
                            else { growOn.stop(); growOff.restart() }
                        }
                    }
                    SequentialAnimation {
                        id: growOn
                        PauseAnimation { duration: barSlot.di * 50 }
                        NumberAnimation { target: barSlot; property: "grow"; from: 0; to: 1; duration: 450; easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 1.6, 0.3, 1] }
                    }
                    NumberAnimation {
                        id: growOff
                        target: barSlot
                        property: "grow"
                        to: 0
                        duration: 120
                        easing.type: Easing.Bezier
                        easing.bezierCurve: Bloom.out
                    }
                    Rectangle {
                        width: barSlot.width * barSlot.grow
                        height: 12
                        color: [root.cA, root.cB, root.cC, colors.foreground][barSlot.di]
                        transform: Shear {
                            xFactor: Math.tan(-20 * Math.PI / 180)
                            origin.x: 0
                            origin.y: 6
                        }
                    }
                }
            }
        }

        // ── glint that runs across the open blade on landing ──
        Item {
            id: glintBox
            z: 5
            visible: root.flood === 0
            x: (root.width - root.restW) / 2
            y: root.topY
            width: root.restW
            height: root.restH
            clip: true
            Rectangle {
                id: glintStripe
                y: 0
                height: glintBox.height
                width: root.restW * 0.22
                x: -root.restW * 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#00000000" }
                    GradientStop { position: 0.5; color: "#66ffffff" }
                    GradientStop { position: 1.0; color: "#00000000" }
                }
                transform: Shear { xFactor: Math.tan(-20 * Math.PI / 180) }
            }
            NumberAnimation {
                id: glintAnim
                target: glintStripe
                property: "x"
                from: -root.restW * 0.35
                to: root.restW * 1.30
                duration: 620
                easing.type: Easing.Bezier
                easing.bezierCurve: [0.3, 0.1, 0.2, 1]
            }
        }

        // ── apply flood slashes ──
        Rectangle {
            id: slash0
            z: 8
            y: -root.height * 0.05
            width: root.width * 0.18
            height: root.height * 1.1
            x: -root.width * 0.45
            color: root.cA
            transform: Shear { xFactor: Math.tan(-18 * Math.PI / 180) }
        }
        Rectangle {
            id: slash1
            z: 8
            y: -root.height * 0.05
            width: root.width * 0.14
            height: root.height * 1.1
            x: -root.width * 0.45
            color: root.cB
            transform: Shear { xFactor: Math.tan(-18 * Math.PI / 180) }
        }
        Rectangle {
            id: slash2
            z: 8
            y: -root.height * 0.05
            width: root.width * 0.10
            height: root.height * 1.1
            x: -root.width * 0.45
            color: root.cC
            transform: Shear { xFactor: Math.tan(-18 * Math.PI / 180) }
        }
        SequentialAnimation {
            id: slashA
            NumberAnimation { target: slash0; property: "x"; from: -root.width * 0.45; to: root.width * 1.30; duration: 560; easing.type: Easing.Bezier; easing.bezierCurve: [0.6, 0, 0.3, 1] }
        }
        SequentialAnimation {
            id: slashB
            PauseAnimation { duration: 75 }
            NumberAnimation { target: slash1; property: "x"; from: -root.width * 0.45; to: root.width * 1.30; duration: 560; easing.type: Easing.Bezier; easing.bezierCurve: [0.6, 0, 0.3, 1] }
        }
        SequentialAnimation {
            id: slashC
            PauseAnimation { duration: 150 }
            NumberAnimation { target: slash2; property: "x"; from: -root.width * 0.45; to: root.width * 1.30; duration: 560; easing.type: Easing.Bezier; easing.bezierCurve: [0.6, 0, 0.3, 1] }
        }

        // ── pointer input ──
        MouseArea {
            id: pointer
            anchors.fill: parent
            z: 20
            acceptedButtons: Qt.LeftButton
            property bool down: false
            property bool moved: false
            property int hitIdx: -1
            property real startX: 0
            property real startY: 0
            property real startP: 0
            property real lastX: 0
            property double lastT: 0
            property real vx: 0
            property real acc: 0
            property double lastWheelAt: 0

            function dragStep() { return Math.max(120, root.width * 0.16) }

            function inTrapezoid(it, mx, my) {
                var ly = my - it.y
                if (ly < 0 || ly > it.height) return false
                var lx = mx - it.x
                var t = ly / Math.max(1e-6, it.height)
                var tx0, tx1, bx0, bx1
                if (it.skew >= 0) { tx0 = it.sk; tx1 = it.totalW; bx0 = 0; bx1 = it.rawW }
                else { tx0 = 0; tx1 = it.rawW; bx0 = it.sk; bx1 = it.totalW }
                var l = tx0 + (bx0 - tx0) * t
                var r = tx1 + (bx1 - tx1) * t
                return lx >= l && lx <= r
            }
            function bladeAt(mx, my) {
                var best = -1, bestZ = -100, bestAd = 99
                for (var i = 0; i < bladeRepeater.count; i++) {
                    var it = bladeRepeater.itemAt(i)
                    if (!it || !it.visible || it.n <= 0) continue
                    if (!inTrapezoid(it, mx, my)) continue
                    if (it.z > bestZ || (it.z === bestZ && it.ad < bestAd)) {
                        best = it.wi
                        bestZ = it.z
                        bestAd = it.ad
                    }
                }
                return best
            }

            onPressed: (mouse) => {
                if (root.flooding) return
                down = true
                moved = false
                startX = mouse.x
                startY = mouse.y
                startP = root.p
                lastX = mouse.x
                lastT = Date.now()
                vx = 0
                hitIdx = bladeAt(mouse.x, mouse.y)
            }
            onPositionChanged: (mouse) => {
                if (!down || root.flooding) return
                var dx = mouse.x - startX
                var dy = mouse.y - startY
                if (!moved) {
                    if (Math.abs(dx) < 6 || Math.abs(dx) <= Math.abs(dy)) return
                    moved = true
                }
                var now = Date.now()
                var dt = Math.max(8, now - lastT) / 1000
                vx = (mouse.x - lastX) / dt
                lastX = mouse.x
                lastT = now
                root.p = startP - dx / dragStep()
                root.vel = 0
                root.target = Math.round(root.p)
            }
            onReleased: (mouse) => {
                if (!down) return
                down = false
                if (root.flooding) { moved = false; hitIdx = -1; return }
                if (moved) {
                    var vIdx = -vx / dragStep()
                    var fl = root.clamp(vIdx * 0.25, -6, 6)
                    root.target = Math.round(root.p + fl)
                } else if (hitIdx >= 0) {
                    if (hitIdx === root.mod(Math.round(root.target), root.count)) root.applySelected()
                    else root.go(hitIdx)
                }
                moved = false
                hitIdx = -1
            }
            onCanceled: { down = false; moved = false; hitIdx = -1 }
            onWheel: (wheel) => {
                if (root.flooding) return
                var raw = Math.abs(wheel.angleDelta.y) >= Math.abs(wheel.angleDelta.x) ? wheel.angleDelta.y : wheel.angleDelta.x
                if (!raw) return
                wheel.accepted = true
                var now = Date.now()
                var fresh = now - lastWheelAt > 140
                lastWheelAt = now
                if (fresh && Math.abs(raw) >= 40) {
                    acc = 0
                    root.spin(raw < 0 ? 2 : -2)
                    return
                }
                if (fresh) acc = 0
                acc += raw
                var steps = Math.trunc(acc / 32)
                if (steps !== 0) {
                    acc -= steps * 32
                    root.spin(-steps)
                }
            }
        }
    }
}
