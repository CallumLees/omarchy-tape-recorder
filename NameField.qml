import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The clip's file name, under the tape. One click and it is being edited:
// Enter or clicking away keeps the new name, Escape puts the old one back.
// Only the name is edited; the ".wav" stays where it is.
Item {
  id: root

  readonly property var easeOut: Style.easeOut || [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]
  function ms(d) { return typeof Style.duration === "function" ? Style.duration(d) : d }

  property string label: ""
  // Shown in place of the name while it is being written somewhere else.
  property string preview: ""
  property real maxWidth: Style.space(280)
  property bool ready: false
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family

  signal renameCommitted(string name)

  readonly property bool hasExt: label.length >= 4 && label.slice(-4).toLowerCase() === ".wav"
  readonly property string base: hasExt ? label.slice(0, label.length - 4) : label
  readonly property string ext: hasExt ? label.slice(-4) : ""

  property bool editing: false
  // What has been typed so far, while editing.
  readonly property string draft: input.text
  function startRename() {
    if (!ready || editing) return
    input.text = base
    editing = true
    input.forceActiveFocus()
    input.selectAll()
  }
  function commitRename() {
    if (!editing) return
    var name = input.text
    editing = false
    renameCommitted(name)
  }
  function cancelRename() { editing = false }

  function fade(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  readonly property bool hot: hover.hovered && ready && !editing
  readonly property real padX: Style.space(9)
  readonly property real nameRoom: maxWidth - extText.implicitWidth - padX * 2

  implicitWidth: line.width + padX * 2
  implicitHeight: Math.max(shown.implicitHeight, input.implicitHeight) + Style.space(6)
  opacity: ready ? 1 : 0.55
  Behavior on opacity { NumberAnimation { duration: root.ms(160) } }

  Rectangle {
    anchors.fill: parent
    radius: Math.min(Style.cornerRadius, height / 2)
    color: root.fade(root.foreground, root.editing ? 0.1 : root.hot ? 0.07 : 0)
    border.width: Math.max(1, Style.spaceReal(1))
    border.color: root.editing ? root.fade(root.accent, 0.8) : root.fade(root.foreground, root.hot ? 0.22 : 0)
    antialiasing: true
    Behavior on color { ColorAnimation { duration: root.ms(120) } }
    Behavior on border.color { ColorAnimation { duration: root.ms(120) } }
  }

  Row {
    id: line
    anchors.centerIn: parent

    Text {
      id: shown
      anchors.verticalCenter: parent.verticalCenter
      visible: !root.editing
      width: Math.min(implicitWidth, root.nameRoom)
      textFormat: Text.PlainText
      text: root.preview !== "" ? root.preview : root.base
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      elide: Text.ElideMiddle
    }
    TextInput {
      id: input
      anchors.verticalCenter: parent.verticalCenter
      visible: root.editing
      width: Math.max(Style.space(60), Math.min(contentWidth + Style.space(4), root.nameRoom))
      clip: true
      color: root.foreground
      selectionColor: root.fade(root.accent, 0.35)
      selectedTextColor: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      onActiveFocusChanged: if (!activeFocus) root.commitRename()
      Keys.onReturnPressed: root.commitRename()
      Keys.onEnterPressed: root.commitRename()
      Keys.onEscapePressed: root.cancelRename()
    }
    Text {
      id: extText
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.ext
      color: root.fade(root.foreground, 0.5)
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
    }
  }

  HoverHandler {
    id: hover
    cursorShape: root.ready ? Qt.IBeamCursor : Qt.ArrowCursor
  }
  TapHandler {
    enabled: root.ready && !root.editing
    onTapped: root.startRename()
  }
  PanelToolTip {
    visible: hover.hovered && root.ready && !root.editing
    text: "Rename (R)"
  }
}
