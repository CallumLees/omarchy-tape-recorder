import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A push key, a nod to a tape recorder's: a cap standing proud of the
// deck, with its front edge showing below it. It goes down when pressed
// and stays down while `latched`.
Item {
  id: root

  // Omarchy before 4.5 has no Style.duration, easeOut or reduceMotion:
  // without them motion simply runs at its written length.
  readonly property bool still: Style.reduceMotion === true
  readonly property var easeOut: Style.easeOut || [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]
  function ms(d) { return typeof Style.duration === "function" ? Style.duration(d) : d }

  property string iconText: ""
  property string text: ""
  // Down and staying down (record, while a take runs).
  property bool latched: false
  // The key that finishes the job.
  property bool primary: false
  property color foreground: Commons.Color.foreground
  property color paper: Commons.Color.popups.background
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family
  property string tooltipText: ""
  property real keyWidth: Style.space(46)
  // Anything put inside is the key's face, in place of icon and text.
  default property alias face: faceSlot.data

  signal clicked()

  readonly property real travel: Style.space(5)
  readonly property real capHeight: Style.space(38)
  readonly property bool hot: area.containsMouse
  readonly property bool down: area.pressed || latched
  readonly property bool darkPaper: paper.r * 0.299 + paper.g * 0.587 + paper.b * 0.114 < 0.5
  function mix(a, b, t) { return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1) }
  readonly property color capColor: primary ? mix(paper, accent, hot ? 0.36 : 0.28)
                                            : mix(paper, foreground, hot ? 0.17 : 0.11)
  readonly property real corner: Math.max(Style.spaceReal(2), Math.min(Style.cornerRadius, Style.space(6)))

  readonly property real pad: Style.space(13)
  readonly property real glyphRoom: iconText !== "" ? glyph.implicitWidth + label.spacing : 0
  implicitWidth: text !== "" ? Math.max(keyWidth, glyphRoom + caption.implicitWidth + pad * 2) : keyWidth
  implicitHeight: capHeight + travel

  // The key's front edge, in the cap's own shade.
  Rectangle {
    x: 0
    y: cap.y + root.corner
    width: parent.width
    height: parent.height - y
    radius: root.corner
    color: Qt.darker(root.capColor, root.darkPaper ? 1.9 : 1.28)
    antialiasing: true
  }

  Rectangle {
    id: cap
    x: 0
    y: root.down ? root.travel - Math.max(1, Style.spaceReal(1)) : 0
    width: parent.width
    height: root.capHeight
    radius: root.corner
    color: root.capColor
    border.width: Math.max(1, Style.spaceReal(1))
    border.color: root.mix(root.capColor, root.foreground, root.primary ? 0.3 : 0.16)
    antialiasing: true
    Behavior on y { NumberAnimation { duration: root.ms(90); easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: root.ms(120) } }

    // Light catching the top edge.
    Rectangle {
      x: root.corner
      y: parent.border.width
      width: parent.width - root.corner * 2
      height: Math.max(1, Style.spaceReal(1))
      color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, root.darkPaper ? 0.16 : 0.5)
    }

    Item { id: faceSlot; anchors.fill: parent }

    Row {
      id: label
      anchors.centerIn: parent
      visible: faceSlot.children.length === 0
      spacing: Style.space(8)

      Text {
        id: glyph
        anchors.verticalCenter: parent.verticalCenter
        visible: root.iconText !== ""
        textFormat: Text.PlainText
        text: root.iconText
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.iconLarge
      }
      Text {
        id: caption
        anchors.verticalCenter: parent.verticalCenter
        visible: root.text !== ""
        width: Math.min(implicitWidth, Math.max(Style.space(20), root.width - root.pad * 2 - root.glyphRoom))
        textFormat: Text.PlainText
        text: root.text
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        font.weight: Font.DemiBold
        elide: Text.ElideMiddle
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
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
