import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Greetd

ShellRoot {
    id: root

    // Edit these two for your machine.
    readonly property string user: "uthman"
    readonly property var sessions: [
        { name: "HYPRLAND", command: ["uwsm", "start", "-e", "-D", "Hyprland", "hyprland.desktop"] },
        { name: "NIRI", command: ["niri-session"] }
    ]

    // Without greetd this is a preview: password 1234, nothing is executed.
    readonly property bool preview: !Greetd.available

    PanelWindow {
        id: win
        anchors { top: true; bottom: true; left: true; right: true }
        color: "black"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        property int session: 0
        property int face: 1
        property int fails: 0
        property bool busy: false
        property bool wrong: false
        property real shut: 0
        property string message: ""
        property var now: new Date()

        FontLoader { id: ui; source: "assets/font.ttf" }
        FontLoader { id: wide; source: "assets/michroma.ttf" }
        FontLoader { id: c1; source: "assets/c1.ttf" }
        FontLoader { id: c2; source: "assets/c2.ttf" }
        FontLoader { id: c3; source: "assets/c3.ttf" }

        Timer { interval: 1000; running: true; repeat: true; onTriggered: win.now = new Date() }

        function login() {
            if (busy || input.text === "") return
            busy = true
            message = ""
            if (!root.preview) Greetd.createSession(root.user)
            else if (input.text === "1234") success.start()
            else fail()
        }
        function fail() {
            fails += 1
            wrong = true
            message = "WRONG PASSWORD  ·  ATTEMPT " + fails
            shake.restart()
            recover.restart()
        }
        function reset() {
            input.text = ""
            busy = false
            wrong = false
            shut = 0
            message = ""
            input.forceActiveFocus()
        }
        function power(command, name) {
            if (root.preview) message = name + " (PREVIEW ONLY)"
            else Quickshell.execDetached(command)
        }

        Connections {
            target: Greetd
            function onAuthMessage(message, error, responseRequired, echoResponse) {
                if (responseRequired) Greetd.respond(echoResponse ? root.user : input.text)
                else win.message = message.toUpperCase()
            }
            function onAuthFailure(message) { win.fail() }
            function onReadyToLaunch() { success.start() }
            function onError(error) {
                Greetd.cancelSession()
                win.reset()
                win.message = error.toUpperCase()
            }
        }

        Timer { id: recover; interval: 1100; onTriggered: { win.reset(); win.message = "TRY AGAIN" } }

        // Iris shuts, flashes, opens; greetd launches only after the animation.
        SequentialAnimation {
            id: success
            NumberAnimation { target: win; property: "shut"; to: 1; duration: 260; easing.type: Easing.InOutQuad }
            NumberAnimation { target: flash; property: "opacity"; to: 0.85; duration: 110 }
            NumberAnimation { target: flash; property: "opacity"; to: 0; duration: 110 }
            NumberAnimation { target: win; property: "shut"; to: 0; duration: 380; easing.type: Easing.InOutQuad }
            NumberAnimation { target: end; property: "opacity"; to: 1; duration: 700 }
            ScriptAction {
                script: {
                    if (!root.preview) Greetd.launch(root.sessions[win.session].command)
                    else { end.opacity = 0; win.reset() }
                }
            }
        }

        TextInput {
            id: input
            opacity: 0
            width: 1
            focus: true
            echoMode: TextInput.Password
            readOnly: win.busy
            onTextEdited: win.message = ""
            onAccepted: win.login()
            Keys.onEscapePressed: if (!win.busy) win.reset()
            Keys.onPressed: event => {
                if (root.preview && event.key === Qt.Key_Q && (event.modifiers & Qt.ControlModifier)) Qt.quit()
            }
        }
        MouseArea { anchors.fill: parent; onClicked: input.forceActiveFocus() }

        // Text centred on cx with its baseline at by, like SVG.
        component Label: Text {
            property real cx
            property real by
            x: cx - width / 2
            anchors.baseline: parent.top
            anchors.baselineOffset: by
            font.family: "Michroma"
            color: "#999999"
        }
        component Icon: Shape {
            property string d
            property color ink: "#bbbbbb"
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: ink
                strokeWidth: 2.2
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: d }
            }
        }
        component PowerButton: Item {
            id: button
            property real cx
            property string name
            property string icon
            property color accent: "white"
            signal pressed()
            anchors.fill: parent
            Rectangle {
                x: button.cx - 28; y: 930; width: 56; height: 56; radius: 28
                color: area.containsMouse ? button.accent : "transparent"
                border { width: 1.5; color: area.containsMouse ? button.accent : "#4a4a4a" }
                Behavior on color { ColorAnimation { duration: 250 } }
                MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; onClicked: button.pressed() }
            }
            Icon {
                x: button.cx; y: 958
                d: button.icon
                ink: !area.containsMouse ? "#bbbbbb" : button.accent == "#ffffff" ? "black" : "white"
            }
            Label { cx: button.cx; by: 1020; text: button.name; font.pixelSize: 12; font.letterSpacing: 3 }
        }

        // The design is 1920x1080, scaled to fit the screen.
        Item {
            id: stage
            width: 1920
            height: 1080
            anchors.centerIn: parent
            scale: Math.min(win.width / width, win.height / height)

            transform: Translate { id: nudge }
            SequentialAnimation {
                id: shake
                loops: 2
                NumberAnimation { target: nudge; property: "x"; to: -18; duration: 80 }
                NumberAnimation { target: nudge; property: "x"; to: 18; duration: 80 }
                NumberAnimation { target: nudge; property: "x"; to: 0; duration: 40 }
            }

            Image {
                source: "assets/cam.png"
                width: 1920
                height: 1080
                NumberAnimation on opacity { from: 0; to: 1; duration: 1400 }
            }

            Label {
                cx: 1067; by: 491
                text: Qt.locale("en_GB").toString(win.now, "ddd d MMM").toUpperCase()
                font.family: ui.name; font.pixelSize: 16; font.letterSpacing: 3
                color: "#888888"
            }
            Label {
                cx: 1067; by: 570
                text: Qt.formatDateTime(win.now, "HH:mm")
                font.family: [c1.name, c2.name, c3.name][win.face]
                font.pixelSize: [76, 52, 88][win.face]
                font.letterSpacing: [0, 0, 2][win.face]
                color: win.wrong ? "#e5322d" : "#e6e6e6"
            }
            MouseArea { x: 932; y: 436; width: 270; height: 196; onClicked: win.face = (win.face + 1) % 3 }

            // Password dots sit on the lens contacts; after ten they empty again.
            Repeater {
                model: [[994,398],[1009,391],[1025,385.5],[1042,382],[1058,380.3],[1075,380.3],[1092,382],[1108,385.5],[1125,391],[1140,398]]
                Rectangle {
                    required property var modelData
                    required property int index
                    readonly property int on: input.length <= 10 ? input.length : input.length % 20
                    x: modelData[0] - 5; y: modelData[1] - 5; width: 10; height: 10; radius: 5
                    color: win.wrong ? "#e5322d" : "white"
                    scale: win.wrong || (on > 10 ? index >= on - 10 : index < on) ? 1 : 0
                    Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.OutBack } }
                }
            }

            Rectangle {
                x: 808; y: 663; width: 68; height: 68; radius: 34
                color: "#e5322d"
                scale: input.length > 0 ? 1 : 0
                Behavior on scale { NumberAnimation { duration: 350; easing.type: Easing.OutBack } }
            }
            MouseArea { x: 798; y: 653; width: 88; height: 88; onClicked: win.login() }

            Label {
                cx: 960; by: 858
                text: win.message !== "" ? win.message : input.length > 0 ? "PRESS ENTER" : "ENTER PASSWORD"
                font.pixelSize: 17; font.letterSpacing: 4
                color: win.wrong ? "#e5322d" : "#999999"
            }
            Label {
                visible: root.preview
                cx: 960; by: 894
                text: "PREVIEW  ·  PASSWORD 1234  ·  CTRL+Q QUITS"
                font.pixelSize: 11; font.letterSpacing: 2
                color: "#777777"
            }

            Rectangle {
                x: 592; y: 494; width: 200; height: 40; radius: 20
                color: "transparent"
                border { width: 1.5; color: pick.containsMouse ? "white" : "#4a4a4a" }
                MouseArea {
                    id: pick
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: win.session = (win.session + 1) % root.sessions.length
                }
            }
            Label { cx: 692; by: 519; text: root.sessions[win.session].name; font.pixelSize: 13; font.letterSpacing: 2; color: "#dddddd" }
            Icon { d: "M614 508l-6 6 6 6M770 508l6 6-6 6"; ink: pick.containsMouse ? "white" : "#bbbbbb" }

            PowerButton {
                cx: 800; name: "SLEEP"
                icon: "M6 -11A12 12 0 1 0 11 7A10 10 0 0 1 6 -11Z"
                onPressed: win.power(["systemctl", "suspend"], name)
            }
            PowerButton {
                cx: 960; name: "RESTART"
                icon: "M10 -5A11 11 0 1 0 11 3M11 -11V-4H4"
                onPressed: win.power(["systemctl", "reboot"], name)
            }
            PowerButton {
                cx: 1120; name: "POWER OFF"; accent: "#e5322d"
                icon: "M-7 -7A11 11 0 1 0 7 -7M0 -13V-1"
                onPressed: win.power(["systemctl", "poweroff"], name)
            }

            Canvas {
                anchors.fill: parent
                property real q: win.shut
                onQChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d"), cx = 1067, cy = 533, R = 167, r = R * (1 - q)
                    c.reset()
                    if (q <= 0) return
                    const v = []
                    for (let i = 0; i < 8; i++) {
                        const a = i * Math.PI / 4 + q * 1.4
                        v.push([cx + Math.cos(a) * r, cy + Math.sin(a) * r, a])
                    }
                    c.fillStyle = "#050505"
                    c.strokeStyle = "#e6e6e6"
                    c.lineWidth = 1.6
                    c.fillRule = Qt.OddEvenFill
                    c.beginPath()
                    c.arc(cx, cy, R, 0, 2 * Math.PI)
                    c.moveTo(v[0][0], v[0][1])
                    for (const p of v) c.lineTo(p[0], p[1])
                    c.closePath()
                    c.fill()
                    c.stroke()
                    c.beginPath()
                    for (const [x, y, a] of v) {
                        const b = a + Math.acos(Math.min(1, r / R))
                        c.moveTo(x, y)
                        c.lineTo(cx + Math.cos(b) * R, cy + Math.sin(b) * R)
                    }
                    c.stroke()
                }
            }
            Rectangle { id: flash; anchors.fill: parent; color: "white"; opacity: 0 }
            Rectangle { id: end; anchors.fill: parent; color: "black"; opacity: 0 }
        }
    }
}
