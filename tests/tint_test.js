#!/usr/bin/env node
// Tests for Tint.js. Run: node tests/tint_test.js [themes-dir]
// Every theme Omarchy ships (in $OMARCHY_PATH/themes, or the directory
// given) must give the record lamp a red: a red hue, saturated enough to
// read as one, and clear of the theme's background. A theme whose own red
// is a red keeps it exactly.

const fs = require("fs");
const path = require("path");
const src = fs.readFileSync(path.join(__dirname, "..", "Tint.js"), "utf8")
  .split("\n").filter(l => !l.startsWith(".pragma")).join("\n");
const T = new Function(src + "\nreturn {hsl, fromHsl, isRed, recordRed, luminance};")();

let fails = 0;
const check = (name, cond, extra) => {
  console.log((cond ? "PASS " : "FAIL ") + name, extra ?? "");
  if (!cond) fails++;
};

const hex = h => ({ r: parseInt(h.slice(1, 3), 16) / 255, g: parseInt(h.slice(3, 5), 16) / 255, b: parseInt(h.slice(5, 7), 16) / 255 });
const toHex = c => "#" + [c.r, c.g, c.b].map(v => Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16).padStart(2, "0")).join("");
// WCAG relative luminance and contrast.
const lin = v => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
const rel = c => 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
const contrast = (a, b) => { const x = rel(a), y = rel(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); };

// The same rules the shell reads colors.toml by (Commons/Color.qml).
function readTheme(file) {
  const named = {};
  let urgent = "#a55555";
  for (const line of fs.readFileSync(file, "utf8").split("\n")) {
    const m = line.match(/^\s*([A-Za-z0-9_-]+)\s*=\s*(?:"(#[0-9A-Fa-f]{6})"|'(#[0-9A-Fa-f]{6})'|(#[0-9A-Fa-f]{6}))(?:\s*(?:#.*)?$)/);
    if (!m) continue;
    const value = m[2] || m[3] || m[4];
    named[m[1]] = value;
    if (m[1] === "red" || m[1] === "color1") urgent = value;
  }
  return {
    urgent,
    accent: named.accent || named.color4 || "#7aa2f7",
    background: named.background || named.color0 || "#1a1b26",
  };
}

// Round trip.
for (const h of ["#d8414f", "#2a2a2a", "#50f872", "#ffffff", "#000000", "#4d86b0"]) {
  const x = T.hsl(hex(h));
  check("hsl round trip " + h, toHex(T.fromHsl(x.h, x.s, x.l)) === h, toHex(T.fromHsl(x.h, x.s, x.l)));
}

const dir = process.argv[2] || path.join(process.env.OMARCHY_PATH || "/usr/share/omarchy", "themes");
const themes = fs.existsSync(dir) ? fs.readdirSync(dir).filter(t => fs.existsSync(path.join(dir, t, "colors.toml"))).sort() : [];
check("found the shipped themes", themes.length > 0, dir);
for (const t of themes) {
  const th = readTheme(path.join(dir, t, "colors.toml"));
  const urgent = hex(th.urgent), bg = hex(th.background);
  const out = T.recordRed(urgent, hex(th.accent), bg);
  const x = T.hsl(out);
  const own = T.isRed(urgent);
  const red = (x.h >= 335 || x.h <= 20) && x.s >= 0.3;
  const c = contrast(out, bg);
  check(`${t.padEnd(18)} ${own ? "own red " : "mixed   "} ${th.urgent} -> ${toHex(out)}`,
    red && c >= 2.5 && (!own || toHex(out) === th.urgent.toLowerCase()),
    `hue ${x.h.toFixed(0)} sat ${x.s.toFixed(2)} contrast ${c.toFixed(1)}`);
}

console.log(fails ? `\nRESULT: ${fails} FAILED` : "\nRESULT: ALL PASS");
process.exit(fails ? 1 : 0);
