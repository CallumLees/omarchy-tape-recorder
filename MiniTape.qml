import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons

// The take as a thing to hold: a little cassette drawn the way the
// minimal ones are, in flat shapes and the keys' own plain shade. A shell;
// across its top a strip of tape with the take's name on it; a window with
// the two hubs; and the step at the bottom where the tape head goes in.
//
// The name is written on the tape. A click on the tape writes a new one
// there and then: Enter or clicking away keeps it, Escape puts the old one
// back. The writing gets smaller as the name gets longer, down to a small
// hand, and past that the middle of the name gives way.
Item {
  id: root

  property string name: ""
  // Whether there is a clip to name.
  property bool editable: true
  property color foreground: Commons.Color.foreground
  property color paper: Commons.Color.popups.background
  property string fontFamily: Style.font.family
  // In the hand: the tape stops offering to be written on.
  property bool held: false

  signal renameCommitted(string name)

  property bool editing: false
  // What has been written so far, while editing.
  readonly property string draft: input.text
  // Where the writing is, for telling a click on it from a click away.
  readonly property alias label: strip
  function startRename() {
    if (!editable || editing) return
    input.text = name
    editing = true
    input.forceActiveFocus()
    input.selectAll()
  }
  function commitRename() {
    if (!editing) return
    var value = input.text
    editing = false
    renameCommitted(value)
  }
  function cancelRename() { editing = false }
  onEditableChanged: if (!editable) cancelRename()

  implicitWidth: Style.space(76)
  implicitHeight: Style.space(48)

  function mix(a, b, t) { return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1) }
  readonly property bool darkPaper: paper.r * 0.299 + paper.g * 0.587 + paper.b * 0.114 < 0.5
  // The shell is a key's cap; the window shows the same dark the big one does.
  readonly property color shell: mix(paper, foreground, 0.11)
  readonly property color edge: mix(shell, foreground, 0.2)
  readonly property color well: darkPaper ? Qt.darker(paper, 1.34) : Qt.darker(paper, 1.07)
  // Light tape and dark writing in any theme: on a light one, the card's
  // own paper a shade brighter than the shell.
  readonly property color tape: darkPaper ? mix(paper, foreground, 0.86) : mix(paper, Qt.rgba(1, 1, 1, 1), 0.6)
  readonly property color ink: darkPaper ? paper : foreground
  readonly property color hub: mix(paper, foreground, 0.72)
  readonly property real hair: Math.max(1, Style.spaceReal(1))

  // The shell.
  Rectangle {
    anchors.fill: parent
    radius: Style.space(4)
    color: root.shell
    border.width: root.hair
    border.color: root.edge
    antialiasing: true
  }

  // The window, and the two hubs behind it.
  Rectangle {
    id: pane
    anchors.horizontalCenter: parent.horizontalCenter
    y: Math.round(parent.height * 0.45)
    width: Math.round(parent.width * 0.54)
    height: Math.round(parent.height * 0.22)
    radius: height / 2
    color: root.well
    antialiasing: true

    Repeater {
      model: 2
      delegate: Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.round(pane.height * 0.7)
        height: width
        x: (index === 0 ? pane.height / 2 : pane.width - pane.height / 2) - width / 2
        radius: width / 2
        color: root.hub
        antialiasing: true
        Rectangle {
          anchors.centerIn: parent
          width: parent.width * 0.42
          height: width
          radius: width / 2
          color: root.well
          antialiasing: true
        }
      }
    }
  }

  // The step at the bottom, where the head goes in, with its two holes.
  Shape {
    id: step
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    width: Math.round(parent.width * 0.64)
    height: Math.round(parent.height * 0.24)
    preferredRendererType: Shape.CurveRenderer
    readonly property real flare: width * 0.1

    ShapePath {
      fillColor: root.mix(root.shell, root.foreground, 0.08)
      strokeColor: root.edge
      strokeWidth: root.hair
      joinStyle: ShapePath.RoundJoin
      startX: 0
      startY: step.height + root.hair
      PathLine { x: step.flare; y: 0 }
      PathLine { x: step.width - step.flare; y: 0 }
      PathLine { x: step.width; y: step.height + root.hair }
    }
    Repeater {
      model: 2
      delegate: Rectangle {
        width: Math.max(2, Math.round(step.height * 0.24))
        height: width
        radius: width / 2
        x: (index === 0 ? step.width * 0.27 : step.width * 0.73) - width / 2
        y: step.height * 0.5 - height / 2
        color: root.well
        antialiasing: true
      }
    }
  }

  // The strip of tape with the name on it, stuck on a touch askew.
  Rectangle {
    id: strip
    anchors.horizontalCenter: parent.horizontalCenter
    y: Math.round(parent.height * 0.1)
    width: Math.round(parent.width * 0.9)
    height: Style.space(12)
    rotation: -1.5
    color: root.tape
    border.width: root.darkPaper ? 0 : root.hair
    border.color: root.edge
    antialiasing: true

    // The writing: as big as it can be up to `big`, smaller as the name
    // grows, down to `small`. Drawn as curves, so it keeps its shape at
    // any size and angle.
    readonly property real room: width - Style.space(5)
    readonly property real big: Style.space(8)
    readonly property real small: Style.space(6)
    readonly property real fit: Math.max(small / big, Math.min(1, room / Math.max(1, measure.advanceWidth)))
    TextMetrics {
      id: measure
      font: shown.font
      text: root.editing ? input.text : root.name
    }

    Text {
      id: shown
      anchors.centerIn: parent
      visible: !root.editing
      width: strip.room / strip.fit
      scale: strip.fit
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: root.name
      color: root.ink
      font.family: root.fontFamily
      font.pixelSize: strip.big
      font.weight: Font.DemiBold
      font.hintingPreference: Font.PreferNoHinting
      renderType: Text.CurveRendering
      elide: Text.ElideMiddle
    }
    TextInput {
      id: input
      anchors.centerIn: parent
      visible: root.editing
      width: strip.room / strip.fit
      scale: strip.fit
      horizontalAlignment: TextInput.AlignHCenter
      clip: true
      maximumLength: 80
      color: root.ink
      selectionColor: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.28)
      selectedTextColor: root.ink
      font: shown.font
      renderType: Text.CurveRendering
      onActiveFocusChanged: if (!activeFocus) root.commitRename()
      Keys.onReturnPressed: root.commitRename()
      Keys.onEnterPressed: root.commitRename()
      Keys.onEscapePressed: root.cancelRename()
    }

    HoverHandler {
      enabled: root.editable
      cursorShape: root.held ? Qt.ClosedHandCursor : Qt.IBeamCursor
    }
    // Gives way to a carry as soon as the cassette starts to move.
    TapHandler {
      enabled: root.editable && !root.editing
      dragThreshold: Style.space(3)
      onTapped: root.startRename()
    }
  }
}
