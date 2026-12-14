import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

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
  readonly property string activeModel: svc ? svc.activeModelName : ""
  readonly property string selectedLanguage: svc ? svc.selectedLanguage : "auto"
  readonly property bool overlayPill: svc ? svc.overlayPill : true
  readonly property bool edgeGlow: svc ? svc.edgeGlow : true
  readonly property string lastTranscript: svc ? svc.lastTranscript : ""

  property bool popupOpen: false
  property bool copiedFlash: false

  function close() {
    popupOpen = false
  }

  function statusLabel() {
    if (isRecording) return strings.t("status.recording")
    if (isTranscribing) return strings.t("status.transcribing")
    return strings.t("status.ready")
  }

  function tooltipLabel() {
    if (isRecording) return strings.t("tooltip.recording")
    if (isTranscribing) return strings.t("tooltip.transcribing")
    return strings.t("tooltip.idle")
  }

  function glyphForState() {
    if (isRecording) return "\u{F044A}"    // md-record_circle
    if (isTranscribing) return "\u{F051F}" // md-timer_sand
    return "\u{F036C}"                     // md-microphone
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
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
    text: root.glyphForState()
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
          text: strings.t("popup.model")
          color: Util.alpha(Commons.Color.popups.text, 0.65)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          elide: Text.ElideRight
          text: root.activeModel !== "" ? root.activeModel : strings.t("popup.noModel")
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
          text: strings.t("popup.language")
          color: Util.alpha(Commons.Color.popups.text, 0.65)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Row {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: [
              { code: "auto", label: strings.t("popup.langAuto") },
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

      // Indicator toggles (Pill & Edge Glow)
      Column {
        width: parent.width
        spacing: Style.space(4)

        Text {
          textFormat: Text.PlainText
          text: strings.t("popup.indicators")
          color: Util.alpha(Commons.Color.popups.text, 0.65)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Row {
          width: parent.width
          spacing: Style.space(6)

          Rectangle {
            width: Math.floor((column.width - Style.space(6)) / 2)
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
              text: strings.t("popup.pill")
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

          Rectangle {
            width: Math.floor((column.width - Style.space(6)) / 2)
            height: Style.space(28)
            radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(5)) : 0
            color: root.edgeGlow
              ? Util.alpha(Commons.Color.accent, 0.24)
              : Util.alpha(Commons.Color.popups.text, 0.08)
            border.width: root.edgeGlow ? 1 : 0
            border.color: Commons.Color.accent

            Text {
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: strings.t("popup.glow")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: root.edgeGlow
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (root.bar) root.bar.run("omarchandy-set-pref edgeGlow " + (root.edgeGlow ? "false" : "true"))
              }
            }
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
            text: root.copiedFlash ? strings.t("popup.copied") : strings.t("popup.lastTranscript")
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
              ? strings.t("popup.stopDictation")
              : (root.isTranscribing ? strings.t("popup.cancel") : strings.t("popup.startDictation"))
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
            text: strings.t("popup.openSettings")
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
