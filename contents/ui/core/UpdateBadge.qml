import QtQuick

// "Update available" dot, shown by Ring in its bottom gap. It pulses a few
// times when it appears, then stays still.
Rectangle {
    id: badge

    property real baseOpacity: 1.0
    property bool animationsEnabled: true
    signal clicked

    property real _pulse: 1.0

    height: width
    radius: width / 2
    // Black outline so the dot stays readable on any background
    // (e.g. a red wallpaper that camouflages a red ring color).
    border.color: "black"
    border.width: 1
    opacity: baseOpacity * _pulse

    SequentialAnimation on _pulse {
        id: pulse
        running: badge.visible && badge.animationsEnabled
        // Finite on purpose: an endless pulse redraws the whole widget at the
        // display's refresh rate for as long as the update is pending (#184).
        loops: 5
        onStopped: badge._pulse = 1.0
        NumberAnimation {
            from: 1.0
            to: 0.45
            duration: 900
            easing.type: Easing.InOutSine
        }
        NumberAnimation {
            from: 0.45
            to: 1.0
            duration: 900
            easing.type: Easing.InOutSine
        }
    }

    MouseArea {
        anchors.fill: parent
        anchors.margins: -6   // larger hit-target than the dot
        cursorShape: Qt.PointingHandCursor
        onClicked: badge.clicked()
    }

    // ── Test hooks ──────────────────────────────────────────────────
    readonly property alias _pulseAnimation: pulse
}
