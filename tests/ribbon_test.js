#!/usr/bin/env node
// Tests for TapeRibbon.js. Run: node tests/ribbon_test.js
// Covers snap/advance layout invariants, the height spring, fraction
// mapping round-trips, and paint() against a mock canvas context.

const fs = require("fs");
const path = require("path");
const src = fs.readFileSync(path.join(__dirname, "..", "TapeRibbon.js"), "utf8")
  .split("\n").filter(l => !l.startsWith(".pragma")).join("\n");
const R = new Function(src + "\nreturn {level, newState, sync, layout, advance, snap," +
  " fracToX, xToFrac, paint, build, morphAmount, strokeFor, lead, envelope};")();

let seed = 42;
const rnd = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;
function peaksFor(n, kind) {
  const p = [];
  for (let i = 0; i < n; i++) {
    if (kind === "silence") p.push(0);
    else if (kind === "loud") p.push(0.9);
    else {
      const t = i / 25;
      p.push(t < 2 ? 0 : Math.min(1, Math.max(0, Math.sin(t * 0.7)) * (0.35 + 0.6 * rnd()) * (0.5 + rnd() * 0.7)));
    }
  }
  return p;
}

let fails = 0;
const check = (name, cond, extra) => {
  console.log((cond ? "PASS " : "FAIL ") + name, extra ?? "");
  if (!cond) fails++;
};

// deck geometry at the panel's real size: guide rollers at 98 and 430, the
// folds between them with room either side to bend up out of the tape
const G = { x0: 126, x1: 402, amplitude: 60, maxPitch: 12 };
const CY = 69, ROLL = 5.5;
const LEADS = {
  leftX: 98, rightX: 430,
  left: R.lead(26, CY, 20, 98, CY - ROLL, ROLL, -1),
  right: R.lead(502, CY, 50, 430, CY - ROLL, ROLL, 1),
};

check("level(1)=1", Math.abs(R.level(1) - 1) < 1e-9, R.level(1));
check("level(-48dB)~0", R.level(0.004) < 0.001, R.level(0.004));
check("level(-60dB) gated flat", R.level(0.001) === 0, R.level(0.001));
check("level(-44dB) gated flat", R.level(0.0063) === 0, R.level(0.0063));
check("level(0.1 -20dB)=0.34", Math.abs(R.level(0.1) - 0.3403) < 0.001, R.level(0.1));

// snap invariants across take lengths
for (const count of [0, 1, 2, 25, 250, 1500, 15000, 54000]) {
  const S = R.newState();
  R.snap(S, { ...G, peaks: peaksFor(count, "speech"), count });
  const tag = `count=${count}`;
  check(tag + " finite", S.xs.every(Number.isFinite) && S.hs.every(Number.isFinite));
  check(tag + " xs increasing", S.xs.every((x, i) => i === 0 || x > S.xs[i - 1]));
  check(tag + " hs in [0,amp]", S.hs.every(h => h >= 0 && h <= G.amplitude + 1e-9));
  check(tag + " anchored at left reel", Math.abs(S.T.a - G.x0) < 1e-9, S.T.a);
  check(tag + " stretch inside span", S.T.b <= G.x1 + 1e-9 && S.T.pitch > 0, S.T.pitch);
  check(tag + " runs laid", S.runs.length === (count ? Math.ceil(count / 2) : 0), S.runs.length);
}

// early stretch grows rightward from the left reel at max pitch
{
  const S = R.newState();
  R.snap(S, { ...G, peaks: peaksFor(25, "loud"), count: 25 });
  check("early stretch width = maxPitch * runs",
        Math.abs((S.T.b - S.T.a) - 12 * 12.5) < 0.01, S.T.b - S.T.a);
}

// the height spring: advance() must carry S.hs across frames. (Regression:
// advance used to reassign S.hs = T.hs each frame, snapping heights to
// target and killing the spring.)
{
  const S = R.newState();
  const g = { ...G, peaks: peaksFor(250, "loud"), count: 250 };
  R.advance(S, g, 1 / 60);
  const target = G.amplitude * R.level(0.9);
  const maxH = Math.max(...S.hs);
  check("heights spring from 0 (not snapped)", maxH > 0 && maxH < target * 0.9, maxH.toFixed(1) + " vs " + target.toFixed(1));
  let moving = true, frames = 1, mono = true;
  while (moving && frames < 600) {
    moving = R.advance(S, g, 1 / 60);
    frames++;
    if (!S.xs.every((x, i) => i === 0 || x >= S.xs[i - 1] - 1e-9)) mono = false;
  }
  check("advance converges", frames < 600, frames + " frames");
  check("advance xs monotonic while moving", mono);
  check("advance ends on target heights", S.hs.every(h => Math.abs(h - target) < 0.01),
        Math.max(...S.hs.map(h => Math.abs(h - target))).toFixed(3));
  check("advance ends fully unfolded", S.gs.every(v => v === 1));
}

// incremental growth stays sane frame by frame
{
  const S = R.newState();
  const peaks = peaksFor(2500, "speech");
  let ok = true;
  for (let f = 0; f <= 240; f++) {
    R.advance(S, { ...G, peaks, count: Math.min(2500, f * 10) }, 1 / 60);
    if (!S.xs.every(Number.isFinite) || !S.hs.every(Number.isFinite)) ok = false;
    if (!S.xs.every((x, i) => i === 0 || x >= S.xs[i - 1] - 1e-9)) ok = false;
  }
  check("incremental advance finite + ordered", ok, S.runs.length + " runs");
}

// fraction mapping round-trips at a snapped state
{
  const S = R.newState();
  R.snap(S, { ...G, peaks: peaksFor(1500, "speech"), count: 1500 });
  let ok = true;
  for (const f of [0, 0.1, 0.25, 0.5, 0.9, 1]) {
    const back = R.xToFrac(S, R.fracToX(S, f));
    if (Math.abs(back - f) > 0.002) ok = false;
  }
  check("fracToX/xToFrac round-trip", ok);
}

// paint against a mock context: no throws, every coordinate finite
function mockCtx() {
  const nums = [];
  let strokes = 0, fills = 0;
  const rec = (...a) => { for (const v of a) if (typeof v === "number") nums.push(v); };
  return {
    nums, counts: () => [strokes, fills],
    clearRect: rec, rect: rec, moveTo: rec, lineTo: rec, bezierCurveTo: rec,
    quadraticCurveTo: rec, arc: rec,
    beginPath() {}, closePath() {}, save() {}, restore() {}, clip() {},
    stroke() { strokes++; }, fill() { fills++; },
    createLinearGradient() { return { addColorStop() {} }; },
  };
}
function paintCase(label, count, kind, sel) {
  const S = R.newState();
  R.snap(S, { ...G, peaks: peaksFor(count, kind), count });
  const ctx = mockCtx();
  const g = {
    w: 528, h: 138, cy: CY, ...LEADS,
    pitch: S.T.pitch, xs: S.xs, hs: S.hs, gs: S.gs,
    a: S.T.a, b: S.T.b, tapeWidth: 2.4, edgeWidth: 0.8,
    selStart: sel ? sel[0] : null, selEnd: sel ? sel[1] : null,
    selA: sel ? R.fracToX(S, sel[0]) : undefined, selB: sel ? R.fracToX(S, sel[1]) : undefined,
    colors: { face: "#7aa2d6", edge: "#1c2733", bg: "#14151a", dimFace: "#3d5a73", dimEdge: "#1c2733" },
  };
  let threw = null;
  try { R.paint(ctx, g); } catch (e) { threw = e; }
  const [st, fi] = ctx.counts();
  check(label + " paints finite", !threw && ctx.nums.every(Number.isFinite) && st + fi > 0,
        threw ? threw.message : `${st + fi} draw calls, ${ctx.nums.length} coords`);
}
// Near-silent folds lie flat instead of beading along the tape, while
// real folds still rise: inspect the strand's cubic points directly.
// The strand is stroked a few folds at a time; put it back together.
function strandOf(pieces) {
  return { ops: [].concat(...pieces.filter(p => p.edge && p.ops).map(p => p.ops)) }
}
function opYs(piece) {
  const ys = []
  piece.ops.forEach(o => {
    if (o[0] === "cubic") ys.push(o[2], o[4], o[6])
    else if (o[0] === "line" || o[0] === "move") ys.push(o[2])
  })
  return ys
}
function strandYs(h) {
  const xs = [], hs = [], gs = []
  for (let i = 0; i < 20; i++) { xs.push(132 + i * 12); hs.push(h); gs.push(1) }
  const pieces = R.build({ cy: CY, ...LEADS,
    xs, hs, gs, pitch: 12, tapeWidth: 2.4, strokeW: 2.4, a: 126, b: 402 }, false)
  return opYs(strandOf(pieces))
}
const quietYs = strandYs(1)
check("sub-stroke folds flat", quietYs.every(y => Math.abs(y - 69) < 0.01),
      "max dev " + Math.max(...quietYs.map(y => Math.abs(y - 69))).toFixed(2))
const loudYs = strandYs(30)
check("loud folds rise", Math.max(...loudYs.map(y => Math.abs(y - 69))) > 10,
      "max dev " + Math.max(...loudYs.map(y => Math.abs(y - 69))).toFixed(1))
// Crowded runs stroke thinner than the tape; the deadzone must not shrink
// with them or near-silent folds bead at a 1px stroke.
function crowdedYs(h) {
  const xs = [], hs = [], gs = []
  for (let i = 0; i < 40; i++) { xs.push(132 + i * 2.1); hs.push(h); gs.push(1) }
  const pieces = R.build({ cy: CY, ...LEADS,
    xs, hs, gs, pitch: 2.1, tapeWidth: 2.4, strokeW: 1, a: 126, b: 402 }, false)
  return opYs(strandOf(pieces))
}
const crowdedQuietYs = crowdedYs(1.2)
check("crowded sub-tape folds flat", crowdedQuietYs.every(y => Math.abs(y - 69) < 0.01),
      "max dev " + Math.max(...crowdedQuietYs.map(y => Math.abs(y - 69))).toFixed(2))


// A quiet stretch is one straight line (a run at a time left a tick at
// each), and a burst beside it turns onto the line on a round.
{
  const xs = [], hs = [], gs = []
  for (let i = 0; i < 20; i++) { xs.push(132 + i * 12); hs.push(i >= 6 && i < 14 ? 0 : 30); gs.push(1) }
  const pieces = R.build({ cy: CY, ...LEADS, xs, hs, gs, pitch: 12, tapeWidth: 2.4, strokeW: 2.4, a: 126, b: 402 }, false)
  const ops = strandOf(pieces).ops
  const flat = ops.filter(o => o[0] === "line" && Math.abs(o[2] - CY) < 1e-9)
  // One line for the whole stretch, and no length of the strand starts or
  // ends on it: every joint along a thin level line shows as a bead.
  const onLine = pieces.filter(p => p.edge && p.ops).filter(p => {
    const a = p.ops[0], z = p.ops[p.ops.length - 1]
    return Math.abs(a[2] - CY) < 1e-9 || Math.abs(z[z.length - 1] - CY) < 1e-9 })
  check("quiet stretch is one line, unjointed", flat.length === 1 && onLine.length === 0,
        flat.length + " lines, " + onLine.length + " lengths ending on it")
  // Path continuity: every op starts where the last ended, so consecutive
  // end points never jump more than a fold's reach.
  let px = ops[0][1], py = ops[0][2], jump = 0, back = 0
  for (const o of ops.slice(1)) {
    const x = o[o.length - 2], y = o[o.length - 1]
    if (!o.flat) jump = Math.max(jump, Math.abs(x - px)); if (x < px - 6) back++
    px = x; py = y
  }
  check("strand runs left to right", back === 0 && jump <= 16, "widest step " + jump.toFixed(1))
  // Into the quiet: the last op before the first flat line arrives level.
  const i0 = ops.indexOf(flat[0])
  const turn = ops.slice(0, i0).reverse().find(o => o[0] === "cubic")
  check("burst turns onto the line on a round", turn[0] === "cubic" && Math.abs(turn[4] - CY) < 1e-9 && Math.abs(turn[6] - CY) < 1e-9 && turn[5] - turn[3] > 2,
        JSON.stringify(turn.map(v => typeof v === "number" ? +v.toFixed(1) : v)))
}

// The pieces overlap where they meet (no seam): the bend in reaches past
// the strand's start, the bend out starts before its end.
{
  const xs = [], hs = [], gs = []
  for (let i = 0; i < 20; i++) { xs.push(132 + i * 12); hs.push(30); gs.push(1) }
  const pieces = R.build({ cy: CY, ...LEADS, xs, hs, gs, pitch: 12, tapeWidth: 2.4, strokeW: 2.4, a: 126, b: 402 }, false)
  const ribbons = pieces.filter(p => p.ribbon), strand = strandOf(pieces)
  const sx = strand.ops[0][1], last = strand.ops[strand.ops.length - 1], ex = last[last.length - 2]
  const inEnd = ribbons[0].ribbon[ribbons[0].ribbon.length - 1][0], outStart = ribbons[1].ribbon[0][0]
  check("two bends", ribbons.length === 2)
  check("bend in laps the strand", inEnd > sx && inEnd - sx < 1.5, (inEnd - sx).toFixed(2))
  check("bend out laps the strand", outStart < ex && ex - outStart < 1.5, (ex - outStart).toFixed(2))
  const leadIn = pieces[0].ops, leadOut = pieces[pieces.length - 1].ops
  check("lead in laps the bend", leadIn[leadIn.length - 1][1] > ribbons[0].ribbon[0][0])
  check("lead out laps the bend", leadOut[0][1] < ribbons[1].ribbon[ribbons[1].ribbon.length - 1][0])
  check("bends start and end on the tape line",
        Math.abs(ribbons[0].ribbon[0][1] - CY) < 1e-6 && Math.abs(ribbons[1].ribbon[ribbons[1].ribbon.length - 1][1] - CY) < 1e-6)
}

// While recording, the tape leaves the take level: the newest fold is still
// flat when the next one arrives. (It used to stand part-way up, so the way
// out flicked above and below the line with every new fold.)
for (const rate of [60, 144, 30]) {
  const S = R.newState(), peaks = []
  let t = 0, worst = 0, frames = 0
  while (t < 16) {
    t += 1 / rate
    while (peaks.length < t * 25) peaks.push(0.9)
    R.advance(S, { ...G, peaks, count: peaks.length }, 1 / rate)
    if (S.xs.length < 3) continue
    const w = R.strokeFor(S.T.pitch, 2.4)
    if (S.T.pitch < 1.7) break
    const pieces = R.build({ cy: CY, ...LEADS, xs: S.xs, hs: S.hs, gs: S.gs, pitch: S.T.pitch,
                             tapeWidth: 2.4, strokeW: w, a: S.T.a, b: S.T.b }, false)
    const out = pieces.filter(p => p.ribbon)[1].ribbon
    for (const p of out) worst = Math.max(worst, Math.abs(p[1] - CY))
    frames++
  }
  check(`tape leaves the take level at ${rate} fps`, frames > 100 && worst < 0.01, `${frames} frames, off the line by ${worst.toFixed(2)}`)
}

// lead(): the tape leaves the pack and meets the roller on their circles,
// along a line that touches both.
for (const side of [-1, 1]) {
  const L = R.lead(side < 0 ? 26 : 502, CY, 37, side < 0 ? 98 : 430, CY - ROLL, ROLL, side)
  const onPack = Math.hypot(L.tx - L.px, L.ty - L.py), onRoller = Math.hypot(L.rx - L.gx, L.ry - L.gy)
  const dx = L.rx - L.tx, dy = L.ry - L.ty
  const dotPack = (L.tx - L.px) * dx + (L.ty - L.py) * dy, dotRoller = (L.rx - L.gx) * dx + (L.ry - L.gy) * dy
  check(`lead ${side < 0 ? "left" : "right"} is tangent to pack and roller`,
        Math.abs(onPack - 37) < 1e-6 && Math.abs(onRoller - ROLL) < 1e-6 && Math.abs(dotPack) < 1e-6 && Math.abs(dotRoller) < 1e-6)
}

paintCase("idle", 0, "silence", null);
paintCase("silence strand", 50, "silence", null);
paintCase("silence strand selection", 50, "silence", [0.3, 0.7]);
paintCase("early loud", 50, "loud", null);
paintCase("speech 60s", 1500, "speech", null);
paintCase("speech 60s selection", 1500, "speech", [0.3, 0.75]);
paintCase("silence 10min (fill)", 15000, "silence", null);
paintCase("speech 10min (fill)", 15000, "speech", [0.1, 0.9]);

// The strand is stroked in short lengths (one long path that doubles back
// on itself is many times slower to stroke), each starting where the last
// ended, round-capped so the joins are buried.
{
  const S = R.newState();
  R.snap(S, { ...G, peaks: peaksFor(250, "loud"), count: 250 });
  const pieces = R.build({ cy: CY, ...LEADS, xs: S.xs, hs: S.hs, gs: S.gs, pitch: S.T.pitch,
                           tapeWidth: 2.4, strokeW: R.strokeFor(S.T.pitch, 2.4), a: S.T.a, b: S.T.b }, false)
  const lengths = pieces.filter(p => p.edge && p.ops)
  const longest = Math.max(...lengths.map(p => p.ops.length))
  let joined = true
  for (let i = 1; i < lengths.length; i++) {
    const prev = lengths[i - 1].ops[lengths[i - 1].ops.length - 1], start = lengths[i].ops[0]
    if (Math.abs(prev[prev.length - 2] - start[1]) > 1e-9 || Math.abs(prev[prev.length - 1] - start[2]) > 1e-9) joined = false
  }
  check("strand in short lengths", lengths.length > 40 && longest <= 8, lengths.length + " lengths, longest " + longest + " ops")
  check("lengths join end to start, square", joined && lengths.every(p => p.cap === "butt"))
}

// A microphone's hiss, at whatever level it sits, never draws as dots. A
// take of hiss with two bursts of speech is recorded frame by frame at six
// noise floors. On every frame: runs in the hiss are bound for the level
// tape and stand on it, and every stretch of sound is bound to be either
// wide or tall enough to read as a fold.
{
  const TW = 2.4, FPS = 60, SECS = 14
  const speechAt = t => (t >= 1 && t < 3) || (t >= 8.5 && t < 9.5)
  const hissOnly = t => (t >= 0.3 && t < 0.7) || (t >= 3.4 && t < 8.1) || (t >= 9.9)
  function take(floor, seed) {
    let r = seed
    const rand = () => { r = (r * 1664525 + 1013904223) >>> 0; return r / 4294967296 }
    const gauss = () => { let v = 0; for (let i = 0; i < 6; i++) v += rand(); return (v - 3) * 1.414 }
    const peaks = []
    for (let i = 0; i < SECS * 25; i++) {
      const t = i / 25
      const hiss = floor * Math.pow(10, (1.5 * gauss() + 2 * Math.sin(t * 0.7)) / 20)
      const voice = speechAt(t) ? 0.08 + 0.3 * Math.abs(Math.sin(t * 7.3)) * rand() : 0
      peaks.push(Math.min(1, hiss + voice))
    }
    return peaks
  }
  for (const floor of [0, 0.004, 0.008, 0.015, 0.03, 0.06]) {
    const peaks = take(floor, 7 + Math.round(floor * 1000))
    const S = R.newState()
    let stray = 0, strayAt = "", blips = 0, low = Infinity, voice = 0
    for (let f = 1; f <= SECS * FPS; f++) {
      const count = Math.floor(f / FPS * 25)
      R.advance(S, { ...G, tapeWidth: TW, peaks, count }, 1 / FPS)
      const T = S.T, n = T.hs.length
      let a = -1, peak = 0
      for (let k = 0; k <= n; k++) {
        const h = k < n ? T.hs[k] : 0
        const t0 = k * 2 / 25, t1 = (k + 1) * 2 / 25
        if (k < n && hissOnly(t0) && hissOnly(t1) && count / 25 > t1 + 0.3) {
          const d = Math.max(h, Math.abs(S.hs[k]))
          if (d > stray) { stray = d; strayAt = "run " + k + " at " + (f / FPS).toFixed(2) + "s" }
        }
        if (h > 0) { if (a < 0) { a = k; peak = 0 } peak = Math.max(peak, h); low = Math.min(low, h) }
        else if (a >= 0) { if ((k - a) * T.pitch < 24 && peak < 5 * TW) blips++; a = -1 }
      }
      if (f === SECS * FPS) for (let k = 0; k < n; k++) if (speechAt(k * 2 / 25 + 0.04)) voice = Math.max(voice, T.hs[k])
    }
    const name = "hiss at " + (floor ? (20 * Math.log10(floor)).toFixed(0) + " dB" : "nothing")
    // (Hiss as loud as quiet speech cannot all be told from it: past -30 dB
    // some may show, but as folds that read, which the next check holds to.)
    if (floor <= 0.03) check(name + ": lies flat on every frame", stray < 0.01, stray.toFixed(2) + " px, " + strayAt)
    check(name + ": no short, low stretch is ever a target", blips === 0 && low >= 2.5 * TW - 1e-9, blips + " blips, lowest " + low.toFixed(2))
    check(name + ": speech still stands", voice > 20, voice.toFixed(1))
    // And as drawn, at rest: the strand is on the centre line all through the hiss.
    R.snap(S, { ...G, tapeWidth: TW, peaks, count: SECS * 25 })
    const pieces = R.build({ cy: CY, ...LEADS, xs: S.xs, hs: S.hs, gs: S.gs, pitch: S.T.pitch,
                             tapeWidth: TW, strokeW: R.strokeFor(S.T.pitch, TW), a: S.T.a, b: S.T.b }, false)
    let dev = 0
    for (const p of pieces) for (const o of (p.ops || [])) {
      const x = o[o.length - 2], t = (x - S.T.a) / S.T.pitch * 2 / 25
      if (typeof x === "number" && t > 4.2 && t < 7.6) dev = Math.max(dev, Math.abs(o[o.length - 1] - CY))
    }
    check(name + ": drawn as a straight line", dev < 0.01, "off the line by " + dev.toFixed(2))
  }
}

// Packed solid, the waveform eases down onto the tape where sound gives
// way to silence (it used to stop dead: a wall beside the level tape), and
// a silent gap between two sounds still closes to the tape.
{
  const env = (heights) => {
    const xs = heights.map((_, i) => 130 + i * 1.5)
    return R.envelope({ xs, hs: heights, pitch: 1.5, tapeWidth: 2.4 }, 1.5)
  }
  const steepest = (E, from, to) => {
    let m = 0
    for (let c = 1; c <= E.cols; c++) if (E.X[c] > from && E.X[c] < to) m = Math.max(m, Math.abs(E.e[c] - E.e[c - 1]))
    return m
  }
  const tail = env(Array.from({ length: 160 }, (_, i) => i < 100 ? 40 : 0))
  const edge = 130 + 100 * 1.5
  check("sound eases onto trailing silence", steepest(tail, edge - 4, edge + 60) < 6,
        "steepest step " + steepest(tail, edge - 4, edge + 60).toFixed(1) + " px per px")
  check("and reaches the tape", tail.e[tail.cols] === 0 && tail.e.some((v, c) => tail.X[c] > edge + 8 && v > 8))
  const gap = env(Array.from({ length: 220 }, (_, i) => i >= 100 && i < 120 ? 0 : 40))
  const inGap = gap.e.filter((_, c) => gap.X[c] > 130 + 100 * 1.5 && gap.X[c] < 130 + 120 * 1.5)
  check("a silent gap still closes to the tape", Math.min(...inGap) === 0, Math.min(...inGap).toFixed(1))
  check("with eased sides", steepest(gap, 130 + 98 * 1.5, 130 + 122 * 1.5) < 9, steepest(gap, 130 + 98 * 1.5, 130 + 122 * 1.5).toFixed(1))
}

check("morphAmount ends", R.morphAmount(12) === 0 && R.morphAmount(1.7) === 1);

console.log("\nRESULT:", fails === 0 ? "ALL PASS" : fails + " FAILURES");
process.exit(fails ? 1 : 0);
