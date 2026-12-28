import Quickshell
import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import "DripKind.js" as Drip

// Fluid drip toast. All motion comes from springs stepped once per frame, so
// anything can be interrupted without snapping.
// NotificationCenter keeps assigning root.y; the card springs after it.
Item {
    id: root

    required property var notification
    required property var colors
    required property int railWidth

    signal expired()

    readonly property bool isToast: true
    property string state_: "open"      // open | closing | done

    // Snapshot of the notification, so the exit never goes blank.
    property string titleText: ""
    property string bodyText: ""
    property string imageSource: ""
    property string glyph: ""
    property string kind: ""
    property color kindColor: "white"
    property bool critical: false

    readonly property bool sticky: critical || kind === "run"
    readonly property int targetH: imageSource !== "" ? 64 : 56
    readonly property int targetW: 320
    readonly property int gap: 26
    property int durationMs: 4500
    property real leftMs: durationMs
    readonly property real progress: Math.max(0, Math.min(1, leftMs / durationMs))

    property bool gone: false           // the sender already closed it
    property string closeHow: "dismiss"
    property bool started: false
    property real dragStart: 0
    property real dragSpeed: 0

    width: railWidth
    // The slot is released at once; the springs make the stack flow into it.
    height: state_ === "open" ? targetH + gap : 0
    z: state_ === "open" ? 1 : 0

    // period: seconds per swing. damping: 1 means no bounce.
    component Spring: QtObject {
        property real v: 0
        property real to: 0
        property real s: 0
        property real period: 0.5
        property real damping: 0.8
        function step(dt) {
            const w = 2 * Math.PI / period
            const n = Math.ceil(dt / 0.004)
            const h = dt / n
            let pos = v, vel = s
            for (let i = 0; i < n; i++) {
                vel += (w * w * (to - pos) - 2 * damping * w * vel) * h
                pos += vel * h
            }
            s = vel
            v = pos
        }
    }

    Spring { id: yS; period: 0.5; damping: 0.8 }
    Spring { id: openS; to: 1; period: 0.6; damping: 0.76 }
    Spring { id: xS; period: 0.45; damping: 0.85 }
    Spring { id: pressS; v: 1; to: 1; period: 0.3; damping: 0.6 }
    Spring { id: fadeS; v: 1; to: 1; period: 0.3; damping: 1 }

    // Keeps the notification object (and its image) alive until we are done.
    RetainableLock { object: root.notification; locked: true }

    function clean(text) {
        return String(text || "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim()
    }

    function clamp(x) { return Math.max(0, Math.min(1, x)) }

    function refresh() {
        const n = notification
        if (!n || state_ !== "open") return
        const summary = clean(n.summary), body = clean(n.body), app = clean(n.appName)
        critical = n.urgency === NotificationUrgency.Critical
        const info = Drip.classify(n, critical)
        kind = info.kind
        kindColor = Drip.color(info.kind)
        const appGlyph = Drip.glyphForApp(n.appName)
        glyph = (info.glyph && info.glyph !== "") ? info.glyph : (appGlyph || Drip.glyphs.info)
        titleText = summary || app || "Notification"
        bodyText = body || (summary ? app : "")
        imageSource = n.image || ""
        leftMs = durationMs
    }

    function close(how) {
        if (state_ !== "open") return
        closeHow = how
        state_ = "closing"
        fadeS.to = 0
        pressS.to = 1
        if (how !== "flick") {
            openS.damping = 1
            openS.to = 0
            yS.to = yS.v - 20
        }
    }

    // Public name kept in case NotificationCenter calls it.
    function dismiss() { close("dismiss") }

    function activate() {
        if (state_ !== "open") return
        let action = null
        if (notification && notification.actions) {
            const actions = notification.actions
            for (let i = 0; i < actions.length; i++) {
                if (actions[i].identifier === "default") {
                    action = actions[i]
                    break
                }
            }
        }
        close("dismiss")
        if (action) action.invoke()
    }

    function finish() {
        state_ = "done"
        // Untracking releases the notification from the server after close.
        // Calling expire()/dismiss() here races the server's own close and
        // logs "Cannot close destroyed notification".
        if (notification) notification.tracked = false
        expired()
        destroy()
    }

    Connections {
        target: root.notification
        function onSummaryChanged() { root.refresh() }
        function onBodyChanged() { root.refresh() }
        function onAppNameChanged() { root.refresh() }
        function onImageChanged() { root.refresh() }
        function onUrgencyChanged() { root.refresh() }
        function onClosed(reason) {
            root.gone = true
            root.close("dismiss")
        }
    }

    FrameAnimation {
        running: root.state_ !== "done"
        onTriggered: {
            const dt = Math.min(frameTime, 0.05)
            if (!root.started) {
                yS.v = root.y - 40
                root.started = true
            }
            if (root.state_ === "open") {
                yS.to = root.y
                // Lower cards follow a beat later, like a current.
                yS.period = 0.5 + Math.min(3, root.y / (root.targetH + root.gap)) * 0.07
                if (!root.sticky && !hover.hovered && !drag.active) {
                    root.leftMs -= dt * 1000
                    if (root.leftMs <= 0) root.close("expire")
                }
            }
            yS.step(dt)
            openS.step(dt)
            xS.step(dt)
            pressS.step(dt)
            fadeS.step(dt)
            if (root.state_ === "closing" && fadeS.v < 0.01) root.finish()
        }
    }

    Rectangle {
        id: card

        readonly property real stretch: Math.max(-0.05, Math.min(0.07, yS.s / 5000))
        readonly property real size: (0.55 + 0.45 * root.clamp(openS.v * 2.2)) * pressS.v

        width: root.targetH + (root.targetW - root.targetH) * Math.max(0, openS.v)
        height: root.targetH
        x: (root.width - width) / 2 + xS.v
        y: yS.v - root.y
        radius: height / 2
        color: "#0a0a0a"
        border.width: 1
        border.color: root.colors.alpha(root.kindColor, 0.25)
        clip: true
        opacity: root.clamp(openS.v * 5) * root.clamp(fadeS.v * (root.state_ === "open" ? 2 : 1))
        transform: Scale {
            origin.x: card.width / 2
            origin.y: card.height / 2
            xScale: card.size * (1 - card.stretch)
            yScale: card.size * (1 + card.stretch)
        }

        // Fixed width, so text never reflows while the capsule opens.
        RowLayout {
            id: content
            readonly property real shown: root.clamp((openS.v - 0.35) / 0.6)

            width: root.targetW - 28
            height: parent.height
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10
            opacity: shown
            transform: Translate { y: (1 - content.shown) * 7 }

            Item {
                visible: root.imageSource !== ""
                Layout.preferredWidth: 40
                Layout.preferredHeight: 40

                Image {
                    id: picture
                    anchors.fill: parent
                    source: root.imageSource
                    sourceSize: Qt.size(80, 80)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: false
                }
                Rectangle {
                    id: pictureMask
                    anchors.fill: parent
                    radius: 20
                    layer.enabled: true
                    visible: false
                }
                MultiEffect {
                    anchors.fill: parent
                    source: picture
                    maskEnabled: true
                    maskSource: pictureMask
                }
            }

            Text {
                id: icon
                readonly property bool spinning: root.kind === "run"

                Layout.preferredWidth: 24
                text: root.glyph
                color: root.kindColor
                font.family: "Phosphor"
                font.pixelSize: 20
                horizontalAlignment: Text.AlignHCenter
                onSpinningChanged: if (!spinning) rotation = 0

                RotationAnimator on rotation {
                    running: icon.spinning
                    from: 0; to: 360; duration: 2400
                    loops: Animation.Infinite
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                    Layout.fillWidth: true
                    text: root.titleText
                    textFormat: Text.PlainText
                    color: root.kindColor
                    font.family: root.colors.fontSans
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: root.bodyText
                    textFormat: Text.PlainText
                    color: "#f5f5f0"
                    opacity: 0.66
                    font.family: root.colors.fontSans
                    font.pixelSize: 12
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
            }

            Shape {
                Layout.preferredWidth: 20
                Layout.preferredHeight: 20
                layer.enabled: true
                layer.samples: 4

                ShapePath {
                    strokeColor: "#47f5f5f0"
                    strokeWidth: 2.4
                    fillColor: "transparent"
                    PathAngleArc {
                        centerX: 10; centerY: 10; radiusX: 8.6; radiusY: 8.6
                        startAngle: 0; sweepAngle: 360
                    }
                }
                ShapePath {
                    strokeColor: root.kindColor
                    strokeWidth: 2.4
                    fillColor: "transparent"
                    PathAngleArc {
                        centerX: 10; centerY: 10; radiusX: 8.6; radiusY: 8.6
                        startAngle: -90
                        sweepAngle: root.kind === "run" ? 108 : 360 * root.progress
                    }
                }
            }
        }

        HoverHandler {
            id: hover
            enabled: root.state_ === "open"
            cursorShape: Qt.PointingHandCursor
        }

        TapHandler {
            enabled: root.state_ === "open"
            onPressedChanged: pressS.to = pressed ? 0.96 : 1
            onTapped: root.activate()
        }

        DragHandler {
            id: drag
            enabled: root.state_ === "open"
            target: null
            yAxis.enabled: false

            onActiveTranslationChanged: {
                if (!active) return
                xS.v = xS.to = root.dragStart + activeTranslation.x
                xS.s = 0
            }
            onCentroidChanged: if (active) root.dragSpeed = centroid.velocity.x
            onActiveChanged: {
                if (active) {
                    root.dragStart = xS.v
                    root.dragSpeed = 0
                    return
                }
                xS.s = root.dragSpeed       // keep the finger's speed
                const aim = xS.v + root.dragSpeed * 0.15
                if (Math.abs(aim) > 110) {
                    xS.to = Math.sign(aim) * 460
                    root.close("flick")
                } else {
                    xS.to = 0
                }
            }
        }
    }

    Component.onCompleted: refresh()
}
