.pragma library

// The tape between the reels, drawn as one opaque ribbon pleated into the
// recording. Plain Canvas 2D, so it can be rendered off-screen to check.
//
// The tape leaves the top of the left reel, runs level, bends smoothly up
// into the pleats: straight vertical runs, evenly spaced, joined by
// semicircle folds at the top and bottom, each fold as far from the centre
// line as the audio is loud there. Then it bends smoothly back level and
// runs into the top of the right reel. Runs never cross, so one stroke at
// full opacity draws it.
//
// targets() says where each run should be; the deck keeps what is on screen
// in a state and step() eases it there every frame, so runs swing open and
// glide closer together instead of jumping.

var PEAK_RATE = 25          // peaks per second from the recorder
var BASE_BIN = 2            // peaks per pleat at most zoom (80 ms)

// Peaks in decibels so quiet passages still read: -48 dBFS is the floor.
function level(v) {
    if (!(v > 0)) return 0
    var l = (20 * Math.log(v) / Math.LN10 + 48) / 48
    l = l < 0 ? 0 : (l > 1 ? 1 : l)
    return l * l
}

function binPeak(peaks, count, i0, i1) {
    var m = 0
    for (var i = Math.max(0, i0); i < Math.min(count, i1); i++) if (peaks[i] > m) m = peaks[i]
    return m
}

// g: x0, x1 (the gap the pleats sit in), peaks, count, amplitude, pitch
//    (closest spacing between runs), maxPitch (widest; keeps folds tight).
// Returns where every run should be: { runs, per, pitch, a, b, xs, hs }.
// a..b is the stretch the pleats cover, which maps linearly to the take.
//
// Early on every run is BASE_BIN peaks and new runs keep arriving, packing
// closer as the block fills the gap. Once the gap holds as many runs as the
// tape allows, the count stays put and each run stands for a growing slice
// of the take, so the waveform slides along the runs as it is squeezed:
// nothing is ever regrouped, so nothing jumps.
function targets(g) {
    var span = Math.max(1, g.x1 - g.x0)
    var maxRuns = Math.max(2, Math.floor(span / g.pitch))
    var count = Math.max(0, Math.floor(g.count))
    var n = Math.min(maxRuns, Math.ceil(count / BASE_BIN))
    var per = Math.max(BASE_BIN, count / maxRuns)
    var pitch = Math.min(g.maxPitch || span, span / Math.max(n, 1))
    var width = pitch * Math.max(n, 1)
    var mid = (g.x0 + g.x1) / 2
    var a = mid - width / 2
    var xs = [], hs = []
    for (var k = 0; k < n; k++) {
        xs.push(a + (k + 0.5) * pitch)
        var i0 = Math.floor(k * per), i1 = Math.max(i0 + 1, Math.ceil((k + 1) * per))
        hs.push(g.amplitude * level(binPeak(g.peaks, count, i0, i1)))
    }
    return { runs: n, per: per, pitch: pitch, a: a, b: a + width, xs: xs, hs: hs }
}

// Kept for callers that only need the stretch.
function layout(g) {
    var T = targets({ x0: g.x0, x1: g.x1, peaks: [], count: g.count, amplitude: 0,
                      pitch: g.pitch, maxPitch: g.maxPitch })
    return { runs: T.runs, pitch: T.pitch, a: T.a, b: T.b }
}

// What is on screen: run positions, heights and how far each run has
// unfolded, all gliding toward the targets. A new run is born out of the one
// before it (same x, no height) and swings open.
function newState() { return { xs: [], hs: [], gs: [] } }

function retarget(S, T) {
    if (S.xs.length === T.runs) return
    var xs = [], hs = [], gs = []
    for (var k = 0; k < T.runs; k++) {
        if (k < S.xs.length) { xs.push(S.xs[k]); hs.push(S.hs[k]); gs.push(S.gs[k]) }
        else { xs.push(k > 0 ? xs[k - 1] : T.xs[k]); hs.push(0); gs.push(0) }
    }
    S.xs = xs
    S.hs = hs
    S.gs = gs
}

// Eases the state toward the targets; time based, so it looks the same at
// any frame rate. Returns true while anything is still moving.
function step(S, T, dt, rate) {
    retarget(S, T)
    var f = 1 - Math.exp(-dt * rate)
    var moving = false
    for (var k = 0; k < T.runs; k++) {
        var dx = T.xs[k] - S.xs[k], dh = T.hs[k] - S.hs[k]
        var dg = 1 - S.gs[k]
        if (Math.abs(dx) > 0.05 || Math.abs(dh) > 0.05 || dg > 0.002) moving = true
        S.xs[k] += dx * f
        S.hs[k] += dh * f
        S.gs[k] += dg * f
    }
    return moving
}

function snap(S, T) {
    S.xs = T.xs.slice()
    S.hs = T.hs.slice()
    S.gs = T.xs.map(function() { return 1 })
}

// g: cy (the tape line), leftX, rightX (where the tape leaves each reel's
// top), xs, hs (runs on screen), lead (the widest bend into and out of the
// pleats). One path: level off the left reel, a smooth bend up into the
// first run, vertical runs joined by semicircle folds, a smooth bend out of
// the last run, level into the right reel.
function tracePath(ctx, g) {
    var cy = g.cy
    var xs = g.xs, hs = g.hs, gs = g.gs
    var n = xs.length
    var C = 0.5523                     // cubic handle for a quarter circle
    ctx.beginPath()
    ctx.moveTo(g.leftX, cy)
    if (n < 2) {
        ctx.lineTo(g.rightX, cy)
        return
    }
    function foldR(k) { return Math.max(0.5, (xs[k + 1] - xs[k]) / 2) }
    // Fold k joins run k to run k+1; even folds turn at the top. While run
    // k+1 is unfolding, the fold swings out from the centre line.
    function foldY(k) {
        var r = foldR(k)
        var h = Math.max(hs[k] * (gs ? gs[k + 1] : 1), hs[k + 1], r)
        return k % 2 === 0 ? cy - (h - r) : cy + (h - r)
    }

    // Bend in: leave the level tape and turn up into run 0.
    var x = xs[0]
    var y0 = foldY(0)
    var room = Math.max(0, cy - y0)
    var R = Math.max(0.5, Math.min(g.lead, room, x - g.leftX - 1))
    ctx.lineTo(x - R, cy)
    ctx.bezierCurveTo(x - R + R * C, cy, x, cy - R + R * C, x, cy - R)
    for (var k = 0; k < n - 1; k++) {
        var y = foldY(k)
        var up = k % 2 === 0 ? -1 : 1
        var r = foldR(k)
        var k4 = r * 4 / 3
        x = xs[k]
        ctx.lineTo(x, y)
        var nx = xs[k + 1]
        ctx.bezierCurveTo(x, y + up * k4, nx, y + up * k4, nx, y)
    }
    // Bend out: the last run comes back to the line and turns level.
    x = xs[n - 1]
    var yl = foldY(n - 2)
    var fromAbove = (n - 2) % 2 === 0
    room = Math.abs(cy - yl)
    R = Math.max(0.5, Math.min(g.lead, room, g.rightX - x - 1))
    var s = fromAbove ? 1 : -1         // direction the last run travels
    ctx.lineTo(x, cy - s * R)
    ctx.bezierCurveTo(x, cy - s * R + s * R * C, x + R - R * C, cy, x + R, cy)
    ctx.lineTo(g.rightX, cy)
}

function strokeTape(ctx, g, face, edge) {
    var w = g.tapeWidth
    tracePath(ctx, g)
    if (edge && g.edgeWidth > 0) {
        ctx.strokeStyle = edge
        ctx.lineWidth = w + 2 * g.edgeWidth
        ctx.stroke()
    }
    ctx.strokeStyle = face
    ctx.lineWidth = w
    ctx.stroke()
}

// Also: a, b (the stretch, for the selection), selStart, selEnd (0..1 of the
// take, or null), colors { face, edge, dimFace, dimEdge }.
function paint(ctx, g) {
    ctx.clearRect(0, 0, g.w, g.h)
    ctx.globalAlpha = 1
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    var hasSel = g.selStart !== undefined && g.selStart !== null && g.xs.length >= 2
    if (!hasSel) {
        strokeTape(ctx, g, g.colors.face, g.colors.edge)
        return
    }
    // Outside the selection the same tape, in muted colours; inside, full.
    strokeTape(ctx, g, g.colors.dimFace, g.colors.dimEdge)
    var a = g.a + (g.b - g.a) * g.selStart
    var b = g.a + (g.b - g.a) * g.selEnd
    ctx.save()
    ctx.beginPath()
    ctx.rect(a, 0, Math.max(0, b - a), g.h)
    ctx.clip()
    strokeTape(ctx, g, g.colors.face, g.colors.edge)
    ctx.restore()
}
