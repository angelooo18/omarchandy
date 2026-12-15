import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "I18nStrings.js" as Strings

BarWidget {
  id: root
  moduleName: "omarchandy.panel"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property var svc: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor("omarchandy.panel")
    : null

  // Allow `--set demoState=recording` in `omarchy agent look plugin` to preview states.
  property string demoState: ""
  readonly property string currentState: demoState !== ""
    ? demoState
    : (svc ? svc.dictationState : "idle")
  readonly property bool isRecording: currentState === "recording"
  readonly property bool isTranscribing: currentState === "transcribing"
  readonly property bool isLoading: svc ? svc.modelLoading : false
  readonly property string activeModel: svc ? svc.activeModelName : ""
  readonly property string selectedLanguage: svc ? svc.selectedLanguage : "auto"
  readonly property bool overlayPill: svc ? svc.overlayPill : true
  readonly property string lastTranscript: svc ? svc.lastTranscript : ""

  property bool popupOpen: false
  property bool copiedFlash: false

  function close() {
    popupOpen = false
  }

  function tr(key) {
    return Strings.t(Commons.I18n.language, key)
  }

  function statusLabel() {
    if (isLoading && isRecording) return tr("status.loading")
    if (isRecording) return tr("status.recording")
    if (isTranscribing) return tr("status.transcribing")
    return tr("status.ready")
  }

  function tooltipLabel() {
    if (isLoading && isRecording) return tr("tooltip.loading")
    if (isRecording) return tr("tooltip.recording")
    if (isTranscribing) return tr("tooltip.transcribing")
    return tr("tooltip.idle")
  }

  Timer {
    id: copiedTimer
    interval: 1800
    onTriggered: root.copiedFlash = false
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: true
    fixedWidth: Math.round(Style.space(34))
    active: root.isRecording || root.isTranscribing
    tooltipText: root.tooltipLabel()
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        if (root.bar) root.bar.run("omarchandy")
      } else {
        if (root.svc) root.svc.reloadConfigs()
        root.popupOpen = !root.popupOpen
      }
    }

    // Minimal Omarchandy mark: speaking circle silhouette + vertical soundwave.
    Canvas {
      id: logoMark
      anchors.centerIn: parent
      width: Math.round(Style.space(22))
      height: Math.round(Style.space(14))
      readonly property color markColor: button.active ? button.activeColor : button.foreground
      onMarkColorChanged: requestPaint()
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      Component.onCompleted: requestPaint()

      onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        var sx = width / 46.0
        var sy = height / 28.0
        var s = Math.min(sx, sy)
        var ox = (width - 46.0 * s) / 2.0
        var oy = (height - 28.0 * s) / 2.0

        ctx.save()
        ctx.translate(ox, oy)
        ctx.scale(s, s)
        ctx.fillStyle = markColor
        ctx.strokeStyle = markColor

        // Speaking circle silhouette (mouth facing right)
        var cx = 13.0
        var cy = 14.0
        var r = 11.5
        ctx.beginPath()
        ctx.moveTo(cx, cy)
        ctx.arc(cx, cy, r, Math.PI * 0.23, Math.PI * 1.77, false)
        ctx.closePath()
        ctx.fill()

        // Minimal vertical rounded-cap waveform bars
        var bars = [
          { x: 20.5, h: 3.4 },
          { x: 24.4, h: 6.4 },
          { x: 28.3, h: 12.0 },
          { x: 32.2, h: 16.4 },
          { x: 36.1, h: 10.8 },
          { x: 40.0, h: 8.0 },
          { x: 43.9, h: 3.0 }
        ]
        ctx.lineWidth = 2.0
        ctx.lineCap = "round"
        for (var i = 0; i < bars.length; i++) {
          var b = bars[i]
          ctx.beginPath()
          ctx.moveTo(b.x, cy - b.h / 2.0)
          ctx.lineTo(b.x, cy + b.h / 2.0)
          ctx.stroke()
        }
        ctx.restore()
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(300))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      // Header row: title + status pill
      Item {
        width: parent.width
        height: Math.max(titleText.implicitHeight, statusChip.implicitHeight)

        Text {
          id: titleText
          textFormat: Text.PlainText
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: "Omarchandy"
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Rectangle {
          id: statusChip
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: statusRow.implicitWidth + Style.space(14)
          height: Style.space(22)
          radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(6)) : 0
          color: root.isRecording
            ? Util.alpha(Commons.Color.accent, 0.22)
            : Util.alpha(Commons.Color.popups.text, 0.10)

          Row {
            id: statusRow
            anchors.centerIn: parent
            spacing: Style.space(6)

            Rectangle {
              width: Style.space(7)
              height: Style.space(7)
              radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: root.isRecording || root.isTranscribing
                ? Commons.Color.accent
                : Util.alpha(Commons.Color.popups.text, 0.72)
            }

            Text {
              textFormat: Text.PlainText
              text: root.statusLabel()
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }
        }
      }

      // Active model info
      Column {
        width: parent.width
        spacing: Style.space(2)

        Text {
          textFormat: Text.PlainText
          text: root.tr("popup.model")
          color: Util.alpha(Commons.Color.popups.text, 0.65)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          elide: Text.ElideRight
          text: root.activeModel !== "" ? root.activeModel : root.tr("popup.noModel")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }

      // Quick language switcher (Auto / ES / EN)
      Column {
        width: parent.width
        spacing: Style.space(4)

        Text {
          textFormat: Text.PlainText
          text: root.tr("popup.language")
          color: Util.alpha(Commons.Color.popups.text, 0.65)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Row {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: [
              { code: "auto", label: root.tr("popup.langAuto") },
              { code: "es", label: "ES" },
              { code: "en", label: "EN" }
            ]
            delegate: Rectangle {
              required property var modelData
              readonly property bool selected: root.selectedLanguage === modelData.code
              width: Math.floor((column.width - Style.space(12)) / 3)
              height: Style.space(28)
              radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(5)) : 0
              color: selected
                ? Commons.Color.accent
                : Util.alpha(Commons.Color.popups.text, 0.08)

              Text {
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: modelData.label
                color: selected ? Commons.Color.background : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: selected
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (root.bar) root.bar.run("omarchandy-set-pref selectedLanguage " + modelData.code)
                }
              }
            }
          }
        }
      }

      // Floating recording pill toggle
      Rectangle {
        width: parent.width
        height: Style.space(28)
        radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(5)) : 0
        color: root.overlayPill
          ? Util.alpha(Commons.Color.accent, 0.24)
          : Util.alpha(Commons.Color.popups.text, 0.08)
        border.width: root.overlayPill ? 1 : 0
        border.color: Commons.Color.accent

        Text {
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: root.overlayPill ? root.tr("popup.pillOn") : root.tr("popup.pillOff")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: root.overlayPill
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            if (root.bar) root.bar.run("omarchandy-set-pref overlayPill " + (root.overlayPill ? "false" : "true"))
          }
        }
      }

      // Last transcription snippet (click to copy)
      Rectangle {
        visible: root.lastTranscript !== ""
        width: parent.width
        height: lastCol.implicitHeight + Style.space(14)
        radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(6)) : 0
        color: Util.alpha(Commons.Color.popups.text, 0.07)

        Column {
          id: lastCol
          anchors.fill: parent
          anchors.margins: Style.space(7)
          spacing: Style.space(3)

          Text {
            textFormat: Text.PlainText
            text: root.copiedFlash ? root.tr("popup.copied") : root.tr("popup.lastTranscript")
            color: root.copiedFlash ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.65)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            maximumLineCount: 3
            elide: Text.ElideRight
            wrapMode: Text.Wrap
            text: root.lastTranscript
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            if (root.bar) {
              root.bar.run("omarchandy-ctl copy-last")
              root.copiedFlash = true
              copiedTimer.restart()
            }
          }
        }
      }

      // Primary actions: Start/Stop dictation + Open Settings
      Row {
        width: parent.width
        spacing: Style.space(6)

        Rectangle {
          width: Math.floor((column.width - Style.space(6)) / 2)
          height: Style.space(32)
          radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(6)) : 0
          color: Commons.Color.accent

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: root.isRecording
              ? root.tr("popup.stopDictation")
              : (root.isTranscribing ? root.tr("popup.cancel") : root.tr("popup.startDictation"))
            color: Commons.Color.background
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              root.popupOpen = false
              if (root.bar) {
                root.bar.run(root.isTranscribing ? "omarchandy-ctl cancel" : "omarchandy-ctl toggle")
              }
            }
          }
        }

        Rectangle {
          width: Math.floor((column.width - Style.space(6)) / 2)
          height: Style.space(32)
          radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(6)) : 0
          color: Util.alpha(Commons.Color.popups.text, 0.12)

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: root.tr("popup.openSettings")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              root.popupOpen = false
              if (root.bar) root.bar.run("omarchandy")
            }
          }
        }
      }
    }
  }
}
