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
  property string folderSetting: ""
  property int maxMinutes: 10
  readonly property string saveFolder: folderSetting !== "" ? expandHome(folderSetting) : home + "/Music/sampleplugin"
  readonly property string saveFolderLabel: home !== "" && (saveFolder === home || saveFolder.indexOf(home + "/") === 0) ? "~" + saveFolder.slice(home.length) : saveFolder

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

  // ---- the crop, as fractions of the take
  property real cropStart: 0
  property real cropEnd: 1
  readonly property real clipSeconds: Math.max(0, (cropEnd - cropStart) * duration)
  readonly property string clipName: "sample-" + takeStamp + ".wav"
  property string clipPath: ""
  property bool clipReady: false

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
    folderSetting = String(folder || "")
    var m = Number(minutes)
    maxMinutes = isFinite(m) && m > 0 ? Math.min(60, Math.max(1, Math.round(m))) : 10
  }

  function saveSources() {
    if (canRecord && error.indexOf("Turn on") === 0) error = ""
    stateFile.setText(JSON.stringify({ mic: includeMic, system: includeSystem }) + "\n")
  }
  function setIncludeMic(on) {
    if (includeMic === !!on) return
    includeMic = !!on
    saveSources()
  }
  function setIncludeSystem(on) {
    if (includeSystem === !!on) return
    includeSystem = !!on
    saveSources()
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
    lastSaved = ""
    error = ""
    var files = [takePath]
    if (clipPath !== "") files.push(clipPath)
    cleanup.command = helper.concat(["discard"]).concat(files)
    cleanup.running = true
    clipPath = ""
  }

  function copyClip() {
    if (!clipReady || copier.running) return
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
      } catch (e) {}
    }
  }
}
