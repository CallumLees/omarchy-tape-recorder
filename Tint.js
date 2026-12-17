.pragma library

// The red a recorder lights when it records: the record key's dot, the
// sources' lamps, the counter's blinking dot, the bar's reels.
//
// Omarchy hands a theme's red to the shell as its urgent colour, and most
// themes' red is a red. Some themes keep to one hue or none (green
// Hackerman, blue Lumon, grey Vantablack, White, Solitude...), and their
// "red" is green, blue or grey. There the recorder mixes a red of its own
// in the theme's terms: as light as the theme's red sits on its background,
// as saturated as the theme is colourful, a muted brick red for a grey or
// earthy theme and a vivid one for a neon theme.
//
// Colours in and out are { r, g, b } in 0..1, as QML colours have them.

function hsl(c) {
    var r = c.r, g = c.g, b = c.b
    var max = Math.max(r, g, b), min = Math.min(r, g, b)
    var l = (max + min) / 2
    if (max === min) return { h: 0, s: 0, l: l }
    var d = max - min
    var s = l > 0.5 ? d / (2 - max - min) : d / (max + min)
    var h = max === r ? (g - b) / d + (g < b ? 6 : 0) : max === g ? (b - r) / d + 2 : (r - g) / d + 4
    return { h: h * 60, s: s, l: l }
}

function fromHsl(h, s, l) {
    function f(n) {
        var k = (n + h / 30) % 12
        var a = s * Math.min(l, 1 - l)
        return l - a * Math.max(-1, Math.min(k - 3, Math.min(9 - k, 1)))
    }
    return { r: f(0), g: f(8), b: f(4) }
}

function luminance(c) { return c.r * 0.299 + c.g * 0.587 + c.b * 0.114 }

// Red enough to read as record: crimson round to red-orange, and not grey.
function isRed(c) {
    var x = hsl(c)
    return x.s >= 0.3 && (x.h >= 335 || x.h <= 20)
}

function clamp(v, lo, hi) { return v < lo ? lo : v > hi ? hi : v }

function recordRed(red, accent, background) {
    if (isRed(red)) return { r: red.r, g: red.g, b: red.b }
    var dark = luminance(background) < 0.5
    var x = hsl(red), a = hsl(accent)
    // How colourful the theme is, from its accent and its own "red".
    var colour = (a.s * (a.l > 0.08 && a.l < 0.92 ? 1 : 0) + x.s * (x.l > 0.08 && x.l < 0.92 ? 1 : 0)) / 2
    var s = clamp(0.45 + 0.5 * colour, 0.55, 0.82)
    // Leaning towards how light the theme's red sits, held to what reads
    // as a lamp rather than pink or brown.
    var l = dark ? clamp(0.55 + (x.l - 0.55) * 0.35, 0.5, 0.6) : clamp(0.45 + (x.l - 0.45) * 0.3, 0.38, 0.5)
    return fromHsl(357, s, l)
}
