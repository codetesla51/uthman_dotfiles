import QtQuick

// Wallpaper — the desktop backdrop, switched with the sketch-then-colour
// transition. The previous wallpaper stays on screen while the next decodes,
// then the new one is drawn as line art and filled in (~1.8s). A switch during
// the animation snaps the current one to done and immediately starts the next.
Item {
    id: root

    property string path: ""
    property color inkColor: "#ece9e2"
    property color paperColor: "#0d0f12"

    // Wallpaper actually settled on screen. The clock gates the subject
    // (cutout) reveal on this: true only when the new backdrop has fully landed.
    property string currentPath: ""

    readonly property bool animating: sketch.animating
    readonly property bool settled: currentPath !== "" && currentPath === path
        && !sketch.animating
    // diagnostics
    readonly property bool fading: sketch.animating
    readonly property string pendingPath: settled ? "" : path
    readonly property string targetPath: sketch.targetSource

    function urlFor(p) {
        return p && p.length > 0 ? Qt.resolvedUrl(p).toString() : ""
    }

    Connections {
        target: sketch
        function onSettled(source) {
            if (source === root.urlFor(root.path))
                root.currentPath = root.path
        }
    }

    SketchTransition {
        id: sketch
        anchors.fill: parent
        source: root.urlFor(root.path)
        inkColor: root.inkColor
        paperColor: root.paperColor
    }
}
