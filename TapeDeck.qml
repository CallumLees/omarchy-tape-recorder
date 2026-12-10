import QtQuick
import qs.Commons
import qs.Commons as Commons
import "TapeRibbon.js" as Ribbon

// Two equal reels and the tape between them, and the tape is the waveform.
// The tape runs off the rim of the left reel, level, then folds up and down
// in the gap: near-upright runs with round folds, each reaching as far
// from the centre line as the audio is loud. Then it runs level onto the rim
// of the right reel. TapeRibbon.js draws it.
//
//   idle    still reels, plain level tape
//   live    new folds drop in on the right and settle; the whole take stays
//           on the tape, zooming out evenly as it grows: folds get closer,
//           thinner, then warp onto a smooth rounded waveform
//   full    the whole take, with a selection: drag across the tape to pick
//           it, or nudge either edge with its handle
//
// Every fold springs to its place and height (time based), so it never
// snaps. Painting runs every frame only while something moves and the
// popout is shown; a still or closed popout costs nothing.
Item {
  id: root

  property var peaks: []
  property int revision: 0
  property string mode: "idle"
  property bool spinning: false
  property bool active: true
  property real selectionStart: 0
  property real selectionEnd: 1
  property bool playing: false
  property real playProgress: 0
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color tint: Commons.Color.urgent
  property color surface: Commons.Color.popups.background
  property string fontFamily: Style.font.family

  signal cropMoved(real start, real end)

  function mixColor(a, b, t) {
    return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
  }
  readonly property color opaqueSurface: Qt.rgba(surface.r, surface.g, surface.b, 1)
  readonly property color faceColor: Qt.rgba(accent.r, accent.g, accent.b, 1)
  readonly property color edgeColor: mixColor(faceColor, Qt.rgba(0, 0, 0, 1), 0.72)
  readonly property color dimFaceColor: mixColor(faceColor, opaqueSurface, 0.62)
  readonly property color dimEdgeColor: mixColor(edgeColor, opaqueSurface, 0.62)
  readonly property color packColor: mixColor(faceColor, opaqueSurface, 0.78)
  readonly property color flangeColor: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.14)
  readonly property color hubColor: spinning && mode === "live" ? tint : Qt.rgba(foreground.r, foreground.g, foreground.b, 0.9)

  // ---- geometry: the tape line sits on the reels' tops
  readonly property real tapeY: Math.round(height * 0.5)
  readonly property real flangeR: Math.min(height * 0.23, width * 0.09)
  readonly property real packR: flangeR * 0.88
  readonly property real hubR: flangeR * 0.32
  // The tape's centre line meets the centre of the pack's outer turn.
  readonly property real reelY: tapeY + packR - tapeWidth / 2
  readonly property real leftHubX: flangeR + 1
  readonly property real rightHubX: width - flangeR - 1
  // No Math here: this binding is first evaluated during creation, where
  // Math.max came back undefined in Quickshell (tape drew 0 px wide).
  readonly property real tapeWidth: Style.spaceReal(2.4) > 2 ? Style.spaceReal(2.4) : 2
  // Room above for the running time, so the pile never covers it.
  readonly property real amplitude: Math.min(tapeY - Style.space(17), height - tapeY - Style.space(4))
  // The gap the pleats fill.
  readonly property real spanStart: leftHubX + flangeR + Style.space(8)
  readonly property real spanEnd: rightHubX - flangeR - Style.space(8)
  readonly property real spanWidth: Math.max(1, spanEnd - spanStart)
  readonly property real tapeMidY: tapeY
  readonly property real runPitchMax: tapeWidth * 5.0
  readonly property real leadRadius: Style.spaceReal(10)
  readonly property int arrivedCount: (revision >= 0 && peaks ? peaks.length : 0)

  function geom() {
    return { x0: spanStart, x1: spanEnd, peaks: peaks,
             count: mode === "idle" ? 0 : arrivedCount,
             amplitude: amplitude, maxPitch: runPitchMax }
  }

  // The take's runs (stable once laid down) and where each is on screen.
  // layoutRev bumps whenever it changes, for the bindings that read it.
  property var shown: Ribbon.newState()
  property int layoutRev: 0
  property bool easing: false
  readonly property real takeStart: layoutRev >= 0 ? shown.T.a : 0
  readonly property real takeWidth: layoutRev >= 0 ? Math.max(1, shown.T.b - shown.T.a) : 1
  // The selection and playhead are linear in time along the tape.
  function xAt(f) { return layoutRev >= 0 ? Ribbon.fracToX(shown, f) : 0 }
  function fracAt(x) { return Ribbon.xToFrac(shown, x) }

  property real reelAngle: 0

  implicitHeight: Style.space(170)

  readonly property bool moving: active && visible && (mode === "live" || spinning || easing)

  FrameAnimation {
    running: root.moving
    onTriggered: {
      var dt = Math.min(0.1, frameTime)
      if (Style.reduceMotion) {
        Ribbon.snap(root.shown, root.geom())
        root.easing = false
      } else {
        root.easing = Ribbon.advance(root.shown, root.geom(), dt)
      }
      root.layoutRev++
      if (root.spinning && !Style.reduceMotion)
        root.reelAngle = (root.reelAngle + 140 * dt) % 360
      tape.requestPaint()
    }
  }

  function repaint() { tape.requestPaint() }
  // Jump straight to the take when the popout opens; glide while it is open.
  function settle() { Ribbon.snap(shown, geom()); easing = false; layoutRev++; repaint() }
  // While closed the FrameAnimation does not run (moving requires active),
  // so an easing flag left standing costs nothing; settle() on open snaps.
  function takeChanged() { easing = true }
  Component.onCompleted: settle()
  onArrivedCountChanged: takeChanged()
  onModeChanged: takeChanged()
  onAmplitudeChanged: settle()
  onSelectionStartChanged: repaint()
  onSelectionEndChanged: repaint()
  onAccentChanged: repaint()
  onSurfaceChanged: repaint()
  onWidthChanged: settle()
  onHeightChanged: settle()
  onActiveChanged: if (active) settle()
  onVisibleChanged: if (visible) settle()

  function css(c) {
    return "rgb(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + ")"
  }

  // ---- reels, under the tape
  Repeater {
    model: 2
    delegate: Item {
      id: reel
      readonly property real hubX: index === 0 ? root.leftHubX : root.rightHubX
      readonly property real pack: root.packR
      x: hubX - root.flangeR
      y: root.reelY - root.flangeR
      width: root.flangeR * 2
      height: width

      // Flange.
      Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.035)
        border.width: Math.max(1, Style.spaceReal(1.25))
        border.color: root.flangeColor
        antialiasing: true
      }
      // Tape pack, its outer turn the same tape as the ribbon.
      Rectangle {
        anchors.centerIn: parent
        width: reel.pack * 2
        height: width
        radius: width / 2
        color: root.packColor
        border.width: root.tapeWidth
        border.color: root.faceColor
        antialiasing: true
        Repeater {
          model: 2
          delegate: Rectangle {
            anchors.centerIn: parent
            width: parent.width * (index === 0 ? 0.74 : 0.5)
            height: width
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(root.faceColor.r, root.faceColor.g, root.faceColor.b, 0.08)
            antialiasing: true
          }
        }
      }
      // Hub with three windows, turning.
      Item {
        anchors.centerIn: parent
        width: root.hubR * 2
        height: width
        rotation: root.reelAngle

        Rectangle {
          anchors.fill: parent
          radius: width / 2
          color: root.hubColor
          antialiasing: true
          Behavior on color { ColorAnimation { duration: Style.duration(240) } }
        }
        Repeater {
          model: 3
          delegate: Rectangle {
            readonly property real d: root.hubR * 0.5
            readonly property real a: index * 2.0944
            x: root.hubR + Math.sin(a) * root.hubR * 0.52 - d / 2
            y: root.hubR - Math.cos(a) * root.hubR * 0.52 - d / 2
            width: d
            height: d
            radius: d / 2
            color: root.surface
            antialiasing: true
          }
        }
        Rectangle {
          anchors.centerIn: parent
          width: root.hubR * 0.32
          height: width
          radius: width / 2
          color: root.surface
        }
      }
    }
  }

  // ---- the tape, over the reels' tops
  Canvas {
    id: tape
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Cooperative

    onPaint: {
      var ctx = getContext("2d")
      Ribbon.paint(ctx, {
        w: width, h: height,
        cy: root.tapeY, leftX: root.leftHubX, rightX: root.rightHubX,
        rimR: root.packR - root.tapeWidth / 2, rimY: root.reelY,
        x0: root.spanStart - Style.space(4), x1: root.spanEnd + Style.space(4),
        pitch: root.shown.T.pitch,
        xs: root.shown.xs, hs: root.shown.hs, gs: root.shown.gs,
        lead: root.leadRadius, a: root.shown.T.a, b: root.shown.T.b,
        tapeWidth: root.tapeWidth,
        edgeWidth: Math.max(0.6, Style.spaceReal(0.8)),
        selStart: root.mode === "full" ? root.selectionStart : null,
        selEnd: root.mode === "full" ? root.selectionEnd : null,
        selA: root.mode === "full" ? Ribbon.fracToX(root.shown, root.selectionStart) : undefined,
        selB: root.mode === "full" ? Ribbon.fracToX(root.shown, root.selectionEnd) : undefined,
        colors: { face: root.css(root.faceColor), edge: root.css(root.edgeColor), bg: root.css(root.opaqueSurface),
                  dimFace: root.css(root.dimFaceColor), dimEdge: root.css(root.dimEdgeColor) }
      })
    }
  }

  // ---- selection: drag across the tape, nudge with the handles
  Item {
    id: crop
    x: root.takeStart
    width: root.takeWidth
    height: root.height
    visible: root.mode === "full"
    enabled: visible

    readonly property real startX: root.xAt(root.selectionStart) - root.takeStart
    readonly property real endX: root.xAt(root.selectionEnd) - root.takeStart
    readonly property real reach: root.amplitude + Style.space(4)

    function fractionAt(px) { return Math.max(0, Math.min(1, root.fracAt(px + root.takeStart))) }

    // Press anywhere on the tape and drag either way: where you pressed is
    // one end, where you are is the other. A plain click leaves it alone.
    MouseArea {
      id: sweep
      x: -Style.space(8)
      width: parent.width + Style.space(16)
      y: root.tapeY - crop.reach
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
    }

    Rectangle {
      visible: root.playing
      x: root.xAt(root.selectionStart + (root.selectionEnd - root.selectionStart) * root.playProgress) - root.takeStart - width / 2
      y: root.tapeY - crop.reach
      width: Math.max(1.5, Style.spaceReal(2))
      height: crop.reach * 2
      radius: width / 2
      color: root.foreground
      opacity: 0.9
    }

    Repeater {
      model: 2
      delegate: Item {
        id: handle
        readonly property bool isStart: index === 0
        readonly property bool hot: grab.containsMouse || grab.pressed
        width: Style.space(16)
        height: crop.reach * 2 + Style.space(8)
        y: root.tapeY - crop.reach - Style.space(4)
        x: (isStart ? crop.startX : crop.endX) - width / 2

        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.max(1.5, Style.spaceReal(handle.hot ? 2.5 : 1.5))
          height: parent.height
          radius: width / 2
          color: root.foreground
          opacity: handle.hot ? 0.95 : 0.55
          Behavior on width { NumberAnimation { duration: Style.duration(120) } }
          Behavior on opacity { NumberAnimation { duration: Style.duration(120) } }
        }
        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.top: handle.isStart ? parent.top : undefined
          anchors.bottom: handle.isStart ? undefined : parent.bottom
          width: Style.space(handle.hot ? 10 : 8)
          height: Style.space(handle.hot ? 16 : 13)
          radius: width / 2
          color: root.foreground
          border.width: Math.max(1, Style.spaceReal(1.5))
          border.color: root.opaqueSurface
          antialiasing: true
          Behavior on width { NumberAnimation { duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
          Behavior on height { NumberAnimation { duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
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
