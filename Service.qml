import QtQuick
import Quickshell
import Quickshell.Io

// One per shell. The bar builds a widget per monitor, so the recorder, the
// take and the crop all live here and keep going while the popout is closed.
// Widgets reach this object with bar.shell.serviceFor(pluginId).
Item {
  id: root

  // Injected by the shell after creation.
  property var shell: null
  property var manifest: null

  readonly property string pluginId: "clumzeez.taperecorder"
  // What the widgets expect of this object. A service is kept loaded across
  // a plugin update, so a newer widget checks this before relying on it.
  readonly property int apiVersion: 2

  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "")).replace(/\/$/, "")
  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || home + "/.cache") + "/clumzeez.taperecorder"
  readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/omarchy/settings/taperecorder.json"
  readonly property string takePath: cacheDir + "/take.wav"
  readonly property string clipDir: cacheDir + "/clip"
  readonly property var helper: ["python3", "-B", pluginDir + "/bin/taperecorder"]
  readonly property int peaksPerSecond: 25
  readonly property int rate: 48000

  // ---- settings, pushed by the bar widget from its shell.json entry
  // The shell setting wins when present; otherwise the folder chosen in
  // the popout (remembered in the state file below) applies; otherwise
  // the default. folderSetting is the effective path, unexpanded forms
  // kept in the two backing properties.
  property string shellFolderSetting: ""
  property string stateFolder: ""
  property string folderSetting: ""
  property int maxMinutes: 0
  readonly property string saveFolder: folderSetting !== "" ? expandHome(folderSetting) : home + "/Music/sampleplugin"
  readonly property string saveFolderLabel: home !== "" && (saveFolder === home || saveFolder.indexOf(home + "/") === 0) ? "~" + saveFolder.slice(home.length) : saveFolder
  function applyFolderSetting() {
    folderSetting = shellFolderSetting !== "" ? expandHome(shellFolderSetting) : stateFolder
  }

  // ---- remembered between sessions
  // Sources: the microphone is on and system audio off until changed.
  property bool includeMic: true
  property bool includeSystem: false
  readonly property bool canRecord: includeMic || includeSystem

  // ---- the take. status: idle | starting | recording | stopping | review
  property string status: "idle"
  readonly property bool recording: status === "starting" || status === "recording" || status === "stopping"
  readonly property bool hasTake: status === "review"
  // Peak per 40 ms, 0..1. Mutated in place; peakRevision says it changed.
  property var peaks: []
  property int peakRevision: 0
  property real elapsed: 0
  property real duration: 0
  property string takeStamp: ""
  property bool micInTake: false
  property bool systemInTake: false
  // How far the reels have changed over, 0..1, for the popout's reels and
  // the bar's hubs alike. Quickly at first and ever more slowly, so even a
  // ten-second take visibly moves tape across, and fully over at ten
  // minutes (or the longest take allowed, if shorter).
  readonly property real tapeUsed: {
    var seconds = recording ? elapsed : hasTake ? duration : 0
    var full = maxMinutes > 0 ? Math.min(600, maxMinutes * 60) : 600
    var tau = full / 5
    return Math.min(1, (1 - Math.exp(-seconds / tau)) / (1 - Math.exp(-full / tau)))
  }

  // ---- the crop, as fractions of the take
  property real cropStart: 0
  property real cropEnd: 1
  readonly property real clipSeconds: Math.max(0, (cropEnd - cropStart) * duration)
  // The user's name for this take's clip, without ".wav"; empty means the
  // timestamped default. Kept across re-crops, cleared with the take.
  property string customClipName: ""
  readonly property string clipName: customClipName !== "" ? customClipName + ".wav" : "sample-" + takeStamp + ".wav"
  property string clipPath: ""
  property bool clipReady: false
  // The clip last put on the clipboard (Eject), so a rename, which cuts the
  // clip under a new name and clears the old file, can put the new one
  // there in its place. Cleared with the take.
  property string copiedPath: ""

  // ---- preview and saving
  property bool playing: false
  property string lastSaved: ""
  property string error: ""

  signal saved(string path)
  signal copied()

  function expandHome(path) {
    var p = String(path || "").trim()
    if (p === "~") return home
    if (p.indexOf("~/") === 0) return home + p.slice(1)
    return p
  }

  function stamp() {
    var d = new Date()
    function two(n) { return n < 10 ? "0" + n : "" + n }
    return d.getFullYear() + two(d.getMonth() + 1) + two(d.getDate())
      + "-" + two(d.getHours()) + two(d.getMinutes()) + two(d.getSeconds())
  }

  function configure(folder, minutes) {
    shellFolderSetting = String(folder || "")
    applyFolderSetting()
    var m = Number(minutes)
    // 0: no limit (the take runs until stopped, the disk is nearly full,
    // or a WAV file can hold no more).
    maxMinutes = isFinite(m) && m > 0 ? Math.min(720, Math.max(1, Math.round(m))) : 0
  }

  function saveState() {
    if (canRecord && error.indexOf("Turn on") === 0) error = ""
    stateFile.setText(JSON.stringify({ mic: includeMic, system: includeSystem, folder: stateFolder }) + "\n")
  }
  function setIncludeMic(on) {
    if (includeMic === !!on) return
    includeMic = !!on
    saveState()
  }
  function setIncludeSystem(on) {
    if (includeSystem === !!on) return
    includeSystem = !!on
    saveState()
  }

  // The popout's folder form lands here. "~" expands, a
  // bare relative path is taken under the home directory, trailing
  // slashes go; empty clears back to the shell setting or the default.
  function setSaveFolder(path) {
    var s = expandHome(String(path || ""))
    if (s !== "" && s.charAt(0) !== "/") s = home + "/" + s
    while (s.length > 1 && s.charAt(s.length - 1) === "/") s = s.slice(0, s.length - 1)
    stateFolder = s
    applyFolderSetting()
    saveState()
  }

  // ---- recording

  function toggleRecording() {
    if (recording) stopRecording()
    else startRecording()
  }

  function startRecording() {
    if (recording) return
    if (!canRecord) {
      error = "Turn on the microphone or system audio first"
      return
    }
    stopPreview()
    error = ""
    lastSaved = ""
    peaks = []
    peakRevision++
    elapsed = 0
    duration = 0
    cropStart = 0
    cropEnd = 1
    clipReady = false
    clipPath = ""
    copiedPath = ""
    customClipName = ""
    takeStamp = stamp()
    micInTake = includeMic
    systemInTake = includeSystem
    status = "starting"
    var argv = helper.concat(["record", takePath, "--max-seconds", String(maxMinutes * 60)])
    if (includeSystem) argv.push("--system")
    if (includeMic) argv.push("--mic")
    recorder.command = argv
    recorder.running = true
  }

  function stopRecording() {
    if (!recorder.running) {
      if (recording) status = "idle"
      return
    }
    status = "stopping"
    recorder.signal(15)
    stopGuard.restart()
  }

  function recorderLine(line) {
    var parts = String(line).split(" ")
    var kind = parts[0]
    if (kind === "p") {
      peaks.push(Math.max(0, Math.min(1, Number(parts[1]) || 0)))
      elapsed = (Number(parts[2]) || 0) / rate
      peakRevision++
    } else if (kind === "ready") {
      if (status === "starting") status = "recording"
    } else if (kind === "done") {
      duration = (Number(parts[1]) || 0) / rate
    } else if (kind === "limit") {
      if (parts[1] === "disk") error = "Stopped: the disk is nearly full"
      else if (parts[1] === "size") error = "Stopped: a WAV file can hold no more (about 6 hours)"
      status = "stopping"
    } else if (kind === "s") {
      // A source stopped: what is still in the take is the truth from here.
      var lost = parts[1] === "mic" ? "Microphone" : "System audio"
      if (parts[1] === "mic") micInTake = false
      else if (parts[1] === "system") systemInTake = false
      var reason = parts.slice(2).join(" ")
      error = lost + " stopped" + (reason !== "" ? ": " + reason : "")
        + (micInTake || systemInTake ? " — recording continues without it" : " — saved what was recorded")
    } else if (kind === "e") {
      error = parts.slice(1).join(" ")
    }
  }

  function recorderExited(code) {
    stopGuard.stop()
    if (code === 0 && duration > 0) {
      status = "review"
      prepareClip()
    } else {
      // A quick cancel (stop pressed before any audio arrived) is not an error.
      var cancelled = status === "stopping" && error === "No audio came through"
      status = "idle"
      if (cancelled) error = ""
      else if (error === "") error = "Recording stopped unexpectedly"
    }
  }

  // ---- crop

  function setCrop(start, end) {
    var minGap = duration > 0 ? Math.min(1, 0.02 / duration) : 0.01
    var s = Math.max(0, Math.min(1, start))
    var e = Math.max(0, Math.min(1, end))
    if (e - s < minGap) {
      if (s !== cropStart) s = e - minGap
      else e = s + minGap
    }
    cropStart = Math.max(0, s)
    cropEnd = Math.min(1, e)
    clipReady = false
    if (playing) stopPreview()
    clipTimer.restart()
  }

  // A clip name typed by the user: trimmed, ".wav" taken off if they typed
  // it, path separators and control characters flattened, capped in
  // length. Empty (or all punctuation) reverts to the timestamped default.
  function sanitizeClipName(name) {
    var s = String(name || "").replace(/^\s+|\s+$/g, "")
    s = s.replace(/\.wav$/i, "")
    s = s.replace(/[/\\\x00-\x1f\x7f]/g, "-")
    s = s.replace(/^[\s.]+/, "").replace(/[\s.]+$/, "")
    return s.slice(0, 80)
  }

  function renameClip(name) {
    if (!hasTake) return
    var base = sanitizeClipName(name)
    var current = customClipName !== "" ? customClipName : "sample-" + takeStamp
    if (base === current) return
    customClipName = base
    lastSaved = ""
    stopPreview()
    prepareClip()
  }

  property int clipGeneration: 0

  function prepareClip() {
    if (!hasTake) return
    clipReady = false
    clipGeneration++
    // A running job keeps its command; the newest crop is cut once it ends.
    if (clipJob.running) {
      clipJob.pending = true
      return
    }
    var target = clipDir + "/" + clipName
    clipJob.generation = clipGeneration
    clipJob.command = helper.concat(["trim", takePath, target,
      String(cropStart * duration), String(cropEnd * duration), "--clear-dir"])
    clipJob.running = true
  }

  // ---- preview

  function togglePreview() {
    if (playing) stopPreview()
    else startPreview()
  }

  function startPreview() {
    if (!clipReady || recording) return
    player.command = ["pw-play", clipPath]
    player.running = true
    playing = true
  }

  function stopPreview() {
    if (player.running) player.signal(15)
    playing = false
  }

  // ---- keep or drop

  function save() {
    if (!hasTake || saveJob.running) return
    error = ""
    saveJob.command = helper.concat(["trim", takePath, saveFolder + "/" + clipName,
      String(cropStart * duration), String(cropEnd * duration), "--unique"])
    saveJob.running = true
  }

  function discard() {
    if (recording) return
    stopPreview()
    // In-flight cuts/saves belong to the take being dropped: stop them and
    // invalidate their results so they cannot resurrect clipPath/lastSaved.
    clipGeneration++
    clipJob.pending = false
    if (clipJob.running) clipJob.running = false
    if (saveJob.running) saveJob.running = false
    status = "idle"
    peaks = []
    peakRevision++
    elapsed = 0
    duration = 0
    clipReady = false
    customClipName = ""
    lastSaved = ""
    error = ""
    var files = [takePath]
    if (clipPath !== "") files.push(clipPath)
    cleanup.command = helper.concat(["discard"]).concat(files)
    cleanup.running = true
    clipPath = ""
    copiedPath = ""
  }

  function copyClip() {
    if (!clipReady || copier.running) return
    copiedPath = clipPath
    copier.command = ["wl-copy", "--type", "text/uri-list", "file://" + encodeURI(clipPath)]
    copier.running = true
  }

  function openFolder() {
    var folder = lastSaved !== "" ? lastSaved.replace(/\/[^\/]*$/, "") : saveFolder
    Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && exec xdg-open \"$1\"", "sh", folder])
  }

  Component.onDestruction: {
    if (recorder.running) recorder.signal(15)
    if (player.running) player.signal(15)
  }

  // For keybinds and scripts:  omarchy-shell taperecorder toggle
  IpcHandler {
    target: "taperecorder"

    function toggle(): void { root.toggleRecording() }
    function start(): void { root.startRecording() }
    function stop(): void { root.stopRecording() }
    function save(): void { root.save() }
    function discard(): void { root.discard() }
    function sources(mic: bool, system: bool): void {
      root.setIncludeMic(mic)
      root.setIncludeSystem(system)
    }
    function crop(start: real, end: real): void { root.setCrop(start, end) }
    function status(): string {
      return JSON.stringify({
        status: root.status,
        elapsed: root.elapsed,
        duration: root.duration,
        includeMic: root.includeMic,
        includeSystem: root.includeSystem,
        cropStart: root.cropStart,
        cropEnd: root.cropEnd,
        clipReady: root.clipReady,
        clipPath: root.clipPath,
        lastSaved: root.lastSaved,
        error: root.error
      })
    }
  }

  Process {
    id: recorder
    stdout: SplitParser { onRead: function(line) { root.recorderLine(line) } }
    stderr: StdioCollector {}
    onExited: function(code) { root.recorderExited(code) }
  }

  // A recorder that ignores the stop is ended after a few seconds.
  Timer {
    id: stopGuard
    interval: 4000
    onTriggered: if (recorder.running) recorder.running = false
  }

  Timer {
    id: clipTimer
    interval: 250
    onTriggered: root.prepareClip()
  }

  Process {
    id: clipJob
    property int generation: 0
    property bool pending: false
    stdout: StdioCollector {
      onStreamFinished: {
        var r = null
        try { r = JSON.parse(String(text || "").trim()) } catch (e) {}
        if (r && r.ok && root.hasTake && clipJob.generation === root.clipGeneration) {
          root.clipPath = String(r.path)
          root.clipReady = !clipTimer.running
          // Renamed since it was copied: the clipboard's file is gone.
          if (root.clipReady && root.copiedPath !== "" && root.copiedPath !== root.clipPath) root.copyClip()
        } else if (root.hasTake && clipJob.generation === root.clipGeneration && !clipJob.pending) {
          root.error = r && r.error ? "Could not cut the clip: " + r.error : "Could not cut the clip"
        }
      }
    }
    onExited: {
      if (!pending) return
      pending = false
      Qt.callLater(root.prepareClip)
    }
  }

  Process {
    id: saveJob
    stdout: StdioCollector {
      onStreamFinished: {
        if (!root.hasTake) return
        var r = null
        try { r = JSON.parse(String(text || "").trim()) } catch (e) {}
        if (r && r.ok) {
          root.lastSaved = String(r.path)
          root.saved(root.lastSaved)
        } else {
          root.error = r && r.error ? "Could not save: " + r.error : "Could not save the clip"
        }
      }
    }
  }

  Process {
    id: player
    // A preview we stopped on purpose clears `playing` first (stopPreview),
    // so a nonzero exit seen while still playing is a genuine failure.
    onExited: function(code) {
      if (code !== 0 && root.playing) root.error = "Could not play the preview"
      root.playing = false
    }
  }

  Process {
    id: copier
    onExited: function(code) {
      if (code === 0) root.copied()
      else root.error = "Could not copy the clip"
    }
  }

  Process { id: cleanup }

  FileView {
    id: stateFile
    path: root.statePath
    atomicWrites: true
    printErrors: false
    onLoaded: {
      try {
        var s = JSON.parse(text() || "{}")
        // Older builds saved only includeMic; the new defaults win over it.
        if (s.mic !== undefined) root.includeMic = !!s.mic
        if (s.system !== undefined) root.includeSystem = !!s.system
        if (s.folder !== undefined) {
          root.stateFolder = String(s.folder || "")
          root.applyFolderSetting()
        }
      } catch (e) {}
    }
  }
}
