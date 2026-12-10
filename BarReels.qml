import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons

// The bar mark: two reels with the tape across their tops. The tape leaves
// each reel at its highest point (a true tangent, so the join is seamless)
// and runs straight across. One stroke width throughout, drawn as vector
// paths so it stays crisp at bar size. The spokes turn only while
// `spinning`, as a transform, so nothing around it re-measures.
Item {
  id: root

  property color ink: Commons.Color.foreground
  property bool spinning: false
  property real angle: 0

  implicitWidth: 22
  implicitHeight: 11

  readonly property real sw: Math.max(1.1, width * 0.06)
  readonly property real reelR: Math.max(2, Math.min((width - 2 * sw - width * 0.09) / 4, (height - sw) / 2))
  readonly property real hubY: height - sw / 2 - reelR
  readonly property real leftHub: sw / 2 + reelR
  readonly property real rightHub: width - sw / 2 - reelR
  readonly property real tapeY: hubY - reelR

  NumberAnimation on angle {
    running: root.spinning
    from: 0
    to: -360
    duration: 1400
    loops: Animation.Infinite
  }
  onSpinningChanged: if (!spinning) angle = 0

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeColor: root.ink
      strokeWidth: root.sw
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      joinStyle: ShapePath.RoundJoin

      PathAngleArc { centerX: root.leftHub; centerY: root.hubY; radiusX: root.reelR; radiusY: root.reelR; startAngle: 0; sweepAngle: 360; moveToStart: true }
      PathAngleArc { centerX: root.rightHub; centerY: root.hubY; radiusX: root.reelR; radiusY: root.reelR; startAngle: 0; sweepAngle: 360; moveToStart: true }
    }

    ShapePath {
      strokeColor: root.ink
      strokeWidth: root.sw
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      joinStyle: ShapePath.RoundJoin

      startX: root.leftHub
      startY: root.tapeY
      PathLine { x: root.rightHub; y: root.tapeY }

    }
  }

  // Three spokes in each reel, turned as one.
  Repeater {
    model: 2
    delegate: Item {
      readonly property real hubX: index === 0 ? root.leftHub : root.rightHub
      x: hubX - root.reelR
      y: root.hubY - root.reelR
      width: root.reelR * 2
      height: root.reelR * 2
      transform: Rotation { origin.x: root.reelR; origin.y: root.reelR; angle: root.angle }

      Repeater {
        model: 3
        delegate: Rectangle {
          readonly property real reach: root.reelR * 0.78
          width: root.sw * 0.62
          height: reach + width / 2
          radius: width / 2
          x: root.reelR - width / 2
          y: root.reelR - reach
          color: root.ink
          antialiasing: true
          transform: Rotation { origin.x: width / 2; origin.y: reach; angle: index * 120 }
        }
      }
    }
  }
}
