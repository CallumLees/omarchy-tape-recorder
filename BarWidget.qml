import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Bar icon and popout. One per monitor; the recorder itself lives in
// Service.qml so a take carries on with the popout closed.
//
//   left click    open / close the popout
//   right click   start / stop recording
Panel {
  id: root

  moduleName: "clumzeez.taperecorder"
  manageIpc: false

  readonly property string pluginId: "clumzeez.taperecorder"
  readonly property var service: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor(pluginId) : null
  readonly property bool serviceFits: service !== null && service !== undefined && service.apiVersion === 2
  readonly property bool recording: serviceFits && service.recording
  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  // Left and right bars: no running time beside the icon, just the reels.
  readonly property bool vertical: bar ? bar.vertical : false

  property bool everOpened: false

  function pushSettings() {
    if (serviceFits) service.configure(setting("folder", ""), setting("maxMinutes", 10))
  }

  function clock(seconds) {
    var s = Math.max(0, Math.floor(seconds || 0))
    var m = Math.floor(s / 60)
    return m + ":" + (s % 60 < 10 ? "0" : "") + (s % 60)
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // The bar hands a new widget `bar` before `settings`.
  onServiceChanged: greet.restart()
  onSettingsChanged: pushSettings()

  Timer {
    id: greet
    interval: 0
    onTriggered: root.pushSettings()
  }

  onOpenedChanged: {
    if (opened) {
      everOpened = true
      pushSettings()
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // An empty icon-sized stand-in keeps the bar's own spacing and label
    // placement; the reels are drawn over it below. A two-reel mark is wider
    // than it is tall, and the bar would shrink it to fit a square glyph box.
    iconComponent: Component {
      Rectangle {
        width: 16
        height: 16
        color: "transparent"
      }
    }
    labelText: root.recording && !root.vertical ? root.clock(root.service.elapsed) : ""
    tooltipText: {
      if (!root.serviceFits) return "Tape Recorder"
      if (root.recording) return "Recording " + root.clock(root.service.elapsed) + " · right-click to stop"
      if (root.service.hasTake) return "Tape Recorder · clip ready"
      return "Tape Recorder · right-click to record"
    }

    // Two reels and the tape, where the icon would sit. They turn, in the
    // bar's urgent colour, while recording.
    BarReels {
      width: Math.round(Style.bar.iconCanvas * 1.4)
      height: Math.round(width * 0.5)
      x: Math.round(button.width / 2 + button.labelExtent / 2 - width / 2)
      y: Math.round((button.height - height) / 2)
      scale: button.pressScale
      ink: root.recording ? (root.bar ? root.bar.urgent : Commons.Color.urgent) : button.foreground
      spinning: root.recording && !Style.reduceMotion
    }

    onPressed: function(b) {
      if (b === Qt.LeftButton) root.toggle()
      else if (b === Qt.RightButton && root.serviceFits) root.service.toggleRecording()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keys
    // While a clip is dragged out, only the card keeps the pointer so the
    // drop reaches the window underneath.
    yielding: !!(content.item && content.item.handingOff)

    contentWidth: panel.fittedContentWidth(Style.space(440))
    contentHeight: panel.fittedContentHeight(content.item ? content.item.implicitHeight : Style.space(520), Style.space(640))

    PanelKeyCatcher {
      id: keys
      anchors.fill: parent

      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onActivateRequested: if (content.item) content.item.activate()
      onDeleteRequested: if (content.item) content.item.remove()
      onTextKey: function(text) { if (content.item) content.item.typed(text) }

      Loader {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        active: root.everOpened && root.serviceFits
        sourceComponent: RecorderView {
          service: root.service
          shown: root.opened
          foreground: root.fg
          fontFamily: root.fontFamily
        }
      }

      Text {
        anchors.centerIn: parent
        width: parent.width - Style.space(40)
        visible: !root.serviceFits
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: root.service === null || root.service === undefined
          ? "Tape Recorder is still starting."
          : "Tape Recorder was updated.\nRestart the shell to finish:  omarchy restart shell"
        color: Qt.darker(root.fg, 1.5)
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }
    }
  }
}
