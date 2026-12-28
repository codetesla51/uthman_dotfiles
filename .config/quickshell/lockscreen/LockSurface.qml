import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import QtQuick
import QtQuick.Shapes
import Qt5Compat.GraphicalEffects as Fx
import "sources"

// Glass-blade lock surface. Same interface as the old LockSurface.
Item {
    id: root

    property var theme
    property var config
    property string authState: "idle"
    property int authAttempts: 0
    property string authMessage: ""
    property var notifications: []   // unused, kept for LockScreen
    property int autoUnlockIn: -1
    property bool unlocking: false

    // ── make it yours ─────────────────────────────
    property var roasts: [
        "Nope. Not even close.",
        "Even a stranger would've got that.",
        "Nice try, burglar.",
        "Did you type that with your elbow?",
        "Wrong. The laptop is judging you.",
        "Bold guess. Terrible, but bold.",
        "Your fingers are freelancing again.",
        "Check Caps Lock, genius.",
        "Forgot it already?",
        "That is someone else's password.",
        "Skill issue.",
        "My grandma types better passwords."
    ]
    property var quotes: [
        ["Nothing great was ever achieved without enthusiasm.", "Ralph Waldo Emerson"],
        ["The best way out is always through.", "Robert Frost"],
        ["Our doubts are traitors.", "William Shakespeare"],
        ["The readiness is all.", "William Shakespeare"],
        ["Fortune favours the bold.", "Latin proverb"],
        ["Well begun is half done.", "Proverb"]
    ]
    property int roast: -1
    property int quote: Math.floor(Math.random() * quotes.length)
    function nextRoast() {   // random, never the same one twice running
        let i = Math.floor(Math.random() * (roasts.length - (roast < 0 ? 0 : 1)))
        roast = roast >= 0 && i >= roast ? i + 1 : i
    }

    signal submitted(string password)
    signal unlockAnimationFinished()
    signal ready()

    function themed(name, fallback) { return theme && theme[name] !== undefined ? theme[name] : fallback }
    readonly property color ivory: themed("foreground", "#ece9e2")
    readonly property color accent: themed("primary", "#ff5a36")
    readonly property color accent2: themed("secondary", "#ffb38a")
    readonly property color accent3: themed("tertiary", "#8fd0c8")
    readonly property color base: themed("surface", "#0d0f12")
    readonly property color danger: themed("error", "#ff5470")
    readonly property bool busy: authState === "checking"
    readonly property bool bad: authState === "failed" || authState === "error"

    property real intro: 0
    property real out: 0
    property real shake: 0
    property real crack: 0       // runs only while the password is being checked
    property int shown: 0
    property var now: new Date()

    // the whole layout is drawn 1080 high and scaled to the screen
    readonly property real s: Math.max(0.1, Math.min(width / 1920, height / 1080))

    function phase(a, b) {
        const t = Math.max(0, Math.min(1, (intro - a) / (b - a)))
        return (1 - Math.pow(1 - t, 4)) * (1 - out)
    }
    function fade(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

    Timer { interval: 250; running: true; repeat: true; onTriggered: root.now = new Date() }
    FrameAnimation { running: root.busy; onTriggered: root.crack += frameTime * 250
        onRunningChanged: if (!running) root.crack = 0 }

    NumberAnimation { id: introAnim; target: root; property: "intro"; from: 0; to: 1
        duration: 1400; onFinished: root.ready() }
    NumberAnimation { id: outAnim; target: root; property: "out"; to: 1
        duration: root.theme ? root.theme.lockOutMs : 850; easing.type: Easing.InOutCubic
        onFinished: root.unlockAnimationFinished() }
    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: root; property: "shake"; to: 22; duration: 60 }
        NumberAnimation { target: root; property: "shake"; to: -22; duration: 90 }
        NumberAnimation { target: root; property: "shake"; to: 12; duration: 80 }
        NumberAnimation { target: root; property: "shake"; to: 0; duration: 80 }
    }

    onUnlockingChanged: if (unlocking) { introAnim.stop(); outAnim.start() }
    onAuthAttemptsChanged: if (authAttempts > 0) { nextRoast(); shown = input.text.length; shakeAnim.restart() }
    onAuthStateChanged: if (!busy) {
        shown = input.text.length
        Qt.callLater(input.forceActiveFocus)
    }
    Component.onCompleted: introAnim.start()
    Timer { interval: 240; running: true; onTriggered: input.forceActiveFocus() }

    // ── wallpaper: sharp, plus a small blurred copy the glass looks through ──
    Rectangle { anchors.fill: parent; color: "#0d0f12" }
    Image {
        anchors.fill: parent
        source: root.config ? "file://" + root.config.wallpaperPath : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
    Item {
        id: frostSource
        anchors.fill: parent
        visible: false
        Image {
            id: small
            anchors.fill: parent
            source: root.config ? "file://" + root.config.wallpaperPath : ""
            sourceSize.width: 640
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: false
        }
        Fx.FastBlur { anchors.fill: parent; source: small; radius: 64 }
    }
    Rectangle { anchors.fill: parent; color: "#05060a"; opacity: 0.26 * (1 - root.out) }
    MouseArea { anchors.fill: parent; onClicked: input.forceActiveFocus() }

    // ── stats ────────────────────────────────────────────
    property real cpu: 0
    property real ram: 0
    property real prevTotal: 0
    property real prevIdle: 0
    property var cpuHist: []
    property var ramHist: []
    function pushed(h, v) {
        const a = h.length ? h.slice(1) : Array(27).fill(v)
        a.push(v)
        return a
    }

    FileView {
        id: statView; path: "/proc/stat"
        onLoaded: {
            const p = text().split("\n")[0].trim().split(/\s+/)
            let total = 0
            for (let i = 1; i < p.length; i++) total += Number(p[i]) || 0
            const idle = Number(p[4]) + Number(p[5])
            if (root.prevTotal > 0 && total > root.prevTotal)
                {
                root.cpu = 1 - (idle - root.prevIdle) / (total - root.prevTotal)
                root.cpuHist = root.pushed(root.cpuHist, root.cpu)
            }
            root.prevTotal = total
            root.prevIdle = idle
        }
    }
    FileView {
        id: memView; path: "/proc/meminfo"
        onLoaded: {
            const t = text()
            const total = Number(t.match(/MemTotal:\s+(\d+)/)[1])
            const free = Number(t.match(/MemAvailable:\s+(\d+)/)[1])
            root.ram = 1 - free / total
            root.ramHist = root.pushed(root.ramHist, root.ram)
        }
    }
    Timer {
        interval: 1000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            statView.path = ""; statView.path = "/proc/stat"
            memView.path = ""; memView.path = "/proc/meminfo"
        }
    }

    // ── music ────────────────────────────────────────────
    readonly property var player: {
        const l = Mpris.players.values
        for (let i = 0; i < l.length; i++) if (l[i].isPlaying) return l[i]
        return l.length ? l[0] : null
    }
    readonly property bool playing: player ? player.isPlaying : false
    property real position: 0
    onPlayerChanged: position = player ? player.position : 0
    Timer { interval: 250; repeat: true; running: root.playing
        onTriggered: root.position = root.player.position }

    LyricsSource {
        id: lyrics
        config: root.config
        artist: root.player ? root.player.trackArtist || "" : ""
        title: root.player ? root.player.trackTitle || "" : ""
        duration: root.player ? root.player.length || 0 : 0
        active: title !== ""
    }
    readonly property int line: {
        let i = -1
        for (let k = 0; k < lyrics.lines.length; k++) {
            if (lyrics.lines[k].t <= position + 0.12) i = k
            else break
        }
        return i
    }
    function lyric(i) { return i >= 0 && i < lyrics.lines.length ? lyrics.lines[i].x : "" }
    onLineChanged: rise.restart()

    component Label: Text {
        color: root.ivory
        font.family: "Azeret Mono"
        font.weight: Font.Light
        font.pixelSize: 18
        textFormat: Text.PlainText
    }

    component Button: Label {
        signal clicked()
        font.family: "FiraCode Nerd Font"
        font.pixelSize: 30
        scale: press.pressed ? 0.85 : press.containsMouse ? 1.18 : 1
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
        MouseArea { id: press; anchors.fill: parent; anchors.margins: -10; hoverEnabled: true
            onClicked: parent.clicked() }
    }

    // a slanted sheet of frosted glass
    component Glass: Item {
        id: glass
        property real slant: 40
        property color edge: "#55ffffff"
        default property alias content: inner.data

        Shape {
            id: maskShape
            width: glass.width; height: glass.height
            visible: false
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "white"; strokeColor: "transparent"
                startX: glass.slant; startY: 0
                PathLine { x: glass.width; y: 0 }
                PathLine { x: glass.width - glass.slant; y: glass.height }
                PathLine { x: 0; y: glass.height }
                PathLine { x: glass.slant; y: 0 }
            }
        }
        ShaderEffectSource {
            id: behind
            width: glass.width; height: glass.height
            sourceItem: frostSource
            sourceRect: Qt.rect(glass.x * root.s, glass.y * root.s, glass.width * root.s, glass.height * root.s)
            visible: false
        }
        Fx.OpacityMask { anchors.fill: parent; source: behind; maskSource: maskShape }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {   // tint and sheen
                strokeColor: glass.edge
                strokeWidth: 1.5
                fillGradient: LinearGradient {
                    x1: 0; y1: 0; x2: glass.width * 0.6; y2: glass.height
                    GradientStop { position: 0.0; color: "#38ffffff" }
                    GradientStop { position: 0.3; color: root.fade(root.base, 0.34) }
                    GradientStop { position: 1.0; color: root.fade(root.base, 0.62) }
                }
                startX: glass.slant; startY: 0
                PathLine { x: glass.width; y: 0 }
                PathLine { x: glass.width - glass.slant; y: glass.height }
                PathLine { x: 0; y: glass.height }
                PathLine { x: glass.slant; y: 0 }
            }
            ShapePath {   // lit left edge
                fillColor: "transparent"
                strokeColor: root.accent
                strokeWidth: 4
                startX: glass.slant; startY: 0
                PathLine { x: 0; y: glass.height }
            }
        }
        Item { id: inner; anchors.fill: parent }
    }

    // a row of slanted segments, used for seconds and meters
    component Segments: Row {
        id: seg
        property int count: 20
        property real value: 0
        property real segWidth: 10
        property real segHeight: 14
        property color tint: root.accent
        spacing: 3
        Repeater {
            model: seg.count
            Rectangle {
                required property int index
                width: seg.segWidth; height: seg.segHeight
                antialiasing: true
                color: index < Math.round(seg.value * seg.count) ? seg.tint : "#30ffffff"
                Behavior on color { ColorAnimation { duration: 250 } }
                transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -0.36, 0, 0.18 * seg.segHeight,
                    0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1) }
            }
        }
    }

    // one rolling digit
    component Reel: Item {
        id: reel
        property int digit: 0
        property int px: 290
        property color tint: root.ivory
        width: 148; height: 240
        clip: true
        Column {
            y: -reel.digit * reel.height
            Behavior on y { NumberAnimation { duration: 550; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
            Repeater {
                model: 10
                Text {
                    required property int index
                    width: reel.width; height: reel.height
                    text: index
                    color: reel.tint
                    font.family: "Iceberg"; font.pixelSize: reel.px
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }

    // glowing history line with a pulsing live point
    component Graph: Item {
        id: graph
        property string name
        property var history: []
        property color tint: root.accent
        property real slide: 1
        readonly property real value: history.length ? history[history.length - 1] : 0
        property real shownValue: value
        Behavior on shownValue { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
        width: 315; height: 260

        onHistoryChanged: scroll.restart()
        NumberAnimation { id: scroll; target: graph; property: "slide"; from: 0; to: 1
            duration: 500; easing.type: Easing.InOutSine }
        onSlideChanged: plot.requestPaint()
        onTintChanged: plot.requestPaint()

        Label { x: 34; text: graph.name; font.pixelSize: 16; opacity: 0.65 }
        Text { x: 30; y: 20; text: Math.round(graph.shownValue * 100) + "%"
            color: graph.tint; font.family: "Iceberg"; font.pixelSize: 72 }
        Label { x: 176; y: 64; font.pixelSize: 14; opacity: 0.55
            text: "peak " + Math.round(Math.max(0, ...graph.history) * 100) + "%" }

        Canvas {
            id: plot
            y: 96; width: 630; height: 330
            scale: 0.5; transformOrigin: Item.TopLeft
            onPaint: {
                const g = getContext("2d"), W = width, H = height, h = graph.history
                g.reset()
                const y = v => H - 26 - v * (H - 60)
                g.fillStyle = "rgba(255,255,255,0.09)"
                for (const v of [0.25, 0.5, 0.75, 1])
                    for (let x = 0; x < W; x += 16) g.fillRect(x, y(v), 4, 2)
                if (h.length < 3) return
                const right = W - 44, step = right / (h.length - 3), t = graph.slide
                const head = h[h.length - 2] + (h[h.length - 1] - h[h.length - 2]) * t
                const pts = []
                for (let i = 0; i < h.length - 1; i++) pts.push([(i - t) * step, y(h[i])])
                pts.push([right, y(head)])
                const curve = () => {
                    g.moveTo(pts[0][0], pts[0][1])
                    for (let i = 1; i < pts.length - 1; i++)
                        g.quadraticCurveTo(pts[i][0], pts[i][1],
                            (pts[i][0] + pts[i + 1][0]) / 2, (pts[i][1] + pts[i + 1][1]) / 2)
                    g.lineTo(right, y(head))
                }
                const area = g.createLinearGradient(0, y(1), 0, H)
                area.addColorStop(0, root.fade(graph.tint, 0.36))
                area.addColorStop(1, root.fade(graph.tint, 0))
                g.beginPath(); curve(); g.lineTo(right, H); g.lineTo(pts[0][0], H)
                g.fillStyle = area; g.fill()
                g.lineJoin = "round"; g.lineCap = "round"
                for (const [w, a] of [[22, 0.08], [13, 0.18], [6, 1]]) {   // cheap glow
                    g.beginPath(); curve()
                    g.lineWidth = w; g.strokeStyle = root.fade(graph.tint, a); g.stroke()
                }
                g.globalCompositeOperation = "destination-out"   // fade old readings
                const fadeOut = g.createLinearGradient(0, 0, W * 0.35, 0)
                fadeOut.addColorStop(0, "rgba(0,0,0,1)")
                fadeOut.addColorStop(1, "rgba(0,0,0,0)")
                g.fillStyle = fadeOut; g.fillRect(0, 0, W * 0.35, H)
                g.globalCompositeOperation = "source-over"
                g.beginPath(); g.arc(right, y(head), 9, 0, Math.PI * 2)
                g.fillStyle = "white"; g.fill()
                dot.y = plot.y + y(head) * 0.5
            }
        }
        Rectangle {   // the pulse, animated outside the canvas to stay cheap
            id: dot
            x: 293 - width / 2
            property real ping: 0
            width: 9 + ping * 30; height: width; radius: width / 2
            color: "transparent"; border.color: graph.tint; border.width: 1.5
            opacity: 1 - ping
            visible: graph.history.length > 2
            transform: Translate { y: -dot.height / 2 }
            NumberAnimation on ping { from: 0; to: 1; duration: 1400; loops: Animation.Infinite }
        }
    }

    // ── stage ────────────────────────────────────────────
    Item {
        id: stage
        width: root.width / root.s
        height: root.height / root.s
        scale: root.s
        transformOrigin: Item.TopLeft
        readonly property real lift0: (height - 1080) / 2

        // clock
        Glass {
            id: clock
            x: 96
            y: stage.lift0 + 80 - (1 - root.phase(0.0, 0.7)) * 1100
            width: 700; height: 690; slant: 92

            readonly property string hms: Qt.formatDateTime(root.now, "HHmmss")
            Row { x: 118; y: 48
                Reel { digit: Number(clock.hms[0]) }
                Reel { digit: Number(clock.hms[1]) } }
            Row { x: 82; y: 300
                Reel { digit: Number(clock.hms[2]); tint: root.accent }
                Reel { digit: Number(clock.hms[3]); tint: root.accent } }
            Row { x: 432; y: 416
                Reel { digit: Number(clock.hms[4]); tint: root.accent2; width: 58; height: 92; px: 110 }
                Reel { digit: Number(clock.hms[5]); tint: root.accent2; width: 58; height: 92; px: 110 } }
            Text { x: 446; y: 56; text: root.now.getDate(); color: root.ivory
                font.family: "Iceberg"; font.pixelSize: 150 }
            Text { x: 446; y: 210; text: Qt.formatDateTime(root.now, "MMMM"); color: root.accent
                font.family: "Iceberg"; font.pixelSize: 44 }
            Label { x: 446; y: 264; font.pixelSize: 22; opacity: 0.55
                text: root.now.getFullYear() }
            Row {   // the week, today stretched open
                x: 50; y: 586; spacing: 8
                Repeater {
                    model: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
                    Rectangle {
                        required property int index
                        required property string modelData
                        readonly property int day: (root.now.getDay() + 6) % 7
                        readonly property bool today: index === day
                        width: today ? 190 : 46; height: 62
                        antialiasing: true
                        color: today ? root.accent : index < day ? "#30ffffff" : "#17ffffff"
                        Behavior on width { NumberAnimation { duration: 500; easing.type: Easing.OutBack } }
                        transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -0.14, 0, 4.3,
                            0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1) }
                        Text { anchors.centerIn: parent
                            text: parent.today ? parent.modelData : parent.modelData[0]
                            color: parent.today ? "#140d0b" : root.ivory
                            font.family: "Iceberg"; font.pixelSize: parent.today ? 30 : 24 }
                    }
                }
            }
        }

        // password
        Glass {
            id: pass
            x: 68 + root.shake
            y: stage.lift0 + 800 + (1 - root.phase(0.15, 0.85)) * 500
            width: 700; height: 190; slant: 26
            edge: root.bad ? root.danger : input.activeFocus ? root.accent : "#55ffffff"

            Label {
                x: 56; y: 30; font.pixelSize: 20
                color: root.bad ? root.danger : root.ivory
                text: root.authState === "error" ? root.authMessage
                    : root.bad ? (root.roast >= 0 ? root.roasts[root.roast] : "Wrong password")
                    : root.busy ? "Checking"
                    : input.activeFocus ? "Enter password" : "Click here to type"
            }
            Repeater {   // one blade per typed character
                model: 16
                Rectangle {
                    id: blade
                    required property int index
                    x: 56 + index * 37; y: 80; width: 22; height: 52
                    antialiasing: true
                    readonly property bool next: input.activeFocus && !root.busy && !root.bad && index === root.shown
                    color: root.bad && root.shown === 0 ? root.danger
                        : index < root.shown || next ? root.accent : "#24ffffff"
                    SequentialAnimation on opacity {
                        running: blade.next; loops: Animation.Infinite; alwaysRunToEnd: true
                        PropertyAction { value: 1 } PauseAnimation { duration: 500 }
                        PropertyAction { value: 0.15 } PauseAnimation { duration: 500 }
                        onStopped: blade.opacity = 1
                    }
                    Behavior on color { ColorAnimation { duration: 160 } }
                    transform: [
                        Scale { origin.y: 26; yScale: index < root.shown ? 1 : 0.22
                            Behavior on yScale { NumberAnimation { duration: 280; easing.type: Easing.OutBack } } },
                        Matrix4x4 { matrix: Qt.matrix4x4(1, -0.28, 0, 7.3,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1) },
                        Translate { y: root.busy ? Math.sin(root.crack / 25 - index * 0.55) * 10 : 0 }
                    ]
                }
            }
            Label { x: 46; y: 152; opacity: 0.6; font.pixelSize: 16; visible: root.autoUnlockIn > 0
                text: "Auto-unlock in " + root.autoUnlockIn + "s" }
            TextInput {
                id: input
                anchors.fill: parent
                opacity: 0
                echoMode: TextInput.NoEcho
                cursorVisible: false
                enabled: !root.busy && !root.unlocking
                onTextChanged: if (!root.busy) root.shown = text.length
                onAccepted: {
                    if (!text.length) return
                    const pw = text
                    text = ""
                    root.shown = pw.length
                    root.submitted(pw)
                }
                Keys.onEscapePressed: text = ""
                TapHandler { onTapped: input.forceActiveFocus() }
            }
        }

        // system
        Glass {
            x: stage.width - width - 96
            y: stage.lift0 + 46 - (1 - root.phase(0.25, 0.9)) * 500
            width: 720; height: 300; slant: 44
            Graph { x: 44; y: 24; name: "CPU"; history: root.cpuHist }
            Graph { x: 376; y: 24; name: "RAM"; history: root.ramHist; tint: root.accent3 }
        }

        // quote
        Glass {
            x: stage.width - width - 96
            y: stage.lift0 + 476 + (1 - root.phase(0.28, 0.95)) * 700
            width: 760; height: 180; slant: 26
            Text { x: 46; y: 8; text: "\u201c"; color: root.accent
                font.family: "Iceberg"; font.pixelSize: 150 }
            Column {
                x: 138; anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                Label { width: 574; wrapMode: Text.WordWrap; font.pixelSize: 25
                    text: root.quotes[root.quote][0] }
                Label { font.pixelSize: 16; color: root.accent
                    text: root.quotes[root.quote][1] }
            }
            TapHandler { onTapped: { root.quote = (root.quote + 1) % root.quotes.length
                input.forceActiveFocus() } }
        }

        // music and lyrics
        Glass {
            id: music
            visible: root.player !== null
            x: stage.width - width - 96
            y: stage.lift0 + 680 + (1 - root.phase(0.3, 1.0)) * 600
            width: 820; height: 370; slant: 50

            Artwork { x: 70; y: 38; width: 150; height: 150; radius: 10; theme: root.theme
                source: root.player ? root.player.trackArtUrl || "" : "" }
            Label { x: 246; y: 46; width: 520; font.pixelSize: 32; elide: Text.ElideRight
                text: lyrics.title || "Untitled" }
            Label { x: 246; y: 94; width: 510; opacity: 0.65; elide: Text.ElideRight
                text: lyrics.artist }
            Row {
                x: 246; y: 140; spacing: 40
                Button { text: "󰒮"; onClicked: if (root.player.canGoPrevious) root.player.previous() }
                Button { text: root.playing ? "󰏤" : "󰐊"; color: root.accent
                    onClicked: if (root.player.canTogglePlaying) root.player.togglePlaying() }
                Button { text: "󰒭"; onClicked: if (root.player.canGoNext) root.player.next() }
            }
            Segments { x: 58; y: 214; count: 72; segWidth: 6; segHeight: 14
                value: root.player && root.player.length > 0
                    ? Math.min(1, root.position / root.player.length) : 0 }
            Label {
                x: 56; y: 258; width: 690; font.pixelSize: 28; elide: Text.ElideRight
                color: root.accent
                text: lyrics.state === "loading" ? "Finding lyrics"
                    : lyrics.state === "none" ? "No synced lyrics" : root.lyric(root.line) || "♪"
                transform: Translate { id: lift }
                NumberAnimation { id: rise; target: lift; property: "y"; from: 20; to: 0
                    duration: 450; easing.type: Easing.OutBack }
            }
            Label { x: 46; y: 314; width: 690; opacity: 0.45; elide: Text.ElideRight
                text: root.lyric(root.line + 1) }
        }
    }

    // ── unlock: three colour blades cut across ───────────
    Repeater {
        model: 3
        Rectangle {
            required property int index
            readonly property real k: Math.max(0, Math.min(1, root.out * 1.28 - index * 0.1))
            visible: k > 0 && k < 1
            width: root.width * (0.30 - index * 0.05); height: root.height * 1.2
            y: -root.height * 0.1
            x: -root.width * 0.55 + root.width * 1.9 * k
            antialiasing: true
            color: index === 0 ? root.accent : index === 1 ? root.accent2 : root.accent3
            transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -0.32, 0, 0.16 * root.height,
                0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1) }
            Rectangle {   // bright leading edge
                anchors.right: parent.right
                width: 8; height: parent.height
                color: root.ivory
                opacity: 0.55
            }
        }
    }
}
