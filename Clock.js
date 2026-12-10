.pragma library

// m:ss, optionally with tenths: the one clock for the bar label and the
// popout. Seconds are floored; negatives read as zero.
function format(seconds, tenths) {
    var s = Math.max(0, seconds || 0)
    var m = Math.floor(s / 60)
    var rest = s - m * 60
    var whole = Math.floor(rest)
    var text = m + ":" + (whole < 10 ? "0" : "") + whole
    if (tenths) text += "." + Math.floor((rest - whole) * 10)
    return text
}
