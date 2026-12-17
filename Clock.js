.pragma library

// m:ss (h:mm:ss past an hour), optionally with tenths: the one clock for the bar label and the
// popout. Seconds are floored; negatives read as zero.
function format(seconds, tenths) {
    var s = Math.max(0, seconds || 0)
    var m = Math.floor(s / 60)
    var rest = s - m * 60
    var whole = Math.floor(rest)
    var ss = (whole < 10 ? "0" : "") + whole
    // Past an hour: h:mm:ss, and the tenths give way to the hours.
    if (m >= 60) return Math.floor(m / 60) + ":" + (m % 60 < 10 ? "0" : "") + (m % 60) + ":" + ss
    var text = m + ":" + ss
    if (tenths) text += "." + Math.floor((rest - whole) * 10)
    return text
}
