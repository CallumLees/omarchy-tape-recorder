import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "TapeRibbon.js" as Ribbon

// The cassette's window: two reels, a guide roller beside each, and the
// tape running from one reel to the other. The tape is the waveform: level
// where the take is quiet, folded into pleats where it is loud
// (TapeRibbon.js draws it).
//
//   idle   a fresh tape: all of it on the right reel, level between the
//          rollers
//   live   new folds drop in at the take's end and settle. The whole take
//          stays in view, closing up evenly as it grows: the folds get
//          closer, thinner, then become one smooth waveform. The right reel
//          empties onto the left one
//   full   the same take, with a selection: drag across the tape to pick
//          it, or move either edge by its handle
//
// Reels ease up to speed and back down, and the fuller reel turns slower,
// as on a real deck. Frames are only drawn while something moves and the
// popout is shown.
Item {
  id: root

  // Omarchy before 4.5 has no Style.duration, easeOut or reduceMotion:
  // without them motion simply runs at its written length.
  readonly property bool still: Style.reduceMotion === true
  readonly property var easeOut: Style.easeOut || [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]
  function ms(d) { return typeof Style.duration === "function" ? Style.duration(d) : d }

  property var peaks: []
  property int revision: 0
  property string mode: "idle"
  property bool spinning: false
  property bool active: true
  property real selectionStart: 0
  property real selectionEnd: 1
  property bool playing: false
  property real playProgress: 0
  // How far the reels have changed over, 0..1: the take-up reel's tape
  // grows by this much of the way from empty to full, the other shrinks.
  property real tapeUsed: 0
  // A line of help along the bottom of the window; empty for none.
  property string hint: ""
  property color hintColor: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.5)
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color tint: Commons.Color.urgent
  // What shows through the window.
  property color surface: Commons.Color.popups.background
  property string fontFamily: Style.font.family

  signal cropMoved(real start, real end)

  function mixColor(a, b, t) {
    return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
  }
  function fade(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  readonly property color well: Qt.rgba(surface.r, surface.g, surface.b, 1)
  readonly property color tapeColor: Qt.rgba(accent.r, accent.g, accent.b, 1)
  readonly property color edgeColor: mixColor(tapeColor, Qt.rgba(0, 0, 0, 1), 0.72)
  readonly property color packColor: mixColor(tapeColor, well, 0.74)

  // ---- geometry: reels centred on the tape line, a roller inside each
  readonly property real tapeWidth: Math.max(2, Style.spaceReal(2.4))
  // The widest the folds sit apart, before the take fills the window.
  readonly property real foldPitch: tapeWidth * 5
  // How fast tape leaves the reels (what turns them).
  readonly property real tapeSpeed: Style.spaceReal(56)
  // Room either side of the folds for the tape to bend up into them.
  readonly property real inset: Style.space(28)
  readonly property real cy: Math.round(height / 2)
  readonly property real reelR: Math.min(height * 0.31, width * 0.115)
  readonly property real hubR: reelR * 0.36
  readonly property real packMax: reelR - Style.spaceReal(4)
  readonly property real packMin: hubR + Style.spaceReal(3)
  // The reels are bigger than the window shows: their outer edges run off
  // its sides, as a cassette's do.
  readonly property real leftHubX: Math.round(reelR * 0.44)
  readonly property real rightHubX: width - Math.round(reelR * 0.44)
  readonly property real rollerR: Style.spaceReal(5.5)
  readonly property real xa: Math.round(leftHubX + reelR + Style.space(8) + rollerR)
  readonly property real xb: Math.round(rightHubX - reelR - Style.space(8) - rollerR)
  readonly property real amplitude: Math.max(4, Math.min(cy - Style.space(24), Style.space(72)))
  readonly property real used: Math.max(0, Math.min(1, tapeUsed))
  readonly property real packLeft: packMin + used * (packMax - packMin)
  readonly property real packRight: packMax - used * (packMax - packMin)

  readonly property int count: (revision >= 0 && peaks) ? peaks.length : 0
  // Computed fresh, not from bindings: on a resize settle() runs before
  // they are evaluated again.
  function geom() {
    return { x0: xa + inset, x1: xb - inset, peaks: peaks,
             count: mode === "idle" ? 0 : count,
             amplitude: amplitude, maxPitch: foldPitch, tapeWidth: tapeWidth }
  }

  // ---- what moves
  // The take's folds and where each is; layoutRev bumps when that changes.
  property var shown: Ribbon.newState()
  property int layoutRev: 0
  property bool easing: false
  readonly property real takeStart: layoutRev >= 0 ? shown.T.a : 0
  readonly property real takeWidth: layoutRev >= 0 ? Math.max(1, shown.T.b - shown.T.a) : 1
  // The selection and playhead are linear in time along the take.
  function xAt(f) { return layoutRev >= 0 ? Ribbon.fracToX(shown, f) : 0 }
  function fracAt(x) { return Ribbon.xToFrac(shown, x) }
  // All folds together: 1, or on its way to 0 while a discarded take
  // flattens out.
  property real gain: 1
  property bool erasing: false
  // Where the unselected tape was when the take was discarded: it stays
  // dim while it flattens.
  property var heldDim: null
  property string lastMode: "idle"
  property real angleLeft: 0
  property real angleRight: 0
  property real omegaLeft: 0
  property real omegaRight: 0
  property bool coasting: false
  property real owed: 0
  property int waited: 0

  implicitHeight: Style.space(190)

  readonly property bool moving: active && visible && !root.still
    && (mode === "live" || spinning || coasting || easing || erase.running)

  function repaint() { tape.requestPaint() }

  // Straight to where things are now: the popout opening, a resize.
  function settle() {
    if (!erasing) { Ribbon.snap(shown, geom()); easing = false; layoutRev++ }
    repaint()
  }

  function step(dt) {
    var tapeMoved = erase.running
    if (!erasing && (easing || mode === "live")) {
      // A very long take moves a hair a second, and laying it out costs
      // more the longer it is: past half an hour it is drawn less often
      // (every other frame at an hour, a few times a second by six).
      owed += dt
      var every = Math.min(20, Math.floor(shown.runs.length / 22500))
      if (++waited > every) {
        easing = Ribbon.advance(shown, geom(), Math.min(0.5, owed))
        owed = 0
        waited = 0
        layoutRev++
        tapeMoved = true
      }
    }
    // Reels: tape speed over the pack's radius, eased.
    var ease = 1 - Math.exp(-dt / 0.16)
    omegaLeft += ((spinning ? tapeSpeed / packLeft : 0) - omegaLeft) * ease
    omegaRight += ((spinning ? tapeSpeed / packRight : 0) - omegaRight) * ease
    angleLeft = (angleLeft - omegaLeft * dt * 57.2958) % 360
    angleRight = (angleRight - omegaRight * dt * 57.2958) % 360
    coasting = Math.abs(omegaLeft) > 0.02 || Math.abs(omegaRight) > 0.02
    if (tapeMoved) repaint()
  }

  FrameAnimation {
    running: root.moving
    onTriggered: root.step(Math.min(0.1, frameTime))
  }

  // Discarding: the folds flatten out, then the take is gone.
  NumberAnimation {
    id: erase
    target: root
    property: "gain"
    from: 1
    to: 0
    duration: root.ms(200)
    easing.type: Easing.OutCubic
    onFinished: root.finishErase()
  }
  function finishErase() {
    erasing = false
    heldDim = null
    gain = 1
    settle()
  }

  onModeChanged: {
    var from = lastMode
    lastMode = mode
    var animate = active && visible && !root.still
    if (erase.running) { erase.stop(); finishErase() }
    if (mode === "idle" && animate && shown.runs.length > 0) {
      // The peaks are already gone from the service; the folds kept here,
      // where they were, are what flattens.
      heldDim = from === "full" ? dimEdges.slice() : null
      erasing = true
      erase.start()
    } else if (animate) {
      easing = true
    } else {
      settle()
    }
    repaint()
  }
  onCountChanged: {
    if (erasing) return
    if (moving) easing = true
    else settle()
  }
  Component.onCompleted: settle()
  onTapeColorChanged: repaint()
  onWellChanged: repaint()
  onPackLeftChanged: if (!moving) repaint()
  onWidthChanged: settle()
  onHeightChanged: settle()
  onActiveChanged: if (active) settle()
  onVisibleChanged: if (visible) settle()

  function css(c) {
    return "rgb(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + ")"
  }

  // ---- the window
  Rectangle {
    anchors.fill: parent
    radius: Math.max(Style.cornerRadius, Style.space(10))
    color: root.well
    antialiasing: true
  }

  // ---- reels, under the tape, cut off by the window's sides
  Item {
    anchors.fill: parent
    clip: true

  Reel {
    x: root.leftHubX - root.reelR
    y: root.cy - root.reelR
    flangeRadius: root.reelR
    packRadius: root.packLeft
    hubRadius: root.hubR
    tapeWidth: root.tapeWidth
    angle: root.angleLeft
    ink: root.foreground
    tape: root.tapeColor
    pack: root.packColor
    well: root.well
  }
  Reel {
    x: root.rightHubX - root.reelR
    y: root.cy - root.reelR
    flangeRadius: root.reelR
    packRadius: root.packRight
    hubRadius: root.hubR
    tapeWidth: root.tapeWidth
    angle: root.angleRight
    ink: root.foreground
    tape: root.tapeColor
    pack: root.packColor
    well: root.well
  }
  }

  // ---- the selection's band, under the tape
  Rectangle {
    id: band
    visible: crop.visible
    opacity: crop.opacity
    x: crop.x + crop.startX
    width: Math.max(0, crop.endX - crop.startX)
    y: root.cy - crop.reach
    height: crop.reach * 2
    color: root.fade(root.accent, 0.08)
  }

  // ---- the tape
  Canvas {
    id: tape
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Cooperative

    onPaint: {
      var ctx = getContext("2d")
      var tw = root.tapeWidth, S = root.shown
      var hs = S.hs
      if (root.gain < 1) hs = hs.map(function(h) { return h * root.gain })
      Ribbon.paint(ctx, {
        w: width, h: height, cy: root.cy, leftX: root.xa, rightX: root.xb,
        left: Ribbon.lead(root.leftHubX, root.cy, root.packLeft - tw / 2,
                          root.xa, root.cy - root.rollerR, root.rollerR, -1),
        right: Ribbon.lead(root.rightHubX, root.cy, root.packRight - tw / 2,
                           root.xb, root.cy - root.rollerR, root.rollerR, 1),
        pitch: S.T.pitch, xs: S.xs, hs: hs, gs: S.gs, a: S.T.a, b: S.T.b,
        tapeWidth: tw, edgeWidth: Math.max(0.6, Style.spaceReal(0.8)),
        colors: { face: root.css(root.tapeColor), edge: root.css(root.edgeColor) }
      })
    }
  }

  // ---- what is not selected, dimmed: the window's own shade laid over
  // the tape from each roller to the selection. Moving the selection moves
  // these; the tape is not drawn again.
  readonly property var dimEdges: [xa, xAt(selectionStart), xAt(selectionEnd), xb]
  Repeater {
    model: 2
    delegate: Rectangle {
      readonly property var edges: root.erasing && root.heldDim ? root.heldDim : root.dimEdges
      visible: crop.shown || (root.erasing && root.heldDim !== null)
      opacity: crop.shown ? crop.opacity : 1
      x: edges[index * 2]
      width: Math.max(0, edges[index * 2 + 1] - edges[index * 2])
      y: root.cy - crop.reach
      height: crop.reach * 2
      color: root.fade(root.well, 0.66)
    }
  }

  // The window's rim, over the reels it cuts off.
  Rectangle {
    anchors.fill: parent
    radius: Math.max(Style.cornerRadius, Style.space(10))
    color: "transparent"
    border.width: Math.max(1, Style.spaceReal(1))
    border.color: root.fade(root.foreground, 0.12)
    antialiasing: true
  }

  // ---- guide rollers
  Repeater {
    model: 2
    delegate: Rectangle {
      x: (index === 1 ? root.xb : root.xa) - width / 2
      y: root.cy - root.rollerR - height / 2
      width: Math.max(2, (root.rollerR - root.tapeWidth / 2) * 2 - 1)
      height: width
      radius: width / 2
      color: root.mixColor(root.foreground, root.well, 0.45)
      antialiasing: true
    }
  }

  // ---- a line of help
  Text {
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Style.space(7)
    textFormat: Text.PlainText
    text: root.hint
    color: root.hintColor
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    opacity: root.hint !== "" ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: root.ms(160) } }
  }

  // ---- selection: drag across the tape, move an edge by its handle
  Item {
    id: crop
    x: root.takeStart
    width: root.takeWidth
    height: root.height
    // Fades in; goes at once.
    readonly property bool shown: root.mode === "full" && !root.erasing
    visible: shown
    opacity: 0
    onShownChanged: {
      arrive.stop()
      if (shown) arrive.start()
      else opacity = 0
    }
    Component.onCompleted: if (shown) opacity = 1
    NumberAnimation {
      id: arrive
      target: crop
      property: "opacity"
      from: 0
      to: 1
      duration: root.ms(160)
      easing.type: Easing.OutCubic
    }

    readonly property real startX: root.xAt(root.selectionStart) - root.takeStart
    readonly property real endX: root.xAt(root.selectionEnd) - root.takeStart
    readonly property real reach: root.amplitude + Style.space(6)

    function fractionAt(px) { return root.fracAt(px + root.takeStart) }

    // Press anywhere on the tape and drag either way: where you pressed is
    // one end, where you are is the other. A plain click leaves it alone;
    // a double click selects the whole take again.
    MouseArea {
      id: sweep
      x: -Style.space(8)
      width: parent.width + Style.space(16)
      y: root.cy - crop.reach
      height: crop.reach * 2
      hoverEnabled: true
      cursorShape: Qt.IBeamCursor
      preventStealing: true
      property real anchorF: 0
      property real pressX: 0
      property bool sweeping: false
      onPressed: function(mouse) {
        pressX = mouse.x
        anchorF = crop.fractionAt(mouse.x + x)
        sweeping = false
      }
      onPositionChanged: function(mouse) {
        if (!pressed) return
        if (!sweeping && Math.abs(mouse.x - pressX) < Style.space(3)) return
        sweeping = true
        var f = crop.fractionAt(mouse.x + x)
        root.cropMoved(Math.min(anchorF, f), Math.max(anchorF, f))
      }
      onReleased: sweeping = false
      onDoubleClicked: root.cropMoved(0, 1)
    }

    // Preview position.
    Rectangle {
      visible: root.playing
      x: root.xAt(root.selectionStart + (root.selectionEnd - root.selectionStart) * root.playProgress) - root.takeStart - width / 2
      y: root.cy - crop.reach
      width: Math.max(1.5, Style.spaceReal(1.5))
      height: crop.reach * 2
      color: root.foreground
    }

    Repeater {
      model: 2
      delegate: Item {
        id: handle
        readonly property bool isStart: index === 0
        readonly property bool hot: grab.containsMouse || grab.pressed
        width: Style.space(18)
        height: crop.reach * 2
        y: root.cy - crop.reach
        x: (isStart ? crop.startX : crop.endX) - width / 2

        // The edge.
        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.max(1.5, Style.spaceReal(1.5))
          height: parent.height
          radius: width / 2
          color: root.foreground
          opacity: handle.hot ? 1 : 0.75
          Behavior on opacity { NumberAnimation { duration: root.ms(120) } }
        }
        // The grip.
        Rectangle {
          anchors.centerIn: parent
          width: Style.space(handle.hot ? 9 : 7)
          height: Style.space(handle.hot ? 32 : 26)
          radius: width / 2
          color: root.foreground
          border.width: Math.max(1, Style.spaceReal(1.5))
          border.color: root.well
          antialiasing: true
          Behavior on width { NumberAnimation { duration: root.ms(140); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut } }
          Behavior on height { NumberAnimation { duration: root.ms(140); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut } }
        }

        PanelToolTip {
          visible: handle.hot && !grab.pressed
          text: handle.isStart ? "Drag to trim the start" : "Drag to trim the end"
        }

        MouseArea {
          id: grab
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.SizeHorCursor
          preventStealing: true
          onPositionChanged: function(mouse) {
            if (!pressed) return
            var f = crop.fractionAt(mapToItem(crop, mouse.x, 0).x)
            if (handle.isStart) root.cropMoved(Math.min(f, root.selectionEnd), root.selectionEnd)
            else root.cropMoved(root.selectionStart, Math.max(f, root.selectionStart))
          }
        }
      }
    }
  }
}
