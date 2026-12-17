import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Clock.js" as Clock
import "Tint.js" as Tint

// Bar icon and popout. One per monitor; the recorder itself lives in
// Service.qml so a take carries on with the popout closed.
//
//   left click    open / close the popout
//   right click   start / stop recording
Panel {
  id: root

  // Omarchy before 4.5 has no Style.duration, easeOut or reduceMotion:
  // without them motion simply runs at its written length.
  readonly property bool still: Style.reduceMotion === true
  readonly property var easeOut: Style.easeOut || [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]
  function ms(d) { return typeof Style.duration === "function" ? Style.duration(d) : d }

  moduleName: "clumzeez.taperecorder"
  manageIpc: false

  readonly property string pluginId: "clumzeez.taperecorder"
  readonly property var service: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor(pluginId) : null
  readonly property bool serviceFits: service !== null && service !== undefined && service.apiVersion === 2
  readonly property bool recording: serviceFits && service.recording
  readonly property bool playing: serviceFits && service.playing
  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  // Recording shows red, the bar's own wherever it is a red (Tint.js).
  readonly property color recordRed: {
    var c = Tint.recordRed(bar ? bar.urgent : Commons.Color.urgent, Commons.Color.accent, Commons.Color.background)
    return Qt.rgba(c.r, c.g, c.b, 1)
  }
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  // Left and right bars: no running time beside the icon, just the cassette.
  readonly property bool vertical: bar ? bar.vertical : false

  property bool everOpened: false

  // The popout card is a compact cassette, shell and all: 100.4 x 63.8 mm.
  // Width is fitted to the screen first; height follows from the ratio, so
  // the card stays cassette-shaped wherever it fits at all.
  readonly property real cassetteRatio: 100.4 / 63.8
  readonly property real cassetteWidth: panel.fittedContentWidth(Style.space(560))

  function pushSettings() {
    if (serviceFits) service.configure(setting("folder", ""), setting("maxMinutes", 0))
  }

  // Right-click toggles recording and says what it is recording, briefly.
  // With nothing armed it arms the microphone first rather than refusing:
  // the right-click is unambiguous intent to record.
  function sourcePhrase(mic, system) {
    return mic && system ? "microphone and system audio" : system ? "system audio" : "microphone"
  }
  function toggleFromBar() {
    if (!serviceFits) return
    if (recording) {
      service.toggleRecording()
      return
    }
    if (!service.includeMic && !service.includeSystem) service.setIncludeMic(true)
    service.toggleRecording()
    announce.show("Recording " + sourcePhrase(!!service.includeMic, !!service.includeSystem))
  }

  // The running-time group: time label, a fixed gap, then the cassette.
  // The shell label's gap is measured to a 12px glyph box and the cassette
  // is wider than that box, so the time is our own label (below), anchored
  // left of the cassette. The widget allocates the group plus the icon
  // slot's usual margins, and the group is centred as a whole in that
  // allocation — centring the cassette alone would push the label out of
  // the slot and into the previous widget (or off the screen edge when
  // this widget is first), wherever in the bar the icon sits.
  readonly property real timeGroupWidth: (root.recording && !root.vertical
    ? timeLabel.implicitWidth + Style.space(6) : 0) + mark.width
  implicitWidth: Math.max(button.implicitWidth, root.recording && !root.vertical
    ? root.timeGroupWidth + (Style.bar.iconSlot - Style.bar.iconCanvas) : 0)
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
    // placement; the cassette is drawn over it below. It is wider than it
    // is tall, and the bar would shrink it to fit a square glyph box.
    iconComponent: Component {
      Rectangle {
        width: 16
        height: 16
        color: "transparent"
      }
    }
    tooltipText: {
      if (!root.serviceFits) return "Tape Recorder"
      if (root.recording) return "Recording " + Clock.format(root.service.elapsed, false) + " · right-click to stop"
      if (root.playing) return "Tape Recorder · playing preview"
      if (root.service.hasTake) return "Tape Recorder · clip ready"
      return "Tape Recorder · right-click to record"
    }

    // The cassette, where the icon would sit: 17 x 12 on the bar's usual
    // 16 px canvas, one pixel to a unit of its grid. Its hubs turn while
    // recording (in red) or playing a preview.
    BarCassette {
      id: mark
      width: Math.round(Style.bar.iconCanvas * 17 / 16)
      height: Math.round(Style.bar.iconCanvas * 12 / 16)
      // Centred as a group with the time label (see timeGroupWidth), so
      // the label and cassette stay inside the allocated slot at any bar
      // position or screen edge; the cassette alone when there is no label.
      x: Math.round((button.width - root.timeGroupWidth) / 2
        + (root.recording && !root.vertical ? timeLabel.implicitWidth + Style.space(6) : 0))
      y: Math.round((button.height - height) / 2)
      scale: button.pressScale
      // Red only while recording; a playing preview turns the hubs in
      // the ordinary foreground colour.
      ink: root.recording ? root.recordRed : button.foreground
      spinning: (root.recording || root.playing) && !root.still
      used: root.serviceFits ? root.service.tapeUsed || 0 : 0
    }

    // Running time while recording, a fixed gap left of the cassette and
    // centred on it, in red like the cassette.
    Text {
      id: timeLabel
      anchors.right: mark.left
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: mark.verticalCenter
      visible: root.recording && !root.vertical
      textFormat: Text.PlainText
      text: Clock.format(root.service ? root.service.elapsed : 0, false)
      color: root.recordRed
      font.family: root.fontFamily
      font.pixelSize: Style.bar.iconFont
      renderType: Text.NativeRendering
    }

    onPressed: function(b) {
      if (b === Qt.LeftButton) root.toggle()
      else if (b === Qt.RightButton) root.toggleFromBar()
    }
  }

  // "Recording microphone" and friends, under the icon for a moment when
  // recording starts from the bar. A plain popup window on the bar window,
  // not a PopupCard: it takes no part in popout coordination, grabs no
  // focus, and never closes (or is closed by) the popout.
  PopupWindow {
    id: announce

    property bool shown: false
    property string message: ""
    readonly property int gap: Style.gapsOut

    function show(text) {
      message = text
      shown = true
      announceTimer.restart()
    }
    Timer {
      id: announceTimer
      interval: 1800
      onTriggered: announce.shown = false
    }

    visible: shown || card.opacity > 0
    color: "transparent"
    implicitWidth: announceRow.implicitWidth + Style.space(36)
    implicitHeight: announceRow.implicitHeight + Style.space(18)

    anchor {
      window: button.QsWindow.window
      adjustment: PopupAdjustment.Slide
      edges: Edges.Top | Edges.Left
      gravity: Edges.Bottom | Edges.Right
      rect.width: 1
      rect.height: 1

      onAnchoring: {
        if (!root.bar || !button.QsWindow.window) return
        var popupWidth = announce.implicitWidth
        var popupHeight = announce.implicitHeight
        var pos = root.bar.position || "top"
        var localX = button.width / 2 - popupWidth / 2
        var localY = button.height + announce.gap
        if (pos === "bottom") {
          localY = -popupHeight - announce.gap
        } else if (pos === "left") {
          localX = button.width + announce.gap
          localY = button.height / 2 - popupHeight / 2
        } else if (pos === "right") {
          localX = -popupWidth - announce.gap
          localY = button.height / 2 - popupHeight / 2
        }
        var win = button.QsWindow.window
        var point = win.contentItem.mapFromItem(button, localX, localY)
        if (pos === "top" || pos === "bottom")
          point.x = Math.max(announce.gap, Math.min(point.x, win.width - popupWidth - announce.gap))
        else
          point.y = Math.max(announce.gap, Math.min(point.y, win.height - popupHeight - announce.gap))
        anchor.rect.x = Math.round(point.x)
        anchor.rect.y = Math.round(point.y)
      }
    }

    Rectangle {
      id: card
      anchors.fill: parent
      radius: Style.cornerRadius
      color: Commons.Color.popups.background
      border.width: Math.max(1, Style.space(2))
      border.color: Commons.Color.popups.border
      antialiasing: true

      property real shown: announce.shown ? 1 : 0
      Behavior on shown {
        id: showing
        NumberAnimation {
          duration: root.ms(showing.targetValue > 0 ? 180 : 120)
          easing.type: Easing.Bezier
          easing.bezierCurve: root.easeOut
        }
      }
      opacity: shown
      scale: 0.97 + 0.03 * shown
      transformOrigin: !root.bar || root.bar.position === "top" ? Item.Top
        : root.bar.position === "bottom" ? Item.Bottom
        : root.bar.position === "left" ? Item.Left : Item.Right

      Row {
        id: announceRow
        anchors.centerIn: parent
        spacing: Style.space(8)

        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(7)
          height: width
          radius: width / 2
          color: root.recordRed
          antialiasing: true
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: announce.message
          color: Commons.Color.popups.text
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
        }
      }
    }
  }

  // While a clip is dragged out, only the card keeps the pointer so the
  // drop reaches the window underneath. (Set by hand, not bound: the panel
  // has had `yielding` only since Omarchy 4.6, and naming a property it
  // lacks would stop the whole widget loading.)
  readonly property bool handingOff: !!(content.item && content.item.handingOff)
  onHandingOffChanged: {
    if ("yielding" in panel) panel.yielding = handingOff
    reenteredFor = ""
    reenterAgain = false
  }

  // Dropping into an XWayland window (Ableton Live). Hyprland (0.57.2, and
  // its main branch as of December 2026) offers the drag to such a window
  // through the window that has the keyboard, and when the keyboard then
  // follows the pointer onto it, Hyprland puts the clipboard there through
  // the same slot: the drag's offer is lost and the drop never arrives. So
  // each time the keyboard moves to another window while the clip is out,
  // if that window is an XWayland one the pointer steps onto the card and
  // straight back, in one Lua call (nothing is drawn or read in between):
  // the drag enters the window again, now that it has the keyboard, and
  // this offer lasts. Hyprland without the Lua config gets the same from
  // the helper (bin/taperecorder, reenter).
  property string reenteredFor: ""
  property bool reenterAgain: false
  property point reenterPoint: Qt.point(0, 0)
  Connections {
    target: Hyprland
    enabled: root.handingOff
    function onRawEvent(event) {
      if (!event || String(event.name) !== "activewindowv2") return
      var address = String(event.data || "")
      if (address === "" || address === root.reenteredFor) return
      root.reenteredFor = address
      root.reenterDrag()
    }
  }
  function reenterDrag() {
    if (!panel.screen || !content.item) return
    if (reenterLua.running || reenterHelper.running) {
      reenterAgain = true
      return
    }
    // The middle of the card: while the clip is out it is all the panel
    // keeps of the pointer, and it never takes the keyboard.
    var p = content.mapToItem(null, content.width / 2, content.height / 2)
    reenterPoint = Qt.point(Math.round(panel.screen.x + p.x), Math.round(panel.screen.y + p.y))
    reenterLua.command = ["hyprctl", "repl",
      "local w = hl.get_active_window()\n"
      + "if not (w and w.xwayland) then return \"skip\" end\n"
      + "local p = hl.get_cursor_pos()\n"
      + "hl.dispatch(hl.dsp.cursor.move({ x = " + reenterPoint.x + ", y = " + reenterPoint.y + " }))\n"
      + "hl.dispatch(hl.dsp.cursor.move({ x = p.x, y = p.y }))\n"
      + "return \"moved\""]
    reenterLua.running = true
  }
  // A focus change that came while a call was still out gets one more,
  // once every call has ended.
  function reenterDone() {
    if (!reenterAgain || reenterLua.running || reenterHelper.running) return
    reenterAgain = false
    if (handingOff) Qt.callLater(reenterDrag)
  }
  Process {
    id: reenterLua
    stdout: StdioCollector {
      onStreamFinished: {
        var said = String(text || "").trim()
        if (said === "moved" || said === "skip" || !root.handingOff
            || !root.serviceFits || !root.service.helper) return
        reenterHelper.command = root.service.helper.concat(["reenter",
          String(root.reenterPoint.x), String(root.reenterPoint.y)])
        reenterHelper.running = true
      }
    }
    onExited: Qt.callLater(root.reenterDone)
  }
  Process {
    id: reenterHelper
    onExited: Qt.callLater(root.reenterDone)
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keys

    contentWidth: root.cassetteWidth
    contentHeight: panel.fittedContentHeight(root.cassetteWidth / root.cassetteRatio - panel.verticalContentInset)

    PanelKeyCatcher {
      id: keys
      anchors.fill: parent
      // While a name or the save folder is being edited every key belongs
      // to the editor: letters type, Escape cancels instead of closing.
      blocked: !!(content.item && content.item.textEditing)

      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        // Left/right shift the crop; with Shift held they move its end.
        if (dx !== 0 && content.item && content.item.nudge) content.item.nudge(dx, keys.shiftHeld)
      }
      onActivateRequested: if (content.item) content.item.activate()
      onDeleteRequested: if (content.item) content.item.remove()
      onTextKey: function(text) { if (content.item) content.item.typed(text) }

      Loader {
        id: content
        anchors.fill: parent
        active: root.everOpened && root.serviceFits
        sourceComponent: RecorderView {
          service: root.service
          shown: root.opened
          foreground: root.fg
          fontFamily: root.fontFamily
          // A name or folder written and kept (or put back): the keyboard
          // comes back to the panel, so its keys work again at once.
          onTextEditingChanged: if (!textEditing && root.opened) keys.forceActiveFocus()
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
