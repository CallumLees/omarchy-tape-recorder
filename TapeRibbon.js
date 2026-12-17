.pragma library

// The tape between the reels, drawn as one opaque strand folded into the
// waveform: near-vertical runs with a subtle lean and slightly varied fold
// widths and heights, joined by round folds at the top and bottom. Each
// fold reaches as far from the centre line as the audio is loud there, and
// the folds span the whole take, zooming out as it grows. Plain Canvas 2D,
// so it can be rendered off-screen to check.
//
// The tape is opaque, stroked in order with a thin dark edge. The variation
// is seeded by each run's id, so nothing jitters from frame to frame.
//
// The deck keeps one state per take: advance() lays down new runs, eases
// the zoom and springs new runs' heights every frame, so new folds drop in
// and settle and the take compresses smoothly as it grows. snap() jumps
// straight there.

var PEAK_RATE = 25          // peaks per second from the recorder
var BASE_BIN = 2            // peaks per pleat at most zoom (80 ms)

// Peaks in decibels so quiet passages still read: -48 dBFS is the floor.
// Below about -43 dBFS is room tone, not signal: gate it to exactly flat,
// ramping in above that, so silence draws as a straight tape, no squiggle.
function level(v) {
    if (!(v > 0)) return 0
    var l = (20 * Math.log(v) / Math.LN10 + 48) / 48
    l = l < 0 ? 0 : (l > 1 ? 1 : l)
    if (l < 0.1) return 0
    var g = (l - 0.1) / 0.2
    g = g > 1 ? 1 : g
    return l * l * g * g * (3 - 2 * g)
}

// Loudest level in a window of the take whose edges can fall between
// peaks: a peak only partly inside counts for that part, so as the windows
// slide (the take growing) heights change smoothly instead of jumping.
function windowLevel(peaks, count, a, b) {
    var m = 0
    var i0 = Math.max(0, Math.floor(a)), i1 = Math.min(count, Math.ceil(b))
    for (var i = i0; i < i1; i++) {
        var part = Math.min(i + 1, b) - Math.max(i, a)
        if (part <= 0) continue
        var v = level(peaks[i]) * Math.min(1, part)
        if (v > m) m = v
    }
    return m
}

function binPeak(peaks, count, i0, i1) {
    var m = 0
    for (var i = Math.max(0, i0); i < Math.min(count, i1); i++) if (peaks[i] > m) m = peaks[i]
    return m
}

// ---- the fold model
//
// The take is laid down as runs (one stroke of the tape each), BASE_BIN
// peaks apiece. A run is a stable object: once its stretch of the take is
// complete its height never changes, and every random variation is seeded
// by its index, which never changes either. Only the newest run, still
// being recorded, grows as sound arrives.
//
// Placement is a plain zoom: run k sits at (k + 0.5) / N of the stretch
// the take covers, N being the take's length in runs (following it on a
// critically damped spring, so the zoom moves at an even pace). Early on the stretch starts at the left reel at the widest
// spacing and grows rightward; once it fills the gap the whole take
// compresses uniformly as it grows, at any length.
//
// g: x0, x1 (the gap the runs sit in), peaks, count, amplitude, maxPitch
//    (widest spacing between runs).

var ZOOM_RATE = 14          // how tightly the zoom follows the take (1/s)
var RISE = 0.36             // seconds a new fold takes to rise out of the tape

function newState() {
    return { runs: [], count: 0, nc: 0, vn: 0, active: 0,
             hist: zeros(HIST_BINS), hn: 0,
             xs: [], hs: [], vh: [], gs: [], ag: [],
             T: { a: 0, b: 0, pitch: 1, xs: [], hs: [] } }
}

function resetState(S) {
    var f = newState()
    for (var key in f) S[key] = f[key]
}

function zeros(n) { var a = new Array(n); for (var i = 0; i < n; i++) a[i] = 0; return a }

// ---- telling sound from the room
//
// Every microphone hisses at its own level, and a hiss that hovers round
// any fixed threshold draws as dots along the level tape. So the take
// measures its own floor (the quietest tenth of its runs), and a run only
// counts as sound if it clears that floor by a margin, together with the
// runs around it. Then anything left that is both short and low on screen
// is laid flat too: what is drawn is either level tape or a fold tall or
// wide enough to read as one. Nothing in between is ever a target.
var HIST_BINS = 250
var HIST_STEP = 0.004       // of level: the histogram spans 0 to 1
var GATE_MAX = 0.2          // the gate stays under this while there is louder sound to protect
var GATE_LOUD = 0.3         // ...or this, when that sound is loud
var GATE_STEADY = 0.45      // ...or this, when all there is is one steady low level
function noteLevel(S, lv) {
    var b = Math.floor(lv / HIST_STEP)
    S.hist[b < 0 ? 0 : (b >= HIST_BINS ? HIST_BINS - 1 : b)]++
    S.hn++
}
function gateLevel(S) {
    if (S.hn < 1) return 0.015
    var lo = S.hn * 0.1, hi = S.hn * 0.9, seen = 0, p10 = -1, p90 = HIST_BINS - 1
    for (var b = 0; b < HIST_BINS; b++) {
        seen += S.hist[b]
        if (p10 < 0 && seen >= lo) p10 = b
        if (seen >= hi) { p90 = b; break }
    }
    p10 *= HIST_STEP; p90 = (p90 + 1) * HIST_STEP
    var gate = 3 * p10 + 0.015
    // A low level that barely moves is the room itself: the gate goes
    // right over it. (Only when low: steady music is not the room.)
    // Otherwise the gate stops short of the sound there is to show.
    if (S.hn >= 6 && p90 <= 2 * p10 && gate <= GATE_STEADY) return gate
    return Math.min(gate, Math.max(GATE_MAX, Math.min(GATE_LOUD, 0.6 * p90)))
}
// The height (px) each run is bound for: 0 for the room, its loudness for
// sound, never less than `low` (the least a fold can be and read as one).
function heights(S, g, pitch) {
    var runs = S.runs, n = runs.length, amp = g.amplitude
    var tw = g.tapeWidth || 2.4
    var low = tw * 2.5
    var gate = Math.max(low, gateLevel(S) * amp)
    var hs = new Array(n), k
    var sum = 0
    for (k = 0; k < Math.min(n, 2); k++) sum += runs[k].lv
    var k0 = 0, k1 = Math.min(n, 2)         // window [k0, k1) holds runs k-2 .. k+2
    var a = -1, peak = 0
    for (k = 0; k <= n; k++) {
        var on = false
        if (k < n) {
            if (k + 2 < n && k1 < k + 3) { sum += runs[k1].lv; k1++ }
            if (k0 < k - 2) { sum -= runs[k0].lv; k0++ }
            var h = runs[k].lv * amp, m = sum / (k1 - k0) * amp
            on = h > gate && (m > gate || h > 3 * gate)
            hs[k] = on ? h : 0
        }
        if (on) {
            if (a < 0) { a = k; peak = 0 }
            if (hs[k] > peak) peak = hs[k]
        } else if (a >= 0) {
            // A stretch of sound ends here: keep it only if it will read.
            if ((k - a) * pitch < BLIP_W && peak < tw * BLIP_H)
                for (var j = a; j < k; j++) hs[j] = 0
            a = -1
        }
    }
    return hs
}
var BLIP_W = 24             // px: a stretch of sound narrower than this...
var BLIP_H = 5              // ...and lower than this many tape widths lies flat

function rangeLevel(peaks, i0, i1) {
    var m = 0
    for (var i = i0; i < i1; i++) { var v = level(peaks[i]); if (v > m) m = v }
    return m
}

// Lay down whatever the take has grown by since the last call.
function sync(S, g) {
    var count = Math.max(0, Math.floor(g.count))
    if (count < S.count || count === 0) resetState(S)
    S.count = count
    var peaks = g.peaks
    for (;;) {
        var last = S.runs.length ? S.runs[S.runs.length - 1] : null
        if (last && last.open) {
            if (count - last.t0 >= BASE_BIN) {
                last.t1 = last.t0 + BASE_BIN
                last.lv = rangeLevel(peaks, last.t0, last.t1)
                last.open = false
                noteLevel(S, last.lv)
                continue
            }
            if (count > last.t1) {
                last.lv = Math.max(last.lv, rangeLevel(peaks, last.t1, count))
                last.t1 = count
            }
            break
        }
        var end = last ? last.t1 : 0
        if (count <= end) break
        // (No further than one run: reaching to the take's end here made
        // opening the popout on a long take take seconds.)
        var upTo = Math.min(count, end + BASE_BIN)
        S.runs.push({ t0: end, t1: upTo, lv: rangeLevel(peaks, end, upTo), open: true })
        S.hs.push(0); S.vh.push(0); S.gs.push(0); S.ag.push(0)
    }
}

// Where every run sits for a (fractional) run count nc.
function layout(S, g, nc) {
    var runs = S.runs, n = runs.length
    var span = Math.max(1, g.x1 - g.x0)
    var N = Math.max(nc, 1e-3)
    var width = Math.min(span, (g.maxPitch || span) * N)
    var pitch = width / N
    var a = g.x0
    var xs = new Array(n), hs = heights(S, g, pitch)
    for (var k = 0; k < n; k++) xs[k] = a + (k + 0.5) * pitch
    return { a: a, b: a + width, pitch: pitch, xs: xs, hs: hs }
}

// The zoom eases toward the run count; heights spring (a little
// underdamped, so a new run drops in and settles). Only the newest runs
// are still settling, so the cost per frame doesn't grow with the take.
// Returns true while anything is still moving.
function advance(S, g, dt) {
    sync(S, g)
    var n = S.runs.length
    var goal = S.count / BASE_BIN
    var steps = Math.max(1, Math.ceil(dt / (1 / 120)))
    var h = dt / steps
    for (var i = 0; i < steps; i++) {
        S.vn += (ZOOM_RATE * ZOOM_RATE * (goal - S.nc) - 2 * ZOOM_RATE * S.vn) * h
        S.nc += S.vn * h
    }
    if (Math.abs(goal - S.nc) < 1e-4 && Math.abs(S.vn) < 1e-3) { S.nc = goal; S.vn = 0 }
    var T = layout(S, g, S.nc)
    S.T = T
    S.xs = T.xs
    // S.hs is deliberately not assigned from T.hs: it is the spring state,
    // carried across frames (sync pushes a 0 for each new run), and the
    // loop below springs it toward T.hs. Assigning T.hs here would snap
    // the heights to target every frame and kill the spring.
    var kh = 160, ch = 2 * 0.62 * Math.sqrt(kh)
    var moving = S.nc !== goal
    var first = -1
    // A settled run whose target has since moved (the floor rose, or the
    // zoom made a stretch too small to read) springs to the new one.
    var lim = Math.min(S.active, n)
    for (var q = 0; q < lim; q++) if (T.hs[q] !== S.hs[q]) { S.active = q; break }
    for (var k = Math.min(S.active, n); k < n; k++) {
        for (i = 0; i < steps; i++) {
            S.vh[k] += (kh * (T.hs[k] - S.hs[k]) - ch * S.vh[k]) * h
            S.hs[k] += S.vh[k] * h
        }
        // How far in the run is: a smooth ramp over RISE seconds, so the
        // fold at the very end of the take is still almost flat. (The tape
        // leaves that fold for the reel, from above or below it by turns:
        // if the fold stood tall already, the way out would flick from
        // side to side with every new fold.)
        S.ag[k] = Math.min(1, S.ag[k] + dt / RISE)
        S.gs[k] = S.ag[k] * S.ag[k] * (3 - 2 * S.ag[k])
        if (S.runs[k].open || Math.abs(T.hs[k] - S.hs[k]) > 0.002 || Math.abs(S.vh[k]) > 0.05 || S.gs[k] < 0.999) {
            moving = true
            if (first < 0) first = k
        } else if (first < 0) {
            // Settled for good: exactly on its height from now on.
            S.hs[k] = T.hs[k]; S.vh[k] = 0; S.gs[k] = 1
        }
    }
    S.active = first < 0 ? n : first
    return moving
}

// Jump straight to the take (popout opening, reduced motion).
function snap(S, g) {
    sync(S, g)
    var n = S.runs.length
    S.nc = S.count / BASE_BIN
    S.vn = 0
    var T = layout(S, g, S.nc)
    S.T = T
    S.xs = T.xs
    S.hs = T.hs.slice()
    S.vh = T.xs.map(function() { return 0 })
    S.gs = T.xs.map(function() { return 1 })
    S.ag = S.gs.slice()
    S.active = n
}

// The take maps linearly onto the tape: run k covers peaks
// [k, k + 1) * BASE_BIN, run k's lane is [a + k * pitch, a + (k + 1) * pitch].
function fracToX(S, f) {
    var T = S.T
    if (!S.count) return T.a
    var t = Math.max(0, Math.min(1, f)) * S.count / BASE_BIN
    return Math.min(T.b, T.a + t * T.pitch)
}

function xToFrac(S, x) {
    var T = S.T
    if (!S.count) return 0
    var t = (x - T.a) / Math.max(1e-6, T.pitch) * BASE_BIN / S.count
    return Math.max(0, Math.min(1, t))
}

// Stroke width for a spacing: thinner as runs crowd, down to MIN_STROKE,
// so the pleats stay readable longer. Past that the runs touch and blend.
var MIN_STROKE = 1
function strokeFor(pitch, tw) {
    var w = pitch / 2.6
    w = w > tw ? tw : (w < MIN_STROKE ? MIN_STROKE : w)
    // Close to the fill spacing the strokes swell until they just touch
    // (no gaps, so no dark seams between them), so the strand hands over
    // to the filled band without any change in texture.
    var t = (CLOSE_FROM - pitch) / (CLOSE_FROM - FILL_PITCH)
    t = t < 0 ? 0 : (t > 1 ? 1 : t)
    t = t * t * (3 - 2 * t)
    var c = pitch * (1 + 0.06 * t) * t
    return c > w ? c : w
}

// From afar the folds read as a smooth waveform. As runs crowd, every
// fold's height warps (smoothstep on the spacing) from its own loudness to
// a smooth envelope of the take around it, so the strand itself bends into
// the waveform shape: no crossfade, one strand all the way. Once the runs
// are packed far tighter than a stroke (FILL_PITCH), the strand's outline
// is exactly the envelope band, so that band is filled instead of stroking
// thousands of runs.
var MORPH_FROM = 2.9        // spacing (px) where the warp starts
var MORPH_TO = 1.7          // spacing (px) where the folds sit on the envelope
var CLOSE_FROM = 2.3        // spacing (px) where strokes start to swell shut
var FILL_PITCH = 1.7        // spacing (px) below which the band is filled
function morphAmount(pitch) {
    var t = (MORPH_FROM - pitch) / (MORPH_FROM - MORPH_TO)
    t = t < 0 ? 0 : (t > 1 ? 1 : t)
    return t * t * (3 - 2 * t)
}

// The take's smooth envelope, sampled every pixel along the tape: a
// loudness-weighted average (power 4, so it follows the peaks) of the runs
// under a soft bell a little wider than a pixel or a run spacing. It
// depends only on where the runs are, so as the take zooms out it changes
// smoothly too: no buckets, nothing jumps.
function envelope(g, w) {
    var xs = g.xs, hs = g.hs
    var n = xs.length
    var p = Math.max(1e-6, g.pitch)
    var x0 = xs[0] - w / 2, x1 = xs[n - 1] + w / 2
    // Samples on whole pixels (fixed on screen, so a sample only changes
    // as the runs under it move), plus the two ends.
    var base = Math.ceil(x0), last = Math.floor(x1)
    var X = [x0]
    for (var xi = base; xi <= last; xi++) if (xi > x0 && xi < x1) X.push(xi)
    X.push(x1)
    var cols = X.length - 1
    var sigma = Math.max(2.4, 2 * p)
    // Bell (1 - u^2)^8, about exp(-8 u^2): its tail fades out so softly
    // that even the 4th root of a far-off loud run's weight stays smooth.
    var R = 4 * sigma
    var e = new Array(cols + 1)
    // Packed tighter than a quarter pixel, the runs are first shared out
    // between quarter-pixel bins (each split between its two nearest, so
    // nothing jumps as they move), so the cost stays flat on long takes.
    var px = xs, pw = null, ph = null, m = n
    if (p < 0.25) {
        var bw = 0.25, b0 = x0 - R - bw
        m = Math.ceil((x1 + R + bw - b0) / bw) + 2
        px = new Array(m); pw = new Array(m); ph = new Array(m)
        for (var i = 0; i < m; i++) { px[i] = b0 + i * bw; pw[i] = 0; ph[i] = 0 }
        for (var r = 0; r < n; r++) {
            var pos = (xs[r] - b0) / bw
            var bi = Math.floor(pos), fr = pos - bi
            var h2 = hs[r] * hs[r], h4 = h2 * h2
            pw[bi] += 1 - fr; ph[bi] += (1 - fr) * h4
            pw[bi + 1] += fr; ph[bi + 1] += fr * h4
        }
    }
    var step = pw ? 0.25 : p
    for (var c = 0; c <= cols; c++) {
        var x = X[c]
        var j0 = Math.max(0, Math.ceil((x - R - px[0]) / step))
        var j1 = Math.min(m - 1, Math.floor((x + R - px[0]) / step))
        var sw = 0, sh = 0
        for (var j = j0; j <= j1; j++) {
            var u = (px[j] - x) / R
            if (u <= -1 || u >= 1) continue
            var k = 1 - u * u
            k *= k; k *= k; k *= k
            if (pw) { sw += k * pw[j]; sh += k * ph[j] }
            else { var h = hs[j]; h *= h; sw += k; sh += k * h * h }
        }
        e[c] = sw > 0 ? Math.sqrt(Math.sqrt(sh / sw)) : 0
        e[c] = quiet(taperH(g, x, e[c]), g.tapeWidth, e[c])
    }
    skirts(g, X, e)
    return { X: X, cols: cols, e: e, first: X.length > 2 ? X[1] : x1 }
}

// Where sound gives way to silence the envelope stops dead: a wall beside
// the level tape. Each silent stretch gets a skirt at either end instead,
// the waveform easing down onto the tape the way it does at the take's
// ends. A skirt is as long as its height asks, but never reaches the
// middle of a gap between two sounds, so the gap still closes to the tape.
var SKIRT_MIN = 3           // a silent stretch narrower than this (px) is just a dip
function skirts(g, X, e) {
    var xs = g.xs, hs = g.hs, n = xs.length, N = X.length - 1
    if (n < 2 || N < 2) return
    var p = Math.max(1e-6, g.pitch), thr = g.tapeWidth * 2
    var src = e.slice()
    function at(x) {
        if (x <= X[0]) return src[0]
        if (x >= X[N]) return src[N]
        var i = Math.min(N - 1, Math.max(0, Math.floor(x - X[1]) + 1))
        while (i > 0 && X[i] > x) i--
        while (i < N - 1 && X[i + 1] < x) i++
        var d = X[i + 1] - X[i]
        return src[i] + (src[i + 1] - src[i]) * (d > 0 ? (x - X[i]) / d : 0)
    }
    function fall(u) { return u >= 1 ? 0 : (u <= 0 ? 1 : 1 - smoother(u)) }
    var c = 0, k = 0
    while (k < n) {
        if (hs[k] >= thr) { k++; continue }
        var ka = k
        while (k < n && hs[k] < thr) k++
        var kb = k - 1
        var xa = xs[ka] - p / 2, xb = xs[kb] + p / 2, G = xb - xa
        if (G < SKIRT_MIN) continue
        var first = ka === 0, last = kb === n - 1
        var hl = first ? 0 : at(xa), hr = last ? 0 : at(xb)
        var room = first || last ? G : G * 0.45
        var Ll = Math.min(8 + 0.45 * hl, room), Lr = Math.min(8 + 0.45 * hr, room)
        while (c < N && X[c] <= xa) c++
        for (; c <= N && X[c] < xb; c++) {
            var v = 0
            if (hl > 0 && Ll > 0) v = hl * fall((X[c] - xa) / Ll)
            if (hr > 0 && Lr > 0) v = Math.max(v, hr * fall((xb - X[c]) / Lr))
            if (v > e[c]) e[c] = v
        }
    }
}

function envAt(env, x) {
    var X = env.X, N = env.cols
    if (x <= X[0]) return env.e[0]
    if (x >= X[N]) return env.e[N]
    var i = x < env.first ? 0 : Math.min(N - 1, Math.floor(x) - env.first + 1)
    var d = X[i + 1] - X[i]
    return env.e[i] + (env.e[i + 1] - env.e[i]) * (d > 0 ? (x - X[i]) / d : 0)
}

// Room tone sits just over the level gate: a few pixels of height that
// come and go. Drawn as folds that low they are a row of beads along the
// tape, so heights under two tape widths lie flat, easing in to their
// true size by four and a half. `ref` is the height that decides.
function quiet(H, tw, ref) {
    var t = (ref - tw * 1.2) / (tw * 1.2)
    if (t <= 0) return 0
    if (t >= 1) return H
    return H * t * t * (3 - 2 * t)
}

// Same numbers for the same run every frame.
function rnd(k, salt) {
    var v = Math.sin(k * 12.9898 + salt * 78.233) * 43758.5453
    return v - Math.floor(v)
}

// Where each run's top and bottom ends sit, in its own lane. The lean
// and the shift are clamped to the clear space beside the run, so as runs
// crowd the variation shrinks to nothing instead of strands crossing.
function laneEnds(g) {
    var xs = g.xs, hs = g.hs, gs = g.gs
    var n = xs.length
    var p = Math.max(0.01, g.pitch)
    var w = g.strokeW || g.tapeWidth
    var st = g.style || {}
    var LEAN_DEG = st.leanDeg !== undefined ? st.leanDeg : 4.5
    var SHIFT = st.shift !== undefined ? st.shift : 0.14
    var minC = 2 * w                           // centre to centre: one stroke clear
    var hj = [], top = [], bot = []
    for (var k = 0; k < n; k++) {
        var gk = gs ? gs[k] : 1
        hj.push(foldJitter(k, n))
        var sl = k > 0 ? xs[k] - xs[k - 1] : Infinity
        var sr = k < n - 1 ? xs[k + 1] - xs[k] : Infinity
        var space = Math.min(sl, sr)
        if (space === Infinity) space = p
        var room = Math.max(0, (space - minC) / 2)  // how far an end may move
        var len = Math.max(w, 2 * hs[k])
        var lean = Math.tan((rnd(k, 1) * 2 - 1) * LEAN_DEG * Math.PI / 180) * len * gk
        var shift = (rnd(k, 11) * 2 - 1) * SHIFT * space * gk
        var t = shift + lean / 2, b = shift - lean / 2
        top.push(xs[k] + (t < -room ? -room : (t > room ? room : t)))
        bot.push(xs[k] + (b < -room ? -room : (b > room ? room : b)))
    }
    return { top: top, bot: bot, hj: hj }
}

// Fold k (after run k) is a little lower than the loudness, seeded by the
// run it leads into.
function foldJitter(k, n) { return 0.84 + rnd(k + 1 < n ? k + 1 : k, 4) * 0.16 }

// Height of fold k (joining run k and k + 1), from the centre line.
function foldHeight(hs, gs, k, n) {
    var g1 = gs ? gs[k + 1] : 1
    var a = hs[k], b = hs[k + 1]
    return (a > b ? a : b) * g1 * foldJitter(k, n)
}

// The strand as drawable pieces, oldest first. Each piece is a list of path
// ops; `edge` says whether it gets the dark edge (the folds do; the level
// tape near the reels doesn't, so it runs onto the reel rims clean), and
// `w` / `taper` its stroke width (the level tape is full width, the runs
// may be thinner; the bends between taper from one to the other).
// g: cy, leftX, rightX (where the level tape starts and ends: the guide
// rollers), left, right (the way round each reel and roller, from lead()),
// xs, hs, gs,
// pitch, lead (widest bend into and out of the pile), tapeWidth, strokeW.
// With leadsOnly, just the level tape and the two bends (the band draws
// the runs).
function build(g, leadsOnly) {
    var cy = g.cy, xs = g.xs, hs = g.hs, gs = g.gs
    var n = xs.length
    var tw = g.tapeWidth
    var w = g.strokeW || tw
    var C = 0.5523
    var pieces = []
    // Off the left reel: round its pack, across to the guide roller, under
    // it, then level. The same the other way onto the right reel. Without
    // leads (g.left, g.right from lead()), just level from leftX to rightX.
    var L = g.left, R = g.right
    var leftIn, rightOut
    if (L) {
        var la = Math.atan2(L.ty - L.py, L.tx - L.px)
        leftIn = [["arc", L.px, L.py, L.pr, la, la + 2 * Math.PI, false],
                  ["line", L.rx, L.ry],
                  ["arc", L.gx, L.gy, L.gr, L.a, Math.PI / 2, true]]
    } else {
        leftIn = [["move", g.leftX, cy]]
    }
    if (R) {
        var ra = Math.atan2(R.ty - R.py, R.tx - R.px)
        rightOut = [["arc", R.gx, R.gy, R.gr, Math.PI / 2, R.a, true],
                    ["line", R.tx, R.ty],
                    ["arc", R.px, R.py, R.pr, ra, ra + 2 * Math.PI, false]]
    } else {
        rightOut = []
    }

    if (n < 2) {
        leftIn.push(["line", g.rightX, cy])
        pieces.push({ ops: leftIn.concat(rightOut), edge: false, w: tw })
        return pieces
    }

    if (leadsOnly) {
        pieces.push({ ops: leftIn.concat([["line", g.rightX, cy]]).concat(rightOut), edge: false, w: tw })
        return pieces
    }

    // Every run keeps to its own lane: near vertical with a subtle lean
    // (a few degrees), a little shift that varies the fold widths, and a
    // little height jitter, all seeded by the run's index and eased in as
    // it settles. Neighbouring strands never cross: the variation is
    // clamped to the clear space beside each run.
    var ends = laneEnds(g)
    var env = g.env || null
    var morph = g.morph || 0
    function topX(k) { return ends.top[k] }
    function botX(k) { return ends.bot[k] }
    // Fold k joins run k and run k + 1: even folds at the top, round like
    // a semicircle; quiet folds flatten instead of rising past the loudness.
    function shape(f, H) {
        // No floor on the fold radius: at H=0 the fold must vanish onto the
        // centre line, not bounce a stroke-width above and below it. And a
        // fold shallower than the tape's own width is near-silence beading
        // along the tape, one dot per run: below that it lies flat instead.
        // (Against tw, not the thinned stroke w: crowded runs bead too.)
        if (H < tw * 0.9) H = 0
        var ry = Math.min(f.rf, H)
        f.ry = ry
        f.H = Math.max(H, ry)               // height of the apex over the centre line
        f.y = cy + f.s * Math.max(0, H - ry)
        f.k4 = ry * 4 / 3
    }
    function fold(k) {
        var up = k % 2 === 0
        var x1 = up ? topX(k) : botX(k)
        var x2 = up ? topX(k + 1) : botX(k + 1)
        // Judged with the folds either side, so one blip of room tone on
        // its own stays flat while a quiet sound that lasts still shows.
        var own = foldHeight(hs, null, k, n)
        var H = taperH(g, (x1 + x2) / 2, own)
        if (env) H += (envAt(env, (x1 + x2) / 2) - H) * morph
        // A fold rises with its newer run, whatever height it is bound for.
        if (gs) H *= gs[k + 1]
        var f = { x1: x1, x2: x2, s: up ? -1 : 1, rf: Math.max(w * 0.5, (x2 - x1) / 2) }
        shape(f, H)
        return f
    }
    var folds = []
    var k
    for (k = 0; k < n - 1; k++) folds.push(fold(k))

    // The two ends. The first and last folds are half folds: the strand
    // comes up from the level tape in one wide S to the first fold's apex,
    // and leaves the last fold's apex the same way. If the S cannot be
    // gentle in the room there is, that fold is made shallower.
    var fa = folds[0], fz = folds[n - 2]
    var axA = (fa.x1 + fa.x2) / 2, axZ = (fz.x1 + fz.x2) / 2
    var kA = apexK(fa.rf, fa.ry), kZ = apexK(fz.rf, fz.ry)
    var availA = axA - g.leftX - 4, availZ = g.rightX - axZ - 4
    var cA = endCurve(kA, fa.H, availA)
    var cZ = endCurve(kZ, fz.H, availZ)
    if (fa === fz) {
        var Hm = Math.min(cA.H, cZ.H)
        cA = endCurve(kA, Hm, availA)
        cZ = endCurve(kZ, Hm, availZ)
        shape(fa, Hm)
    } else {
        if (cA.H < fa.H) shape(fa, cA.H)
        if (cZ.H < fz.H) shape(fz, cZ.H)
    }
    function apexY(f) { return cy + f.s * f.H }

    // Lead in: round the reel, under the roller, level, then the S up to
    // the first fold's apex. Each piece runs a little way into the next,
    // so no seam shows between them.
    var inPts = []
    for (var pi = cA.pts.length - 1; pi >= 0; pi--)
        inPts.push([axA - cA.pts[pi][0], apexY(fa) - fa.s * cA.pts[pi][1]])
    inPts.push([axA + LAP, apexY(fa)])
    leftIn.push(["line", Math.min(inPts[0][0] + LAP, axA), cy])
    pieces.push({ ops: leftIn, edge: false, w: tw })
    pieces.push({ ribbon: inPts, taper: [tw, w], growEdge: "start" })

    // All the runs and folds are one path from the first fold's apex to
    // the last one's, stroked edge first and face second, so where runs
    // crowd and touch the tape reads solid.
    // (Drawn a few folds at a time: one long path that doubles back on
    // itself hundreds of times takes the canvas many times longer to
    // stroke than the same path in short lengths. Each length ends in a
    // round cap buried in the next, so the joins do not show.)
    // A length never ends on a flat stretch, and a flat stretch is one
    // line however many runs it covers: every joint or overlap along a thin
    // level line shows as a bead, one per run. Lengths meet end to end,
    // square, at a fold's apex.
    var ops = null, held = 0
    for (k = 1; k < n - 1; k++) {
        var pa = folds[k - 1]
        if (!ops || (held >= CHUNK && pa.ry > 0)) {
            ops = [["move", (pa.x1 + pa.x2) / 2, apexY(pa)]]
            pieces.push({ ops: ops, edge: true, w: w, cap: "butt" })
            held = 0
        }
        var lastOp = ops[ops.length - 1]
        if (pa.ry <= 0 && folds[k].ry <= 0 && lastOp[0] === "line" && lastOp.flat)
            lastOp[1] = (folds[k].x1 + folds[k].x2) / 2
        else {
            span(ops, pa, folds[k], cy)
            if (pa.ry <= 0 && folds[k].ry <= 0) ops[ops.length - 1].flat = true
        }
        held++
    }
    // Out: from the last fold's apex, the S down to the level tape.
    var outPts = [[axZ - LAP, apexY(fz)]]
    for (var qi = 0; qi < cZ.pts.length; qi++)
        outPts.push([axZ + cZ.pts[qi][0], apexY(fz) - fz.s * cZ.pts[qi][1]])
    var tx = outPts[outPts.length - 1][0]
    pieces.push({ ribbon: outPts, taper: [w, tw], growEdge: "end" })
    pieces.push({ ops: [["move", Math.max(tx - LAP, axZ), cy], ["line", g.rightX, cy]].concat(rightOut), edge: false, w: tw })
    return pieces
}

var LAP = 0.75              // how far a piece runs into the next (px)
var CHUNK = 2               // folds stroked as one path

// The strand from one fold's apex to the next one's: the rest of the first
// fold, the run between them, and the start of the second. Where the take
// goes quiet a fold lies flat on the centre line: the run into or out of
// it turns the corner on a round, and a quiet stretch is one straight line
// (not a run at a time, which left a tick at each).
function span(ops, pf, f, cy) {
    var C = 0.5523
    var pFlat = pf.ry <= 0, fFlat = f.ry <= 0
    var ax = (pf.x1 + pf.x2) / 2, bx = (f.x1 + f.x2) / 2
    if (pFlat && fFlat) { ops.push(["line", bx, cy]); return }
    if (!pFlat && !fFlat) {
        // Out of the first fold along its handle, into the second along
        // its own.
        ops.push(cubicTo(subCubic(bez(pf), 0.5, 1)))
        var L = Math.max(1, Math.abs(f.y - pf.y)) / 3
        ops.push(["cubic", pf.x2, pf.y - pf.s * L, f.x1, f.y - f.s * L, f.x1, f.y])
        ops.push(cubicTo(subCubic(bez(f), 0, 0.5)))
        return
    }
    // One end flat: from the tall fold's apex round a quarter turn, straight
    // toward the centre line, and round a quarter turn onto it (or the same
    // backwards). Each turn takes half the height at most, so a low fold is
    // one soft S.
    var t = pFlat ? f : pf                      // the tall one
    var H = t.H
    var xr = pFlat ? f.x1 : pf.x2               // where the run stands
    var ry = Math.min(t.rf, H / 2)
    var rv = Math.min(Math.max(Math.abs((pFlat ? ax : bx) - xr), 0.01), H / 2)
    var ya = cy + t.s * H                       // the apex
    var d = -t.s                                // from the apex toward the line
    if (!pFlat) {
        ops.push(["cubic", ax + (xr - ax) * C, ya, xr, ya + d * ry * (1 - C), xr, ya + d * ry])
        ops.push(["line", xr, cy - d * rv])
        ops.push(["cubic", xr, cy - d * rv * (1 - C), xr + (bx - xr) * (1 - C), cy, bx, cy])
    } else {
        ops.push(["cubic", ax + (xr - ax) * C, cy, xr, cy - d * rv * (1 - C), xr, cy - d * rv])
        ops.push(["line", xr, ya + d * ry])
        ops.push(["cubic", xr, ya + d * ry * (1 - C), xr + (bx - xr) * (1 - C), ya, bx, ya])
    }
}
function bez(f) {
    return [f.x1, f.y, f.x1, f.y + f.s * f.k4, f.x2, f.y + f.s * f.k4, f.x2, f.y]
}
function cubicTo(q) { return ["cubic", q[2], q[3], q[4], q[5], q[6], q[7]] }

// How the strand leaves the end fold and settles onto the level tape: one
// wide S. From the fold's apex (heading level) the heading turns up to a
// gentle maximum and back to level again, with curvature
// k0 * (1 - u)^2 * (1 - 4u) over u = 0..1 along its length: it starts at
// the fold's own curvature (so no step where it leaves the fold), crosses
// zero once (the single inflection), and is exactly zero at the tape, with
// no overshoot (the heading never passes the maximum, the height only
// rises) and never more curved than the fold it leaves. The heading is
// m * u * (1 - u)^3, m = k0 * length.
var END_K_MAX = 1 / 9       // tightest the S may be at its start (radius px)
var END_K_MIN = 1 / 18      // gentlest start (wide, shallow folds)
var END_M_MAX = 11          // heading peak stays below ~66 degrees
function endRise(k0, L) {
    var n = 48, i, sum = 0
    for (i = 0; i < n; i++) {
        var u = (i + 0.5) / n
        sum += Math.sin(k0 * L * u * (1 - u) * (1 - u) * (1 - u))
    }
    return L * sum / n
}
// The S from a fold apex of height H toward the tape, at most `avail` px
// long. Returns { L, H, pts } with pts as [distance from the apex, drop
// toward the tape]. If the tape cannot be reached gently within `avail`,
// H is lowered (the end fold gets shallower) instead of tightening it.
function endCurve(k0, H, avail) {
    var Lcap = Math.min(avail, END_M_MAX / k0), L, i
    if (!(Lcap > 2)) Lcap = 2
    if (H < 0.05) { L = Math.min(Lcap, 20); H = 0 }
    else if (endRise(k0, Lcap) <= H) { L = Lcap; H = endRise(k0, Lcap) }
    else {
        var lo = 0, hi = Lcap
        for (i = 0; i < 40; i++) {
            var mid = (lo + hi) / 2
            if (endRise(k0, mid) < H) lo = mid; else hi = mid
        }
        L = (lo + hi) / 2
    }
    var N = 80, pts = [[0, 0]], x = 0, y = 0, dt = L / N
    for (i = 0; i < N; i++) {
        var u = (i + 0.5) / N
        var th = k0 * L * u * (1 - u) * (1 - u) * (1 - u)
        x += Math.cos(th) * dt
        y += Math.sin(th) * dt
        pts.push([x, y])
    }
    // Pin the end exactly on the tape (the rise was solved, not integrated).
    var sc = H > 0 ? H / y : 0
    for (i = 0; i <= N; i++) pts[i][1] *= sc
    return { L: x, H: H, pts: pts }
}
// How far toward the tape the S has come, 0..1, at distance d from the apex.
function endRiseAt(c, d) {
    var p = c.pts, i = 1
    if (c.H <= 0 || d <= 0) return 0
    if (d >= c.L) return 1
    while (i < p.length - 1 && p[i][0] < d) i++
    var f = p[i][0] > p[i - 1][0] ? (d - p[i - 1][0]) / (p[i][0] - p[i - 1][0]) : 0
    return (p[i - 1][1] + (p[i][1] - p[i - 1][1]) * f) / c.H
}
// Curvature of a fold's top at its apex (the half-ellipse bezier).
function apexK(rf, ry) {
    var k = 0.8889 * ry / (rf * rf)
    return k < END_K_MIN ? END_K_MIN : (k > END_K_MAX ? END_K_MAX : k)
}

// Fold and envelope heights ease down toward the tape near each end of
// the span, over TAPER_LEN, so the waveform narrows into its ends instead
// of stopping at full height. It depends only on where a fold is.
var TAPER_LEN = 54          // px over which heights ease down at each end
var END_H = 10              // height left at the very end (px)
function taperH(g, x, H) {
    if (g.a === undefined || g.b === undefined) return H
    var t = Math.min(smoother((x - g.a) / TAPER_LEN), smoother((g.b - x) / TAPER_LEN))
    return H > END_H ? END_H + (H - END_H) * t : H
}

// Where the waveform runs out toward the reels: the band's outline carries
// on past the block, its height eased (1 at the block's ends, down to the
// tape's own thickness just onto each reel's top), so the band narrows
// smoothly into the tape instead of ending in a vertical edge. Quintic
// smootherstep: flat at both ends, no corner. Only once the block has
// filled the gap between the reels (before that it is anchored left and
// still growing toward the right reel).
var LEAD_IN = -6            // fade ends this far past the reel top (onto the rim), so no seam
var FADE_MAX = 64           // longest fade, from the block's end outward (px)
function smoother(t) {
    t = t < 0 ? 0 : (t > 1 ? 1 : t)
    return t * t * t * (t * (t * 6 - 15) + 10)
}
// Fade zones [l0, l1] (left, outward is left) and [r1, r0]; null if none.
function endZones(g) {
    if (g.leftX === undefined || g.rightX === undefined || g.a === undefined) return null
    var l1 = g.a, r1 = g.b
    var l0 = g.leftX + LEAD_IN, r0 = g.rightX - LEAD_IN
    if (l1 - l0 < 3 || r0 - r1 < 3) return null
    if (l1 - l0 > FADE_MAX) l0 = l1 - FADE_MAX
    if (r0 - r1 > FADE_MAX) r0 = r1 + FADE_MAX
    return { l0: l0, l1: l1, r0: r0, r1: r1 }
}
function endFade(z, x) {
    if (x < z.l1) return smoother((x - z.l0) / (z.l1 - z.l0))
    if (x > z.r1) return smoother((z.r0 - x) / (z.r0 - z.r1))
    return 1
}

// The runs packed solid: the envelope band, its outline where the
// strand's outline would be (the round fold tops sit on the envelope,
// half a stroke out). Smooth: quadratic curves through the pixel samples.
// Its cost depends on the tape's width, not the length of the take.
function bandOutline(g, env, w) {
    var cy = g.cy, N = env.cols
    // The strand is a stroke w wide, so its outline is the envelope grown
    // by a disc of radius w / 2 (not just w / 2 straight up): on steep
    // edges that reaches sideways too.
    var r = w / 2
    var e = new Array(N + 1)
    for (var i = 0; i <= N; i++) {
        var best = 0
        for (var d = -r; d <= r + 1e-9; d += r / 4) {
            var v = Math.max(envAt(env, env.X[i] + d), r) + Math.sqrt(Math.max(0, r * r - d * d))
            if (v > best) best = v
        }
        e[i] = best
    }
    // End fades: extend the outline outward past the block, the height
    // eased from the block's end down to the level tape's half thickness.
    var z = endZones(g)
    var tw2 = g.tapeWidth / 2
    var XL = [], XR = [], eL = [], eR = []
    // The fades grow in by reaching further out toward the reels (their
    // length), not by getting shorter, so they always meet the block at
    // its full height.
    if (z) {
        // The same curve the strand's bend follows, so the filled band's
        // ends are the shape the folds were already tracing.
        var steps = 48, j, u, xx
        var hL = e[0] - tw2, hR = e[N] - tw2
        var cL = endCurve(END_K_MAX, hL, z.l1 - g.leftX - 4)
        var cR = endCurve(END_K_MAX, hR, g.rightX - z.r1 - 4)
        for (j = 0; j <= steps; j++) {
            u = j / steps
            var dl = cL.L * (1 - u)
            xx = env.X[0] - dl
            if (xx >= env.X[0]) break
            XL.push(xx)
            eL.push(tw2 + hL * (1 - endRiseAt(cL, dl)))
        }
        for (j = 1; j <= steps; j++) {
            u = j / steps
            XR.push(env.X[N] + cR.L * u)
            eR.push(tw2 + hR * (1 - endRiseAt(cR, cR.L * u)))
        }
    }
    var PX = XL.concat(env.X, XR)
    var PE = eL.concat(e, eR)
    var M = PX.length - 1
    function yt(c) { return cy - PE[c] }
    function yb(c) { return cy + PE[c] }
    function X(c) { return PX[c] }
    var ops = [["move", X(0), yt(0)]]
    var c
    for (c = 1; c < M; c++)
        ops.push(["quad", X(c), yt(c), (X(c) + X(c + 1)) / 2, (yt(c) + yt(c + 1)) / 2])
    ops.push(["line", X(M), yt(M)])
    ops.push(["line", X(M), yb(M)])
    for (c = M - 1; c > 0; c--)
        ops.push(["quad", X(c), yb(c), (X(c) + X(c - 1)) / 2, (yb(c) + yb(c - 1)) / 2])
    ops.push(["line", X(0), yb(0)])
    ops.push(["close"])
    // Where the two tips end (null if no skirt on that side).
    ops.tips = { l: XL.length ? XL[0] : null, r: XR.length ? XR[XR.length - 1] : null }
    return ops
}

// ---- leads
//
// The tape leaves the top of a reel's pack and passes under the guide
// roller beside it: the tangent that crosses between the two circles.
// Pack (px, py, pr); roller (gx, gy, gr); side -1 for the left reel, +1 for
// the right. Returns where it leaves the pack (tx, ty), where it meets the
// roller (rx, ry) and that point's angle on the roller (a).
function lead(px, py, pr, gx, gy, gr, side) {
    var mx = -side                       // work in the left reel's frame
    var dx = (gx - px) * mx, dy = gy - py
    var d = Math.sqrt(dx * dx + dy * dy) || 1
    var ux = dx / d, uy = dy / d
    var c = (pr + gr) / d
    if (c > 1) c = 1
    var s = Math.sqrt(1 - c * c)
    var nx = c * ux + s * uy, ny = c * uy - s * ux
    return { tx: px + mx * pr * nx, ty: py + pr * ny,
             rx: gx - mx * gr * nx, ry: gy - gr * ny,
             gx: gx, gy: gy, gr: gr, px: px, py: py, pr: pr,
             a: Math.atan2(-ny, -mx * nx) }
}

function trace(ctx, ops) {
    ctx.beginPath()
    for (var i = 0; i < ops.length; i++) {
        var o = ops[i]
        if (o[0] === "move") ctx.moveTo(o[1], o[2])
        else if (o[0] === "line") ctx.lineTo(o[1], o[2])
        else if (o[0] === "cubic") ctx.bezierCurveTo(o[1], o[2], o[3], o[4], o[5], o[6])
        else if (o[0] === "arc") ctx.arc(o[1], o[2], o[3], o[4], o[5], o[6])
        else if (o[0] === "quad") ctx.quadraticCurveTo(o[1], o[2], o[3], o[4])
        else if (o[0] === "close") ctx.closePath()
    }
}

// Part of a cubic, from t0 to t1 (de Casteljau).
function subCubic(p, t0, t1) {
    function at(t) {
        var u = 1 - t
        return [u * u * u * p[0] + 3 * u * u * t * p[2] + 3 * u * t * t * p[4] + t * t * t * p[6],
                u * u * u * p[1] + 3 * u * u * t * p[3] + 3 * u * t * t * p[5] + t * t * t * p[7]]
    }
    function d(t) {
        var u = 1 - t
        return [3 * u * u * (p[2] - p[0]) + 6 * u * t * (p[4] - p[2]) + 3 * t * t * (p[6] - p[4]),
                3 * u * u * (p[3] - p[1]) + 6 * u * t * (p[5] - p[3]) + 3 * t * t * (p[7] - p[5])]
    }
    var a = at(t0), b = at(t1), da = d(t0), db = d(t1), s = (t1 - t0) / 3
    return [a[0], a[1], a[0] + da[0] * s, a[1] + da[1] * s, b[0] - db[0] * s, b[1] - db[1] * s, b[0], b[1]]
}

// A bend between the level tape and the folds, as a filled shape: the
// curve `pts` given a width that tapers from taper[0] to taper[1], and the
// dark edge growing out of nothing at the level tape's end. Filled, not
// stroked a slice at a time: one smooth outline, no caps along the way.
function ribbonOutline(pts, half) {
    var n = pts.length, L = [], R = []
    for (var i = 0; i < n; i++) {
        var a = pts[i > 0 ? i - 1 : 0], b = pts[i < n - 1 ? i + 1 : n - 1]
        var dx = b[0] - a[0], dy = b[1] - a[1]
        var d = Math.sqrt(dx * dx + dy * dy) || 1
        var h = half(i / (n - 1))
        L.push([pts[i][0] - dy / d * h, pts[i][1] + dx / d * h])
        R.push([pts[i][0] + dy / d * h, pts[i][1] - dx / d * h])
    }
    return L.concat(R.reverse())
}
function fillRibbon(ctx, pc, tw, ew, color, edgePass) {
    var w0 = pc.taper[0], w1 = pc.taper[1]
    function width(u) { return w0 + (w1 - w0) * u }
    function grown(u) { return smoother((pc.growEdge === "start" ? u : 1 - u) / 0.5) }
    var out = ribbonOutline(pc.ribbon, edgePass
        ? function(u) { return width(u) / 2 + ew * width(u) / tw * grown(u) }
        : function(u) { return width(u) / 2 })
    ctx.beginPath()
    ctx.moveTo(out[0][0], out[0][1])
    for (var i = 1; i < out.length; i++) ctx.lineTo(out[i][0], out[i][1])
    ctx.closePath()
    ctx.fillStyle = color
    ctx.fill()
}

// Every piece's dark edge first, then every face: where two pieces meet,
// face lies on face and nothing of the edge shows through the join.
function strokePieces(ctx, g, pieces, face, edge) {
    var tw = g.tapeWidth
    var ew0 = g.edgeWidth || 0
    ctx.lineCap = "butt"
    ctx.lineJoin = "round"
    for (var pass = edge && ew0 > 0 ? 0 : 1; pass < 2; pass++) {
        for (var i = 0; i < pieces.length; i++) {
            var pc = pieces[i]
            if (pass === 0 && !pc.edge && !pc.ribbon) continue
            if (pc.ribbon) { fillRibbon(ctx, pc, tw, ew0, pass === 0 ? edge : face, pass === 0); continue }
            var w = pc.w || tw
            ctx.lineCap = pc.cap || "butt"
            trace(ctx, pc.ops)
            ctx.strokeStyle = pass === 0 ? edge : face
            ctx.lineWidth = pass === 0 ? w + 2 * ew0 * w / tw : w
            ctx.stroke()
        }
    }
}

function drawBand(ctx, g, ops, w, face, edge) {
    if (!ops) return
    var ew = (g.edgeWidth || 0) * w / g.tapeWidth
    trace(ctx, ops)
    if (ew > 0 && edge) {
        ctx.lineJoin = "round"
        ctx.strokeStyle = edge
        ctx.lineWidth = 2 * ew
        ctx.stroke()
    }
    ctx.fillStyle = face
    ctx.fill()
}

// Also: a, b (the stretch, for the selection), selStart, selEnd (0..1 of the
// take, or null), selA, selB (the same as x, if known),
// colors { face, edge, bg, dimFace, dimEdge }. fill (testing): true/false
// forces the band or the strand.
//
// Runs get thinner as they crowd, then warp onto the smooth envelope, and
// once packed solid the envelope band is filled in their place.
function paint(ctx, g) {
    ctx.clearRect(0, 0, g.w, g.h)
    ctx.globalAlpha = 1
    var n = g.xs.length
    var w = strokeFor(g.pitch, g.tapeWidth)
    var gg = {}
    for (var key in g) gg[key] = g[key]
    gg.strokeW = w
    gg.morph = n >= 3 ? morphAmount(g.pitch) : 0
    gg.env = gg.morph > 0 ? envelope(gg, w) : null
    var fill = g.fill !== undefined ? g.fill : (n >= 3 && g.pitch < FILL_PITCH)
    if (fill && !gg.env) { gg.morph = 1; gg.env = envelope(gg, w) }
    var pieces = build(gg, fill)
    var outline = fill ? bandOutline(gg, gg.env, w) : null
    // Only the filled band carries a solid end taper (it follows the same
    // envelope the folds traced). Before it fills, the ends are folds and
    // thin strand only: never a filled shape beside outlined folds.
    var ends = fill && endZones(gg)
    function draw(face, edge) {
        strokePieces(ctx, gg, pieces, face, edge)
        drawBand(ctx, gg, outline, w, face, edge)
        // Where each end taper runs out onto the level tape, lay the plain
        // tape back over the tip so its outline leaves no tick there.
        if (ends && outline && outline.tips) {
            var tl = outline.tips.l !== null ? outline.tips.l + 2 : 0
            var tr = outline.tips.r !== null ? outline.tips.r - 2 : g.w
            ctx.save()
            ctx.beginPath()
            ctx.rect(0, 0, Math.max(0, tl), g.h)
            ctx.rect(tr, 0, Math.max(0, g.w - tr), g.h)
            ctx.clip()
            var plain = []
            for (var pi = 0; pi < pieces.length; pi++) if (!pieces[pi].edge && !pieces[pi].ribbon) plain.push(pieces[pi])
            strokePieces(ctx, gg, plain, face, edge)
            ctx.restore()
        }
    }
    var hasSel = g.selStart !== undefined && g.selStart !== null && n >= 2
    if (!hasSel) {
        draw(g.colors.face, g.colors.edge)
        return
    }
    // Outside the selection the same tape, in muted colours; inside, full.
    draw(g.colors.dimFace, g.colors.dimEdge)
    var a = g.selA !== undefined ? g.selA : g.a + (g.b - g.a) * g.selStart
    var b = g.selB !== undefined ? g.selB : g.a + (g.b - g.a) * g.selEnd
    ctx.save()
    ctx.beginPath()
    ctx.rect(a, 0, Math.max(0, b - a), g.h)
    ctx.clip()
    draw(g.colors.face, g.colors.edge)
    ctx.restore()
}
