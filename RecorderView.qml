import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The popout. Three moments, one screen:
//   idle       the record button, the mic toggle, where clips go
//   recording  reels turning, the live waveform on the tape, the stop button
//   review     the whole take with crop handles, preview, drag, save, discard
Item {
  id: root

  property var service: null
  // False while the popout is closed: the reels stop turning.
  property bool shown: true
  property color foreground: Commons.Color.foreground
  property string fontFamily: Style.font.family

  readonly property color accent: Commons.Color.accent
  readonly property color tint: Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.45)
  readonly property bool recording: service ? service.recording : false
  readonly property bool review: service ? service.hasTake : false
  readonly property bool micOn: service ? !!service.includeMic : false
  readonly property bool systemOn: service ? !!service.includeSystem : false
  readonly property bool canRecord: micOn || systemOn
  function sourcesLabel(mic, system) {
    return mic && system ? "Mic + system audio" : mic ? "Microphone" : system ? "System audio" : "No source on"
  }
  // True while the clip is being dragged out: the panel steps aside so the
  // drop reaches the window underneath.
  readonly property bool handingOff: chip.handingOff

  // A short note over the controls: copied, saved, dropped.
  function notify(icon, text) {
    toast.icon = icon
    toast.text = text
    toast.shown = true
    toastTimer.restart()
  }
  Timer { id: toastTimer; interval: 2600; onTriggered: toast.shown = false }
  Connections {
    target: root.service
    function onLastSavedChanged() {
      if (root.service && root.service.lastSaved !== "")
        root.notify(0xF012C, "Saved to " + root.service.saveFolderLabel)
    }
  }

  implicitWidth: Style.space(440)
  implicitHeight: column.implicitHeight

  function clock(seconds, tenths) {
    var s = Math.max(0, seconds || 0)
    var m = Math.floor(s / 60)
    var rest = s - m * 60
    var whole = Math.floor(rest)
    var text = m + ":" + (whole < 10 ? "0" : "") + whole
    if (tenths) text += "." + Math.floor((rest - whole) * 10)
    return text
  }

  // Keyboard: Enter or Space records and stops (and previews a take),
  // S saves, M toggles the microphone, Delete or X drops the take.
  function activate() {
    if (!service) return
    if (review) service.togglePreview()
    else if (recording || canRecord) service.toggleRecording()
  }
  function typed(t) {
    if (!service) return
    if ((t === "s" || t === "S") && review) service.save()
    else if ((t === "m" || t === "M") && !recording) service.setIncludeMic(!micOn)
    else if ((t === "a" || t === "A") && !recording) service.setIncludeSystem(!systemOn)
  }
  function remove() { if (service && review) service.discard() }

  Column {
    id: column
    width: parent.width
    spacing: Style.spacing.panelGap

    // ---- header
    PanelHero {
      width: parent.width
      foreground: root.foreground
      fontFamily: root.fontFamily
      iconComponent: BarReels {
        width: Math.round(Style.font.display * 1.5)
        height: Math.round(width * 0.5)
        ink: root.recording ? root.tint : root.foreground
        spinning: root.recording && root.shown && !Style.reduceMotion
      }
      title: "Tape Recorder"
      meta: {
        if (!root.service) return ""
        if (root.service.error !== "") return root.service.error
        switch (root.service.status) {
        case "starting": return "Starting…"
        case "recording": return "Recording · " + root.sourcesLabel(root.service.micInTake, root.service.systemInTake)
        case "stopping": return "Finishing…"
        case "review": return "Drag across the tape to select"
        default: return root.sourcesLabel(root.micOn, root.systemOn)
        }
      }
      // What to record: the microphone, what the computer plays, or both.
      trailingControl: Row {
        visible: !root.recording
        spacing: Style.space(6)
        Button {
          iconText: String.fromCodePoint(root.micOn ? 0xF036C : 0xF036D)
          iconSize: Style.font.iconLarge
          selected: root.micOn
          bordered: true
          foreground: root.foreground
          fontFamily: root.fontFamily
          tooltipText: root.micOn ? "Microphone on (M)" : "Microphone off (M)"
          onClicked: if (root.service) root.service.setIncludeMic(!root.micOn)
        }
        Button {
          iconText: String.fromCodePoint(root.systemOn ? 0xF057E : 0xF0581)
          iconSize: Style.font.iconLarge
          selected: root.systemOn
          bordered: true
          foreground: root.foreground
          fontFamily: root.fontFamily
          tooltipText: root.systemOn ? "System audio on (A)" : "System audio off (A)"
          onClicked: if (root.service) root.service.setIncludeSystem(!root.systemOn)
        }
      }
    }

    // ---- reels and tape; the tape is the waveform
    Item {
      width: parent.width
      height: deck.height + Style.space(18)

      TapeDeck {
        id: deck
        width: parent.width
        height: Style.space(170)
        peaks: root.service ? root.service.peaks : []
        revision: root.service ? root.service.peakRevision : 0
        mode: root.recording ? "live" : root.review ? "full" : "idle"
        active: root.shown
        spinning: root.service ? (root.service.status === "recording" || root.service.playing) : false
        selectionStart: root.service ? root.service.cropStart : 0
        selectionEnd: root.service ? root.service.cropEnd : 1
        playing: root.service ? root.service.playing : false
        playProgress: playClock.progress
        foreground: root.foreground
        accent: root.accent
        tint: root.tint
        fontFamily: root.fontFamily
        onCropMoved: function(start, end) { if (root.service) root.service.setCrop(start, end) }
      }

      // Preview position, eased across the clip while it plays.
      QtObject {
        id: playClock
        property real progress: 0
        property NumberAnimation anim: NumberAnimation {
          target: playClock
          property: "progress"
          from: 0
          to: 1
        }
      }
      Connections {
        target: root.service
        function onPlayingChanged() {
          playClock.anim.stop()
          playClock.progress = 0
          if (root.service.playing) {
            playClock.anim.duration = Math.max(1, root.service.clipSeconds * 1000)
            playClock.anim.start()
          }
        }
      }

      // Running time over the tape while recording: a dot that breathes and
      // steady digits.
      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: deck.y + Style.space(2)
        spacing: Style.space(6)
        opacity: root.recording ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Style.duration(200) } }

        Rectangle {
          id: recDot
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(7)
          height: width
          radius: width / 2
          color: root.tint
          SequentialAnimation on opacity {
            running: root.recording && root.shown && !Style.reduceMotion
            loops: Animation.Infinite
            NumberAnimation { to: 0.35; duration: 700; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
          }
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.clock(root.service ? root.service.elapsed : 0, true)
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
          font.features: { "tnum": 1 }
        }
      }

      // A hint under blank tape.
      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        visible: !root.recording && !root.review
        textFormat: Text.PlainText
        text: root.canRecord ? (root.systemOn ? "Play something, then hit record" : "Hit record and make some noise")
                             : "Turn on the mic or system audio to record"
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      // Crop times under the tape.
      Item {
        visible: root.review
        x: deck.takeStart
        width: deck.takeWidth
        anchors.bottom: parent.bottom
        height: startLabel.implicitHeight
        Text {
          id: startLabel
          x: Math.max(-deck.takeStart + Style.space(2), (root.service ? root.service.cropStart : 0) * parent.width - implicitWidth / 2)
          textFormat: Text.PlainText
          text: root.service ? root.clock(root.service.cropStart * root.service.duration, true) : ""
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.features: { "tnum": 1 }
        }
        Text {
          x: Math.min(parent.width - implicitWidth / 2, (root.service ? root.service.cropEnd : 1) * parent.width - implicitWidth / 2)
          textFormat: Text.PlainText
          text: root.service ? root.clock(root.service.cropEnd * root.service.duration, true) : ""
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.features: { "tnum": 1 }
        }
      }
    }

    // ---- controls
    Item {
      width: parent.width
      height: Math.max(record.height, reviewRow.implicitHeight)

      RecordButton {
        id: record
        anchors.centerIn: parent
        visible: !root.review
        recording: root.recording
        busy: root.service ? (root.service.status === "starting" || root.service.status === "stopping") : false
        foreground: root.foreground
        tint: root.tint
        // Nothing to record from: the button rests, the hint says why.
        opacity: root.recording || root.canRecord ? 1 : 0.35
        enabled: root.recording || root.canRecord
        Behavior on opacity { NumberAnimation { duration: Style.duration(160) } }
        onClicked: if (root.service) root.service.toggleRecording()
      }

      Row {
        id: reviewRow
        anchors.centerIn: parent
        visible: root.review
        spacing: Style.space(8)

        Button {
          anchors.verticalCenter: parent.verticalCenter
          iconText: String.fromCodePoint(0xF0A7A)
          iconSize: Style.font.iconLarge
          bordered: true
          foreground: root.foreground
          fontFamily: root.fontFamily
          tooltipText: "Discard (Delete)"
          onClicked: if (root.service) root.service.discard()
        }

        Button {
          anchors.verticalCenter: parent.verticalCenter
          iconText: String.fromCodePoint(root.service && root.service.playing ? 0xF04DB : 0xF040A)
          iconSize: Style.font.iconLarge
          bordered: true
          foreground: root.foreground
          fontFamily: root.fontFamily
          opacity: root.service && root.service.clipReady ? 1 : 0.5
          tooltipText: root.service && root.service.playing ? "Stop preview (Space)" : "Preview (Space)"
          onClicked: if (root.service) root.service.togglePreview()
        }

        DragChip {
          id: chip
          anchors.verticalCenter: parent.verticalCenter
          filePath: root.service ? root.service.clipPath : ""
          ready: root.service ? root.service.clipReady : false
          label: root.service ? root.service.clipName : ""
          detail: root.service ? root.clock(root.service.clipSeconds, true) + " · WAV" : ""
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          onCopyRequested: {
            if (!root.service) return
            root.service.copyClip()
            root.notify(0xF018F, "Copied · paste into any folder with Ctrl+V")
          }
          onDragBegan: if (root.service) root.service.copyClip()
          onDropped: {
            root.notify(0xF012C, "Dropped into the folder")
            // The file manager may have moved the file away; cut a fresh one.
            if (root.service) root.service.prepareClip()
          }
        }

        Button {
          anchors.verticalCenter: parent.verticalCenter
          text: "Save"
          iconText: String.fromCodePoint(root.service && root.service.lastSaved !== "" ? 0xF012C : 0xF0193)
          bordered: true
          active: true
          foreground: root.foreground
          fontFamily: root.fontFamily
          tooltipText: "Save to " + (root.service ? root.service.saveFolderLabel : "") + " (S)"
          onClicked: if (root.service) root.service.save()
        }
      }
    }

    // ---- where clips go
    Item {
      width: parent.width
      height: Math.max(folderRow.implicitHeight, toast.height)

      Rectangle {
        id: toast
        property int icon: 0xF012C
        property string text: ""
        property bool shown: false
        anchors.centerIn: parent
        width: toastRow.implicitWidth + Style.space(24)
        height: toastRow.implicitHeight + Style.space(10)
        radius: height / 2
        color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.14)
        border.width: Math.max(1, Style.normalBorderWidth)
        border.color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45)
        opacity: shown ? 1 : 0
        scale: shown ? 1 : 0.94
        Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
        Behavior on scale { NumberAnimation { duration: Style.duration(220); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

        Row {
          id: toastRow
          anchors.centerIn: parent
          spacing: Style.space(6)
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: String.fromCodePoint(toast.icon)
            color: root.accent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: toast.text
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }
        }
      }

      Row {
        id: folderRow
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.space(6)
        opacity: toast.shown ? 0 : folderArea.containsMouse ? 1 : 0.75
        Behavior on opacity { NumberAnimation { duration: Style.duration(140) } }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: String.fromCodePoint(root.service && root.service.lastSaved !== "" ? 0xF012C : 0xF135A)
          color: root.service && root.service.lastSaved !== "" ? root.accent : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: {
            if (!root.service) return ""
            if (root.service.lastSaved !== "") return "Saved " + root.service.lastSaved.replace(/^.*\//, "")
            if (root.recording) return "Right-click the bar icon to stop anytime"
            return "Saves to " + root.service.saveFolderLabel
          }
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.underline: folderArea.containsMouse
        }
      }

      MouseArea {
        id: folderArea
        anchors.fill: folderRow
        enabled: !toast.shown
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: if (root.service) root.service.openFolder()
      }
    }
  }
}
