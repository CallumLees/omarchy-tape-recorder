import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Clock.js" as Clock
import "Tint.js" as Tint

// The popout: a cassette. The card around it (cassette-shaped, see
// BarWidget.qml) is the shell; this is its face, top to bottom:
//
//   the label    the recorder's name, and the counter
//   the window   the reels and the tape, which is the waveform (TapeDeck);
//                on a take, the clip's file name under it (click to edit)
//   the keys     the two sources' switches and the record key; on a take,
//                discard, preview, save, where to save, and eject
//
// Eject copies the clip and pushes a little cassette up from behind its
// key: that cassette is the clip, to be dragged out into a folder or an app.
// A click on its strip of tape renames the clip, written on the tape.
//
// One line under the name says what is going on: the state, what was just
// saved or copied, or what went wrong.
Item {
  id: root

  // Omarchy before 4.5 has no Style.duration, easeOut or reduceMotion:
  // without them motion simply runs at its written length.
  readonly property bool still: Style.reduceMotion === true
  readonly property var easeOut: Style.easeOut || [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]
  function ms(d) { return typeof Style.duration === "function" ? Style.duration(d) : d }

  property var service: null
  // False while the popout is closed: nothing turns or scrolls.
  property bool shown: true
  property color foreground: Commons.Color.foreground
  property string fontFamily: Style.font.family

  readonly property color accent: Commons.Color.accent
  readonly property color paper: Commons.Color.popups.background
  // What went wrong, in the theme's own urgent colour.
  readonly property color alarm: Commons.Color.urgent
  // What is recording: the record key, the lamps, the counter's dot. A red
  // in every theme, the theme's own wherever it has one (Tint.js).
  readonly property color tint: {
    var c = Tint.recordRed(Commons.Color.urgent, accent, paper)
    return Qt.rgba(c.r, c.g, c.b, 1)
  }
  function fade(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  readonly property color dim: fade(foreground, 0.58)
  // What shows through the window: the card, a shade deeper.
  readonly property bool darkPaper: paper.r * 0.299 + paper.g * 0.587 + paper.b * 0.114 < 0.5
  readonly property color well: darkPaper ? Qt.darker(paper, 1.34) : Qt.darker(paper, 1.07)

  // One state, read once: the flags below and the deck's mode all follow
  // it, so stopping is a single step from recording to review, never a
  // flicker through idle on the way.
  readonly property string status: service ? service.status : "idle"
  readonly property bool recording: status === "starting" || status === "recording" || status === "stopping"
  readonly property bool review: status === "review"
  readonly property bool micOn: service ? !!service.includeMic : false
  readonly property bool systemOn: service ? !!service.includeSystem : false
  readonly property bool canRecord: micOn || systemOn
  // Set only by trying to record with nothing armed; cleared as soon as a
  // source is armed.
  property bool noSourceWarned: false
  onCanRecordChanged: if (canRecord) noSourceWarned = false
  function sourcesLabel(mic, system) {
    return mic && system ? "Mic + system audio" : mic ? "Microphone" : system ? "System audio" : "No source on"
  }

  // True once the clip is out of the card and in the desktop's hands: the
  // panel steps aside so the drop reaches the window underneath.
  readonly property bool handingOff: out.handed
  // True while the clip name is being edited; the panel's key catcher
  // stands down so every key goes to the editor instead.
  readonly property bool renaming: nameField.editing || cassette.editing
  // True while the save folder is being edited (the keys give way to it).
  property bool folderEditing: false
  readonly property bool textEditing: renaming || folderEditing
  onReviewChanged: if (!review) { folderEditing = false; ejected = false }
  // The cassette is up: a take is ejected and its keys are showing.
  readonly property bool tapeOut: ejected && review && !folderEditing
  function startFolderEdit() {
    if (!review || folderEditing || !service) return
    folderInput.text = service.saveFolderLabel
    folderEditing = true
    folderInput.forceActiveFocus()
    folderInput.selectAll()
  }
  function commitFolder() {
    if (!folderEditing) return
    var value = folderInput.text
    folderEditing = false
    if (service) service.setSaveFolder(value)
  }
  function cancelFolder() { folderEditing = false }

  // Whether what is selected now is what was last saved.
  property string savedKey: ""
  function clipKey() {
    return service ? service.clipName + "/" + service.cropStart + "/" + service.cropEnd + "/" + service.saveFolderLabel : ""
  }
  readonly property bool isSaved: !!service && service.lastSaved !== "" && savedKey === clipKey()

  // A short note on the status line: copied, saved, dropped.
  property string note: ""
  function notify(text) {
    note = text
    noteTimer.restart()
  }
  Timer { id: noteTimer; interval: 2600; onTriggered: root.note = "" }
  Connections {
    target: root.service
    function onLastSavedChanged() {
      if (!root.service || root.service.lastSaved === "") return
      root.savedKey = root.clipKey()
      root.notify("Saved to " + root.service.saveFolderLabel)
    }
    function onCopied() { root.notify("Copied to the clipboard") }
  }

  readonly property bool failing: !!service && service.error !== ""
  readonly property string statusText: {
    if (!service) return ""
    if (failing) return service.error
    if (note !== "") return note
    if (out.dragging) return "Drop it into a folder or an app"
    switch (status) {
    case "starting": return "Starting…"
    case "recording": return "Recording · " + sourcesLabel(service.micInTake, service.systemInTake)
    case "stopping": return "Finishing…"
    case "review": return "Take · " + sourcesLabel(service.micInTake, service.systemInTake)
    default:
      if (noSourceWarned) return "Turn on the mic or system audio to record"
      return canRecord ? "Ready · " + sourcesLabel(micOn, systemOn) : "No source on"
    }
  }
  readonly property color statusColor: failing || (noSourceWarned && !recording && !review) ? alarm
    : note !== "" ? accent : dim

  implicitWidth: Style.space(528)
  implicitHeight: Style.space(324)

  // Keyboard: Enter or Space records and stops (and previews a take),
  // S saves, R renames the clip, E ejects it, M toggles the microphone, A system audio,
  // Delete or X discards the take, Left/Right move the selection,
  // Shift+Left/Right move its end.
  function activate() {
    if (!service) return
    if (review) service.togglePreview()
    else if (recording || canRecord) service.toggleRecording()
    else noSourceWarned = true
  }
  function typed(t) {
    if (!service) return
    if ((t === "s" || t === "S") && review) service.save()
    else if ((t === "r" || t === "R") && review) nameField.startRename()
    else if ((t === "e" || t === "E") && review) eject()
    else if ((t === "m" || t === "M") && !recording) service.setIncludeMic(!micOn)
    else if ((t === "a" || t === "A") && !recording) service.setIncludeSystem(!systemOn)
  }
  function remove() { if (service && review) service.discard() }
  function nudge(dx, resize) {
    if (!service || !review || dx === 0) return
    var step = Math.max(0.002, Math.min(0.02, 0.5 / Math.max(0.001, service.duration)))
    if (resize) service.setCrop(service.cropStart, service.cropEnd + dx * step)
    else {
      var len = service.cropEnd - service.cropStart
      var start = Math.max(0, Math.min(1 - len, service.cropStart + dx * step))
      service.setCrop(start, start + len)
    }
  }

  // Preview position, run across the clip while it plays.
  QtObject {
    id: playClock
    property real progress: 0
    property NumberAnimation anim: NumberAnimation {
      target: playClock
      property: "progress"
      from: 0
      to: 1
    }
  }
  Connections {
    target: root.service
    function onPlayingChanged() {
      playClock.anim.stop()
      playClock.progress = 0
      if (root.service.playing) {
        playClock.anim.duration = Math.max(1, root.service.clipSeconds * 1000)
        playClock.anim.start()
      }
    }
  }

  // ---- the label: what is on the tape, and the counter
  //
  // Two lines. The name and the running time share the first; the status
  // and the counter's small print share the second, on one baseline. When
  // something has gone wrong the small print steps aside and the message
  // takes the whole line, so it rarely has to wrap and push the window down.
  Item {
    id: label
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.leftMargin: Style.space(6)
    anchors.rightMargin: Style.space(6)
    height: Math.max(Style.space(44), written.implicitHeight)

    Column {
      id: written
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(3)

      Item {
        width: parent.width
        height: Math.max(title.implicitHeight, time.implicitHeight)

        Text {
          id: title
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - time.width - Style.space(18)
          textFormat: Text.PlainText
          text: "Tape Recorder"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.weight: Font.Bold
          elide: Text.ElideRight
        }

        // The counter: the take's running time, the clip's length, or
        // where the preview has got to.
        Row {
          id: time
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(7)
            height: width
            radius: width / 2
            color: root.recording ? root.tint : "transparent"
            border.width: root.recording ? 0 : Math.max(1, Style.spaceReal(1))
            border.color: root.fade(root.foreground, 0.32)
            antialiasing: true
            SequentialAnimation on opacity {
              running: root.recording && root.shown && !root.still
              loops: Animation.Infinite
              alwaysRunToEnd: true
              NumberAnimation { to: 0.35; duration: 700; easing.type: Easing.InOutSine }
              NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
            }
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: {
              if (!root.service) return Clock.format(0, true)
              if (root.recording) return Clock.format(root.service.elapsed, true)
              if (!root.review) return Clock.format(0, true)
              return Clock.format(root.service.playing ? playClock.progress * root.service.clipSeconds
                                                       : root.service.clipSeconds, true)
            }
            color: root.recording || root.review ? root.foreground : root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.heading
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
          }
        }
      }

      Item {
        width: parent.width
        height: said.implicitHeight

        Text {
          id: said
          width: root.failing ? parent.width : parent.width - smallPrint.implicitWidth - Style.space(18)
          textFormat: Text.PlainText
          text: root.statusText
          color: root.statusColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.4
          // A message that still does not fit wraps rather than losing the
          // part that matters; the window gives up the room.
          wrapMode: Text.WordWrap
          maximumLineCount: 3
          elide: Text.ElideRight
          Behavior on color { ColorAnimation { duration: root.ms(140) } }
        }

        // The small print: how much tape there is, or what is selected.
        Text {
          id: smallPrint
          anchors.right: parent.right
          anchors.baseline: said.baseline
          visible: !root.failing
          textFormat: Text.PlainText
          text: {
            if (!root.service) return ""
            if (root.review)
              return Clock.format(root.service.cropStart * root.service.duration, true) + " – "
                + Clock.format(root.service.cropEnd * root.service.duration, true)
            return root.service.maxMinutes > 0 ? root.service.maxMinutes + " min tape" : ""
          }
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.4
          font.features: { "tnum": 1 }
        }
      }
    }
  }

  // ---- the window: reels and tape
  TapeDeck {
    id: deck
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: label.bottom
    anchors.topMargin: Style.space(8)
    anchors.bottom: keys.top
    anchors.bottomMargin: Style.space(root.mouthShown ? 18 : 12)
    peaks: root.service ? root.service.peaks : []
    revision: root.service ? root.service.peakRevision : 0
    mode: root.status === "review" ? "full" : root.status === "idle" ? "idle" : "live"
    active: root.shown
    spinning: root.status === "recording" || (root.service ? root.service.playing : false)
    selectionStart: root.service ? root.service.cropStart : 0
    selectionEnd: root.service ? root.service.cropEnd : 1
    playing: root.service ? root.service.playing : false
    playProgress: playClock.progress
    tapeUsed: root.service ? root.service.tapeUsed || 0 : 0
    foreground: root.foreground
    accent: root.accent
    tint: root.tint
    surface: root.well
    fontFamily: root.fontFamily
    onCropMoved: function(start, end) { if (root.service) root.service.setCrop(start, end) }
  }

  // ---- the clip's file name, under the tape
  // The cassette comes up over the window's bottom edge, where a long name
  // runs: while it is out the name keeps to its left.
  NameField {
    id: nameField
    readonly property real limit: root.tapeOut ? out.homeX - out.halfWide - Style.space(2) : deck.x + deck.width
    readonly property real dodge: Math.max(0, deck.x + (deck.width + width) / 2 - limit)
    anchors.horizontalCenter: deck.horizontalCenter
    anchors.horizontalCenterOffset: -shift
    property real shift: dodge
    Behavior on shift { NumberAnimation { duration: root.ms(200); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut } }
    anchors.bottom: deck.bottom
    anchors.bottomMargin: Style.space(4)
    visible: root.review
    maxWidth: Math.min(deck.width * 0.62, limit - deck.x - Style.space(10))
    label: root.service ? root.service.clipName : ""
    // While the tape is being written on, the name under the window shows it as it comes.
    preview: cassette.editing ? cassette.draft : ""
    ready: root.review && (root.service ? root.service.clipReady : false)
    foreground: root.foreground
    accent: root.accent
    fontFamily: root.fontFamily
    onRenameCommitted: function(name) { if (root.service) root.service.renameClip(name) }
  }

  // ---- the cassette's mouth: the raised edge the tape head reaches into,
  // here holding the keys. It runs on down to the shell's bottom edge.
  property bool mouthShown: true
  readonly property real shellInset: Style.spacing.popupPadding
  // The room a row of keys has inside it.
  readonly property real keysRoom: mouth.width - 2 * mouth.slant - Style.space(8)
  Shape {
    id: mouth
    visible: root.mouthShown
    anchors.horizontalCenter: parent.horizontalCenter
    y: keys.y - Style.space(8)
    width: Math.round(parent.width * 0.86)
    height: parent.height - y + root.shellInset
    preferredRendererType: Shape.CurveRenderer
    readonly property real slant: Style.space(22)
    readonly property real round: Style.space(8)

    ShapePath {
      strokeColor: root.fade(root.foreground, 0.14)
      strokeWidth: Math.max(1, Style.spaceReal(1))
      fillColor: root.fade(root.foreground, 0.03)
      joinStyle: ShapePath.RoundJoin
      startX: 0
      startY: mouth.height
      PathLine { x: mouth.slant - mouth.round * 0.25; y: mouth.round }
      PathQuad { x: mouth.slant + mouth.round * 0.75; y: 0; controlX: mouth.slant; controlY: 0 }
      PathLine { x: mouth.width - mouth.slant - mouth.round * 0.75; y: 0 }
      PathQuad { x: mouth.width - mouth.slant + mouth.round * 0.25; y: mouth.round; controlX: mouth.width - mouth.slant; controlY: 0 }
      PathLine { x: mouth.width; y: mouth.height }
    }
  }

  // Screws in the shell's corners.
  Repeater {
    model: root.mouthShown ? 4 : 0
    delegate: Item {
      readonly property real off: root.shellInset * 0.5
      width: Style.space(7)
      height: width
      x: (index % 2 === 0 ? -off - width / 2 : root.width + off - width / 2)
      y: (index < 2 ? -off - height / 2 : root.height + off - height / 2)
      Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: root.fade(root.foreground, 0.05)
        border.width: Math.max(1, Style.spaceReal(1))
        border.color: root.fade(root.foreground, 0.3)
        antialiasing: true
      }
      Rectangle {
        anchors.centerIn: parent
        width: parent.width * 0.5
        height: Math.max(1, Style.spaceReal(1))
        rotation: [35, -20, 70, 10][index]
        color: root.fade(root.foreground, 0.4)
        antialiasing: true
      }
    }
  }

  // ---- the take, ejected: a little cassette come up out of the slot behind
  // the eject key, resting just over it at a lean. It is the clip. Picked
  // up, it follows the pointer about the card; carried over the card's edge
  // it becomes a real drag, and the desktop shows the same cassette under
  // the pointer until it is dropped. A click on its tape renames the clip,
  // on the tape.
  property bool ejected: false
  function eject() {
    if (!service || !review || !service.clipReady) return
    service.copyClip()
    var p = ejectKey.mapToItem(root, ejectKey.width / 2, 0)
    slot.line = p.y - Style.space(1)
    out.homeX = p.x
    out.homeY = slot.line - Style.space(3) - out.halfTall
    ejected = true
    out.away = false
    out.handed = false
    out.pop()
  }
  // The slot's lip is the top of the keys: on its way up the cassette shows
  // only above it. At rest it stands clear of the lip, all of it showing; in
  // the hand, and on its way back from wherever it was let go, it is free.
  Item {
    id: slot
    property real line: 0
    readonly property real room: Style.space(400)
    readonly property bool open: out.held || settle.running
    x: -room
    y: -room
    width: root.width + 2 * room
    height: open ? root.height + 2 * room : line + room
    clip: !open
    z: open ? 20 : 0

  Item {
    id: out
    property real homeX: 0
    property real homeY: 0
    property real cx: 0
    property real cy: 0
    property real tx: 0
    property real ty: 0
    property real tilt: 0
    readonly property real lean: -12
    // Half of what it spans at that lean, across and up.
    readonly property real leanRad: Math.abs(lean) * Math.PI / 180
    readonly property real halfWide: (width * Math.cos(leanRad) + height * Math.sin(leanRad)) / 2
    readonly property real halfTall: (width * Math.sin(leanRad) + height * Math.cos(leanRad)) / 2
    // Carried off the card: the desktop is to have it.
    property bool away: false
    // And has it: its own drag is under way.
    property bool handed: false
    property var shot: null
    readonly property bool held: carry.active
    readonly property bool dragging: held || away

    width: cassette.implicitWidth
    height: cassette.implicitHeight
    x: cx - width / 2 + slot.room
    y: cy - height / 2 + slot.room
    rotation: tilt
    visible: root.tapeOut
    opacity: 0

    function pop() {
      settle.stop()
      cx = homeX
      cy = homeY + height * 0.8
      tilt = 0
      opacity = 0
      rise.restart()
      snapshot.restart()
    }
    function goHome() { if (!away) settle.restart() }
    function moved(scenePos) {
      var p = root.mapFromItem(null, scenePos.x, scenePos.y)
      tx = p.x
      ty = p.y
      var edge = root.shellInset
      if (away || !root.service || !root.service.clipReady) return
      if (p.x < -edge || p.x > root.width + edge || p.y < -edge || p.y > root.height + edge) {
        // Hidden first: handing it over does not come back until the drop.
        opacity = 0
        away = true
      }
    }

    ParallelAnimation {
      id: rise
      NumberAnimation { target: out; property: "cy"; to: out.homeY; duration: root.ms(260); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut }
      NumberAnimation { target: out; property: "tilt"; to: out.lean; duration: root.ms(260); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut }
      NumberAnimation { target: out; property: "opacity"; to: 1; duration: root.ms(110) }
    }
    ParallelAnimation {
      id: settle
      NumberAnimation { target: out; property: "cx"; to: out.homeX; duration: root.ms(220); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut }
      NumberAnimation { target: out; property: "cy"; to: out.homeY; duration: root.ms(220); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut }
      NumberAnimation { target: out; property: "tilt"; to: out.lean; duration: root.ms(220); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut }
    }
    // In the hand it trails the pointer a little and swings with the move.
    FrameAnimation {
      running: out.held
      onTriggered: {
        var k = root.still ? 1 : 1 - Math.exp(-Math.min(0.05, frameTime) * 18)
        var nx = out.cx + (out.tx - out.cx) * k
        var swing = Math.max(-14, Math.min(14, (out.tx - out.cx) * 0.22))
        out.tilt += (swing - out.tilt) * k
        out.cx = nx
        out.cy += (out.ty - out.cy) * k
      }
    }
    // What the desktop shows under the pointer once it is carried off.
    Timer {
      id: snapshot
      interval: 320
      onTriggered: cassette.grabToImage(function(result) { out.shot = result })
    }

    MiniTape {
      id: cassette
      // While the name is being written under the window, the tape shows
      // it as it comes.
      name: nameField.editing ? nameField.draft : nameField.base
      editable: root.tapeOut && !!(root.service && root.service.clipReady)
      held: out.held
      foreground: root.foreground
      paper: root.paper
      fontFamily: root.fontFamily
      onNameChanged: if (root.ejected) snapshot.restart()
      onRenameCommitted: function(name) { if (root.service) root.service.renameClip(name) }
    }

    Item {
      id: payload
      width: out.width
      height: out.height
      Drag.active: out.away
      Drag.dragType: Drag.Automatic
      Drag.supportedActions: Qt.CopyAction
      Drag.proposedAction: Qt.CopyAction
      Drag.imageSource: out.shot ? out.shot.url : ""
      Drag.hotSpot.x: width / 2
      Drag.hotSpot.y: height / 2
      Drag.mimeData: ({
        "text/uri-list": "file://" + encodeURI(root.service ? root.service.clipPath : "") + "\r\n",
        "text/plain": root.service ? root.service.clipPath : ""
      })
      Drag.onDragStarted: {
        // The clipboard is left alone while the drag is out: it already
        // holds the clip (Eject copied it, and Service copies it again if a
        // rename moves it), for pasting into a folder. (Ableton Live takes
        // files only by drag, never from the clipboard; getting the drag
        // into it under Hyprland is BarWidget's reenterDrag.) A new
        // selection now would reach the window under the pointer, and foot
        // drops the drag's offer for it:
        // Hyprland takes that as the drop being finished, Qt cancels the
        // drag, and the cassette pops back into the card. Only a fast drag
        // got over foot before wl-copy (and wl-clip-persist's echo) landed.
        //
        // The panel steps aside only now, a beat after the drag has gone to
        // the compositor. Until then it keeps the whole screen and the
        // keyboard, so a press on the cassette is never dropped half way
        // and the pointer is still the panel's however fast it left the
        // card. (Stepping aside on hover instead dropped the keyboard
        // mid-press whenever the pointer outran the cassette, and the
        // cassette went home.)
        Qt.callLater(function() { if (out.away) out.handed = true })
      }
      Drag.onDragFinished: function(action) {
        out.away = false
        out.handed = false
        if (action !== Qt.IgnoreAction) {
          root.notify("Dropped")
          // The file manager may have moved the file away; cut a fresh one.
          if (root.service) root.service.prepareClip()
        }
        if (root.ejected) out.pop()
      }
    }

    HoverHandler { cursorShape: out.held ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
    DragHandler {
      id: carry
      target: null
      // While its tape is being written on, a drag across it selects text.
      enabled: !cassette.editing
      dragThreshold: Style.space(3)
      onActiveChanged: {
        if (active) {
          // A name half written is kept: the clip goes out under it.
          if (root.renaming) nameField.commitRename()
          rise.stop(); settle.stop()
          out.opacity = 1
          out.moved(centroid.scenePosition)
        } else out.goHome()
      }
      onCentroidChanged: if (active) out.moved(centroid.scenePosition)
    }
  }
  }

  // ---- the keys
  Item {
    id: keys
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.bottomMargin: root.mouthShown ? -Style.space(4) : 0
    height: Style.space(56)

    // The sources, a slide switch each, side by side, and the record key
    // beside them. The switches are fixed while a take runs; their lamps
    // show what is going onto the tape.
    Item {
      anchors.fill: parent
      visible: !root.review

      Row {
        anchors.centerIn: parent
        spacing: Style.space(20)

        SourceSwitch {
          anchors.verticalCenter: parent.verticalCenter
          on: root.micOn
          lit: root.recording ? !!(root.service && root.service.micInTake) : root.micOn
          enabled: !root.recording
          opacity: root.recording ? 0.5 : 1
          Behavior on opacity { NumberAnimation { duration: root.ms(160) } }
          text: "Mic"
          foreground: root.foreground
          paper: root.paper
          well: root.well
          tint: root.tint
          fontFamily: root.fontFamily
          tooltipText: root.recording ? "" : root.micOn ? "Microphone on · click to leave it out (M)"
                                                        : "Microphone off · click to record it (M)"
          onClicked: if (root.service && !root.recording) root.service.setIncludeMic(!root.micOn)
        }
        SourceSwitch {
          anchors.verticalCenter: parent.verticalCenter
          on: root.systemOn
          lit: root.recording ? !!(root.service && root.service.systemInTake) : root.systemOn
          enabled: !root.recording
          opacity: root.recording ? 0.5 : 1
          Behavior on opacity { NumberAnimation { duration: root.ms(160) } }
          text: "System"
          foreground: root.foreground
          paper: root.paper
          well: root.well
          tint: root.tint
          fontFamily: root.fontFamily
          tooltipText: root.recording ? "" : root.systemOn ? "System audio on · click to leave it out (A)"
                                                           : "System audio off · click to record it (A)"
          onClicked: if (root.service && !root.recording) root.service.setIncludeSystem(!root.systemOn)
        }
        Item { width: Style.space(8); height: 1 }
        Key {
          id: record
          anchors.verticalCenter: parent.verticalCenter
          keyWidth: Style.space(76)
          latched: root.recording
          foreground: root.foreground
          paper: root.paper
          fontFamily: root.fontFamily
          tooltipText: root.recording ? "Stop recording (Space)" : "Record (Space)"
          // Nothing to record from: the key rests dimmed but still takes the
          // press, which is what raises the hint on the label.
          opacity: root.recording || root.canRecord ? 1 : 0.45
          Behavior on opacity { NumberAnimation { duration: root.ms(160) } }
          onClicked: {
            if (!root.service) return
            if (!root.recording && !root.canRecord) root.noSourceWarned = true
            else root.service.toggleRecording()
          }

          // A red dot to record; it squares off into stop while a take runs.
          Rectangle {
            anchors.centerIn: parent
            readonly property real size: Style.space(root.recording ? 13 : 16)
            width: size
            height: size
            radius: root.recording ? Style.space(3) : size / 2
            color: root.tint
            opacity: root.status === "starting" || root.status === "stopping" ? 0.55 : 1
            antialiasing: true
            Behavior on width { NumberAnimation { duration: root.ms(220); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut } }
            Behavior on height { NumberAnimation { duration: root.ms(220); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut } }
            Behavior on radius { NumberAnimation { duration: root.ms(220); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut } }
            Behavior on opacity { NumberAnimation { duration: root.ms(160) } }
          }
        }
      }
    }

    // A take: discard, preview, save, where to, and eject.
    Row {
      id: takeKeys
      anchors.centerIn: parent
      visible: root.review && !root.folderEditing
      spacing: Style.space(4)

      Key {
        keyWidth: Style.space(44)
        iconText: String.fromCodePoint(0xF0A7A)
        foreground: root.foreground
        paper: root.paper
        fontFamily: root.fontFamily
        tooltipText: "Discard the take (Delete)"
        onClicked: if (root.service) root.service.discard()
      }
      Key {
        keyWidth: Style.space(44)
        iconText: String.fromCodePoint(root.service && root.service.playing ? 0xF04DB : 0xF040A)
        latched: !!(root.service && root.service.playing)
        foreground: root.foreground
        paper: root.paper
        fontFamily: root.fontFamily
        opacity: root.service && root.service.clipReady ? 1 : 0.5
        tooltipText: root.service && root.service.playing ? "Stop the preview (Space)" : "Preview (Space)"
        onClicked: if (root.service) root.service.togglePreview()
      }
      Key {
        keyWidth: Style.space(56)
        iconText: String.fromCodePoint(root.isSaved ? 0xF012C : 0xF0193)
        primary: true
        foreground: root.foreground
        paper: root.paper
        accent: root.accent
        fontFamily: root.fontFamily
        tooltipText: (root.isSaved ? "Saved to " : "Save to ") + (root.service ? root.service.saveFolderLabel : "") + " (S)"
        onClicked: if (root.service) root.service.save()
      }
      Key {
        keyWidth: Style.space(44)
        iconText: String.fromCodePoint(0xF0DCE)
        foreground: root.foreground
        paper: root.paper
        fontFamily: root.fontFamily
        tooltipText: "Saving to " + (root.service ? root.service.saveFolderLabel : "") + " · change"
        onClicked: root.startFolderEdit()
      }
      Key {
        id: ejectKey
        keyWidth: Style.space(44)
        iconText: String.fromCodePoint(0xF01EA)
        foreground: root.foreground
        paper: root.paper
        fontFamily: root.fontFamily
        opacity: root.service && root.service.clipReady ? 1 : 0.5
        tooltipText: "Eject: copy the clip, and drag the tape out (E)"
        onClicked: root.eject()
      }
    }

    // Where to save: type a path (Enter or the tick keeps it, Escape
    // cancels, clicking away keeps it too); the folder key opens the
    // folder.
    Row {
      id: folderForm
      anchors.centerIn: parent
      visible: root.review && root.folderEditing
      spacing: Style.space(5)

      Item {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(Style.space(110), root.keysRoom - Style.space(46) * 2 - folderForm.spacing * 2 - Style.space(6))
        height: Style.space(42)

        Text {
          id: folderGlyph
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: String.fromCodePoint(0xF0256)
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.icon
        }
        TextInput {
          id: folderInput
          anchors.left: folderGlyph.right
          anchors.leftMargin: Style.space(8)
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          clip: true
          color: root.foreground
          selectionColor: root.fade(root.accent, 0.35)
          selectedTextColor: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          onActiveFocusChanged: if (!activeFocus) root.commitFolder()
          Keys.onReturnPressed: root.commitFolder()
          Keys.onEnterPressed: root.commitFolder()
          Keys.onEscapePressed: root.cancelFolder()
        }
        // The line it is written on.
        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(6)
          height: Math.max(1, Style.spaceReal(1))
          color: root.fade(root.foreground, 0.35)
        }
      }

      Key {
        iconText: String.fromCodePoint(0xF0DCF)
        foreground: root.foreground
        paper: root.paper
        fontFamily: root.fontFamily
        tooltipText: "Open this folder"
        onClicked: {
          root.commitFolder()
          if (root.service) root.service.openFolder()
        }
      }
      Key {
        iconText: String.fromCodePoint(0xF012C)
        primary: true
        foreground: root.foreground
        paper: root.paper
        accent: root.accent
        fontFamily: root.fontFamily
        tooltipText: "Use this folder (Enter)"
        onClicked: root.commitFolder()
      }
    }
  }

  // A click anywhere else in the popout keeps what is being written (the
  // name on the tape, the name under the window, the save folder). Clicking
  // something that takes no keyboard leaves the editor holding it, so this
  // watches every press without taking any.
  function within(item, scene) {
    var p = item.mapFromItem(null, scene.x, scene.y)
    return p.x >= 0 && p.y >= 0 && p.x <= item.width && p.y <= item.height
  }
  function pressedAt(scene) {
    if (cassette.editing && !within(cassette.label, scene)) cassette.commitRename()
    if (nameField.editing && !within(nameField, scene)) nameField.commitRename()
    if (folderEditing && !within(folderForm, scene)) commitFolder()
  }
  Item {
    anchors.fill: parent
    z: 100
    PointHandler {
      enabled: root.textEditing
      onActiveChanged: if (active) root.pressedAt(point.scenePosition)
    }
  }
}
