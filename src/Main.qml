import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 980
    height: 680
    minimumWidth: 720
    minimumHeight: 500
    visible: true
    title: "Omarchandy"
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property color surfaceColor: theme.colors.lighter_background || Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04)
    readonly property color cardColor: theme.light
        ? Qt.rgba(0, 0, 0, 0.035)
        : Qt.rgba(1, 1, 1, 0.045)
    readonly property color borderColor: theme.colors.selection || Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.14)
    readonly property color mutedColor: theme.colors.muted || theme.colors.dark_foreground || Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.62)
    readonly property color dangerColor: theme.colors.red || "#e05252"
    readonly property color successColor: theme.colors.green || "#4ec970"

    property int currentPage: pageIndexForName(backend.initialPage)
    property string modelFilter: "recommended"
    property string modelSearch: ""
    property string historySearch: ""

    readonly property bool typing: (activeFocusItem instanceof TextInput)
        || (activeFocusItem instanceof TextEdit)
        || help.opened

    function pageIndexForName(name) {
        switch (name) {
        case "models": return 1
        case "vocabulary": return 2
        case "history": return 3
        case "shortcuts": return 4
        default: return 0
        }
    }

    function filteredModels() {
        var list = backend.models || []
        var q = modelSearch.trim().toLowerCase()
        var out = []
        for (let i = 0; i < list.length; i++) {
            const m = list[i]
            if (modelFilter === "recommended" && !m.recommendedForUser) continue
            if (modelFilter === "installed" && !m.isDownloaded) continue
            if (modelFilter === "language" && !m.supportsSelectedLanguage) continue
            if (q.length > 0) {
                const hay = (m.name + " " + m.description + " " + m.id).toLowerCase()
                if (hay.indexOf(q) === -1) continue
            }
            out.push(m)
        }
        if (modelFilter === "recommended") {
            out.sort(function(a, b) {
                return (a.recommendRank || 9999) - (b.recommendRank || 9999)
            })
        }
        return out
    }

    function languageDisplayName(code) {
        for (let i = 0; i < win.languageChoices.length; i++) {
            if (win.languageChoices[i].code === code)
                return win.languageChoices[i].label
        }
        return code
    }

    function badgeLabel(badge) {
        if (badge === "best") return qsTr("Best match")
        if (badge === "accurate") return qsTr("Most accurate")
        if (badge === "fast") return qsTr("Fastest")
        return ""
    }

    function modelLanguageChip(m) {
        if (backend.selectedLanguage !== "auto" && m.supportsSelectedLanguage)
            return backend.selectedLanguage.toUpperCase()
        if (m.isMultilingual)
            return qsTr("Multi")
        return m.primaryLanguageCode || ""
    }

    function filteredHistory() {
        var list = backend.historyEntries || []
        var q = historySearch.trim().toLowerCase()
        if (q.length === 0) return list
        var out = []
        for (let i = 0; i < list.length; i++) {
            const h = list[i]
            const text = (h.text || "") + " " + (h.title || "")
            if (text.toLowerCase().indexOf(q) !== -1)
                out.push(h)
        }
        return out
    }

    function formatTimestamp(ts) {
        void translator.language
        if (!ts || ts <= 0) return ""
        var d = new Date(ts * 1000)
        return d.toLocaleString(Qt.locale(), Locale.ShortFormat)
    }

    function stateLabel(st) {
        if (st === "recording") return qsTr("Listening")
        if (st === "transcribing") return qsTr("Transcribing")
        if (st === "error") return qsTr("Error")
        return backend.daemonRunning ? qsTr("Ready") : qsTr("Stopped")
    }

    function stateColor(st) {
        if (st === "recording") return win.dangerColor
        if (st === "transcribing") return theme.accent
        if (st === "error") return win.dangerColor
        return backend.daemonRunning ? win.successColor : win.mutedColor
    }

    Connections {
        target: backend
        function onInitialPageChanged() {
            win.currentPage = win.pageIndexForName(backend.initialPage)
        }
    }

    // Keyboard-first navigation & actions.
    Shortcut { sequence: "1"; enabled: !win.typing; onActivated: win.currentPage = 0 }
    Shortcut { sequence: "2"; enabled: !win.typing; onActivated: win.currentPage = 1 }
    Shortcut { sequence: "3"; enabled: !win.typing; onActivated: win.currentPage = 2 }
    Shortcut { sequence: "4"; enabled: !win.typing; onActivated: win.currentPage = 3 }
    Shortcut { sequence: "5"; enabled: !win.typing; onActivated: win.currentPage = 4 }
    Shortcut { sequence: "Space"; enabled: !win.typing; onActivated: backend.toggleDictation() }
    Shortcut { sequence: "R"; enabled: !win.typing; onActivated: backend.refreshAll() }
    Shortcut { sequence: "?"; enabled: !win.typing; onActivated: help.open() }
    Shortcut { sequence: "Q"; enabled: !win.typing; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }

    readonly property var navItems: [
        { title: qsTr("General"), key: "1" },
        { title: qsTr("Models"), key: "2" },
        { title: qsTr("Vocabulary"), key: "3" },
        { title: qsTr("History"), key: "4" },
        { title: qsTr("Shortcuts"), key: "5" }
    ]

    readonly property var languageChoices: [
        { code: "auto", label: qsTr("Automatic") },
        { code: "es", label: "Español" },
        { code: "en", label: "English" },
        { code: "fr", label: "Français" },
        { code: "de", label: "Deutsch" },
        { code: "pt", label: "Português" },
        { code: "it", label: "Italiano" },
        { code: "da", label: "Dansk" },
        { code: "ja", label: "日本語" },
        { code: "zh", label: "中文" },
        { code: "ko", label: "한국어" }
    ]

    readonly property var timeoutChoices: [
        { code: "never", label: qsTr("Never") },
        { code: "min2", label: qsTr("2 minutes") },
        { code: "min5", label: qsTr("5 minutes") },
        { code: "min15", label: qsTr("15 minutes") },
        { code: "hour1", label: qsTr("1 hour") },
        { code: "immediately", label: qsTr("Immediately") }
    ]

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // Left navigation sidebar (Superwhisper-inspired rail).
            Rectangle {
                Layout.preferredWidth: 232
                Layout.fillHeight: true
                color: win.surfaceColor

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 12

                    // Brand header + live status badge.
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Image {
                                source: "qrc:/omarchandy.svg"
                                Layout.preferredWidth: 30
                                Layout.preferredHeight: 30
                                sourceSize.width: 60
                                sourceSize.height: 60
                                fillMode: Image.PreserveAspectFit
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Label {
                                    text: "Omarchandy"
                                    font.pixelSize: 16
                                    font.bold: true
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }
                                Label {
                                    text: qsTr("Local Handy Engine")
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 30
                            radius: Math.min(6, theme.radius)
                            color: win.cardColor
                            border.color: win.borderColor
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8

                                Rectangle {
                                    Layout.preferredWidth: 8
                                    Layout.preferredHeight: 8
                                    radius: 4
                                    color: win.stateColor(backend.recordingState)
                                }

                                Label {
                                    objectName: "statusLabel"
                                    text: win.stateLabel(backend.recordingState)
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }

                                Label {
                                    visible: backend.installedModelCount > 0
                                    text: qsTr("%Ln models", "", backend.installedModelCount)
                                    font.pixelSize: 11
                                    color: win.mutedColor
                                }
                            }
                        }
                    }

                    // Navigation entries.
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Repeater {
                            model: win.navItems
                            delegate: Rectangle {
                                required property int index
                                required property var modelData
                                readonly property bool selected: win.currentPage === index
                                objectName: "nav_" + index
                                Layout.fillWidth: true
                                implicitHeight: 38
                                radius: Math.min(6, theme.radius)
                                color: selected ? theme.accent : (navHover.hovered ? win.cardColor : "transparent")

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 10
                                    spacing: 8

                                    Label {
                                        text: modelData.title
                                        font.pixelSize: 14
                                        font.weight: selected ? Font.DemiBold : Font.Normal
                                        color: selected ? theme.accentForeground : theme.foreground
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                    }

                                    Label {
                                        text: modelData.key
                                        font.pixelSize: 11
                                        color: selected
                                            ? Qt.rgba(theme.accentForeground.r, theme.accentForeground.g, theme.accentForeground.b, 0.72)
                                            : win.mutedColor
                                    }
                                }

                                HoverHandler { id: navHover }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.currentPage = index
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // Active model summary chip.
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: modelSummaryCol.implicitHeight + 16
                        radius: Math.min(6, theme.radius)
                        color: win.cardColor
                        border.color: win.borderColor
                        border.width: 1

                        ColumnLayout {
                            id: modelSummaryCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 2

                            Label {
                                text: qsTr("Active model")
                                font.pixelSize: 11
                                color: win.mutedColor
                                Layout.fillWidth: true
                            }
                            Label {
                                objectName: "activeModelLabel"
                                text: backend.selectedModelName !== "" ? backend.selectedModelName : qsTr("None installed")
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                            }
                        }
                    }

                    // Primary dictation action button.
                    Button {
                        objectName: "dictateButton"
                        Layout.fillWidth: true
                        highlighted: true
                        Material.roundedScale: theme.radius
                        onClicked: backend.toggleDictation()
                        contentItem: Label {
                            text: backend.recordingState === "recording" ? qsTr("Stop dictation") : qsTr("Start dictation")
                            color: theme.accentForeground
                            font.weight: Font.DemiBold
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }

                    Button {
                        Layout.fillWidth: true
                        flat: true
                        Material.roundedScale: theme.radius
                        text: qsTr("Keyboard shortcuts (?)")
                        onClicked: help.open()
                    }
                }
            }

            // Divider line.
            Rectangle {
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                color: win.borderColor
            }

            // Main content area.
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Transient error/status banner.
                Rectangle {
                    visible: backend.statusBanner !== ""
                    Layout.fillWidth: true
                    implicitHeight: bannerRow.implicitHeight + 16
                    color: Qt.rgba(win.dangerColor.r, win.dangerColor.g, win.dangerColor.b, 0.16)

                    RowLayout {
                        id: bannerRow
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 12
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 12

                        Label {
                            text: backend.statusBanner
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                            font.pixelSize: 13
                        }

                        Button {
                            flat: true
                            text: qsTr("Dismiss")
                            onClicked: backend.clearStatusBanner()
                        }
                    }
                }

                StackLayout {
                    id: pages
                    objectName: "pages"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: win.currentPage

                    // ===================== PAGE 0: GENERAL =====================
                    Item {
                        ScrollView {
                            anchors.fill: parent
                            clip: true
                            contentWidth: availableWidth

                            ColumnLayout {
                                width: parent.width - 48
                                x: 24
                                spacing: 18

                                Item { implicitHeight: 8 }

                                // Page header.
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    Label {
                                        text: qsTr("General")
                                        font.pixelSize: 24
                                        font.bold: true
                                    }
                                    Label {
                                        text: qsTr("Control the local Handy engine, recording indicators, and audio input.")
                                        color: win.mutedColor
                                        wrapMode: Text.Wrap
                                        Layout.fillWidth: true
                                    }
                                }

                                // Warning prompt if no model installed yet.
                                Rectangle {
                                    visible: backend.installedModelCount === 0 && !backend.modelsLoading
                                    Layout.fillWidth: true
                                    implicitHeight: noModelRow.implicitHeight + 24
                                    radius: theme.radius
                                    color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.14)
                                    border.color: theme.accent
                                    border.width: 1

                                    RowLayout {
                                        id: noModelRow
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 12

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                text: qsTr("No local model installed yet")
                                                font.bold: true
                                                Layout.fillWidth: true
                                                wrapMode: Text.Wrap
                                            }
                                            Label {
                                                text: qsTr("Download a local Whisper, Canary, or Parakeet model in Models to begin dictating offline.")
                                                color: win.mutedColor
                                                wrapMode: Text.Wrap
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Button {
                                            highlighted: true
                                            Material.roundedScale: theme.radius
                                            onClicked: win.currentPage = 1
                                            contentItem: Label {
                                                text: qsTr("Browse models")
                                                color: theme.accentForeground
                                                font.weight: Font.Medium
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                        }
                                    }
                                }

                                // Engine card.
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: engineCol.implicitHeight + 28
                                    radius: theme.radius
                                    color: win.cardColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    ColumnLayout {
                                        id: engineCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 12

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label {
                                                    text: qsTr("Background Engine")
                                                    font.pixelSize: 15
                                                    font.weight: Font.DemiBold
                                                }
                                                Label {
                                                    text: backend.daemonRunning
                                                        ? qsTr("Handy runs silently in the background with your model warm in memory.")
                                                        : qsTr("The Handy background service is currently stopped.")
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    Layout.fillWidth: true
                                                }
                                            }

                                            Button {
                                                Material.roundedScale: theme.radius
                                                text: backend.daemonRunning ? qsTr("Restart") : qsTr("Start")
                                                onClicked: backend.daemonRunning ? backend.restartDaemon() : backend.startDaemon()
                                            }

                                            Button {
                                                visible: backend.daemonRunning
                                                flat: true
                                                Material.roundedScale: theme.radius
                                                text: qsTr("Stop")
                                                onClicked: backend.stopDaemon()
                                            }
                                        }

                                        // Compute devices detected.
                                        Flow {
                                            visible: backend.computeDevices.length > 0
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Repeater {
                                                model: backend.computeDevices
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    implicitWidth: devLbl.implicitWidth + 16
                                                    implicitHeight: 26
                                                    radius: Math.min(4, theme.radius)
                                                    color: win.surfaceColor
                                                    border.color: win.borderColor
                                                    border.width: 1

                                                    Label {
                                                        id: devLbl
                                                        anchors.centerIn: parent
                                                        font.pixelSize: 11
                                                        text: modelData.kind.toUpperCase() + " · " + modelData.name + " (" + modelData.vram + ")"
                                                        color: win.mutedColor
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Recording Overlay & Superwhisper-style Edge Glow card.
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: overlayCol.implicitHeight + 28
                                    radius: theme.radius
                                    color: win.cardColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    ColumnLayout {
                                        id: overlayCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 10

                                        Label {
                                            text: qsTr("Recording Indicator")
                                            font.pixelSize: 15
                                            font.weight: Font.DemiBold
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label { text: qsTr("Floating recording pill") }
                                                Label {
                                                    text: qsTr("Minimal waveform pill showing live audio levels while speaking.")
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    Layout.fillWidth: true
                                                }
                                            }
                                            Switch {
                                                objectName: "overlayPillSwitch"
                                                checked: backend.overlayPill
                                                onToggled: backend.setOverlayPill(checked)
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            enabled: backend.overlayPill
                                            Label {
                                                text: qsTr("Pill position")
                                                Layout.fillWidth: true
                                            }
                                            ComboBox {
                                                Material.roundedScale: theme.radius
                                                model: [qsTr("Bottom"), qsTr("Top")]
                                                currentIndex: backend.overlayPosition === "top" ? 1 : 0
                                                onActivated: function(idx) {
                                                    backend.setOverlayPosition(idx === 1 ? "top" : "bottom")
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label { text: qsTr("Escape cancels recording") }
                                                Label {
                                                    text: qsTr("Press Escape while dictating to discard without pasting.")
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    Layout.fillWidth: true
                                                }
                                            }
                                            Switch {
                                                checked: backend.escapeToCancel
                                                onToggled: backend.setEscapeToCancel(checked)
                                            }
                                        }
                                    }
                                }

                                // Audio & Output card.
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: audioCol.implicitHeight + 28
                                    radius: theme.radius
                                    color: win.cardColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    ColumnLayout {
                                        id: audioCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 10

                                        Label {
                                            text: qsTr("Audio & Output")
                                            font.pixelSize: 15
                                            font.weight: Font.DemiBold
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                text: qsTr("Microphone")
                                                Layout.fillWidth: true
                                            }
                                            ComboBox {
                                                Layout.preferredWidth: 320
                                                Material.roundedScale: theme.radius
                                                model: {
                                                    const labels = []
                                                    for (let i = 0; i < backend.microphones.length; i++) {
                                                        const l = backend.microphones[i].label
                                                        labels.push(l === "" ? qsTr("System default") : l)
                                                    }
                                                    return labels.length > 0 ? labels : [qsTr("System default")]
                                                }
                                                currentIndex: {
                                                    for (let i = 0; i < backend.microphones.length; i++) {
                                                        if (backend.microphones[i].id === backend.selectedMicrophone)
                                                            return i
                                                    }
                                                    return 0
                                                }
                                                onActivated: function(idx) {
                                                    if (idx >= 0 && idx < backend.microphones.length)
                                                        backend.setSelectedMicrophone(backend.microphones[idx].id)
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                text: qsTr("Paste method")
                                                Layout.fillWidth: true
                                            }
                                            ComboBox {
                                                implicitContentWidthPolicy: ComboBox.WidestText
                                                Layout.minimumWidth: 270
                                                Material.roundedScale: theme.radius
                                                model: [
                                                    qsTr("Universal paste (terminals & apps)"),
                                                    qsTr("Clipboard only"),
                                                    qsTr("Direct typing (wtype)")
                                                ]
                                                currentIndex: backend.pasteMode === "clipboard" ? 1 : (backend.pasteMode === "type" ? 2 : 0)
                                                onActivated: function(idx) {
                                                    backend.setPasteMode(idx === 1 ? "clipboard" : (idx === 2 ? "type" : "universal"))
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label { text: qsTr("Keep microphone ready") }
                                                Label {
                                                    text: qsTr("Starts recording immediately so opening words are never clipped.")
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    Layout.fillWidth: true
                                                }
                                            }
                                            Switch {
                                                checked: backend.alwaysOnMicrophone
                                                onToggled: backend.setAlwaysOnMicrophone(checked)
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                text: qsTr("Sound effects on start and stop")
                                                Layout.fillWidth: true
                                            }
                                            Switch {
                                                checked: backend.audioFeedback
                                                onToggled: backend.setAudioFeedback(checked)
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                text: qsTr("Remove filler words (um, uh)")
                                                Layout.fillWidth: true
                                            }
                                            Switch {
                                                checked: backend.fillerWordRemoval
                                                onToggled: backend.setFillerWordRemoval(checked)
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                text: qsTr("Append trailing space")
                                                Layout.fillWidth: true
                                            }
                                            Switch {
                                                checked: backend.appendTrailingSpace
                                                onToggled: backend.setAppendTrailingSpace(checked)
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                text: qsTr("Voice activity detection (skip silence)")
                                                Layout.fillWidth: true
                                            }
                                            Switch {
                                                checked: backend.vadEnabled
                                                onToggled: backend.setVadEnabled(checked)
                                            }
                                        }
                                    }
                                }

                                Item { implicitHeight: 16 }
                            }
                        }
                    }

                    // ===================== PAGE 1: MODELS =====================
                    Item {
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 24
                            spacing: 14

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    Label {
                                        text: qsTr("Models")
                                        font.pixelSize: 24
                                        font.bold: true
                                    }
                                    Label {
                                        text: qsTr("Offline speech recognition models managed directly in Handy's local store.")
                                        color: win.mutedColor
                                        wrapMode: Text.Wrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ComboBox {
                                    objectName: "computeTargetCombo"
                                    Material.roundedScale: theme.radius
                                    implicitContentWidthPolicy: ComboBox.WidestText
                                    Layout.minimumWidth: 190
                                    Layout.maximumWidth: 305
                                    model: {
                                        const opts = backend.computeTargetOptions || []
                                        const labels = []
                                        for (let i = 0; i < opts.length; i++) {
                                            const o = opts[i]
                                            if (o.kind === "auto") labels.push(qsTr("Device: Auto"))
                                            else if (o.kind === "cpu") labels.push(qsTr("Device: CPU"))
                                            else labels.push(qsTr("GPU: %1").arg(o.label))
                                        }
                                        return labels.length > 0 ? labels : [qsTr("Device: Auto")]
                                    }
                                    currentIndex: {
                                        const opts = backend.computeTargetOptions || []
                                        for (let i = 0; i < opts.length; i++) {
                                            const o = opts[i]
                                            if (o.accelerator === backend.computeAccelerator
                                                && (o.accelerator !== "gpu" || o.gpuDevice === backend.computeDevice))
                                                return i
                                        }
                                        return 0
                                    }
                                    onActivated: function(idx) {
                                        const opts = backend.computeTargetOptions || []
                                        if (idx >= 0 && idx < opts.length)
                                            backend.selectComputeTarget(opts[idx].accelerator, opts[idx].gpuDevice)
                                    }
                                }

                                ComboBox {
                                    Material.roundedScale: theme.radius
                                    implicitContentWidthPolicy: ComboBox.WidestText
                                    Layout.minimumWidth: 175
                                    model: {
                                        const out = []
                                        for (let i = 0; i < win.timeoutChoices.length; i++)
                                            out.push(qsTr("Unload: %1").arg(win.timeoutChoices[i].label))
                                        return out
                                    }
                                    currentIndex: {
                                        for (let i = 0; i < win.timeoutChoices.length; i++) {
                                            if (win.timeoutChoices[i].code === backend.modelUnloadTimeout) return i
                                        }
                                        return 3
                                    }
                                    onActivated: function(idx) {
                                        if (idx >= 0 && idx < win.timeoutChoices.length)
                                            backend.setModelUnloadTimeout(win.timeoutChoices[idx].code)
                                    }
                                }
                            }

                            // Active download progress banner.
                            Rectangle {
                                visible: backend.downloadingModelId !== ""
                                Layout.fillWidth: true
                                implicitHeight: dlCol.implicitHeight + 20
                                radius: theme.radius
                                color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.14)
                                border.color: theme.accent
                                border.width: 1

                                ColumnLayout {
                                    id: dlCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Label {
                                            text: qsTr("Downloading model...")
                                            font.weight: Font.DemiBold
                                            Layout.fillWidth: true
                                        }
                                        Label {
                                            text: backend.downloadDetail
                                            font.pixelSize: 12
                                            color: win.mutedColor
                                        }
                                        Button {
                                            flat: true
                                            text: qsTr("Cancel")
                                            onClicked: backend.cancelDownload()
                                        }
                                    }

                                    ProgressBar {
                                        Layout.fillWidth: true
                                        value: backend.downloadProgress
                                    }
                                }
                            }

                            // Filter bar + search field.
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Repeater {
                                    model: [
                                        { id: "recommended", label: qsTr("Recommended") },
                                        { id: "installed", label: qsTr("Installed") },
                                        { id: "language", label: backend.selectedLanguage === "auto" ? qsTr("Multilingual") : win.languageDisplayName(backend.selectedLanguage) },
                                        { id: "all", label: qsTr("All") }
                                    ]
                                    delegate: Button {
                                        required property var modelData
                                        readonly property bool active: win.modelFilter === modelData.id
                                        highlighted: active
                                        flat: !active
                                        Material.roundedScale: theme.radius
                                        onClicked: win.modelFilter = modelData.id
                                        contentItem: Label {
                                            text: modelData.label
                                            color: active ? theme.accentForeground : theme.foreground
                                            font.weight: active ? Font.DemiBold : Font.Normal
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                TextField {
                                    objectName: "modelSearchField"
                                    Layout.preferredWidth: 240
                                    placeholderText: qsTr("Filter models...")
                                    text: win.modelSearch
                                    onTextChanged: win.modelSearch = text
                                }
                            }

                            // Language + hardware tailored recommendation strip.
                            Rectangle {
                                visible: win.modelFilter === "recommended"
                                Layout.fillWidth: true
                                implicitHeight: recInfoRow.implicitHeight + 14
                                radius: Math.min(6, theme.radius)
                                color: win.cardColor
                                border.color: win.borderColor
                                border.width: 1

                                RowLayout {
                                    id: recInfoRow
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    anchors.topMargin: 7
                                    anchors.bottomMargin: 7
                                    spacing: 10

                                    Label {
                                        text: qsTr("Ranked for %1 on %2").arg(win.languageDisplayName(backend.selectedLanguage)).arg(backend.activeHardwareName)
                                        font.pixelSize: 12
                                        color: win.mutedColor
                                        wrapMode: Text.Wrap
                                        Layout.fillWidth: true
                                    }
                                }
                            }

                            // Model list.
                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                ListView {
                                    id: modelListView
                                    objectName: "modelList"
                                    anchors.fill: parent
                                    clip: true
                                    spacing: 10
                                    model: {
                                        void backend.models
                                        void backend.selectedModel
                                        void backend.selectedLanguage
                                        void backend.downloadingModelId
                                        void win.modelFilter
                                        void win.modelSearch
                                        return win.filteredModels()
                                    }

                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool isSelected: backend.selectedModel === modelData.id
                                            || (backend.selectedModel !== "" && backend.selectedModel === modelData.filename)
                                        readonly property bool isDownloading: backend.downloadingModelId === modelData.id

                                        width: ListView.view.width
                                        implicitHeight: cardRow.implicitHeight + 24
                                        radius: theme.radius
                                        color: isSelected
                                            ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.12)
                                            : win.cardColor
                                        border.color: isSelected ? theme.accent : win.borderColor
                                        border.width: 1

                                        RowLayout {
                                            id: cardRow
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 14

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 4

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 8

                                                    Label {
                                                        text: modelData.name
                                                        font.pixelSize: 15
                                                        font.weight: Font.DemiBold
                                                        elide: Text.ElideRight
                                                    }

                                                    Rectangle {
                                                        visible: isSelected
                                                        implicitWidth: activeBadge.implicitWidth + 12
                                                        implicitHeight: 20
                                                        radius: Math.min(4, theme.radius)
                                                        color: theme.accent

                                                        Label {
                                                            id: activeBadge
                                                            anchors.centerIn: parent
                                                            text: qsTr("Active")
                                                            font.pixelSize: 11
                                                            font.bold: true
                                                            color: theme.accentForeground
                                                        }
                                                    }

                                                    Rectangle {
                                                        visible: (modelData.recommendBadge || "") !== ""
                                                        implicitWidth: recBadgeLbl.implicitWidth + 12
                                                        implicitHeight: 20
                                                        radius: Math.min(4, theme.radius)
                                                        color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.20)
                                                        border.color: theme.accent
                                                        border.width: 1

                                                        Label {
                                                            id: recBadgeLbl
                                                            anchors.centerIn: parent
                                                            text: win.badgeLabel(modelData.recommendBadge || "")
                                                            font.pixelSize: 11
                                                            font.weight: Font.DemiBold
                                                            color: theme.foreground
                                                        }
                                                    }

                                                    Rectangle {
                                                        visible: modelData.sizeMb > 0
                                                        implicitWidth: sizeBadge.implicitWidth + 10
                                                        implicitHeight: 20
                                                        radius: Math.min(4, theme.radius)
                                                        color: win.surfaceColor

                                                        Label {
                                                            id: sizeBadge
                                                            anchors.centerIn: parent
                                                            text: modelData.sizeMb + " MB"
                                                            font.pixelSize: 11
                                                            color: win.mutedColor
                                                        }
                                                    }

                                                    Rectangle {
                                                        readonly property string langChip: win.modelLanguageChip(modelData)
                                                        visible: langChip !== ""
                                                        implicitWidth: langBadge.implicitWidth + 10
                                                        implicitHeight: 20
                                                        radius: Math.min(4, theme.radius)
                                                        color: win.surfaceColor

                                                        Label {
                                                            id: langBadge
                                                            anchors.centerIn: parent
                                                            text: parent.langChip
                                                            font.pixelSize: 11
                                                            color: win.mutedColor
                                                        }
                                                    }

                                                    Item { Layout.fillWidth: true }
                                                }

                                                Label {
                                                    text: modelData.description
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    Layout.fillWidth: true
                                                }

                                                RowLayout {
                                                    spacing: 16
                                                    Label {
                                                        text: qsTr("Accuracy: %1%").arg(Math.round((modelData.accuracy || 0) * 100))
                                                        font.pixelSize: 11
                                                        color: win.mutedColor
                                                    }
                                                    Label {
                                                        text: qsTr("Speed: %1%").arg(Math.round((modelData.speed || 0) * 100))
                                                        font.pixelSize: 11
                                                        color: win.mutedColor
                                                    }
                                                    Label {
                                                        visible: modelData.supportsStreaming
                                                        text: qsTr("Streaming")
                                                        font.pixelSize: 11
                                                        color: theme.accent
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                spacing: 6

                                                Button {
                                                    visible: modelData.isDownloaded && !isSelected
                                                    highlighted: true
                                                    Material.roundedScale: theme.radius
                                                    onClicked: backend.selectModel(modelData.id)
                                                    contentItem: Label {
                                                        text: qsTr("Use")
                                                        color: theme.accentForeground
                                                        font.weight: Font.Medium
                                                        horizontalAlignment: Text.AlignHCenter
                                                        verticalAlignment: Text.AlignVCenter
                                                    }
                                                }

                                                Button {
                                                    visible: !modelData.isDownloaded
                                                    enabled: backend.downloadingModelId === "" || isDownloading
                                                    highlighted: !isDownloading
                                                    Material.roundedScale: theme.radius
                                                    onClicked: isDownloading ? backend.cancelDownload() : backend.downloadModel(modelData.id)
                                                    contentItem: Label {
                                                        text: isDownloading ? qsTr("Cancel") : qsTr("Download")
                                                        color: !isDownloading ? theme.accentForeground : theme.foreground
                                                        font.weight: Font.Medium
                                                        horizontalAlignment: Text.AlignHCenter
                                                        verticalAlignment: Text.AlignVCenter
                                                    }
                                                }

                                                Button {
                                                    visible: modelData.isDownloaded
                                                    flat: true
                                                    Material.roundedScale: theme.radius
                                                    text: qsTr("Delete")
                                                    onClicked: backend.deleteModel(modelData.id)
                                                }
                                            }
                                        }
                                    }
                                }

                                Label {
                                    anchors.centerIn: parent
                                    visible: modelListView.count === 0
                                    text: backend.modelsLoading ? qsTr("Loading Handy model catalog...") : qsTr("No models match this filter")
                                    color: win.mutedColor
                                }
                            }
                        }
                    }

                    // ===================== PAGE 2: VOCABULARY & LANGUAGE =====================
                    Item {
                        ScrollView {
                            anchors.fill: parent
                            clip: true
                            contentWidth: availableWidth

                            ColumnLayout {
                                width: parent.width - 48
                                x: 24
                                spacing: 18

                                Item { implicitHeight: 8 }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    Label {
                                        text: qsTr("Language & Vocabulary")
                                        font.pixelSize: 24
                                        font.bold: true
                                    }
                                    Label {
                                        text: qsTr("Choose your spoken language and teach custom terms so Handy spells them accurately.")
                                        color: win.mutedColor
                                        wrapMode: Text.Wrap
                                        Layout.fillWidth: true
                                    }
                                }

                                // Language settings card.
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: langCol.implicitHeight + 28
                                    radius: theme.radius
                                    color: win.cardColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    ColumnLayout {
                                        id: langCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 12

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                text: qsTr("Spoken language")
                                                Layout.fillWidth: true
                                            }
                                            ComboBox {
                                                Layout.preferredWidth: 220
                                                Material.roundedScale: theme.radius
                                                model: {
                                                    const labels = []
                                                    for (let i = 0; i < win.languageChoices.length; i++)
                                                        labels.push(win.languageChoices[i].label)
                                                    return labels
                                                }
                                                currentIndex: {
                                                    for (let i = 0; i < win.languageChoices.length; i++) {
                                                        if (win.languageChoices[i].code === backend.selectedLanguage)
                                                            return i
                                                    }
                                                    return 0
                                                }
                                                onActivated: function(idx) {
                                                    if (idx >= 0 && idx < win.languageChoices.length)
                                                        backend.setSelectedLanguage(win.languageChoices[idx].code)
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Label { text: qsTr("Translate speech to English") }
                                                Label {
                                                    text: qsTr("Applies to multilingual models that support translation.")
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                    wrapMode: Text.Wrap
                                                    Layout.fillWidth: true
                                                }
                                            }
                                            Switch {
                                                checked: backend.translateToEnglish
                                                onToggled: backend.setTranslateToEnglish(checked)
                                            }
                                        }
                                    }
                                }

                                // Custom vocabulary card.
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: vocabCol.implicitHeight + 28
                                    radius: theme.radius
                                    color: win.cardColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    ColumnLayout {
                                        id: vocabCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 12

                                        Label {
                                            text: qsTr("Custom vocabulary")
                                            font.pixelSize: 15
                                            font.weight: Font.DemiBold
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            TextField {
                                                id: customWordField
                                                objectName: "customWordField"
                                                Layout.fillWidth: true
                                                placeholderText: qsTr("Add a word, name, or technical term...")
                                                onAccepted: {
                                                    if (text.trim() !== "") {
                                                        backend.addCustomWord(text)
                                                        text = ""
                                                    }
                                                }
                                            }

                                            Button {
                                                objectName: "addWordButton"
                                                highlighted: true
                                                Material.roundedScale: theme.radius
                                                onClicked: {
                                                    if (customWordField.text.trim() !== "") {
                                                        backend.addCustomWord(customWordField.text)
                                                        customWordField.text = ""
                                                    }
                                                }
                                                contentItem: Label {
                                                    text: qsTr("Add")
                                                    color: theme.accentForeground
                                                    font.weight: Font.Medium
                                                    horizontalAlignment: Text.AlignHCenter
                                                    verticalAlignment: Text.AlignVCenter
                                                }
                                            }
                                        }

                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Repeater {
                                                model: backend.customWords
                                                delegate: Rectangle {
                                                    required property string modelData
                                                    implicitWidth: wordRow.implicitWidth + 16
                                                    implicitHeight: 30
                                                    radius: Math.min(6, theme.radius)
                                                    color: win.surfaceColor
                                                    border.color: win.borderColor
                                                    border.width: 1

                                                    RowLayout {
                                                        id: wordRow
                                                        anchors.centerIn: parent
                                                        spacing: 6
                                                        Label {
                                                            text: modelData
                                                            font.pixelSize: 13
                                                        }
                                                        Label {
                                                            text: "×"
                                                            font.pixelSize: 14
                                                            color: win.mutedColor
                                                            MouseArea {
                                                                anchors.fill: parent
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: backend.removeCustomWord(modelData)
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Label {
                                            visible: backend.customWords.length === 0
                                            text: qsTr("No custom words added yet.")
                                            color: win.mutedColor
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                text: qsTr("Match sensitivity")
                                                Layout.preferredWidth: 160
                                            }
                                            Slider {
                                                Layout.fillWidth: true
                                                from: 0.05
                                                to: 0.40
                                                stepSize: 0.02
                                                value: backend.wordCorrectionThreshold
                                                onMoved: backend.setWordCorrectionThreshold(value)
                                            }
                                            Label {
                                                text: backend.wordCorrectionThreshold.toLocaleString(Qt.locale(), "f", 2)
                                                color: win.mutedColor
                                                Layout.preferredWidth: 42
                                                horizontalAlignment: Text.AlignRight
                                            }
                                        }
                                    }
                                }

                                Item { implicitHeight: 16 }
                            }
                        }
                    }

                    // ===================== PAGE 3: HISTORY =====================
                    Item {
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 24
                            spacing: 14

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    Label {
                                        text: qsTr("History")
                                        font.pixelSize: 24
                                        font.bold: true
                                    }
                                    Label {
                                        text: qsTr("Recent local transcriptions stored in Handy's history database.")
                                        color: win.mutedColor
                                        wrapMode: Text.Wrap
                                        Layout.fillWidth: true
                                    }
                                }

                                TextField {
                                    Layout.preferredWidth: 220
                                    placeholderText: qsTr("Search history...")
                                    text: win.historySearch
                                    onTextChanged: win.historySearch = text
                                }

                                Button {
                                    visible: backend.historyEntries.length > 0
                                    flat: true
                                    Material.roundedScale: theme.radius
                                    text: qsTr("Clear all")
                                    onClicked: backend.clearHistory()
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                ListView {
                                    id: historyListView
                                    objectName: "historyList"
                                    anchors.fill: parent
                                    clip: true
                                    spacing: 10
                                    model: {
                                        void backend.historyEntries
                                        void win.historySearch
                                        return win.filteredHistory()
                                    }

                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool isPlaying: backend.playingHistoryId === modelData.id

                                        width: ListView.view.width
                                        implicitHeight: histCol.implicitHeight + 24
                                        radius: theme.radius
                                        color: win.cardColor
                                        border.color: win.borderColor
                                        border.width: 1

                                        ColumnLayout {
                                            id: histCol
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 8

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                Label {
                                                    text: win.formatTimestamp(modelData.timestamp) || modelData.title
                                                    font.pixelSize: 12
                                                    color: win.mutedColor
                                                }

                                                Rectangle {
                                                    visible: (modelData.language || "") !== ""
                                                    implicitWidth: histLangLbl.implicitWidth + 10
                                                    implicitHeight: 20
                                                    radius: Math.min(4, theme.radius)
                                                    color: win.surfaceColor

                                                    Label {
                                                        id: histLangLbl
                                                        anchors.centerIn: parent
                                                        text: (modelData.language || "").toUpperCase()
                                                        font.pixelSize: 10
                                                        color: win.mutedColor
                                                    }
                                                }

                                                Item { Layout.fillWidth: true }

                                                Button {
                                                    visible: modelData.audioExists
                                                    flat: true
                                                    Material.roundedScale: theme.radius
                                                    text: isPlaying ? qsTr("Stop") : qsTr("Play")
                                                    onClicked: backend.playHistoryAudio(modelData.id, modelData.fileName)
                                                }

                                                Button {
                                                    flat: true
                                                    Material.roundedScale: theme.radius
                                                    text: qsTr("Copy")
                                                    onClicked: backend.copyText(modelData.text)
                                                }

                                                Button {
                                                    flat: true
                                                    Material.roundedScale: theme.radius
                                                    text: qsTr("Delete")
                                                    onClicked: backend.deleteHistoryEntry(modelData.id, modelData.fileName)
                                                }
                                            }

                                            Label {
                                                text: modelData.text
                                                wrapMode: Text.Wrap
                                                Layout.fillWidth: true
                                                font.pixelSize: 14
                                            }
                                        }
                                    }
                                }

                                Label {
                                    anchors.centerIn: parent
                                    visible: historyListView.count === 0
                                    text: qsTr("No dictations yet. Hold Right Alt or press Alt + Space to start.")
                                    color: win.mutedColor
                                }
                            }
                        }
                    }

                    // ===================== PAGE 4: SHORTCUTS =====================
                    Item {
                        ScrollView {
                            anchors.fill: parent
                            clip: true
                            contentWidth: availableWidth

                            ColumnLayout {
                                width: parent.width - 48
                                x: 24
                                spacing: 18

                                Item { implicitHeight: 8 }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    Label {
                                        text: qsTr("Shortcuts")
                                        font.pixelSize: 24
                                        font.bold: true
                                    }
                                    Label {
                                        text: qsTr("Omarchandy uses Omarchy's native Superwhisper-style Hyprland bindings.")
                                        color: win.mutedColor
                                        wrapMode: Text.Wrap
                                        Layout.fillWidth: true
                                    }
                                }

                                // Omarchy default integration card.
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: defRow.implicitHeight + 28
                                    radius: theme.radius
                                    color: backend.omarchyDefaultActive
                                        ? Qt.rgba(win.successColor.r, win.successColor.g, win.successColor.b, 0.12)
                                        : win.cardColor
                                    border.color: backend.omarchyDefaultActive ? win.successColor : win.borderColor
                                    border.width: 1

                                    RowLayout {
                                        id: defRow
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 12

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                text: backend.omarchyDefaultActive
                                                    ? qsTr("Active as Omarchy's default dictation backend")
                                                    : qsTr("Not yet set as Omarchy's default dictation backend")
                                                font.weight: Font.DemiBold
                                                wrapMode: Text.Wrap
                                                Layout.fillWidth: true
                                            }
                                            Label {
                                                text: qsTr("Hyprland automatically binds Right Alt and Alt + Space when Omarchandy is selected.")
                                                font.pixelSize: 12
                                                color: win.mutedColor
                                                wrapMode: Text.Wrap
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Button {
                                            visible: !backend.omarchyDefaultActive
                                            highlighted: true
                                            Material.roundedScale: theme.radius
                                            onClicked: backend.activateOmarchyDefault()
                                            contentItem: Label {
                                                text: qsTr("Activate")
                                                color: theme.accentForeground
                                                font.weight: Font.Medium
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                        }
                                    }
                                }

                                // System shortcuts table.
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: sysKeysCol.implicitHeight + 28
                                    radius: theme.radius
                                    color: win.cardColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    ColumnLayout {
                                        id: sysKeysCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 12

                                        Label {
                                            text: qsTr("Global Dictation Shortcuts")
                                            font.pixelSize: 15
                                            font.weight: Font.DemiBold
                                        }

                                        Repeater {
                                            model: [
                                                { key: "Right Alt", desc: qsTr("Hold to dictate (push-to-talk), release to paste") },
                                                { key: "Alt + Space", desc: qsTr("Toggle hands-free dictation on or off") },
                                                { key: "Escape", desc: qsTr("Cancel active recording without pasting") }
                                            ]
                                            delegate: RowLayout {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                spacing: 14

                                                Rectangle {
                                                    Layout.preferredWidth: 130
                                                    implicitHeight: 30
                                                    radius: Math.min(4, theme.radius)
                                                    color: win.surfaceColor
                                                    border.color: win.borderColor
                                                    border.width: 1

                                                    Label {
                                                        anchors.centerIn: parent
                                                        text: modelData.key
                                                        font.family: "monospace"
                                                        font.pixelSize: 12
                                                        font.bold: true
                                                    }
                                                }

                                                Label {
                                                    text: modelData.desc
                                                    wrapMode: Text.Wrap
                                                    Layout.fillWidth: true
                                                }
                                            }
                                        }
                                    }
                                }

                                Item { implicitHeight: 16 }
                            }
                        }
                    }
                }
            }
        }
    }

    // Keyboard shortcuts help popup (`?`).
    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: 24
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: win.borderColor
            radius: theme.radius
        }

        ColumnLayout {
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true
            implicitWidth: 360
            spacing: 12

            Label {
                text: qsTr("Keyboard shortcuts")
                font.pixelSize: 18
                font.bold: true
            }

            GridLayout {
                columns: 2
                columnSpacing: 20
                rowSpacing: 8
                Layout.fillWidth: true

                Label { text: "1–5"; font.family: "monospace"; color: theme.accent }
                Label { text: qsTr("Switch section"); Layout.fillWidth: true }
                Label { text: "Space"; font.family: "monospace"; color: theme.accent }
                Label { text: qsTr("Start or stop dictation"); Layout.fillWidth: true }
                Label { text: "R"; font.family: "monospace"; color: theme.accent }
                Label { text: qsTr("Refresh status, models, and history"); Layout.fillWidth: true }
                Label { text: "?"; font.family: "monospace"; color: theme.accent }
                Label { text: qsTr("Show this shortcuts overlay"); Layout.fillWidth: true }
                Label { text: "Q"; font.family: "monospace"; color: theme.accent }
                Label { text: qsTr("Quit Omarchandy"); Layout.fillWidth: true }
            }

            Button {
                Layout.alignment: Qt.AlignRight
                highlighted: true
                Material.roundedScale: theme.radius
                onClicked: help.close()
                contentItem: Label {
                    text: qsTr("Close")
                    color: theme.accentForeground
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }
}
