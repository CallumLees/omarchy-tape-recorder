import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A slide switch for one source, as a tape recorder has for its inputs:
// the name with a lamp above, and a knob in a slot that sits to the right
// when the source is on. Click anywhere on it to throw it.
Item {
  id: root

  // Omarchy before 4.5 has no Style.duration, easeOut or reduceMotion:
  // without them motion simply runs at its written length.
  readonly property bool still: Style.reduceMotion === true
  readonly property var easeOut: Style.easeOut || [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]
  function ms(d) { return typeof Style.duration === "function" ? Style.duration(d) : d }

  property bool on: false
  // The lamp, when it should say something other than `on` (a source that
  // dropped out of a running take).
  property bool lit: on
  property string text: ""
  property string tooltipText: ""
  property color foreground: Commons.Color.foreground
  property color paper: Commons.Color.popups.background
  property color well: "black"
  property color tint: Commons.Color.urgent
  property string fontFamily: Style.font.family

  signal clicked()

  readonly property bool hot: area.containsMouse && enabled
  function fade(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  function mix(a, b, t) { return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1) }
  readonly property real corner: Math.max(Style.spaceReal(2), Math.min(Style.cornerRadius, Style.space(5)))

  implicitWidth: Math.max(name.implicitWidth, slot.width)
  implicitHeight: name.implicitHeight + Style.space(6) + slot.height

  Row {
    id: name
    anchors.horizontalCenter: parent.horizontalCenter
    spacing: Style.space(6)

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(5)
      height: width
      radius: width / 2
      color: root.lit ? root.tint : "transparent"
      border.width: root.lit ? 0 : Math.max(1, Style.spaceReal(1))
      border.color: root.fade(root.foreground, 0.4)
      antialiasing: true
      Behavior on color { ColorAnimation { duration: root.ms(140) } }
    }
    Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.text
      color: root.on ? root.foreground : root.fade(root.foreground, 0.58)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.weight: Font.DemiBold
      font.letterSpacing: 1.2
      font.capitalization: Font.AllUppercase
      Behavior on color { ColorAnimation { duration: root.ms(140) } }
    }
  }

  // The slot, and the knob in it.
  Rectangle {
    id: slot
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    width: Style.space(44)
    height: Style.space(18)
    radius: root.corner
    color: root.well
    border.width: Math.max(1, Style.spaceReal(1))
    border.color: root.fade(root.foreground, root.hot ? 0.42 : 0.2)
    antialiasing: true
    Behavior on border.color { ColorAnimation { duration: root.ms(120) } }

    Rectangle {
      id: knob
      readonly property real inset: Style.space(3)
      x: root.on ? parent.width - width - inset : inset
      y: inset
      width: Style.space(20)
      height: parent.height - inset * 2
      radius: Math.max(1, root.corner - inset * 0.5)
      color: root.mix(root.paper, root.foreground, root.on ? 0.72 : 0.42)
      antialiasing: true
      Behavior on x { NumberAnimation { duration: root.ms(140); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut } }
      Behavior on color { ColorAnimation { duration: root.ms(140) } }

      // Grip ridges.
      Row {
        anchors.centerIn: parent
        spacing: Style.space(2)
        Repeater {
          model: 3
          delegate: Rectangle {
            width: Math.max(1, Style.spaceReal(1))
            height: knob.height - Style.space(4)
            color: root.fade(root.well, 0.55)
          }
        }
      }
    }
  }

  PanelToolTip {
    visible: area.containsMouse && root.tooltipText !== ""
    text: root.tooltipText
  }

  MouseArea {
    id: area
    anchors.fill: parent
    anchors.margins: -Style.space(6)
    hoverEnabled: true
    cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: root.clicked()
  }
}
