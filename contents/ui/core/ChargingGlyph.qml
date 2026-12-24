import QtQuick
import QtQuick.Shapes

// Monochrome vector bolt for the battery charging cue. Drawn as a filled
// Shape (theme-tinted, crisp at any scale, no emoji-font dependency), with
// a round-joined stroke to soften the corners. Anchors itself centred above
// `target` so the host only chooses size/colour.
Item {
    id: root
    property color color: target ? target.color : "#eeeeee"
    property var target: null

    width: height
    height: target ? Math.round(target.font.pixelSize * 0.55) : 16
    opacity: target ? target.opacity : 1
    anchors.horizontalCenter: target ? target.horizontalCenter : undefined
    anchors.bottom: target ? target.top : undefined

    Shape {
        anchors.fill: parent
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: root.color
            strokeColor: root.color
            strokeWidth: root.width * 0.055
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathMove {
                x: root.width * 0.63
                y: root.height * 0.08
            }
            PathLine {
                x: root.width * 0.16
                y: root.height * 0.56
            }
            PathLine {
                x: root.width * 0.44
                y: root.height * 0.56
            }
            PathLine {
                x: root.width * 0.37
                y: root.height * 0.92
            }
            PathLine {
                x: root.width * 0.84
                y: root.height * 0.44
            }
            PathLine {
                x: root.width * 0.57
                y: root.height * 0.44
            }
            PathLine {
                x: root.width * 0.63
                y: root.height * 0.08
            }
        }
    }
}
