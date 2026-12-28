import QtQuick

// SketchTransition — shows the current picture, and when `source` changes it
// sweeps the new picture in as line art, then fills in its colour (~0.9s).
// Only runs the shader animation during a change; idle is completely still.
Item {
    id: root

    property string source: ""
    property color inkColor: "#ece9e2"
    property color paperColor: "#0d0f12"
    property real progress: 1
    property int duration: 900

    readonly property bool animating: _animating
    readonly property bool ready: _target !== "" && newImage.status === Image.Ready
    readonly property string targetSource: _target
    readonly property string shownSource: _current

    signal settled(string source)

    // _current is the picture fully shown before the current transition;
    // _target is the picture being drawn/filled in.
    property string _current: ""
    property string _target: ""
    property bool _animating: false

    function settle() {
        anim.stop()
        if (root._target !== "")
            root._current = root._target
        root.progress = 1
        root._animating = false
        if (root._current !== "")
            root.settled(root._current)
    }

    function begin() {
        root.progress = 0
        root._animating = true
        anim.restart()
    }

    onSourceChanged: {
        var s = String(root.source || "")
        // A change mid-transition finishes the old one at once...
        if (root._animating)
            root.settle()
        // ...then the next one starts from whatever is now on screen.
        if (s === root._current) {
            root._target = root._current
            root._animating = false
            anim.stop()
            if (newImage.status === Image.Ready) {
                root.progress = 1
                if (root._current !== "")
                    root.settled(root._current)
            } else {
                // Keep the settled picture visible while its image reloads.
                root.progress = 0
            }
            return
        }
        if (root._current === "") {
            // First picture: show it immediately once decoded, no animation.
            root._current = s
            root._target = s
            root.progress = 1
            root._animating = false
            anim.stop()
            return
        }
        root._target = s
        // While the next picture decodes, progress 0 shows fromImage —
        // the settled wallpaper — instead of a blank or stale toImage.
        root.progress = 0
        root._animating = false
        anim.stop()
        if (newImage.status === Image.Ready)
            root.begin()
    }

    Image {
        id: oldImage
        anchors.fill: parent
        source: root._current
        sourceSize: Qt.size(Math.max(1, root.width), Math.max(1, root.height))
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
    }
    Image {
        id: newImage
        anchors.fill: parent
        source: root._target
        sourceSize: Qt.size(Math.max(1, root.width), Math.max(1, root.height))
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        onStatusChanged: {
            if (status === Image.Error && root._target !== root._current) {
                // Keep the last good wallpaper instead of flashing a blank one.
                anim.stop()
                root._target = root._current
                root.progress = 0
                root._animating = false
                return
            }
            if (status !== Image.Ready || root.source !== root._target
                    || root._target === "")
                return
            if (root._animating)
                return
            if (root._target === root._current) {
                // First picture (or a switch back to the shown one) has landed.
                if (root._current !== "")
                    root.settle()
            } else {
                root.begin()
            }
        }
    }

    ShaderEffectSource {
        id: fromTexture
        anchors.fill: parent
        sourceItem: oldImage
        hideSource: true
        live: true
    }
    ShaderEffectSource {
        id: toTexture
        anchors.fill: parent
        sourceItem: newImage
        hideSource: true
        live: true
    }

    ShaderEffect {
        id: effect
        anchors.fill: parent
        property ShaderEffectSource fromImage: fromTexture
        property ShaderEffectSource toImage: toTexture
        property real progress: root.progress
        property vector2d texel: Qt.vector2d(1.5 / Math.max(1, width), 1.5 / Math.max(1, height))
        property color inkColor: root.inkColor
        property color paperColor: root.paperColor
        fragmentShader: Qt.resolvedUrl("sketch.frag.qsb")
    }

    NumberAnimation {
        id: anim
        target: root
        property: "progress"
        from: 0
        to: 1
        duration: root.duration
        running: false
        onFinished: root.settle()
    }
}
