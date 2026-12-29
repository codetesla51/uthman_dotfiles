import Quickshell
import QtQuick

// Island clock — plain small digital clock beside NowPlaying.
// Theme accent, bold mono digits, quiet blinking colon, tiny minute hop.
Item {
    id: root

    property var colors

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
    }

    readonly property string hh: clock.hours.toString().padStart(2, "0")
    readonly property string mm: clock.minutes.toString().padStart(2, "0")

    // Minute change gets a tiny hop instead of a silent digit swap.
    property real tickT: 0
    onMmChanged: tickAnim.restart()
    SequentialAnimation {
        id: tickAnim
        NumberAnimation { target: root; property: "tickT"; to: 1; duration: 80; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "tickT"; to: 0; duration: 230; easing.type: Easing.OutCubic }
    }

    implicitWidth: timeRow.implicitWidth
    implicitHeight: 30

    Row {
        id: timeRow
        anchors.centerIn: parent
        scale: 1 + 0.06 * root.tickT
        y: -root.tickT
        transformOrigin: Item.Center

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.hh
            color: root.colors.primary
            font.family: root.colors.fontSans
            font.pixelSize: 12
            font.weight: Font.ExtraBold
            font.letterSpacing: 0.8
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: ":"
            color: root.colors.primary
            font.family: root.colors.fontSans
            font.pixelSize: 12
            font.weight: Font.ExtraBold
            opacity: clock.seconds % 2 === 0 ? 1 : 0.35
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutQuad } }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.mm
            color: root.colors.primary
            font.family: root.colors.fontSans
            font.pixelSize: 12
            font.weight: Font.ExtraBold
            font.letterSpacing: 0.8
        }
    }
}
