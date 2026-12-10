import QtQuick
import qs.Commons
import qs.Commons as Commons

// The one big control. A red dot to record; while recording it eases into a
// rounded stop square and a soft ring breathes out from it.
Item {
  id: root

  property bool recording: false
  property bool busy: false
  property color foreground: Commons.Color.foreground
  property color tint: Commons.Color.urgent
  property real diameter: Style.space(64)

  signal clicked()

  implicitWidth: diameter
  implicitHeight: diameter

  readonly property bool hot: area.containsMouse

  // Breathing ring, only while recording.
  Rectangle {
    id: pulse
    anchors.centerIn: parent
    width: root.diameter
    height: width
    radius: width / 2
    color: "transparent"
    border.width: Math.max(1, Style.spaceReal(2))
    border.color: root.tint
    opacity: 0
    visible: root.recording

    ParallelAnimation {
      running: root.recording && !Style.reduceMotion
      loops: Animation.Infinite
      onStopped: { pulse.scale = 1; pulse.opacity = 0 }
      NumberAnimation { target: pulse; property: "scale"; from: 1; to: 1.35; duration: 1400; easing.type: Easing.OutCubic }
      NumberAnimation { target: pulse; property: "opacity"; from: 0.55; to: 0; duration: 1400; easing.type: Easing.OutCubic }
    }
  }

  // Ring.
  Rectangle {
    id: ring
    anchors.fill: parent
    radius: width / 2
    color: root.hot ? Qt.rgba(root.tint.r, root.tint.g, root.tint.b, 0.10) : "transparent"
    border.width: Math.max(1, Style.spaceReal(2))
    border.color: root.recording ? root.tint
      : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, root.hot ? 0.55 : 0.28)
    scale: area.pressed ? 0.95 : 1
    Behavior on color { ColorAnimation { duration: Style.duration(140) } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(180) } }
    Behavior on scale { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
  }

  // Dot that becomes a square.
  Rectangle {
    id: core
    anchors.centerIn: parent
    readonly property real size: root.recording ? root.diameter * 0.34 : root.diameter * (root.hot ? 0.48 : 0.44)
    width: size
    height: size
    radius: root.recording ? size * 0.22 : size / 2
    color: root.tint
    opacity: root.busy ? 0.55 : 1
    scale: area.pressed ? 0.92 : 1
    Behavior on width { NumberAnimation { duration: Style.duration(260); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
    Behavior on height { NumberAnimation { duration: Style.duration(260); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
    Behavior on radius { NumberAnimation { duration: Style.duration(260); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
    Behavior on opacity { NumberAnimation { duration: Style.duration(200) } }
    Behavior on scale { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
