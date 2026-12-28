import QtQuick

// Wallpaper — the desktop backdrop, switched with the sketch-then-colour
// transition. The previous wallpaper stays on screen while the next decodes,
// then the new one is drawn as line art and filled in (~0.9s). A switch during
// the animation snaps the current one to done and immediately starts the next.
Item {
    id: root

    property string path: ""
    property color inkColor: "#ece9e2"
    property color paperColor: "#0d0f12"

    // Wallpaper actually settled on screen (derived from the transition's
    // shown picture, so an interrupted transition still reports the one that
    // was snapped in).
    readonly property string currentPath: pathOf(sketch.shownSource)
    readonly property string sourceUrl: urlFor(path)
    readonly property bool animating: sketch.animating
    readonly property bool settled: path !== "" && sketch.ready
        && sketch.shownSource === sourceUrl && !sketch.animating
    readonly property real progress: sketch.progress
    // The colour fill starts at progress 0.45; releasing the subject at 0.47
    // lets its 480ms reveal run alongside the fill and finish with it.
    readonly property bool landing: path !== "" && sketch.animating
        && sketch.targetSource === sourceUrl && sketch.progress >= 0.47
    readonly property bool readyForSubject: settled || landing
    // diagnostics
    readonly property bool fading: sketch.animating
    readonly property string pendingPath: settled ? "" : path
    readonly property string targetPath: sketch.targetSource

    function urlFor(p) {
        return p && p.length > 0 ? Qt.resolvedUrl(p).toString() : ""
    }
    function pathOf(u) {
        var s = u ? u.toString() : ""
        if (s.indexOf("file://") === 0)
            s = s.substring(7)
        try { s = decodeURIComponent(s) } catch (e) {}
        return s
    }

    SketchTransition {
        id: sketch
        anchors.fill: parent
        source: root.urlFor(root.path)
        inkColor: root.inkColor
        paperColor: root.paperColor
    }
}
