import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import QtQuick
import "sources"

// Safe-dial lock surface. Same interface as the old LockSurface.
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

    signal submitted(string password)
    signal unlockAnimationFinished()
    signal ready()

    readonly property color ivory: theme ? theme.foreground : "#ece9e2"
    readonly property color accent: "#ff5a36"
    readonly property bool busy: authState === "checking"
    readonly property bool bad: authState === "failed" || authState === "error"
    readonly property real cx: -130
    readonly property real cy: 540

    property real intro: 0
    property real out: 0
    property real shake: 0
    property real crack: 0
    property int shown: 0
    property real twist: 0
    property var now: new Date()
    property real vh: 0
    property real vm: 0
    property real vs: 0

    Behavior on twist { SpringAnimation { spring: 3; damping: 0.25 } }

    function phase(a, b) {
        const t = Math.max(0, Math.min(1, (intro - a) / (b - a)))
        return (1 - Math.pow(1 - t, 3)) * (1 - out)
    }

    // ── time and dial motion ─────────────────────────────
    FrameAnimation {
        running: true
        onTriggered: {
            const t = new Date()
            const S = t.getSeconds(), M = t.getMinutes(), H = t.getHours()
            const e = 1 - Math.pow(1 - Math.min(1, t.getMilliseconds() / 450), 4)
            const back = (1 - root.phase(0.05, 1)) * 11
            root.now = t
            root.vs = S - 1 + e - back * 3
            root.vm = (S ? M : M - 1 + e) - back * 2
            root.vh = ((M || S) ? H : H - 1 + e) - back
            root.crack = root.busy ? root.crack + frameTime * 250 : 0
        }
    }

    NumberAnimation { id: introAnim; target: root; property: "intro"; from: 0; to: 1
        duration: 1400; onFinished: root.ready() }
    NumberAnimation { id: outAnim; target: root; property: "out"; to: 1
        duration: root.theme ? root.theme.lockOutMs : 340; easing.type: Easing.InCubic
        onFinished: root.unlockAnimationFinished() }
    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: root; property: "shake"; to: 3; duration: 60 }
        NumberAnimation { target: root; property: "shake"; to: -3; duration: 90 }
        NumberAnimation { target: root; property: "shake"; to: 2; duration: 80 }
        NumberAnimation { target: root; property: "shake"; to: 0; duration: 80 }
    }

    onUnlockingChanged: if (unlocking) { introAnim.stop(); outAnim.start() }
    onAuthAttemptsChanged: if (authAttempts > 0) shakeAnim.restart()
    onAuthStateChanged: if (!busy) {
        shown = input.text.length
        Qt.callLater(input.forceActiveFocus)
    }
    Component.onCompleted: introAnim.start()
    Timer { interval: 240; running: true; onTriggered: input.forceActiveFocus() }

    // ── wallpaper and matte ──────────────────────────────
    Rectangle { anchors.fill: parent; color: "#0d0f12" }
    Image {
        anchors.fill: parent
        source: root.config ? "file://" + root.config.wallpaperPath : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
    Rectangle { anchors.fill: parent; color: "#05060a"; opacity: 0.62 * (1 - root.out) }
    MouseArea { anchors.fill: parent; onClicked: input.forceActiveFocus() }

    TextInput {
        id: input
        width: 1; height: 1; opacity: 0
        echoMode: TextInput.NoEcho
        enabled: !root.busy && !root.unlocking
        onTextChanged: {
            if (root.busy) return
            const n = text.length
            root.shown = n
            root.twist = n ? (n % 2 ? 1 : -1) * (10 + Math.min(n, 16) * 2) : 0
        }
        onAccepted: {
            if (!text.length) return
            const pw = text
            const n = text.length
            root.submitted(pw)
            text = ""
            root.shown = n
            root.twist = 0
        }
        Keys.onEscapePressed: text = ""
    }

    // ── stats ────────────────────────────────────────────
    property real cpu: 0
    property real ram: 0
    property real prevTotal: 0
    property real prevIdle: 0

    FileView {
        id: statView; path: "/proc/stat"
        onLoaded: {
            const p = text().split("\n")[0].trim().split(/\s+/)
            let total = 0
            for (let i = 1; i < p.length; i++) total += Number(p[i]) || 0
            const idle = Number(p[4]) + Number(p[5])
            if (root.prevTotal > 0 && total > root.prevTotal)
                root.cpu = 1 - (idle - root.prevIdle) / (total - root.prevTotal)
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
        }
    }
    Timer {
        interval: 2000; running: true; repeat: true; triggeredOnStart: true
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

    component Ticks: Canvas {
        property int count
        property real radius
        property int major
        x: root.cx - 760; y: root.cy - 760
        width: 1520; height: 1520
        onPaint: {
            const c = getContext("2d")
            c.reset()
            c.translate(760, 760)
            c.fillStyle = "#ece9e2"
            for (let i = 0; i < count; i++) {
                const big = i % major === 0
                c.globalAlpha = big ? 0.7 : 0.22
                c.fillRect(radius - (big ? 22 : 11), -0.75, big ? 22 : 11, 1.5)
                c.rotate(2 * Math.PI / count)
            }
        }
    }

    component Wheel: Repeater {
        id: wheel
        property real value
        property real radius
        property real step
        property real gap
        property real big
        property real small
        property color active: root.ivory
        delegate: Label {
            required property int index
            readonly property int n: wheel.count
            readonly property real d: ((index - wheel.value) % n + n * 1.5) % n - n / 2
            readonly property real near: Math.max(0, 1 - Math.abs(d))
            readonly property real a: wheel.step * d + wheel.gap * Math.max(-1, Math.min(1, d))
            visible: Math.abs(a) < 1.1
            x: root.cx + wheel.radius * Math.cos(a) - width / 2
            y: root.cy + wheel.radius * Math.sin(a) - height / 2
            scale: (wheel.small + (wheel.big - wheel.small) * near) / wheel.big
            font.pixelSize: wheel.big
            font.weight: Font.ExtraLight
            text: String(index).padStart(2, "0")
            color: near > 0.5 ? wheel.active : root.ivory
            opacity: near + (1 - near) * Math.max(0, 0.45 - Math.abs(a) * 0.36)
        }
    }

    component Meter: Item {
        property string name
        property real value
        width: 200; height: 24
        Label { text: name; opacity: 0.6 }
        Label { anchors.right: parent.right; text: Math.round(value * 100) + "%" }
        Rectangle { y: 28; width: 200; height: 2; color: "#2eece9e2" }
        Rectangle { y: 28; height: 2; color: root.ivory; width: 200 * value
            Behavior on width { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } } }
    }

    component Button: Label {
        signal clicked()
        font.family: "FiraCode Nerd Font"
        font.pixelSize: 24
        MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: parent.clicked() }
    }

    // ── 1920x1080 stage ──────────────────────────────────
    Item {
        width: 1920; height: 1080
        anchors.verticalCenter: parent.verticalCenter
        scale: Math.min(root.width / 1920, root.height / 1080)
        transformOrigin: Item.Left

        Item {
            anchors.fill: parent
            opacity: 1 - root.out
            transform: [
                Rotation { origin.x: root.cx; origin.y: root.cy
                    angle: (1 - root.phase(0, 0.9)) * -40 + root.shake },
                Translate { x: (1 - root.phase(0, 0.9)) * -700 }
            ]
            Rectangle { x: root.cx - 760; y: root.cy - 760; width: 1520; height: 1520
                radius: 760; color: "#f20a0b0d"; border { color: "#5b5c61"; width: 2 } }
            Ticks { count: 120; radius: 385; major: 2
                rotation: root.vh * 15 + root.twist * 2.2 + root.crack + root.out * 180 }
            Ticks { count: 180; radius: 580; major: 3
                rotation: root.vm * 6 - root.twist * 1.4 - root.crack * 1.5 - root.out * 180 }
            Ticks { count: 240; radius: 744; major: 4
                rotation: root.vs * 6 + root.twist + root.crack * 2 + root.out * 180 }
            Rectangle { x: -80; y: root.cy - 92; width: 710; height: 184; radius: 92; color: "#0dffffff" }
            Wheel { model: 24; value: root.vh; radius: 280; step: 0.4; gap: 0.1; big: 150; small: 40 }
            Wheel { model: 60; value: root.vm; radius: 485; step: 0.11; gap: 0.11; big: 112; small: 28 }
            Wheel { model: 60; value: root.vs; radius: 665; step: 0.07; gap: 0.05; big: 66; small: 22; active: root.accent }

            // one mark on the rim per typed character
            Repeater {
                model: 16
                Item {
                    required property int index
                    x: root.cx; y: root.cy
                    rotation: Math.ceil(index / 2) * (index % 2 ? 1 : -1) * 2.6
                    Rectangle {
                        x: 716; y: -3; width: 42; height: 6
                        color: root.bad && root.theme ? root.theme.error : root.accent
                        opacity: index < root.shown ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 180 } }
                    }
                }
            }
            Rectangle { x: 624; y: root.cy - 6; width: 12; height: 12; radius: 6; color: root.accent }
        }

        Item {
            x: 800; width: 700; height: 1080
            opacity: root.phase(0.35, 0.85)
            transform: Translate { y: (1 - root.phase(0.35, 0.85)) * 24 }

            Meter { y: 86; name: "CPU"; value: root.cpu }
            Meter { x: 248; y: 86; name: "RAM"; value: root.ram }

            Label { y: 366; font.pixelSize: 96; text: Qt.formatDateTime(root.now, "dddd") }
            Label { y: 500; font.pixelSize: 28; opacity: 0.65
                text: Qt.formatDateTime(root.now, "d MMMM yyyy") }

            Item {
                visible: root.player !== null
                Artwork { y: 648; width: 96; height: 96; radius: 8; theme: root.theme
                    source: root.player ? root.player.trackArtUrl || "" : "" }
                Label { x: 120; y: 654; width: 370; font.pixelSize: 28; elide: Text.ElideRight
                    text: lyrics.title || "Untitled" }
                Label { x: 120; y: 698; width: 370; opacity: 0.6; elide: Text.ElideRight
                    text: lyrics.artist }
                Row {
                    x: 510; y: 690; spacing: 24
                    Button { text: "󰒮"; onClicked: if (root.player.canGoPrevious) root.player.previous() }
                    Button { text: root.playing ? "󰏤" : "󰐊"
                        onClicked: if (root.player.canTogglePlaying) root.player.togglePlaying() }
                    Button { text: "󰒭"; onClicked: if (root.player.canGoNext) root.player.next() }
                }
                Rectangle { x: 120; y: 738; width: 496; height: 2; color: "#2eece9e2" }
                Rectangle { x: 120; y: 738; height: 2; color: root.accent
                    width: root.player && root.player.length > 0
                        ? 496 * Math.min(1, root.position / root.player.length) : 0 }

                Label {
                    y: 780; width: 700; font.pixelSize: 28; elide: Text.ElideRight
                    text: lyrics.state === "loading" ? "Finding lyrics"
                        : lyrics.state === "none" ? "No synced lyrics" : root.lyric(root.line) || "♪"
                    transform: Translate { id: lift }
                    ParallelAnimation {
                        id: rise
                        NumberAnimation { target: lift; property: "y"; from: 18; to: 0
                            duration: 450; easing.type: Easing.OutCubic }
                    }
                }
                Label { y: 824; width: 700; opacity: 0.4; elide: Text.ElideRight
                    text: root.lyric(root.line + 1) }
            }

            Label {
                y: 942; opacity: 0.7; visible: root.shown === 0 || root.bad
                color: root.bad && root.theme ? root.theme.error : root.ivory
                x: root.shown ? 380 : 0
                text: root.authState === "error" ? root.authMessage
                    : root.bad ? "Wrong password, try again" : "Enter password"
            }
            Repeater {
                model: 16
                Rectangle {
                    id: pip
                    required property int index
                    x: index * 22; y: 949; width: 14; height: 14; radius: 7; color: root.ivory
                    scale: index < root.shown ? 1 : 0
                    Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
                    transform: Translate {
                        y: root.busy ? Math.sin(root.crack / 25 - pip.index * 0.6) * 5 : 0 }
                }
            }
            Rectangle { y: 984; width: 360; height: 2
                color: root.bad && root.theme ? root.theme.error : "#4dece9e2" }
            Label { y: 1010; opacity: 0.5; visible: root.autoUnlockIn > 0
                text: "Auto-unlock in " + root.autoUnlockIn + "s" }
        }
    }
}
