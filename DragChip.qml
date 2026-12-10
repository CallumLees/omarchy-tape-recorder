import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The cut clip as a thing to pick up. Dragging it out hands the file to
// whatever it lands on (a Files folder, a DAW); clicking copies it so Ctrl+V
// pastes it into any folder instead.
//
// The popout is a full-screen overlay, so as soon as the pointer is over the
// chip it asks the panel to step aside (`handingOff`): only the card keeps
// the pointer and the drop can reach the window underneath. It does this on
// hover, not on press: dropping keyboard focus mid-press makes Qt cancel the
// press, and the drag never starts.
BorderSurface {
  id: root

  property string filePath: ""
  property string label: ""
  property string detail: ""
  property bool ready: false
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family

  signal copyRequested()
  // The drag is starting: XWayland apps (Ableton under Wine) are handed the
  // clipboard instead of the drag by Hyprland, so put the file there too.
  signal dragBegan()
  // A drop happened: the file may have been moved away, so cut it again.
  signal dropped()

  readonly property string fileUrl: "file://" + encodeURI(filePath)
  readonly property bool hot: hover.hovered && ready
  readonly property bool dragging: dragger.active || payload.Drag.active
  readonly property bool handingOff: (hover.hovered && ready) || dragging

  implicitHeight: Style.space(44)
  implicitWidth: row.implicitWidth + Style.space(28)
  radius: Style.cornerRadius
  color: dragging ? Qt.rgba(accent.r, accent.g, accent.b, 0.22)
    : hot ? Qt.rgba(accent.r, accent.g, accent.b, 0.14)
    : Qt.rgba(accent.r, accent.g, accent.b, 0.07)
  borderSpec: Border.flat(Qt.rgba(accent.r, accent.g, accent.b, hot || dragging ? 0.85 : 0.35), Math.max(1, Style.normalBorderWidth))
  opacity: ready ? 1 : 0.55
  scale: tap.pressed && !dragging ? 0.97 : 1
  Behavior on color { ColorAnimation { duration: Style.duration(140) } }
  Behavior on opacity { NumberAnimation { duration: Style.duration(160) } }
  Behavior on scale { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

  Row {
    id: row
    anchors.centerIn: parent
    spacing: Style.space(10)

    // A little waveform glyph that lifts on hover: this is the thing to grab.
    Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: String.fromCodePoint(0xF0386)
      color: root.accent
      font.family: root.fontFamily
      font.pixelSize: Style.font.iconLarge
      transform: Translate { y: root.hot ? -Style.spaceReal(1.5) : 0; Behavior on y { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } } }
    }

    Column {
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(1)
      Text {
        textFormat: Text.PlainText
        text: root.label
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.Medium
        elide: Text.ElideMiddle
        width: Math.min(implicitWidth, Style.space(190))
      }
      Text {
        textFormat: Text.PlainText
        text: !root.ready ? "Cutting…" : root.dragging ? "Drop into a folder" : root.detail
        color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.6)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }
  }

  // What travels: an invisible stand-in carrying the file. The trimmed file
  // already exists (ready), so the drop target gets a real path.
  Item {
    id: payload
    width: root.width
    height: root.height
    Drag.active: dragger.active
    Drag.dragType: Drag.Automatic
    Drag.supportedActions: Qt.CopyAction
    Drag.proposedAction: Qt.CopyAction
    Drag.hotSpot.x: width / 2
    Drag.hotSpot.y: height / 2
    Drag.mimeData: ({
      "text/uri-list": root.fileUrl + "\r\n",
      "text/plain": root.filePath
    })
    Drag.onDragStarted: {
      console.log("taperecorder: drag started", root.filePath)
      root.dragBegan()
    }
    Drag.onDragFinished: function(action) {
      console.log("taperecorder: drag finished, action", action)
      if (action !== Qt.IgnoreAction) root.dropped()
    }
  }

  HoverHandler {
    id: hover
    cursorShape: root.ready ? (root.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.ArrowCursor
  }

  TapHandler {
    id: tap
    enabled: root.ready
    onTapped: root.copyRequested()
  }

  DragHandler {
    id: dragger
    target: null
    enabled: root.ready
    dragThreshold: Style.space(5)
    onActiveChanged: console.log("taperecorder: drag handler", active ? "active" : "released")
  }

  PanelToolTip {
    visible: hover.hovered && root.ready && !root.dragging
    text: "Drag into a folder · click to copy"
  }
}
