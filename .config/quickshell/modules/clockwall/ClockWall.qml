import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

Scope {
    id: root
    readonly property string moduleDir: Quickshell.env("CLOCKWALL_MODULE_DIR") || (Quickshell.env("HOME") + "/.config/quickshell/modules/clockwall")
    property string assetDir: ""
    property string activeWall: ""
    readonly property bool isDesign: !!(cfg && cfg.glyphs)
    function neutralCfg() {
        return { x: 0, y: 0, w: 1280, h: 720, fill: "", ink: "#000000", tops: Array(240).fill(1) }
    }
    property var cfg: neutralCfg()
    readonly property string cutoutSource: root.assetDir ? "file://" + root.assetDir + "/cutout.png" : ""
    readonly property string wallpaperSource: root.assetDir ? "file://" + root.assetDir + "/wallpaper.png" : ""

    readonly property string forcedTime: Quickshell.env("CLOCKWALL_FORCE_TIME") || ""
    readonly property string forcedDate: Quickshell.env("CLOCKWALL_FORCE_DATE") || ""
    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property string time: forcedTime.length ? forcedTime : Qt.formatDateTime(clock.date, "HHmm")
    readonly property var nowDate: {
        if (forcedDate) {
            const p = forcedDate.split("-")
            if (p.length === 3) return new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]), 12, 0, 0)
        }
        return clock.date
    }

    // ---- design renderer helpers (ported from clock.js) ----
    function parseRgba(s) {
        if (s === undefined || s === null) return { r: 0, g: 0, b: 0, a: 0 }
        const str = String(s).trim()
        if (str.indexOf("rgba(") === 0 || str.indexOf("rgb(") === 0) {
            const inner = str.slice(str.indexOf("(") + 1, str.lastIndexOf(")"))
            const parts = inner.split(",")
            const r = parseFloat(parts[0]), g = parseFloat(parts[1]), b = parseFloat(parts[2])
            const a = parts.length > 3 ? parseFloat(parts[3]) : 1
            return { r: r / 255, g: g / 255, b: b / 255, a: a }
        }
        if (str.charAt(0) === "#") {
            let h = str.slice(1)
            if (h.length === 3) h = h.charAt(0) + h.charAt(0) + h.charAt(1) + h.charAt(1) + h.charAt(2) + h.charAt(2)
            if (h.length === 6) return { r: parseInt(h.slice(0, 2), 16) / 255, g: parseInt(h.slice(2, 4), 16) / 255, b: parseInt(h.slice(4, 6), 16) / 255, a: 1 }
            if (h.length === 8) return { r: parseInt(h.slice(0, 2), 16) / 255, g: parseInt(h.slice(2, 4), 16) / 255, b: parseInt(h.slice(4, 6), 16) / 255, a: parseInt(h.slice(6, 8), 16) / 255 }
        }
        return { r: 0, g: 0, b: 0, a: 1 }
    }
    function toColor(s) {
        const c = parseRgba(s)
        return Qt.rgba(c.r, c.g, c.b, c.a)
    }
    function digitColor(index) {
        const c = cfg
        if (c.inks && c.inks.length > index) return toColor(c.inks[index])
        return toColor(c.ink)
    }
    readonly property bool hasShadow: !!(cfg && cfg.shadow && cfg.shadow.length >= 3)
    readonly property color shadowColor: hasShadow ? toColor(cfg.shadow[2]) : "transparent"
    function gradColorAt(globalY) {
        const c = cfg
        const g = c.grad
        if (!g || !g.length) return Qt.rgba(1, 1, 1, 1)
        const y0 = c.y, y1 = c.y + c.maxH
        let k = y1 > y0 ? (globalY - y0) / (y1 - y0) : 0
        k = Math.max(0, Math.min(1, k))
        if (g.length === 1) {
            const c0 = parseRgba(g[0])
            return Qt.rgba(c0.r, c0.g, c0.b, c0.a)
        }
        const seg = k * (g.length - 1)
        const i = Math.min(g.length - 2, Math.floor(seg))
        const f = seg - i
        const a = parseRgba(g[i]), b = parseRgba(g[i + 1])
        return Qt.rgba(a.r + (b.r - a.r) * f, a.g + (b.g - a.g) * f, a.b + (b.b - a.b) * f, a.a + (b.a - a.a) * f)
    }
    function subjectTop(x0, x1) {
        const c = cfg
        const tops = c.tops || []
        const n = tops.length
        const ys = []
        const i0 = Math.max(0, Math.floor(x0 / 1920 * n))
        const i1 = Math.min(n, Math.ceil(x1 / 1920 * n))
        for (let i = i0; i < i1; i++) ys.push(tops[i])
        if (!ys.length) return 9999
        ys.sort(function (a, b) { return a - b })
        return ys[Math.floor(ys.length * c.pct)]
    }
    function fitHeight(x, w, y) {
        const c = cfg
        if (!c.adapt) return c.maxH
        return Math.round(Math.max(c.minH, Math.min(c.maxH, subjectTop(x, x + w) + c.tuck - y)))
    }
    property var boxes: {
        const c = cfg
        if (!c || !c.glyphs) return []
        const t = time
        if (!t || t.length < 4) return []
        const out = []
        const rows = c.layout === "stack" ? [t.slice(0, 2), t.slice(2)] : [t]
        let y = c.y
        for (let r = 0; r < rows.length; r++) {
            const row = rows[r]
            const chars = row.split("")
            const widths = []
            for (let j = 0; j < chars.length; j++) {
                const gj = c.glyphs[chars[j]]
                widths.push(gj.w * c.digitW / c.glyphs["0"].w)
            }
            const mid = c.layout === "stack" ? 0 : c.colon
            let total = 0
            for (let k = 0; k < widths.length; k++) total += widths[k]
            total += c.gap * (chars.length - 1) + mid
            let x = c.cx - total / 2
            let rowH = 0
            for (let i = 0; i < chars.length; i++) {
                const w = widths[i]
                const h = fitHeight(x, w, y)
                out.push({ c: chars[i], x: x, y: y, w: w, h: h })
                rowH = Math.max(rowH, h)
                x += w + c.gap + (i === 1 ? mid : 0)
            }
            y += rowH + c.rowGap
        }
        return out
    }
    function dateString(d) {
        const days = ["SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY"]
        const months = ["JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE", "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER"]
        return days[d.getDay()] + "  \u00b7  " + d.getDate() + " " + months[d.getMonth()]
    }

    FontLoader {
        id: dateFont
        source: root.assetDir && root.isDesign ? "file://" + root.assetDir + "/date.ttf" : ""
    }

    Timer {
        interval: 500; running: true; repeat: true; triggeredOnStart: true
        onTriggered: { activeView.path = ""; activeView.path = root.moduleDir + "/active.json" }
    }
    FileView {
        id: activeView
        path: root.moduleDir + "/active.json"
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                const wall = d.wall || ""
                const dir = d.dir || ""
                if (wall !== root.activeWall || dir !== root.assetDir) {
                    root.activeWall = wall
                    root.assetDir = dir
                    if (dir) {
                        cfgView.path = dir + "/config.js"
                    } else {
                        cfgView.path = ""
                        root.cfg = neutralCfg()
                    }
                }
            } catch (e) {}
        }
    }
    FileView {
        id: cfgView
        path: ""
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const t = text().replace(/^\s*(?:const|var)\s+CFG\s*=\s*/, "").replace(/;\s*$/, "")
                root.cfg = JSON.parse(t)
            } catch (e) {}
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            WlrLayershell.layer: WlrLayer.Background
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: root.isDesign ? "transparent" : (root.assetDir && cfg.fill ? cfg.fill : "transparent")

            // ---- Claude design format: fixed 1920x1080 canvas, cover-scaled ----
            readonly property real designScale: Math.max(width / 1920, height / 1080)
            readonly property real designX: (width - 1920 * designScale) / 2
            readonly property real designY: (height - 1080 * designScale) / 2
            readonly property string time: root.time

            Item {
                id: designStage
                visible: root.isDesign
                x: win.designX
                y: win.designY
                width: 1920
                height: 1080
                scale: win.designScale
                transformOrigin: Item.TopLeft

                Image {
                    anchors.fill: parent
                    source: root.wallpaperSource
                    fillMode: Image.Stretch
                    smooth: true
                    mipmap: true
                }

                // digits (with optional hard drop shadow)
                Item {
                    id: clockGroup
                    anchors.fill: parent
                    Repeater {
                        model: 4
                        Item {
                            id: digitItem
                            required property int index
                            property var box: root.boxes[index] || null
                            property var glyph: box && root.cfg.glyphs ? root.cfg.glyphs[box.c] : null
                            visible: !!box && !!glyph
                            x: box ? box.x : 0
                            y: box ? box.y : 0
                            width: box ? box.w : 0
                            height: box ? box.h : 0
                            Behavior on x { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                            Behavior on y { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                            Behavior on height { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }

                            LinearGradient {
                                id: gradFill
                                x1: 0
                                y1: root.cfg.y ?? 0
                                x2: 0
                                y2: (root.cfg.y ?? 0) + (root.cfg.maxH ?? 1)
                                GradientStop { position: 0.0; color: root.cfg.grad ? root.toColor(root.cfg.grad[0]) : "white" }
                                GradientStop { position: 1.0; color: root.cfg.grad ? root.toColor(root.cfg.grad[root.cfg.grad.length - 1]) : "white" }
                            }

                            Shape {
                                visible: root.hasShadow
                                x: root.hasShadow ? root.cfg.shadow[0] : 0
                                y: root.hasShadow ? root.cfg.shadow[1] : 0
                                width: digitItem.glyph ? digitItem.glyph.w : 0
                                height: digitItem.glyph ? digitItem.glyph.h : 0
                                transform: Scale {
                                    xScale: digitItem.glyph && digitItem.glyph.w > 0 ? digitItem.width / digitItem.glyph.w : 1
                                    yScale: digitItem.glyph && digitItem.glyph.h > 0 ? digitItem.height / digitItem.glyph.h : 1
                                    origin.x: 0; origin.y: 0
                                }
                                ShapePath {
                                    fillColor: root.shadowColor
                                    strokeColor: "transparent"
                                    strokeWidth: 0
                                    fillRule: ShapePath.WindingFill
                                    PathSvg { path: digitItem.glyph ? digitItem.glyph.d : "" }
                                }
                            }

                            Shape {
                                width: digitItem.glyph ? digitItem.glyph.w : 0
                                height: digitItem.glyph ? digitItem.glyph.h : 0
                                opacity: root.cfg.alpha !== undefined && root.cfg.alpha !== null ? root.cfg.alpha : 1
                                transform: Scale {
                                    xScale: digitItem.glyph && digitItem.glyph.w > 0 ? digitItem.width / digitItem.glyph.w : 1
                                    yScale: digitItem.glyph && digitItem.glyph.h > 0 ? digitItem.height / digitItem.glyph.h : 1
                                    origin.x: 0; origin.y: 0
                                }
                                ShapePath {
                                    fillColor: root.cfg.grad ? root.toColor(root.cfg.grad[0]) : root.digitColor(digitItem.index)
                                    fillGradient: root.cfg.grad ? gradFill : null
                                    strokeColor: "transparent"
                                    strokeWidth: 0
                                    fillRule: ShapePath.WindingFill
                                    PathSvg { path: digitItem.glyph ? digitItem.glyph.d : "" }
                                }
                            }
                        }
                    }
                }

                // date (drawn under the cutout, like clock.js)
                Text {
                    id: designDate
                    visible: root.isDesign && !!root.cfg.date
                    text: root.dateString(root.nowDate)
                    color: root.cfg.date ? root.toColor(root.cfg.date.fill) : "white"
                    font.family: dateFont.name.length > 0 ? dateFont.name : "sans-serif"
                    font.pixelSize: root.cfg.date ? root.cfg.date.size : 24
                    font.letterSpacing: root.cfg.date ? root.cfg.date.space : 0
                    x: {
                        const d = root.cfg.date
                        if (!d) return 0
                        if (d.anchor === "middle") return d.x - implicitWidth / 2
                        if (d.anchor === "end") return d.x - implicitWidth
                        return d.x
                    }
                    y: root.cfg.date ? root.cfg.date.y - baselineOffset : 0
                }

                Image {
                    anchors.fill: parent
                    source: root.cutoutSource
                    fillMode: Image.Stretch
                    smooth: true
                    mipmap: true
                }

                // optional hairline copies over the subject
                Item {
                    id: frontGroup
                    anchors.fill: parent
                    Repeater {
                        model: 4
                        Item {
                            id: ghostItem
                            required property int index
                            property var box: root.boxes[index] || null
                            property var glyph: box && root.cfg.glyphs ? root.cfg.glyphs[box.c] : null
                            visible: !!root.cfg.ghost && !!box && !!glyph
                            x: box ? box.x : 0
                            y: box ? box.y : 0
                            width: box ? box.w : 0
                            height: box ? box.h : 0
                            Behavior on x { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                            Behavior on y { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                            Behavior on height { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                            Shape {
                                width: ghostItem.glyph ? ghostItem.glyph.w : 0
                                height: ghostItem.glyph ? ghostItem.glyph.h : 0
                                transform: Scale {
                                    xScale: ghostItem.glyph && ghostItem.glyph.w > 0 ? ghostItem.width / ghostItem.glyph.w : 1
                                    yScale: ghostItem.glyph && ghostItem.glyph.h > 0 ? ghostItem.height / ghostItem.glyph.h : 1
                                    origin.x: 0; origin.y: 0
                                }
                                ShapePath {
                                    fillColor: "transparent"
                                    strokeColor: root.cfg.ghost ? root.toColor(root.cfg.ghost) : "transparent"
                                    strokeWidth: 2 / Math.max(0.0001, win.designScale)
                                    fillRule: ShapePath.WindingFill
                                    PathSvg { path: ghostItem.glyph ? ghostItem.glyph.d : "" }
                                }
                            }
                        }
                    }
                }
            }

            // ---- legacy format (red / angel / Porsche) ----
            Item {
                id: legacyStage
                anchors.fill: parent
                visible: !root.isDesign

                // The design is 1280x720, scaled to cover the screen.
                readonly property real s: Math.max(win.width / 1280, win.height / 720) * 0.75
                readonly property real ox: (win.width - 1280 * s) / 2
                readonly property real oy: (win.height - 720 * s) / 2

                // All in design units (1280x720).
                readonly property var centres: cfg.centres || [191, 449, 831, 1089]
                readonly property real digitTop: cfg.digitTop ?? 76
                readonly property real lowest: cfg.lowest ?? 662
                readonly property real shortest: cfg.shortest ?? 267
                readonly property real tuck: cfg.tuck ?? 80

                function digitHeight(i) {
                    const c = root.cfg, half = c.half ?? 80
                    let bottom = lowest
                    for (let x = centres[i] - half; x <= centres[i] + half; x += 4) {
                        const u = (x - (c.x ?? 0)) / (c.w ?? 1280)
                        if (u >= 0 && u < 1 && c.tops)
                            bottom = Math.min(bottom, (c.y ?? 0) + c.tops[Math.floor(u * c.tops.length)] * (c.h ?? 720) + tuck)
                    }
                    return Math.max(shortest, bottom - digitTop)
                }

                Image {
                    visible: root.assetDir !== "" && !cfg.fill
                    anchors.fill: parent
                    source: root.wallpaperSource
                    fillMode: Image.PreserveAspectCrop
                }
                Text {
                    id: probe
                    visible: false
                    font.family: "Google Sans Flex"
                    font.pixelSize: Math.max(1, Math.round((cfg.size ?? cfg.fontSize ?? 533) * legacyStage.s))
                    font.variableAxes: ({ "wdth": cfg.wdth ?? 45, "wght": cfg.wght ?? 650, "ROND": cfg.rond ?? 100, "opsz": 144 })
                }
                TextMetrics { id: metrics; font: probe.font; text: "1" }

                Item {
                    anchors.fill: parent
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        shadowEnabled: cfg.shadow ?? true
                        shadowColor: cfg.shadowColor ?? "#735a0008"
                        shadowBlur: cfg.shadowBlur ?? 0.8
                        shadowHorizontalOffset: (cfg.shadowX ?? 8) * legacyStage.s
                        shadowVerticalOffset: (cfg.shadowY ?? 12) * legacyStage.s
                    }

                    Repeater {
                        model: 4
                        Text {
                            id: digit
                            required property int index
                            property real h: legacyStage.digitHeight(index)
                            Behavior on h { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }

                            text: win.time.charAt(index)
                            font: probe.font
                            color: cfg.digits || Qt.rgba(1, 1, 1, 0.82)
                            renderType: Text.CurveRendering
                            x: legacyStage.ox + legacyStage.centres[index] * legacyStage.s - width / 2
                            y: legacyStage.oy + (legacyStage.digitTop + h) * legacyStage.s - baselineOffset
                            transform: Scale {
                                origin.y: digit.baselineOffset
                                yScale: digit.h * legacyStage.s / Math.max(1, metrics.tightBoundingRect.height)
                            }
                        }
                    }
                }

                Image {
                    visible: root.assetDir !== ""
                    x: legacyStage.ox + (cfg.x ?? 0) * legacyStage.s
                    y: legacyStage.oy + (cfg.y ?? 0) * legacyStage.s
                    width: (cfg.w ?? 1280) * legacyStage.s
                    height: (cfg.h ?? 720) * legacyStage.s
                    source: root.cutoutSource
                    smooth: true
                    mipmap: true
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        shadowEnabled: cfg.cutoutShadow ?? cfg.shadow ?? true
                        shadowColor: cfg.cutoutShadowColor ?? "#a63c0008"
                        shadowBlur: cfg.cutoutShadowBlur ?? 0.7
                        shadowHorizontalOffset: (cfg.cutoutShadowX ?? 0) * legacyStage.s
                        shadowVerticalOffset: (cfg.cutoutShadowY ?? 4) * legacyStage.s
                    }
                }

                Text {
                    visible: cfg.dateY !== undefined
                    text: Qt.locale("en_US").toString(clock.date, "dddd  d MMMM").toUpperCase()
                    color: cfg.dateInk ?? cfg.ink
                    font.family: "Google Sans Flex"
                    font.pixelSize: Math.max(1, Math.round((cfg.dateSize ?? 27) * legacyStage.s))
                    font.letterSpacing: (cfg.dateSpacing ?? 12) * legacyStage.s
                    font.variableAxes: ({ "wdth": cfg.dateWdth ?? 110, "wght": cfg.dateWght ?? 500, "ROND": cfg.dateRond ?? cfg.rond ?? 100 })
                    x: legacyStage.ox + (cfg.dateX ?? 640) * legacyStage.s - (cfg.dateLeft ? 0 : width / 2)
                    y: legacyStage.oy + (cfg.dateY ?? 0) * legacyStage.s - baselineOffset
                }

                Rectangle {
                    visible: cfg.barY !== undefined
                    x: legacyStage.ox + (cfg.dateX ?? 0) * legacyStage.s
                    y: legacyStage.oy + (cfg.barY ?? 0) * legacyStage.s
                    width: (cfg.barW ?? 50) * legacyStage.s
                    height: (cfg.barH ?? 4.5) * legacyStage.s
                    color: cfg.dateInk ?? cfg.ink
                }

                Row {
                    visible: cfg.dateY === undefined
                    x: (cfg.dateLeft ?? 40) * legacyStage.s
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: (cfg.dateBottom ?? 20) * legacyStage.s
                    spacing: (cfg.dateGap ?? 16) * legacyStage.s
                    Text {
                        text: Qt.formatDateTime(clock.date, "d")
                        font { family: "Unbounded"; pixelSize: (cfg.dateDaySize ?? 52) * legacyStage.s; weight: Font.ExtraBold }
                        color: cfg.dateInk ?? cfg.ink
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Rectangle { width: (cfg.dateDividerWidth ?? 2) * legacyStage.s; height: (cfg.dateDividerHeight ?? 50) * legacyStage.s; color: cfg.dateInk ?? cfg.ink }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: (cfg.dateColumnGap ?? 6) * legacyStage.s
                        Text {
                            text: Qt.locale("en_US").toString(clock.date, "dddd").toUpperCase()
                            font { family: "Unbounded"; pixelSize: (cfg.dateLabelSize ?? 16) * legacyStage.s; weight: Font.ExtraBold; letterSpacing: (cfg.dateLetterSpacing ?? 4) * legacyStage.s }
                            color: cfg.dateInk ?? cfg.ink
                        }
                        Text {
                            text: Qt.locale("en_US").toString(clock.date, "MMMM").toUpperCase()
                            font { family: "Unbounded"; pixelSize: (cfg.dateLabelSize ?? 16) * legacyStage.s; letterSpacing: (cfg.dateLetterSpacing ?? 4) * legacyStage.s }
                            color: cfg.dateInk ?? cfg.ink
                        }
                    }
                }
            }
        }
    }
}
