#!/usr/bin/env node
// Tests for TapeRibbon.js. Run: node tests/ribbon_test.js
// Covers snap/advance layout invariants, the height spring, fraction
// mapping round-trips, and paint() against a mock canvas context.

const fs = require("fs");
const path = require("path");
const src = fs.readFileSync(path.join(__dirname, "..", "TapeRibbon.js"), "utf8")
  .split("\n").filter(l => !l.startsWith(".pragma")).join("\n");
const R = new Function(src + "\nreturn {level, newState, sync, layout, advance, snap," +
  " fracToX, xToFrac, paint, build, morphAmount};")();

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

// deck geometry at the panel's real size (tapeY = 85, amplitude headroom 17)
const G = { x0: 87, x1: 353, amplitude: 68, maxPitch: 12 };

check("level(1)=1", Math.abs(R.level(1) - 1) < 1e-9, R.level(1));
check("level(-48dB)~0", R.level(0.004) < 0.001, R.level(0.004));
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
    w: 440, h: 170, cy: 85, leftX: 41, rightX: 399, rimR: 33, rimY: 118,
    x0: 83, x1: 357, pitch: S.T.pitch, xs: S.xs, hs: S.hs, gs: S.gs, lead: 10,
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
paintCase("idle", 0, "silence", null);
paintCase("early loud", 50, "loud", null);
paintCase("speech 60s", 1500, "speech", null);
paintCase("speech 60s selection", 1500, "speech", [0.3, 0.75]);
paintCase("silence 10min (fill)", 15000, "silence", null);
paintCase("speech 10min (fill)", 15000, "speech", [0.1, 0.9]);

check("morphAmount ends", R.morphAmount(12) === 0 && R.morphAmount(1.7) === 1);

console.log("\nRESULT:", fails === 0 ? "ALL PASS" : fails + " FAILURES");
process.exit(fails ? 1 : 0);
