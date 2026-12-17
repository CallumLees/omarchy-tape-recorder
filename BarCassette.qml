import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.Commons
import qs.Commons as Commons

// The bar mark: the popout's cassette, small. An outline shell, two hubs,
// and the step along the bottom where the head goes in, drawn at the
// weight of the bar's own glyphs and their height (12 px on the usual
// 16 px canvas).
//
// The design is a 17 x 12 grid: a one-unit wall, five-unit hubs a unit in
// from it, and the step's level line on row 8. It is hinted, as a font is:
// at whatever size and display scale it is drawn, fit() lays it out again
// in whole device pixels (stroke, gaps, hubs and step each rounded, the
// rounding shared out where it shows least) and place() puts it on a whole
// device pixel, so its lines stay crisp at 1.25x and 1.6x as well as at
// 1x and 2x. At 1x it is the grid exactly.
//
// The hubs turn while `spinning`, each at the speed its tape pack sets, as
// on a real deck: the take-up hub starts empty and quick, the full one
// slow, and they trade places as `used` goes from 0 to 1. They spin up
// and coast down rather than switching. At rest a hub is a plain ring;
// while it turns it is a disc parted by four spokes, which close back into
// the ring once it has stopped.
Item {
  id: root

  property color ink: Commons.Color.foreground
  property bool spinning: false
  // How far the tape has gone over from the right hub to the left, 0..1.
  property real used: 0

  // Omarchy before 4.5 has no Style.duration or easeOut: without them
  // motion simply runs at its written length.
  readonly property var easeOut: Style.easeOut || [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]
  function ms(d) { return typeof Style.duration === "function" ? Style.duration(d) : d }

  implicitWidth: 17
  implicitHeight: 12

  // ---- fitting to the device's pixels
  readonly property var shellWindow: QsWindow.window
  readonly property real dpr: shellWindow && shellWindow.devicePixelRatio > 0
    ? shellWindow.devicePixelRatio : Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
  readonly property var g: fit(Math.max(1, height) * dpr / 12)

  function sq(v) { return v * v }

  // The grid laid out again at k device pixels a unit, every length a
  // whole number of pixels. The stroke follows the bar's glyphs (about
  // 1.1 of a unit); the hub, the gaps around it and the room under the
  // step are chosen together to stay closest to the grid's proportions,
  // keeping the ring open.
  function fit(k) {
    var s = Math.max(1, Math.round(1.1 * k))
    var tall = Math.round(12 * k)
    var wide = Math.round(17 * k)
    var hub = Math.round(5 * k)
    var best = null
    for (var d = Math.max(3, hub - 1); d <= hub + 1; d++) {
      if (d - 2 * s < 2) continue
      for (var g1 = 1; g1 <= Math.ceil(2 * k); g1++) {
        for (var g2 = 1; g2 <= Math.ceil(2 * k); g2++) {
          var under = tall - 3 * s - d - g1 - g2
          var between = wide - 2 * s - 2 * g1 - 2 * d
          if (under < 1 || between < s) continue
          var e = 2 * sq(d - 5 * k) + sq(g1 - k) + sq(g2 - k) + sq(under - 2 * k) + sq(between - 3 * k)
          if (best === null || e < best.e) best = { e: e, d: d, g1: g1, g2: g2, under: under, between: between }
        }
      }
    }
    // Too small to keep every part: a unit each, as it comes.
    if (best === null) best = { d: Math.max(3, hub), g1: 1, g2: 1, under: 1, between: s }
    var r = { k: k, s: s, d: best.d, g1: best.g1 }
    r.h = 3 * s + best.d + best.g1 + best.g2 + best.under
    r.w = 2 * s + 2 * best.g1 + 2 * best.d + best.between
    r.hubY = s + best.g1
    r.hubLeft = s + best.g1
    r.hubRight = r.w - s - best.g1 - best.d
    r.stepTop = s + best.g1 + best.d + best.g2
    r.stepBottom = r.h - s
    r.stepX = s + best.g1 + Math.round(2 * k)
    // The legs slope out one across for three down; inset is how far the
    // inner edge sits in from the outer one at the level line's foot.
    r.run = (r.stepBottom - r.stepTop) / 3
    r.inset = s - r.run * s / Math.max(1, r.stepBottom - r.stepTop)
    r.outer = 2 * k
    r.inner = Math.max(0, r.outer - s)
    // Hub: radius, half a spoke, and where a spoke's side meets the rim.
    r.c = best.d / 2
    r.half = s / 2
    r.q = Math.sqrt(r.c * r.c - r.half * r.half)
    return r
  }

  // Puts the glyph's top-left corner on a whole device pixel, centred in
  // the item. Run whenever the item or anything holding it moves.
  function place() {
    if (!root || root.gone) return
    var p = root.parent ? root.parent.mapToItem(null, root.x, root.y) : Qt.point(root.x, root.y)
    var d = root.dpr
    canvas.x = Math.round(p.x * d + (root.width * d - root.g.w) / 2) / d - p.x
    canvas.y = Math.round(p.y * d + (root.height * d - root.g.h) / 2) / d - p.y
  }
  property var watched: []
  // The bar outlives this glyph when the plugin is reloaded: its items
  // must not go on calling into a destroyed one.
  property bool gone: false
  function unwatch() {
    for (var i = 0; i < watched.length; i++) {
      var a = watched[i]
      if (!a) continue
      try {
        a.xChanged.disconnect(root.place)
        a.yChanged.disconnect(root.place)
        if (a !== root) a.parentChanged.disconnect(root.watch)
      } catch (e) {}
    }
    watched = []
  }
  Component.onDestruction: {
    gone = true
    unwatch()
  }
  function watch() {
    if (gone) return
    unwatch()
    var list = []
    for (var a = root; a; a = a.parent) {
      a.xChanged.connect(root.place)
      a.yChanged.connect(root.place)
      if (a !== root) a.parentChanged.connect(root.watch)
      list.push(a)
    }
    watched = list
    place()
  }
  Component.onCompleted: watch()
  onParentChanged: watch()
  onGChanged: place()
  onDprChanged: place()
  onWidthChanged: place()
  onHeightChanged: place()

  // ---- the hubs' motion, in degrees; negative is the way tape winds
  property real angleLeft: 0
  property real angleRight: 0
  property real omegaLeft: 0
  property real omegaRight: 0
  // Tape speed over pack radius gives a hub's turn rate. A full pack is
  // about 2.2 times the radius of a bare hub.
  readonly property real tapeSpeed: 280
  readonly property real packLeft: 1 + Math.max(0, Math.min(1, used)) * 1.2
  readonly property real packRight: 2.2 - Math.max(0, Math.min(1, used)) * 1.2

  // 1 while a hub is still (a ring), 0 while it turns (spokes).
  property bool restLeft: true
  property bool restRight: true
  property real stillLeft: restLeft ? 1 : 0
  property real stillRight: restRight ? 1 : 0
  Behavior on stillLeft {
    id: settlingLeft
    NumberAnimation { duration: root.ms(settlingLeft.targetValue > 0 ? 180 : 120); easing.type: Easing.OutCubic }
  }
  Behavior on stillRight {
    id: settlingRight
    NumberAnimation { duration: root.ms(settlingRight.targetValue > 0 ? 180 : 120); easing.type: Easing.OutCubic }
  }

  FrameAnimation {
    id: motor
    running: root.spinning
    onTriggered: {
      var dt = Math.min(0.1, frameTime)
      // Up to speed over about half a second.
      var k = 1 - Math.exp(-dt / 0.18)
      root.omegaLeft += (root.tapeSpeed / root.packLeft - root.omegaLeft) * k
      root.omegaRight += (root.tapeSpeed / root.packRight - root.omegaRight) * k
      root.angleLeft = (root.angleLeft - root.omegaLeft * dt) % 360
      root.angleRight = (root.angleRight - root.omegaRight * dt) % 360
    }
  }

  // Coming to rest: on to the next square position ahead, decelerating
  // from the speed the hub had, never backing up.
  function settle(anim, angle, omega) {
    var target = Math.floor(angle / 90) * 90
    if (angle - target < 24) target -= 90
    var span = angle - target
    anim.from = angle
    anim.to = target
    // OutCubic leaves at three times its average speed: match the hub's.
    anim.duration = root.ms(Math.max(140, Math.min(900, 3000 * span / Math.max(1, omega))))
    anim.restart()
  }

  onSpinningChanged: {
    if (spinning) {
      stopLeft.stop()
      stopRight.stop()
      restLeft = false
      restRight = false
      return
    }
    settle(stopLeft, angleLeft, omegaLeft)
    settle(stopRight, angleRight, omegaRight)
    omegaLeft = 0
    omegaRight = 0
  }

  NumberAnimation {
    id: stopLeft
    target: root
    property: "angleLeft"
    easing.type: Easing.OutCubic
    onFinished: root.restLeft = true
  }
  NumberAnimation {
    id: stopRight
    target: root
    property: "angleRight"
    easing.type: Easing.OutCubic
    onFinished: root.restRight = true
  }

  Behavior on ink {
    ColorAnimation { duration: root.ms(180); easing.type: Easing.Bezier; easing.bezierCurve: root.easeOut }
  }

  // ---- the drawing, in device pixels
  Item {
    id: canvas
    width: root.g.w
    height: root.g.h
    scale: 1 / root.dpr
    transformOrigin: Item.TopLeft

    // Shell and step, as fills (even-odd), so every edge is a pixel edge.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer

      ShapePath {
        fillColor: root.ink
        fillRule: ShapePath.OddEvenFill
        strokeColor: "transparent"
        strokeWidth: 0

        // Shell: the wall.
        startX: 0; startY: 0
        PathRectangle { x: 0; y: 0; width: root.g.w; height: root.g.h; radius: root.g.outer }
        PathMove { x: root.g.s; y: root.g.s }
        PathRectangle {
          x: root.g.s; y: root.g.s
          width: root.g.w - 2 * root.g.s; height: root.g.h - 2 * root.g.s
          radius: root.g.inner
        }
        // The step: the level line, its legs sloping out to meet the
        // bottom wall.
        PathMove { x: root.g.stepX - root.g.run; y: root.g.stepBottom }
        PathLine { x: root.g.stepX; y: root.g.stepTop }
        PathLine { x: root.g.w - root.g.stepX; y: root.g.stepTop }
        PathLine { x: root.g.w - root.g.stepX + root.g.run; y: root.g.stepBottom }
        PathLine { x: root.g.w - root.g.stepX + root.g.run - root.g.s; y: root.g.stepBottom }
        PathLine { x: root.g.w - root.g.stepX - root.g.inset; y: root.g.stepTop + root.g.s }
        PathLine { x: root.g.stepX + root.g.inset; y: root.g.stepTop + root.g.s }
        PathLine { x: root.g.stepX - root.g.run + root.g.s; y: root.g.stepBottom }
        PathLine { x: root.g.stepX - root.g.run; y: root.g.stepBottom }
      }
    }

    // Hubs: a ring at rest, a disc parted by four spokes while it turns.
    Repeater {
      model: 2
      delegate: Item {
        id: hub
        readonly property real still: index === 0 ? root.stillLeft : root.stillRight
        readonly property real c: root.g.c
        readonly property real h: root.g.half
        readonly property real q: root.g.q
        x: index === 0 ? root.g.hubLeft : root.g.hubRight
        y: root.g.hubY
        width: root.g.d
        height: root.g.d
        rotation: index === 0 ? root.angleLeft : root.angleRight

        // The ring.
        Shape {
          anchors.fill: parent
          visible: hub.still > 0
          opacity: hub.still
          preferredRendererType: Shape.CurveRenderer

          ShapePath {
            fillColor: root.ink
            fillRule: ShapePath.OddEvenFill
            strokeColor: "transparent"
            strokeWidth: 0
            PathAngleArc { centerX: hub.c; centerY: hub.c; radiusX: hub.c; radiusY: hub.c; startAngle: 0; sweepAngle: 360; moveToStart: true }
            PathAngleArc {
              centerX: hub.c; centerY: hub.c
              radiusX: hub.c - root.g.s; radiusY: hub.c - root.g.s
              startAngle: 0; sweepAngle: 360; moveToStart: true
            }
          }
        }

        // The spokes: four quarters of the disc, a stroke apart.
        Shape {
          anchors.fill: parent
          visible: hub.still < 1
          opacity: 1 - hub.still
          preferredRendererType: Shape.CurveRenderer

          ShapePath {
            fillColor: root.ink
            strokeColor: "transparent"
            strokeWidth: 0

            startX: hub.c + hub.h; startY: hub.c - hub.h
            PathLine { x: hub.c + hub.h; y: hub.c - hub.q }
            PathArc { x: hub.c + hub.q; y: hub.c - hub.h; radiusX: hub.c; radiusY: hub.c }
            PathLine { x: hub.c + hub.h; y: hub.c - hub.h }

            PathMove { x: hub.c + hub.h; y: hub.c + hub.h }
            PathLine { x: hub.c + hub.q; y: hub.c + hub.h }
            PathArc { x: hub.c + hub.h; y: hub.c + hub.q; radiusX: hub.c; radiusY: hub.c }
            PathLine { x: hub.c + hub.h; y: hub.c + hub.h }

            PathMove { x: hub.c - hub.h; y: hub.c + hub.h }
            PathLine { x: hub.c - hub.h; y: hub.c + hub.q }
            PathArc { x: hub.c - hub.q; y: hub.c + hub.h; radiusX: hub.c; radiusY: hub.c }
            PathLine { x: hub.c - hub.h; y: hub.c + hub.h }

            PathMove { x: hub.c - hub.h; y: hub.c - hub.h }
            PathLine { x: hub.c - hub.q; y: hub.c - hub.h }
            PathArc { x: hub.c - hub.h; y: hub.c - hub.q; radiusX: hub.c; radiusY: hub.c }
            PathLine { x: hub.c - hub.h; y: hub.c - hub.h }
          }
        }
      }
    }
  }
}
