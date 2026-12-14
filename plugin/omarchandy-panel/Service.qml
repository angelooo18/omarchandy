import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property var shell: null
  property string dictationState: "idle" // idle | recording | transcribing | error
  property string dictationMode: ""      // hold | toggle
  property string detailText: ""
  property string lastTranscript: ""
  property int elapsedSeconds: 0

  // Live audio waveform bars (12 normalized floats 0.08..1.0)
  property real audioLevel: 0.0
  property var bars: [0.12, 0.16, 0.22, 0.28, 0.34, 0.40, 0.40, 0.34, 0.28, 0.22, 0.16, 0.12]
  property int spinnerStep: 0

  // Preferences loaded from ~/.config/omarchandy/config.json and Handy's settings_store.json
  property bool overlayPill: true
  property string overlayPosition: "bottom"
  property bool edgeGlow: true
  property real edgeGlowIntensity: 0.85
  property string activeModelName: ""
  property string selectedLanguage: "auto"

  // Active window rect (monitor-relative logical pixels) for Edge Glow
  property bool hasWindowRect: false
  property real glowX: 0
  property real glowY: 0
  property real glowW: 0
  property real glowH: 0

  readonly property bool isActive: dictationState === "recording" || dictationState === "transcribing"
  readonly property bool isRecording: dictationState === "recording"
  readonly property bool isTranscribing: dictationState === "transcribing"

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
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
    return base.replace(/\.gguf$/i, "").replace(/-Q\d+[_A-Za-z0-9]*$/i, "")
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
      if (root.edgeGlow)
        windowRectProc.running = true
    } else if (st === "transcribing") {
      elapsedTimer.stop()
      audioLevel = 0.0
      spinnerTimer.restart()
    } else {
      elapsedTimer.stop()
      spinnerTimer.stop()
      audioLevel = 0.0
      hasWindowRect = false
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
      root.applyState(nextState, "toggle", "")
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
      "cfg = {}; hs = {}; " +
      "p1 = Path(os.environ.get('XDG_CONFIG_HOME', Path.home()/'.config'))/'omarchandy/config.json'; " +
      "p2 = Path(os.environ.get('XDG_DATA_HOME', Path.home()/'.local/share'))/'com.pais.handy/settings_store.json'; " +
      "cfg = json.loads(p1.read_text()) if p1.is_file() else {}; " +
      "hs = (json.loads(p2.read_text()) if p2.is_file() else {}).get('settings', {}); " +
      "print(json.dumps({'overlayPill': cfg.get('overlayPill', True), 'overlayPosition': cfg.get('overlayPosition', 'bottom'), 'edgeGlow': cfg.get('edgeGlow', True), 'edgeGlowIntensity': cfg.get('edgeGlowIntensity', 0.85), 'selectedModel': hs.get('selected_model', ''), 'selectedLanguage': hs.get('selected_language', 'auto')}))"
    ]
    stdout: SplitParser {
      onRead: function(line) {
        try {
          var obj = JSON.parse(line)
          root.overlayPill = obj.overlayPill !== false
          root.overlayPosition = obj.overlayPosition === "top" ? "top" : "bottom"
          root.edgeGlow = obj.edgeGlow !== false
          root.edgeGlowIntensity = Math.max(0.2, Math.min(1.0, Number(obj.edgeGlowIntensity) || 0.85))
          root.activeModelName = root.prettyModelName(obj.selectedModel)
          root.selectedLanguage = String(obj.selectedLanguage || "auto")
        } catch (e) {}
      }
    }
  }

  // Query active window geometry in monitor-local coordinates when recording starts.
  Process {
    id: windowRectProc
    command: [
      "python3", "-c",
      "import json, subprocess; " +
      "w = json.loads(subprocess.check_output(['hyprctl', 'activewindow', '-j']).decode()); " +
      "ms = json.loads(subprocess.check_output(['hyprctl', 'monitors', '-j']).decode()); " +
      "mid = w.get('monitor'); " +
      "m = next((x for x in ms if x.get('id') == mid), None) or (ms[0] if ms else {}); " +
      "at = w.get('at') or [0, 0]; sz = w.get('size') or [0, 0]; " +
      "print(json.dumps({'ok': sz[0] > 0 and sz[1] > 0, 'x': at[0] - m.get('x', 0), 'y': at[1] - m.get('y', 0), 'w': sz[0], 'h': sz[1]}))"
    ]
    stdout: SplitParser {
      onRead: function(line) {
        try {
          var r = JSON.parse(line)
          if (r.ok) {
            root.glowX = Number(r.x) || 0
            root.glowY = Number(r.y) || 0
            root.glowW = Number(r.w) || 0
            root.glowH = Number(r.h) || 0
            root.hasWindowRect = true
          } else {
            root.hasWindowRect = false
          }
        } catch (e) {
          root.hasWindowRect = false
        }
      }
    }
  }

  // Live PipeWire microphone amplitude stream — runs ONLY while recording!
  Process {
    id: levelStream
    running: root.isRecording && (root.overlayPill || root.edgeGlow)
    command: ["omarchandy-audio-levels"]
    stdout: SplitParser {
      onRead: function(line) {
        try {
          var data = JSON.parse(line)
          if (typeof data.level === "number")
            root.audioLevel = Math.max(0.0, Math.min(1.0, data.level))
          if (Array.isArray(data.bars) && data.bars.length === 12)
            root.bars = data.bars
        } catch (e) {}
      }
    }
  }

  // Event-driven Handy journal watcher: immediately clears transcribing state
  // if Handy finishes with empty speech / silence or cancels internally.
  Process {
    id: journalWatcher
    running: true
    command: ["journalctl", "--user", "-u", "omarchandy-handy.service", "-f", "-n", "0", "-o", "cat"]
    stdout: SplitParser {
      onRead: function(line) {
        var s = String(line || "")
        if (root.isTranscribing) {
          if (s.indexOf("Transcription result is empty") !== -1
              || s.indexOf("empty transcription") !== -1
              || s.indexOf("No speech detected") !== -1
              || s.indexOf("Transcription failed") !== -1
              || s.indexOf("Model not loaded") !== -1
              || s.indexOf("Model not found") !== -1
              || s.indexOf("cancelled") !== -1) {
            root.applyState("idle", "", "")
            resetStateProc.running = true
          }
        }
      }
    }
  }

  Process {
    id: resetStateProc
    command: ["omarchandy-ctl", "reset"]
  }

  Timer {
    id: elapsedTimer
    interval: 1000
    repeat: true
    onTriggered: root.elapsedSeconds += 1
  }

  Timer {
    id: spinnerTimer
    interval: 90
    repeat: true
    onTriggered: {
      root.spinnerStep = (root.spinnerStep + 1) % 12
      var next = []
      for (var i = 0; i < 12; i++) {
        var d = Math.abs(i - root.spinnerStep)
        var v = Math.max(0.16, 0.85 - d * 0.22)
        next.push(v)
      }
      root.bars = next
    }
  }

  // ===================== OVERLAY 1: ACTIVE WINDOW EDGE GLOW =====================
  OverlayWindow {
    id: glowOverlay
    shown: root.edgeGlow && root.isActive && root.hasWindowRect
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchandy-glow"
    mask: Region {}

    Item {
      id: glowFrame
      x: root.glowX
      y: root.glowY
      width: root.glowW
      height: root.glowH

      readonly property real pulseBoost: root.isRecording
        ? (0.68 + root.audioLevel * 0.32)
        : 0.55
      readonly property real baseAlpha: root.edgeGlowIntensity * pulseBoost

      opacity: glowOverlay.shown ? 1 : 0
      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(glowOverlay.shown ? 180 : 120)
          easing.type: Easing.OutCubic
        }
      }

      // Soft outer aura ring
      Rectangle {
        anchors.fill: parent
        anchors.margins: -8
        radius: Style.cornerRadius + 8
        color: "transparent"
        border.width: 8
        border.color: Util.alpha(Commons.Color.accent, 0.14 * glowFrame.baseAlpha)
      }

      // Mid-glow halo ring
      Rectangle {
        anchors.fill: parent
        anchors.margins: -4
        radius: Style.cornerRadius + 4
        color: "transparent"
        border.width: 4
        border.color: Util.alpha(Commons.Color.accent, 0.30 * glowFrame.baseAlpha)
      }

      // Crisp inner accent rim hugging the active window edge
      Rectangle {
        anchors.fill: parent
        radius: Style.cornerRadius
        color: "transparent"
        border.width: 2
        border.color: Util.alpha(Commons.Color.accent, 0.88 * glowFrame.baseAlpha)
      }
    }
  }

  // ===================== OVERLAY 2: FLOATING RECORDING PILL =====================
  OverlayWindow {
    id: pillOverlay
    shown: root.overlayPill && root.isActive
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchandy-overlay"
    mask: Region {}

    BorderSurface {
      id: pillCard
      readonly property int padH: Style.space(16)
      readonly property int padV: Style.space(10)

      width: pillCard.borderLeft + padH + pillRow.implicitWidth + padH + pillCard.borderRight
      height: pillCard.borderTop + padV + Math.max(Style.space(26), pillRow.implicitHeight) + padV + pillCard.borderBottom
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: root.overlayPosition === "bottom" ? parent.bottom : undefined
      anchors.top: root.overlayPosition === "top" ? parent.top : undefined
      anchors.bottomMargin: root.overlayPosition === "bottom" ? Style.space(52) : 0
      anchors.topMargin: root.overlayPosition === "top" ? Style.space(52) : 0

      color: Util.alpha(Commons.Color.background, 0.96)
      borderSpec: Border.surfaceSpec(
        "popups",
        "border",
        root.isRecording ? Commons.Color.accent : Commons.Color.popups.border,
        Math.max(1, Style.space(2))
      )
      radius: Style.cornerRadius > 0 ? Math.max(Style.cornerRadius, Math.round(height / 2)) : 0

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

        // 12-bar live waveform visualizer
        Row {
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(3)
          height: Style.space(22)

          Repeater {
            model: 12
            delegate: Rectangle {
              required property int index
              readonly property real barVal: (root.bars && index < root.bars.length) ? Number(root.bars[index]) : 0.14
              width: Style.space(3)
              height: Math.max(Style.space(4), Math.round(Style.space(22) * barVal))
              radius: Style.cornerRadius > 0 ? width / 2 : 0
              anchors.verticalCenter: parent.verticalCenter
              color: root.isRecording
                ? Commons.Color.accent
                : Util.alpha(Commons.Color.popups.text, 0.72)

              Behavior on height {
                NumberAnimation { duration: Style.duration(55); easing.type: Easing.OutCubic }
              }
            }
          }
        }

        // Elapsed time or transcribing status
        Text {
          textFormat: Text.PlainText
          anchors.verticalCenter: parent.verticalCenter
          text: root.isRecording
            ? root.formatElapsed(root.elapsedSeconds)
            : strings.t("overlay.transcribing")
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
            text: strings.t("overlay.escHint")
            color: Util.alpha(Commons.Color.popups.text, 0.72)
            font.family: Style.font.family
            font.pixelSize: Math.max(10, Style.font.caption)
          }
        }
      }
    }
  }
}
