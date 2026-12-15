import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "I18nStrings.js" as Strings

Item {
  id: root

  property var shell: null
  property string dictationState: "idle" // idle | recording | transcribing | error
  property string dictationMode: ""      // hold | toggle
  property string detailText: ""
  property string lastTranscript: ""
  property int elapsedSeconds: 0
  property bool modelLoading: false

  // Live 16-bar vocal spectrum (normalized floats 0.08..1.0)
  property real audioLevel: 0.0
  property var bars: [0.08, 0.08, 0.08, 0.08, 0.08, 0.08, 0.08, 0.08, 0.08, 0.08, 0.08, 0.08, 0.08, 0.08, 0.08, 0.08]
  property int spinnerStep: 0

  // Preferences loaded from ~/.config/omarchandy/config.json and Handy's settings_store.json
  property bool overlayPill: true
  property string overlayPosition: "bottom"
  property string activeModelName: ""
  property string selectedLanguage: "auto"

  readonly property bool isActive: dictationState === "recording" || dictationState === "transcribing"
  readonly property bool isRecording: dictationState === "recording"
  readonly property bool isTranscribing: dictationState === "transcribing"

  function tr(key) {
    return Strings.t(Commons.I18n.language, key)
  }

  function formatElapsed(sec) {
    var s = Math.max(0, Number(sec) || 0)
    var m = Math.floor(s / 60)
    var rem = s % 60
    return m + ":" + (rem < 10 ? "0" + rem : String(rem))
  }

  function prettyModelName(rawId) {
    var s = String(rawId || "").trim()
    if (!s) return ""
    var idx = s.lastIndexOf("/")
    var base = idx >= 0 ? s.substring(idx + 1) : s
    base = base.replace(/\.gguf$/i, "").replace(/-Q\d+[_A-Za-z0-9]*$/i, "")
    var parts = base.split(/[-_]+/)
    var titled = []
    for (var i = 0; i < parts.length; i++) {
      var w = parts[i]
      if (!w) continue
      titled.push(w.charAt(0).toUpperCase() + w.slice(1))
    }
    return titled.join(" ")
  }

  function applyState(nextState, nextMode, nextDetail) {
    var st = String(nextState || "idle")
    if (st !== "idle" && st !== "recording" && st !== "transcribing" && st !== "error")
      st = "idle"
    dictationState = st
    dictationMode = String(nextMode || "")
    detailText = String(nextDetail || "").slice(0, 120)

    if (st === "recording") {
      elapsedSeconds = 0
      elapsedTimer.restart()
      spinnerTimer.stop()
    } else if (st === "transcribing") {
      elapsedTimer.stop()
      audioLevel = 0.0
      spinnerTimer.restart()
    } else {
      elapsedTimer.stop()
      spinnerTimer.stop()
      audioLevel = 0.0
      modelLoading = false
    }
  }

  function finishTranscription(text) {
    var clean = String(text || "").trim()
    if (clean.length > 0)
      lastTranscript = clean.slice(0, 600)
    applyState("idle", "", "")
  }

  function reloadConfigs() {
    configReader.running = true
  }

  Component.onCompleted: reloadConfigs()

  // IPC surface called by omarchandy-ctl, omarchandy-paste, and omarchandy desktop app.
  ShellIpc {
    target: "omarchandy.panel"

    function setState(nextState: string, nextMode: string, nextDetail: string): string {
      root.applyState(nextState, nextMode, nextDetail)
      return "ok"
    }

    function finish(text: string): string {
      root.finishTranscription(text)
      return "ok"
    }

    function refreshConfig(): string {
      root.reloadConfigs()
      return "ok"
    }

    function demo(nextState: string): string {
      if (nextState === "loading") {
        root.applyState("recording", "toggle", "")
        root.modelLoading = true
      } else {
        root.modelLoading = false
        root.applyState(nextState, "toggle", "")
      }
      return "ok"
    }

    function state(): string {
      return root.dictationState
    }

    function ping(): string {
      return "ok"
    }
  }

  // Read Omarchandy UI config + Handy selected model/language without polling.
  Process {
    id: configReader
    command: [
      "python3", "-c",
      "import json, os; from pathlib import Path; " +
      "p1 = Path(os.environ.get('XDG_CONFIG_HOME', Path.home()/'.config'))/'omarchandy/config.json'; " +
      "p2 = Path(os.environ.get('XDG_DATA_HOME', Path.home()/'.local/share'))/'com.pais.handy/settings_store.json'; " +
      "cfg = json.loads(p1.read_text()) if p1.is_file() else {}; " +
      "hs = (json.loads(p2.read_text()) if p2.is_file() else {}).get('settings', {}); " +
      "print(json.dumps({'overlayPill': cfg.get('overlayPill', True), 'overlayPosition': cfg.get('overlayPosition', 'bottom'), 'selectedModel': hs.get('selected_model', ''), 'selectedLanguage': hs.get('selected_language', 'auto')}))"
    ]
    stdout: SplitParser {
      onRead: function(line) {
        try {
          var obj = JSON.parse(line)
          root.overlayPill = obj.overlayPill !== false
          root.overlayPosition = obj.overlayPosition === "top" ? "top" : "bottom"
          root.activeModelName = root.prettyModelName(obj.selectedModel)
          root.selectedLanguage = String(obj.selectedLanguage || "auto")
        } catch (e) {}
      }
    }
  }

  // Live PipeWire microphone amplitude stream — runs ONLY while recording!
  Process {
    id: levelStream
    running: root.isRecording && root.overlayPill
    command: ["omarchandy-audio-levels"]
    stdout: SplitParser {
      onRead: function(line) {
        try {
          var data = JSON.parse(line)
          if (typeof data.level === "number")
            root.audioLevel = Math.max(0.0, Math.min(1.0, data.level))
          if (Array.isArray(data.bars) && data.bars.length === 16)
            root.bars = data.bars
        } catch (e) {}
      }
    }
  }

  // Authoritative event-driven Handy log watcher: tails Handy's debug log
  // (~/.local/share/com.pais.handy/logs/handy.log) so every recording,
  // transcribing, cold model load, silence/VAD drop, cancel, or failure
  // stays 100% synchronized with Handy's real engine state in milliseconds.
  Process {
    id: handyLogWatcher
    running: true
    command: [
      "bash", "-c",
      "log=\"${XDG_DATA_HOME:-$HOME/.local/share}/com.pais.handy/logs/handy.log\"; " +
      "mkdir -p \"${log%/*}\"; touch \"$log\"; exec tail -F -n 0 \"$log\" 2>/dev/null"
    ]
    stdout: SplitParser {
      onRead: function(line) {
        var s = String(line || "")
        if (s.indexOf("transcribe_init_backends") !== -1 && root.isActive) {
          root.modelLoading = true
          return
        }
        if (s.indexOf("Loaded transcribe-cpp model") !== -1) {
          root.modelLoading = false
          return
        }
        if (s.indexOf("tray apply:") !== -1) {
          if (s.indexOf("icon=resources/recording.png") !== -1) {
            if (!root.isRecording)
              root.applyState("recording", root.dictationMode || "toggle", "")
          } else if (s.indexOf("icon=resources/transcribing.png") !== -1) {
            if (!root.isTranscribing)
              root.applyState("transcribing", "", "")
          } else if (s.indexOf("icon=resources/handy.png") !== -1 && s.indexOf("busy=false") !== -1) {
            if (root.isActive) {
              root.applyState("idle", "", "")
              Quickshell.execDetached(["omarchandy-ctl", "reset"])
            }
          }
          return
        }
        if (root.isActive && (
            s.indexOf("Recording produced no audio samples") !== -1
            || s.indexOf("Operation cancellation completed") !== -1
            || s.indexOf("Transcription result is empty") !== -1
            || s.indexOf("The microphone sent only digital silence") !== -1
            || s.indexOf("Transcription failed") !== -1
            || s.indexOf("Model not loaded") !== -1
            || s.indexOf("Model not found") !== -1)) {
          root.applyState("idle", "", "")
          Quickshell.execDetached(["omarchandy-ctl", "reset"])
        }
      }
    }
  }

  Timer {
    id: elapsedTimer
    interval: 1000
    repeat: true
    onTriggered: root.elapsedSeconds += 1
  }

  Timer {
    id: spinnerTimer
    interval: 70
    repeat: true
    onTriggered: {
      root.spinnerStep = (root.spinnerStep + 1) % 32
      var next = []
      var phase = root.spinnerStep * 0.39
      for (var i = 0; i < 16; i++) {
        var wave = 0.5 + 0.5 * Math.sin(phase - i * 0.52)
        var center = 1.0 - 0.35 * Math.abs((i - 7.5) / 7.5)
        next.push(0.14 + 0.68 * wave * center)
      }
      root.bars = next
    }
  }

  // ===================== FLOATING RECORDING PILL =====================
  OverlayWindow {
    id: pillOverlay
    shown: root.overlayPill && root.isActive
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchandy-overlay"
    mask: Region {}

    Column {
      id: pillStack
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: root.overlayPosition === "bottom" ? parent.bottom : undefined
      anchors.top: root.overlayPosition === "top" ? parent.top : undefined
      anchors.bottomMargin: root.overlayPosition === "bottom" ? Style.space(44) : 0
      anchors.topMargin: root.overlayPosition === "top" ? Style.space(44) : 0
      spacing: Style.space(6)

      opacity: pillOverlay.shown ? 1 : 0
      scale: pillOverlay.shown ? 1 : 0.96

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(pillOverlay.shown ? 180 : 120)
          easing.type: Easing.OutCubic
        }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(pillOverlay.shown ? 180 : 120)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      BorderSurface {
        id: pillCard
        readonly property int padH: Style.space(16)
        readonly property int padV: Style.space(10)

        anchors.horizontalCenter: parent.horizontalCenter
        width: pillCard.borderLeft + padH + pillRow.implicitWidth + padH + pillCard.borderRight
        height: pillCard.borderTop + padV + Math.max(Style.space(26), pillRow.implicitHeight) + padV + pillCard.borderBottom

        color: Util.alpha(Commons.Color.background, 0.96)
        borderSpec: Border.surfaceSpec(
          "popups",
          "border",
          root.isRecording ? Commons.Color.accent : Commons.Color.popups.border,
          Math.max(1, Style.space(2))
        )
        radius: Style.cornerRadius > 0 ? Math.max(Style.cornerRadius, Math.round(height / 2)) : 0

        Row {
          id: pillRow
          anchors.centerIn: parent
          spacing: Style.space(12)

          // Pulsing status dot
          Item {
            width: Style.space(12)
            height: Style.space(24)

            Rectangle {
              anchors.centerIn: parent
              width: Style.space(12)
              height: Style.space(12)
              radius: width / 2
              color: Util.alpha(Commons.Color.accent, 0.28 + root.audioLevel * 0.45)
              scale: 1.0 + root.audioLevel * 0.45
            }
            Rectangle {
              anchors.centerIn: parent
              width: Style.space(8)
              height: Style.space(8)
              radius: width / 2
              color: Commons.Color.accent
            }
          }

          // 16-bar live multi-band vocal spectrum visualizer
          Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2.5)
            height: Style.space(26)

            Repeater {
              model: 16
              delegate: Rectangle {
                required property int index
                readonly property real barVal: (root.bars && index < root.bars.length) ? Number(root.bars[index]) : 0.08
                readonly property bool speaking: root.isRecording && barVal > 0.16
                width: Math.max(2, Math.round(Style.space(3)))
                height: Math.max(Style.space(4), Math.round(Style.space(26) * barVal))
                radius: width / 2
                anchors.verticalCenter: parent.verticalCenter
                color: root.isRecording
                  ? (speaking
                      ? Util.alpha(Commons.Color.accent, 0.65 + 0.35 * barVal)
                      : Util.alpha(Commons.Color.popups.text, 0.34))
                  : Util.alpha(Commons.Color.popups.text, 0.35 + 0.50 * barVal)

                Behavior on height {
                  NumberAnimation { duration: Style.duration(30); easing.type: Easing.OutQuad }
                }
              }
            }
          }

          // Elapsed time while recording (stays fixed without jumping)
          Text {
            visible: root.isRecording
            textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            text: root.formatElapsed(root.elapsedSeconds)
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          // Subtle Esc hint while recording
          Rectangle {
            visible: root.isRecording
            anchors.verticalCenter: parent.verticalCenter
            width: escLabel.implicitWidth + Style.space(10)
            height: Style.space(20)
            radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(4)) : 0
            color: Util.alpha(Commons.Color.popups.text, 0.10)

            Text {
              id: escLabel
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: root.tr("overlay.escHint")
              color: Util.alpha(Commons.Color.popups.text, 0.72)
              font.family: Style.font.family
              font.pixelSize: Math.max(10, Style.font.caption)
            }
          }
        }
      }

      // Secondary status caption positioned cleanly BELOW the pill
      // ("Loading model...", "Transcribing...", or any transient status message).
      Rectangle {
        id: statusCaption
        readonly property string captionText: root.isRecording
          ? (root.modelLoading ? root.tr("overlay.loading") : root.detailText)
          : (root.isTranscribing ? root.tr("overlay.transcribing") : root.detailText)
        visible: captionText !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        width: captionLabel.implicitWidth + Style.space(16)
        height: captionLabel.implicitHeight + Style.space(8)
        radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Math.round(height / 2)) : 0
        color: Util.alpha(Commons.Color.background, 0.90)
        border.width: 1
        border.color: Util.alpha(Commons.Color.popups.border, 0.55)

        Text {
          id: captionLabel
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: statusCaption.captionText
          color: Util.alpha(Commons.Color.popups.text, 0.86)
          font.family: Style.font.family
          font.pixelSize: Math.max(11, Style.font.caption)
          font.weight: Font.Medium
        }
      }
    }
  }
}
