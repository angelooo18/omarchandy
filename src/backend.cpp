#include "backend.h"

#include <QClipboard>
#include <QDir>
#include <QDirIterator>
#include <QEventLoopLocker>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QStandardPaths>
#include <QUrl>
#include <QUuid>
#include <algorithm>

namespace {

QString defaultHandyDataDir() {
    const QString xdg = qEnvironmentVariable("XDG_DATA_HOME");
    return (xdg.isEmpty() ? QDir::homePath() + "/.local/share" : xdg) + "/com.pais.handy";
}

QString defaultConfigDir() {
    const QString xdg = qEnvironmentVariable("XDG_CONFIG_HOME");
    return (xdg.isEmpty() ? QDir::homePath() + "/.config" : xdg) + "/omarchandy";
}

QString defaultRuntimeDir() {
    const QString xdg = qEnvironmentVariable("XDG_RUNTIME_DIR");
    return (xdg.isEmpty() ? "/tmp" : xdg) + "/omarchandy";
}

QString defaultOmarchyDefaultsDir() {
    const QString xdg = qEnvironmentVariable("XDG_CONFIG_HOME");
    return (xdg.isEmpty() ? QDir::homePath() + "/.config" : xdg) + "/omarchy/defaults";
}

bool writeJsonAtomically(const QString &path, const QJsonObject &obj) {
    QFileInfo info(path);
    if (!QDir().mkpath(info.absolutePath()))
        return false;

    QSaveFile file(path);
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly))
        return false;

    const QByteArray bytes = QJsonDocument(obj).toJson(QJsonDocument::Indented);
    if (file.write(bytes) != bytes.size()) {
        file.cancelWriting();
        return false;
    }
    return file.commit();
}

QSet<QString> tokenizeName(const QString &text) {
    static const QRegularExpression re("[A-Za-z0-9]+");
    QSet<QString> tokens;
    for (auto it = re.globalMatch(text.toLower()); it.hasNext();) {
        const QString tok = it.next().captured();
        if (tok.size() >= 2)
            tokens.insert(tok);
    }
    return tokens;
}

QString buildHandyDeviceKey(const QString &kind, const QString &pciBusId, const QString &fallbackName) {
    QJsonArray arr;
    arr.append(kind.toLower());
    if (!pciBusId.isEmpty()) {
        arr.append("id");
        arr.append(pciBusId);
    } else {
        arr.append("name");
        arr.append(fallbackName);
    }
    return QString::fromUtf8(QJsonDocument(arr).toJson(QJsonDocument::Compact));
}

int parseVramMb(const QString &vramText) {
    static const QRegularExpression re("(\\d+)");
    const auto m = re.match(vramText);
    return m.hasMatch() ? m.captured(1).toInt() : 0;
}

bool isIntegratedGpuName(const QString &name) {
    const QString lower = name.toLower();
    return lower.contains("intel") && (lower.contains("hd graphics") || lower.contains("uhd") || lower.contains("iris"));
}

bool modelSupportsLanguage(const QStringList &langs, const QString &targetLang) {
    if (targetLang.isEmpty() || targetLang == "auto")
        return langs.size() >= 4;
    const QString base = targetLang.section('-', 0, 0).toLower();
    for (const QString &l : langs) {
        const QString lower = l.toLower();
        if (lower == targetLang.toLower() || lower == base || lower.startsWith(base + "-"))
            return true;
    }
    return false;
}

} // namespace

Backend::Backend(const QString &handyDataDir,
                 const QString &configDir,
                 const QString &runtimeDir,
                 const QString &omarchyDefaultsDir,
                 bool liveSystem,
                 QObject *parent)
    : QObject(parent),
      m_handyDataDir(handyDataDir.isEmpty() ? defaultHandyDataDir() : handyDataDir),
      m_configDir(configDir.isEmpty() ? defaultConfigDir() : configDir),
      m_runtimeDir(runtimeDir.isEmpty() ? defaultRuntimeDir() : runtimeDir),
      m_omarchyDefaultsDir(omarchyDefaultsDir.isEmpty() ? defaultOmarchyDefaultsDir() : omarchyDefaultsDir),
      m_liveSystem(liveSystem) {
    m_restartDebounce.setSingleShot(true);
    m_restartDebounce.setInterval(650);
    connect(&m_restartDebounce, &QTimer::timeout, this, [this] {
        if (m_liveSystem && m_daemonRunning && m_recordingState == "idle")
            restartDaemon();
    });

    m_bannerTimer.setSingleShot(true);
    m_bannerTimer.setInterval(4500);
    connect(&m_bannerTimer, &QTimer::timeout, this, &Backend::clearStatusBanner);

    loadHandySettings();
    loadUiConfig();
    loadRuntimeState();
    checkOmarchyDefault();
    rebuildComputeTargets();
    refreshHistory();
    setupWatchers();

    if (m_liveSystem)
        refreshAll();
}

Backend::~Backend() {
    // Ensure any recently changed Handy setting is applied even if the user
    // closed the window before the debounce timer elapsed.
    if (m_restartDebounce.isActive()) {
        m_restartDebounce.stop();
        if (m_liveSystem && m_daemonRunning && m_recordingState == "idle")
            QProcess::startDetached("systemctl", {"--user", "restart", "omarchandy-handy.service"});
    }
    stopAudio();
    if (m_downloadReply) {
        m_downloadReply->abort();
        m_downloadReply->deleteLater();
        m_downloadReply = nullptr;
    }
    if (m_downloadFile.isOpen())
        m_downloadFile.close();
}

QString Backend::handySettingsPath() const { return m_handyDataDir + "/settings_store.json"; }
QString Backend::uiConfigPath() const { return m_configDir + "/config.json"; }
QString Backend::runtimeStatePath() const { return m_runtimeDir + "/state.json"; }
QString Backend::historyDbPath() const { return m_handyDataDir + "/history.db"; }
QString Backend::modelsDirPath() const { return m_handyDataDir + "/models"; }
QString Backend::recordingsDirPath() const { return m_handyDataDir + "/recordings"; }

void Backend::setInitialPage(const QString &page) {
    if (m_initialPage == page)
        return;
    m_initialPage = page;
    emit initialPageChanged();
}

QString Backend::selectedModelName() const {
    if (m_selectedModel.isEmpty())
        return {};
    for (const QVariant &v : m_models) {
        const QVariantMap map = v.toMap();
        if (map.value("id").toString() == m_selectedModel || map.value("filename").toString() == m_selectedModel)
            return map.value("name").toString();
    }
    const qsizetype slash = m_selectedModel.lastIndexOf('/');
    return slash >= 0 ? m_selectedModel.mid(slash + 1) : m_selectedModel;
}

void Backend::setupWatchers() {
    auto rearm = [this] {
        if (!m_watcher.files().isEmpty())
            m_watcher.removePaths(m_watcher.files());
        if (!m_watcher.directories().isEmpty())
            m_watcher.removePaths(m_watcher.directories());

        const QStringList dirs = {m_runtimeDir, m_handyDataDir, m_omarchyDefaultsDir};
        for (const QString &d : dirs) {
            if (QDir(d).exists())
                m_watcher.addPath(d);
        }
        const QStringList files = {runtimeStatePath(), historyDbPath(), m_omarchyDefaultsDir + "/dictation"};
        for (const QString &f : files) {
            if (QFileInfo::exists(f))
                m_watcher.addPath(f);
        }
    };

    rearm();

    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this, rearm](const QString &path) {
        if (path == runtimeStatePath())
            loadRuntimeState();
        else if (path == historyDbPath())
            refreshHistory();
        else if (path.endsWith("/dictation"))
            checkOmarchyDefault();
        rearm();
    });

    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this, rearm](const QString &path) {
        if (path == m_runtimeDir)
            loadRuntimeState();
        else if (path == m_handyDataDir)
            refreshHistory();
        else if (path == m_omarchyDefaultsDir)
            checkOmarchyDefault();
        rearm();
    });
}

void Backend::loadHandySettings() {
    QFile file(handySettingsPath());
    if (!file.open(QIODevice::ReadOnly))
        return;

    const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
    if (!doc.isObject())
        return;

    m_rawHandyRoot = doc.object();
    const QJsonObject s = m_rawHandyRoot.value("settings").toObject();

    m_selectedModel = s.value("selected_model").toString();
    m_selectedLanguage = s.value("selected_language").toString("auto");
    m_translateToEnglish = s.value("translate_to_english").toBool(false);
    m_selectedMicrophone = s.value("selected_microphone").isNull() ? QString() : s.value("selected_microphone").toString();
    m_computeAccelerator = s.value("transcribe_accelerator").toString("auto");
    m_computeDevice = s.value("transcribe_gpu_device").isNull() ? QString() : s.value("transcribe_gpu_device").toString();
    // Handy v0.10.3 retires generic "gpu" without a specific device key.
    if (m_computeAccelerator == "gpu" && m_computeDevice.isEmpty())
        m_computeAccelerator = "auto";
    m_modelUnloadTimeout = s.value("model_unload_timeout").toString("min15");
    m_alwaysOnMicrophone = s.value("always_on_microphone").toBool(true);
    m_audioFeedback = s.value("audio_feedback").toBool(true);
    m_audioFeedbackVolume = s.value("audio_feedback_volume").toDouble(0.65);
    m_fillerWordRemoval = s.value("filler_word_removal_enabled").toBool(true);
    m_appendTrailingSpace = s.value("append_trailing_space").toBool(false);
    m_vadEnabled = s.value("vad_enabled").toBool(true);
    m_wordCorrectionThreshold = s.value("word_correction_threshold").toDouble(0.18);
    m_historyLimit = s.value("history_limit").toInt(50);

    m_customWords.clear();
    for (const QJsonValue &val : s.value("custom_words").toArray()) {
        const QString w = val.toString().trimmed();
        if (!w.isEmpty())
            m_customWords << w;
    }

    emit settingsChanged();
    emit modelsChanged();
}

bool Backend::saveHandySettings() {
    QJsonObject s = m_rawHandyRoot.value("settings").toObject();

    // Always enforce headless Handy defaults so Handy's native GUI never surfaces.
    s["overlay_style"] = "none";
    s["show_tray_icon"] = false;
    s["start_hidden"] = true;
    s["onboarding_completed"] = true;
    s["update_checks_enabled"] = false;
    s["show_whats_new_on_update"] = false;
    s["shortcut_activation"] = "toggle";
    s["paste_method"] = "external_script";
    s["external_script_path"] = QDir::homePath() + "/.local/bin/omarchandy-paste";

    // Handy normalizes ("gpu", null) back to "auto" on startup; only write "gpu"
    // alongside an explicit persistent device key.
    const QString effectiveAccel = (m_computeAccelerator == "gpu" && m_computeDevice.isEmpty())
                                       ? QString("auto")
                                       : m_computeAccelerator;

    s["selected_model"] = m_selectedModel;
    s["selected_language"] = m_selectedLanguage;
    s["translate_to_english"] = m_translateToEnglish;
    s["selected_microphone"] = m_selectedMicrophone.isEmpty() ? QJsonValue(QJsonValue::Null) : QJsonValue(m_selectedMicrophone);
    s["transcribe_accelerator"] = effectiveAccel;
    s["transcribe_gpu_device"] = (effectiveAccel == "gpu" && !m_computeDevice.isEmpty())
                                     ? QJsonValue(m_computeDevice)
                                     : QJsonValue(QJsonValue::Null);
    s["model_unload_timeout"] = m_modelUnloadTimeout;
    s["always_on_microphone"] = m_alwaysOnMicrophone;
    s["audio_feedback"] = m_audioFeedback;
    s["audio_feedback_volume"] = m_audioFeedbackVolume;
    s["filler_word_removal_enabled"] = m_fillerWordRemoval;
    s["append_trailing_space"] = m_appendTrailingSpace;
    s["vad_enabled"] = m_vadEnabled;
    s["word_correction_threshold"] = m_wordCorrectionThreshold;
    s["history_limit"] = m_historyLimit;

    QJsonArray words;
    for (const QString &w : m_customWords)
        words.append(w);
    s["custom_words"] = words;

    m_rawHandyRoot["settings"] = s;
    return writeJsonAtomically(handySettingsPath(), m_rawHandyRoot);
}

void Backend::loadUiConfig() {
    QFile file(uiConfigPath());
    if (!file.open(QIODevice::ReadOnly))
        return;

    const QJsonObject obj = QJsonDocument::fromJson(file.readAll()).object();
    m_overlayPill = obj.value("overlayPill").toBool(true);
    m_overlayPosition = obj.value("overlayPosition").toString("bottom");
    m_escapeToCancel = obj.value("escapeToCancel").toBool(true);
    m_pasteMode = obj.value("pasteMode").toString("universal");

    emit uiConfigChanged();
}

bool Backend::saveUiConfig() {
    QJsonObject obj;
    obj["overlayPill"] = m_overlayPill;
    obj["overlayPosition"] = m_overlayPosition;
    obj["escapeToCancel"] = m_escapeToCancel;
    obj["pasteMode"] = m_pasteMode;
    obj["autoStartDaemon"] = true;

    const bool ok = writeJsonAtomically(uiConfigPath(), obj);
    if (ok && m_liveSystem)
        notifyShellConfigChanged();
    return ok;
}

void Backend::loadRuntimeState() {
    QFile file(runtimeStatePath());
    if (!file.open(QIODevice::ReadOnly))
        return;

    const QJsonObject obj = QJsonDocument::fromJson(file.readAll()).object();
    const QString nextState = obj.value("state").toString("idle");
    const QString nextText = obj.value("lastText").toString();

    if (nextState != m_recordingState || nextText != m_lastTranscript) {
        m_recordingState = nextState;
        m_lastTranscript = nextText;
        emit stateChanged();
        if (m_recordingState == "idle")
            refreshHistory();
    }
}

void Backend::checkOmarchyDefault() {
    QFile file(m_omarchyDefaultsDir + "/dictation");
    bool active = false;
    if (file.open(QIODevice::ReadOnly))
        active = QString::fromUtf8(file.readAll()).trimmed() == "omarchandy";

    if (active != m_omarchyDefaultActive) {
        m_omarchyDefaultActive = active;
        emit omarchyDefaultChanged();
    }
}

void Backend::scheduleDaemonRestart() {
    if (m_liveSystem)
        m_restartDebounce.start();
}

void Backend::notifyShellConfigChanged() {
    if (!m_liveSystem)
        return;
    QProcess::startDetached("omarchy-shell", {"-q", "omarchandy.panel", "refreshConfig"});
}

void Backend::showBanner(const QString &message) {
    m_statusBanner = message;
    emit statusBannerChanged();
    if (!message.isEmpty())
        m_bannerTimer.start();
}

void Backend::clearStatusBanner() {
    if (m_statusBanner.isEmpty())
        return;
    m_statusBanner.clear();
    emit statusBannerChanged();
}

void Backend::refreshAll() {
    refreshDaemonStatus();
    refreshModels();
    refreshDevices();
    refreshMicrophones();
    refreshHistory();
    loadRuntimeState();
    checkOmarchyDefault();
}

void Backend::refreshDaemonStatus() {
    if (!m_liveSystem)
        return;

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus status) {
        const bool running = (status == QProcess::NormalExit && exitCode == 0);
        if (running != m_daemonRunning) {
            m_daemonRunning = running;
            emit daemonChanged();
        }
        proc->deleteLater();
    });
    connect(proc, &QProcess::errorOccurred, proc, &QObject::deleteLater);
    proc->start("systemctl", {"--user", "is-active", "--quiet", "omarchandy-handy.service"});
}

bool Backend::isModelFilePresent(const QString &filename) const {
    if (filename.isEmpty())
        return false;
    const QString direct = modelsDirPath() + "/" + filename;
    if (QFileInfo::exists(direct) && QFileInfo(direct).size() > 1024 * 1024)
        return true;

    const QString hfHome = qEnvironmentVariable("HF_HOME", QDir::homePath() + "/.cache/huggingface");
    const QString hubDir = hfHome + "/hub";
    if (QDir(hubDir).exists()) {
        QDirIterator it(hubDir, QStringList{filename}, QDir::Files, QDirIterator::Subdirectories);
        if (it.hasNext())
            return true;
    }
    return false;
}

void Backend::rebuildComputeTargets() {
    QVariantList opts;

    QVariantMap autoOpt;
    autoOpt["accelerator"] = "auto";
    autoOpt["gpuDevice"] = "";
    autoOpt["kind"] = "auto";
    autoOpt["label"] = "";
    opts << autoOpt;

    for (const QVariant &v : m_computeDevices) {
        const QVariantMap d = v.toMap();
        if (d.value("kind").toString().toLower() == "cpu")
            continue;
        const QString key = d.value("key").toString();
        if (key.isEmpty())
            continue;
        QVariantMap gpuOpt;
        gpuOpt["accelerator"] = "gpu";
        gpuOpt["gpuDevice"] = key;
        gpuOpt["kind"] = "gpu";
        gpuOpt["label"] = d.value("name").toString();
        opts << gpuOpt;
    }

    QVariantMap cpuOpt;
    cpuOpt["accelerator"] = "cpu";
    cpuOpt["gpuDevice"] = "";
    cpuOpt["kind"] = "cpu";
    cpuOpt["label"] = "CPU";
    opts << cpuOpt;

    m_computeTargetOptions = opts;
    emit computeDevicesChanged();
    recomputeRecommendations();
}

void Backend::recomputeRecommendations() {
    // 1. Determine the active hardware tier based on accelerator selection and detected devices.
    QString hwKind = "cpu";
    QString hwName = "CPU";
    int hwVramMb = 0;

    if (m_computeAccelerator != "cpu") {
        QVariantMap chosenGpu;
        for (const QVariant &v : m_computeDevices) {
            const QVariantMap d = v.toMap();
            if (d.value("kind").toString().toLower() == "cpu")
                continue;
            if (m_computeAccelerator == "gpu" && !m_computeDevice.isEmpty()) {
                if (d.value("key").toString() == m_computeDevice) {
                    chosenGpu = d;
                    break;
                }
            } else if (chosenGpu.isEmpty()) {
                chosenGpu = d;
            }
        }
        if (!chosenGpu.isEmpty()) {
            hwName = chosenGpu.value("name").toString();
            hwVramMb = parseVramMb(chosenGpu.value("vram").toString());
            if (!isIntegratedGpuName(hwName) && hwVramMb >= 4000)
                hwKind = "gpu_high";
            else
                hwKind = "gpu_mid";
        }
    }

    m_activeHardwareKind = hwKind;
    m_activeHardwareName = hwName;

    // 2. Score every model for the selected language and hardware tier.
    struct Scored {
        int idx = 0;
        double score = 0.0;
        double acc = 0.0;
        double spd = 0.0;
        int sizeMb = 0;
        QString fit;
    };
    QVector<Scored> eligible;

    for (int i = 0; i < m_models.size(); ++i) {
        QVariantMap m = m_models[i].toMap();
        const QStringList langs = m.value("languages").toStringList();
        const int sizeMb = m.value("sizeMb").toInt();
        const double acc = m.value("accuracy").toDouble();
        const double spd = m.value("speed").toDouble();

        // Hardware fit classification based on model footprint vs active compute tier.
        QString fit = "good";
        if (hwKind == "gpu_high") {
            const int budget = qMax(3000, hwVramMb - 1500);
            if (sizeMb <= 2800 && sizeMb <= budget)
                fit = "great";
            else if (sizeMb <= budget)
                fit = "good";
            else
                fit = "heavy";
        } else if (hwKind == "gpu_mid") {
            if (sizeMb <= 850)
                fit = "great";
            else if (sizeMb <= 1600)
                fit = "good";
            else
                fit = "heavy";
        } else {
            if (sizeMb <= 350 && spd >= 0.85)
                fit = "great";
            else if (sizeMb <= 850 && spd >= 0.50)
                fit = "good";
            else
                fit = "heavy";
        }

        m["hardwareFit"] = fit;
        m["recommendedForUser"] = false;
        m["recommendBadge"] = "";
        m["recommendRank"] = 9999;

        const bool langMatch = modelSupportsLanguage(langs, m_selectedLanguage);
        m["supportsSelectedLanguage"] = langMatch;
        m["isMultilingual"] = langs.size() >= 4;
        m["primaryLanguageCode"] = (langs.size() == 1) ? langs.first().section('-', 0, 0).toUpper() : QString();
        if (langMatch && acc >= 0.45 && fit != "heavy") {
            // Balance accuracy vs speed according to hardware capability.
            double score = (hwKind == "gpu_high")
                               ? (0.64 * acc + 0.36 * spd)
                               : (hwKind == "gpu_mid"
                                      ? (0.50 * acc + 0.50 * spd)
                                      : (0.34 * acc + 0.66 * spd));
            if (fit == "great")
                score += 0.08;
            if (m.value("supportsStreaming").toBool())
                score += 0.03;
            eligible.push_back({i, score, acc, spd, sizeMb, fit});
        }
        m_models[i] = m;
    }

    std::sort(eligible.begin(), eligible.end(), [](const Scored &a, const Scored &b) {
        return a.score > b.score;
    });

    int bestIdx = -1;
    int accurateIdx = -1;
    int fastIdx = -1;

    if (!eligible.isEmpty()) {
        bestIdx = eligible.first().idx;

        double maxAcc = -1.0;
        double maxSpd = -1.0;
        for (const Scored &s : eligible) {
            if (s.acc > maxAcc || (qFuzzyCompare(s.acc, maxAcc) && s.spd > (accurateIdx >= 0 ? m_models[accurateIdx].toMap().value("speed").toDouble() : -1.0))) {
                maxAcc = s.acc;
                accurateIdx = s.idx;
            }
            if (s.acc >= 0.58 && (s.spd > maxSpd || (qFuzzyCompare(s.spd, maxSpd) && s.sizeMb < (fastIdx >= 0 ? m_models[fastIdx].toMap().value("sizeMb").toInt() : 999999)))) {
                maxSpd = s.spd;
                fastIdx = s.idx;
            }
        }
    }

    const int maxRecommended = qMin(6, static_cast<int>(eligible.size()));
    for (int r = 0; r < maxRecommended; ++r) {
        const int idx = eligible[r].idx;
        QVariantMap m = m_models[idx].toMap();
        m["recommendedForUser"] = true;
        m["recommendRank"] = r + 1;
        if (idx == bestIdx)
            m["recommendBadge"] = "best";
        else if (idx == accurateIdx)
            m["recommendBadge"] = "accurate";
        else if (idx == fastIdx)
            m["recommendBadge"] = "fast";
        m_models[idx] = m;
    }

    // Ensure the top accurate & fast picks are always included in Recommended even if ranked > 6.
    for (int specialIdx : {accurateIdx, fastIdx}) {
        if (specialIdx < 0)
            continue;
        QVariantMap m = m_models[specialIdx].toMap();
        if (!m.value("recommendedForUser").toBool()) {
            m["recommendedForUser"] = true;
            m["recommendRank"] = maxRecommended + 1;
            if (specialIdx == accurateIdx && m.value("recommendBadge").toString().isEmpty())
                m["recommendBadge"] = "accurate";
            if (specialIdx == fastIdx && m.value("recommendBadge").toString().isEmpty())
                m["recommendBadge"] = "fast";
            m_models[specialIdx] = m;
        }
    }

    emit modelsChanged();
}

void Backend::updateInstalledFlags() {
    int count = 0;
    for (QVariant &entry : m_models) {
        QVariantMap map = entry.toMap();
        const QString filename = map.value("filename").toString();
        const bool present = map.value("isDownloaded").toBool();
        const bool actual = isModelFilePresent(filename) || (!m_liveSystem && present);
        map["isDownloaded"] = actual;
        if (actual)
            ++count;
        entry = map;
    }
    m_installedModelCount = count;
    recomputeRecommendations();
}

void Backend::refreshModels() {
    if (!m_liveSystem) {
        updateInstalledFlags();
        return;
    }

    m_modelsLoading = true;
    emit modelsChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus status) {
        m_modelsLoading = false;
        if (status == QProcess::NormalExit && exitCode == 0) {
            const QByteArray out = proc->readAllStandardOutput();
            const qsizetype startIdx = out.indexOf('[');
            if (startIdx >= 0) {
                const QJsonDocument doc = QJsonDocument::fromJson(out.mid(startIdx));
                if (doc.isArray()) {
                    QVariantList parsed;
                    int installed = 0;
                    for (const QJsonValue &val : doc.array()) {
                        const QJsonObject o = val.toObject();
                        const QString id = o.value("id").toString();
                        const QString filename = o.value("filename").toString();
                        const bool downloaded = o.value("is_downloaded").toBool() || isModelFilePresent(filename);
                        if (downloaded)
                            ++installed;

                        QString repoId;
                        QString revision;
                        QString directUrl;
                        const QJsonObject source = o.value("source").toObject();
                        if (source.contains("HuggingFace")) {
                            const QJsonObject hf = source.value("HuggingFace").toObject();
                            repoId = hf.value("repo_id").toString();
                            revision = hf.value("revision").toString("main");
                        } else if (source.contains("Url")) {
                            directUrl = source.value("Url").toObject().value("url").toString();
                        }

                        QStringList langs;
                        for (const QJsonValue &lv : o.value("supported_languages").toArray())
                            langs << lv.toString();

                        QVariantMap m;
                        m["id"] = id;
                        m["name"] = o.value("name").toString();
                        m["description"] = o.value("description").toString();
                        m["filename"] = filename;
                        m["repoId"] = repoId;
                        m["revision"] = revision;
                        m["directUrl"] = directUrl;
                        m["sizeMb"] = o.value("size_mb").toInt();
                        m["isDownloaded"] = downloaded;
                        m["isRecommended"] = o.value("is_recommended").toBool();
                        m["accuracy"] = o.value("accuracy_score").toDouble();
                        m["speed"] = o.value("speed_score").toDouble();
                        m["supportsStreaming"] = o.value("supports_streaming").toBool();
                        m["supportsTranslation"] = o.value("supports_translation").toBool();
                        m["languages"] = langs;
                        m["supportsSpanish"] = langs.contains("es") || langs.contains("es-ES") || langs.contains("es-US");
                        parsed << m;
                    }
                    m_models = parsed;
                    m_installedModelCount = installed;
                    recomputeRecommendations();
                    proc->deleteLater();
                    return;
                }
            }
        }
        emit modelsChanged();
        proc->deleteLater();
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc] {
        m_modelsLoading = false;
        emit modelsChanged();
        proc->deleteLater();
    });
    proc->start("handy", {"--list-models", "--json"});
}

void Backend::refreshDevices() {
    if (!m_liveSystem)
        return;

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus status) {
        if (status == QProcess::NormalExit && exitCode == 0) {
            const QString text = QString::fromUtf8(proc->readAllStandardOutput());
            static const QRegularExpression re("index=(\\d+)\\s+kind=(\\S+)\\s+name=(.+?)\\s+vram=(\\S+)");
            QVariantList devices;
            for (const QString &line : text.split('\n', Qt::SkipEmptyParts)) {
                const QRegularExpressionMatch match = re.match(line);
                if (match.hasMatch()) {
                    QVariantMap d;
                    d["index"] = match.captured(1).toInt();
                    d["kind"] = match.captured(2);
                    d["name"] = match.captured(3).trimmed();
                    d["vram"] = match.captured(4);
                    devices << d;
                }
            }

            // Enrich Vulkan/GPU devices with their persistent PCI bus ID so Handy's
            // DeviceSelector::Key (`["vulkan","id","0000:01:00.0"]`) matches reliably.
            auto *pciProc = new QProcess(this);
            connect(pciProc, &QProcess::finished, this, [this, pciProc, devices](int pciCode, QProcess::ExitStatus pciStatus) mutable {
                struct PciGpu {
                    QString busId;
                    QSet<QString> tokens;
                };
                QVector<PciGpu> pciGpus;
                if (pciStatus == QProcess::NormalExit && pciCode == 0) {
                    const QString pciText = QString::fromUtf8(pciProc->readAllStandardOutput());
                    static const QRegularExpression pciRe("^([0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\\.[0-9a-fA-F])\\s+(.+)$");
                    for (const QString &line : pciText.split('\n', Qt::SkipEmptyParts)) {
                        const QString lower = line.toLower();
                        if (!lower.contains("vga") && !lower.contains("3d") && !lower.contains("display"))
                            continue;
                        const auto m = pciRe.match(line);
                        if (m.hasMatch())
                            pciGpus.push_back({m.captured(1), tokenizeName(m.captured(2))});
                    }
                }

                for (QVariant &v : devices) {
                    QVariantMap d = v.toMap();
                    const QString kind = d.value("kind").toString().toLower();
                    const QString name = d.value("name").toString();
                    if (kind != "cpu") {
                        const QSet<QString> devTokens = tokenizeName(name);
                        QString bestBus;
                        int bestScore = 0;
                        for (const PciGpu &pg : pciGpus) {
                            int overlap = 0;
                            for (const QString &t : devTokens) {
                                if (pg.tokens.contains(t))
                                    ++overlap;
                            }
                            if (overlap > bestScore) {
                                bestScore = overlap;
                                bestBus = pg.busId;
                            }
                        }
                        d["pciBusId"] = bestBus;
                        d["key"] = buildHandyDeviceKey(kind, bestBus, name);
                    }
                    v = d;
                }

                m_computeDevices = devices;
                rebuildComputeTargets();
                pciProc->deleteLater();
            });
            connect(pciProc, &QProcess::errorOccurred, this, [this, pciProc, devices]() mutable {
                for (QVariant &v : devices) {
                    QVariantMap d = v.toMap();
                    const QString kind = d.value("kind").toString().toLower();
                    if (kind != "cpu")
                        d["key"] = buildHandyDeviceKey(kind, QString(), d.value("name").toString());
                    v = d;
                }
                m_computeDevices = devices;
                rebuildComputeTargets();
                pciProc->deleteLater();
            });
            pciProc->start("lspci", {"-D"});
        }
        proc->deleteLater();
    });
    connect(proc, &QProcess::errorOccurred, proc, &QObject::deleteLater);
    proc->start("handy", {"--list-devices"});
}

void Backend::refreshMicrophones() {
    if (!m_liveSystem)
        return;

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus status) {
        QVariantList mics;
        QVariantMap systemDefault;
        systemDefault["id"] = "";
        systemDefault["label"] = "";
        mics << systemDefault;

        if (status == QProcess::NormalExit && exitCode == 0) {
            const QString text = QString::fromUtf8(proc->readAllStandardOutput());
            QString currentName;
            QString currentDesc;
            auto flush = [&] {
                if (!currentName.isEmpty() && !currentName.endsWith(".monitor")) {
                    QVariantMap entry;
                    entry["id"] = currentDesc.isEmpty() ? currentName : currentDesc;
                    entry["label"] = currentDesc.isEmpty() ? currentName : currentDesc;
                    mics << entry;
                }
                currentName.clear();
                currentDesc.clear();
            };

            for (const QString &rawLine : text.split('\n')) {
                const QString line = rawLine.trimmed();
                if (line.startsWith("Source #")) {
                    flush();
                } else if (line.startsWith("Name:")) {
                    currentName = line.mid(5).trimmed();
                } else if (line.startsWith("Description:")) {
                    currentDesc = line.mid(12).trimmed();
                }
            }
            flush();
        }
        m_microphones = mics;
        emit microphonesChanged();
        proc->deleteLater();
    });
    connect(proc, &QProcess::errorOccurred, proc, &QObject::deleteLater);
    proc->start("pactl", {"list", "sources"});
}

void Backend::refreshHistory() {
    QVariantList entries;
    const QString dbPath = historyDbPath();
    if (QFileInfo::exists(dbPath)) {
        const QString connName = "omarchandy_hist_" + QUuid::createUuid().toString(QUuid::WithoutBraces);
        {
            QSqlDatabase db = QSqlDatabase::addDatabase("QSQLITE", connName);
            db.setDatabaseName(dbPath);
            if (db.open()) {
                QSqlQuery q(db);
                if (q.exec("SELECT id, file_name, timestamp, title, transcription_text, post_processed_text, language "
                           "FROM transcription_history ORDER BY timestamp DESC LIMIT 200")) {
                    while (q.next()) {
                        QVariantMap row;
                        const QString fileName = q.value(1).toString();
                        row["id"] = q.value(0).toInt();
                        row["fileName"] = fileName;
                        row["timestamp"] = q.value(2).toLongLong();
                        row["title"] = q.value(3).toString();
                        row["text"] = q.value(4).toString();
                        row["postProcessedText"] = q.value(5).toString();
                        row["language"] = q.value(6).toString();
                        row["audioExists"] = !fileName.isEmpty() && QFileInfo::exists(recordingsDirPath() + "/" + fileName);
                        entries << row;
                    }
                }
                db.close();
            }
        }
        QSqlDatabase::removeDatabase(connName);
    }

    m_historyEntries = entries;
    emit historyChanged();
}

void Backend::startDaemon() {
    if (!m_liveSystem)
        return;
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc] {
        refreshDaemonStatus();
        proc->deleteLater();
    });
    connect(proc, &QProcess::errorOccurred, proc, &QObject::deleteLater);
    proc->start("systemctl", {"--user", "start", "omarchandy-handy.service"});
}

void Backend::stopDaemon() {
    if (!m_liveSystem)
        return;
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc] {
        refreshDaemonStatus();
        proc->deleteLater();
    });
    connect(proc, &QProcess::errorOccurred, proc, &QObject::deleteLater);
    proc->start("systemctl", {"--user", "stop", "omarchandy-handy.service"});
}

void Backend::restartDaemon() {
    if (!m_liveSystem)
        return;
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc] {
        QTimer::singleShot(400, this, &Backend::refreshDaemonStatus);
        proc->deleteLater();
    });
    connect(proc, &QProcess::errorOccurred, proc, &QObject::deleteLater);
    proc->start("systemctl", {"--user", "restart", "omarchandy-handy.service"});
}

void Backend::toggleDictation() {
    if (!m_liveSystem)
        return;
    QProcess::startDetached("omarchandy-ctl", {"toggle"});
}

void Backend::cancelDictation() {
    if (!m_liveSystem)
        return;
    QProcess::startDetached("omarchandy-ctl", {"cancel"});
}

void Backend::selectModel(const QString &modelId) {
    if (modelId.isEmpty() || m_selectedModel == modelId)
        return;
    m_selectedModel = modelId;
    saveHandySettings();
    emit settingsChanged();
    emit modelsChanged();
    notifyShellConfigChanged();
    scheduleDaemonRestart();
}

void Backend::downloadModel(const QString &modelId) {
    if (!m_downloadingModelId.isEmpty())
        return;

    QVariantMap target;
    for (const QVariant &v : m_models) {
        const QVariantMap map = v.toMap();
        if (map.value("id").toString() == modelId) {
            target = map;
            break;
        }
    }
    if (target.isEmpty())
        return;

    const QString filename = target.value("filename").toString();
    const QString repoId = target.value("repoId").toString();
    const QString revision = target.value("revision", "main").toString();
    const QString directUrl = target.value("directUrl").toString();

    QUrl url;
    if (!directUrl.isEmpty()) {
        url = QUrl(directUrl);
    } else if (!repoId.isEmpty() && !filename.isEmpty()) {
        url = QUrl(QString("https://huggingface.co/%1/resolve/%2/%3").arg(repoId, revision, filename));
    }
    if (!url.isValid() || filename.isEmpty())
        return;

    QDir().mkpath(modelsDirPath());
    const QString partialPath = modelsDirPath() + "/" + filename + ".partial";
    m_downloadFile.setFileName(partialPath);
    if (!m_downloadFile.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        showBanner("Failed to open destination file for download.");
        return;
    }

    m_downloadingModelId = modelId;
    m_downloadingFilename = filename;
    m_downloadProgress = 0.0;
    m_downloadDetail = "0%";
    m_downloadTimer.restart();
    m_downloadLocker = std::make_unique<QEventLoopLocker>();
    emit downloadChanged();

    QNetworkRequest req(url);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    req.setHeader(QNetworkRequest::UserAgentHeader, "Omarchandy/0.1.0");
    m_downloadReply = m_network.get(req);

    connect(m_downloadReply, &QNetworkReply::readyRead, this, [this] {
        if (m_downloadReply && m_downloadFile.isOpen())
            m_downloadFile.write(m_downloadReply->readAll());
    });

    connect(m_downloadReply, &QNetworkReply::downloadProgress, this, [this](qint64 received, qint64 total) {
        if (total > 0)
            m_downloadProgress = qBound(0.0, static_cast<double>(received) / static_cast<double>(total), 1.0);
        const double mbRec = received / (1024.0 * 1024.0);
        const double mbTot = total > 0 ? total / (1024.0 * 1024.0) : 0.0;
        const double secs = qMax(0.25, m_downloadTimer.elapsed() / 1000.0);
        const double speed = mbRec / secs;
        if (total > 0)
            m_downloadDetail = QString("%1 / %2 MB (%3 MB/s)")
                                   .arg(mbRec, 0, 'f', 1)
                                   .arg(mbTot, 0, 'f', 0)
                                   .arg(speed, 0, 'f', 1);
        else
            m_downloadDetail = QString("%1 MB (%2 MB/s)").arg(mbRec, 0, 'f', 1).arg(speed, 0, 'f', 1);
        emit downloadChanged();
    });

    connect(m_downloadReply, &QNetworkReply::finished, this, [this, partialPath] {
        QNetworkReply *reply = m_downloadReply;
        m_downloadReply = nullptr;
        const QString finishedId = m_downloadingModelId;
        const QString finishedFile = m_downloadingFilename;

        if (m_downloadFile.isOpen()) {
            if (reply)
                m_downloadFile.write(reply->readAll());
            m_downloadFile.flush();
            m_downloadFile.close();
        }

        const bool ok = reply && reply->error() == QNetworkReply::NoError;
        const QString errMsg = reply ? reply->errorString() : QString();
        if (reply)
            reply->deleteLater();

        m_downloadingModelId.clear();
        m_downloadingFilename.clear();
        m_downloadProgress = 0.0;
        m_downloadDetail.clear();
        m_downloadLocker.reset();

        if (ok) {
            const QString finalPath = modelsDirPath() + "/" + finishedFile;
            QFile::remove(finalPath);
            if (QFile::rename(partialPath, finalPath)) {
                updateInstalledFlags();
                if (m_selectedModel.isEmpty())
                    selectModel(finishedId);
                else
                    scheduleDaemonRestart();
            } else {
                QFile::remove(partialPath);
                showBanner("Could not finalize downloaded model file.");
            }
        } else {
            QFile::remove(partialPath);
            if (!errMsg.isEmpty() && !errMsg.contains("Operation canceled", Qt::CaseInsensitive))
                showBanner(errMsg);
        }

        emit downloadChanged();
    });
}

void Backend::cancelDownload() {
    if (m_downloadReply)
        m_downloadReply->abort();
}

void Backend::deleteModel(const QString &modelId) {
    QString filename;
    for (const QVariant &v : m_models) {
        const QVariantMap map = v.toMap();
        if (map.value("id").toString() == modelId) {
            filename = map.value("filename").toString();
            break;
        }
    }
    if (filename.isEmpty())
        return;

    QFile::remove(modelsDirPath() + "/" + filename);
    QFile::remove(modelsDirPath() + "/" + filename + ".partial");

    if (m_selectedModel == modelId) {
        m_selectedModel.clear();
        saveHandySettings();
        emit settingsChanged();
        scheduleDaemonRestart();
    }
    updateInstalledFlags();
}

void Backend::setSelectedLanguage(const QString &lang) {
    if (m_selectedLanguage == lang)
        return;
    m_selectedLanguage = lang;
    saveHandySettings();
    emit settingsChanged();
    recomputeRecommendations();
    notifyShellConfigChanged();
    scheduleDaemonRestart();
}

void Backend::setTranslateToEnglish(bool enabled) {
    if (m_translateToEnglish == enabled)
        return;
    m_translateToEnglish = enabled;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::setSelectedMicrophone(const QString &mic) {
    if (m_selectedMicrophone == mic)
        return;
    m_selectedMicrophone = mic;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::selectComputeTarget(const QString &accelerator, const QString &gpuDevice) {
    const QString nextAccel = (accelerator == "gpu" && gpuDevice.isEmpty()) ? QString("auto") : accelerator;
    const QString nextDev = (nextAccel == "gpu") ? gpuDevice : QString();
    if (m_computeAccelerator == nextAccel && m_computeDevice == nextDev)
        return;
    m_computeAccelerator = nextAccel;
    m_computeDevice = nextDev;
    saveHandySettings();
    emit settingsChanged();
    recomputeRecommendations();
    scheduleDaemonRestart();
}

void Backend::setModelUnloadTimeout(const QString &timeout) {
    if (m_modelUnloadTimeout == timeout)
        return;
    m_modelUnloadTimeout = timeout;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::setAlwaysOnMicrophone(bool enabled) {
    if (m_alwaysOnMicrophone == enabled)
        return;
    m_alwaysOnMicrophone = enabled;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::setAudioFeedback(bool enabled) {
    if (m_audioFeedback == enabled)
        return;
    m_audioFeedback = enabled;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::setAudioFeedbackVolume(double volume) {
    const double clamped = qBound(0.0, volume, 1.0);
    if (qFuzzyCompare(m_audioFeedbackVolume + 1.0, clamped + 1.0))
        return;
    m_audioFeedbackVolume = clamped;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::setFillerWordRemoval(bool enabled) {
    if (m_fillerWordRemoval == enabled)
        return;
    m_fillerWordRemoval = enabled;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::setAppendTrailingSpace(bool enabled) {
    if (m_appendTrailingSpace == enabled)
        return;
    m_appendTrailingSpace = enabled;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::setVadEnabled(bool enabled) {
    if (m_vadEnabled == enabled)
        return;
    m_vadEnabled = enabled;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::setWordCorrectionThreshold(double threshold) {
    const double clamped = qBound(0.05, threshold, 0.50);
    if (qFuzzyCompare(m_wordCorrectionThreshold + 1.0, clamped + 1.0))
        return;
    m_wordCorrectionThreshold = clamped;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::setHistoryLimit(int limit) {
    const int clamped = qBound(5, limit, 500);
    if (m_historyLimit == clamped)
        return;
    m_historyLimit = clamped;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::addCustomWord(const QString &word) {
    const QString trimmed = word.trimmed();
    if (trimmed.isEmpty() || m_customWords.contains(trimmed, Qt::CaseInsensitive))
        return;
    m_customWords << trimmed;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::removeCustomWord(const QString &word) {
    if (!m_customWords.removeAll(word))
        return;
    saveHandySettings();
    emit settingsChanged();
    scheduleDaemonRestart();
}

void Backend::setOverlayPill(bool enabled) {
    if (m_overlayPill == enabled)
        return;
    m_overlayPill = enabled;
    saveUiConfig();
    emit uiConfigChanged();
}

void Backend::setOverlayPosition(const QString &position) {
    if (m_overlayPosition == position)
        return;
    m_overlayPosition = position;
    saveUiConfig();
    emit uiConfigChanged();
}

void Backend::setEscapeToCancel(bool enabled) {
    if (m_escapeToCancel == enabled)
        return;
    m_escapeToCancel = enabled;
    saveUiConfig();
    emit uiConfigChanged();
}

void Backend::setPasteMode(const QString &mode) {
    if (m_pasteMode == mode)
        return;
    m_pasteMode = mode;
    saveUiConfig();
    emit uiConfigChanged();
}

void Backend::copyText(const QString &text) {
    if (auto *cb = QGuiApplication::clipboard())
        cb->setText(text);
}

void Backend::playHistoryAudio(int id, const QString &fileName) {
    if (m_playingHistoryId == id) {
        stopAudio();
        return;
    }
    stopAudio();

    const QString fullPath = recordingsDirPath() + "/" + fileName;
    if (!QFileInfo::exists(fullPath))
        return;

    m_audioPlayer = new QProcess(this);
    m_playingHistoryId = id;
    emit playbackChanged();

    connect(m_audioPlayer, &QProcess::finished, this, [this] {
        if (m_audioPlayer) {
            m_audioPlayer->deleteLater();
            m_audioPlayer = nullptr;
        }
        if (m_playingHistoryId != -1) {
            m_playingHistoryId = -1;
            emit playbackChanged();
        }
    });
    connect(m_audioPlayer, &QProcess::errorOccurred, this, [this] { stopAudio(); });
    m_audioPlayer->start("ffplay", {"-nodisp", "-autoexit", "-loglevel", "quiet", fullPath});
}

void Backend::stopAudio() {
    if (m_audioPlayer) {
        m_audioPlayer->disconnect();
        m_audioPlayer->kill();
        m_audioPlayer->deleteLater();
        m_audioPlayer = nullptr;
    }
    if (m_playingHistoryId != -1) {
        m_playingHistoryId = -1;
        emit playbackChanged();
    }
}

void Backend::deleteHistoryEntry(int id, const QString &fileName) {
    if (m_playingHistoryId == id)
        stopAudio();

    const QString dbPath = historyDbPath();
    if (QFileInfo::exists(dbPath)) {
        const QString connName = "omarchandy_del_" + QUuid::createUuid().toString(QUuid::WithoutBraces);
        {
            QSqlDatabase db = QSqlDatabase::addDatabase("QSQLITE", connName);
            db.setDatabaseName(dbPath);
            if (db.open()) {
                QSqlQuery q(db);
                q.prepare("DELETE FROM transcription_history WHERE id = ?");
                q.addBindValue(id);
                q.exec();
                db.close();
            }
        }
        QSqlDatabase::removeDatabase(connName);
    }

    if (!fileName.isEmpty())
        QFile::remove(recordingsDirPath() + "/" + fileName);

    refreshHistory();
}

void Backend::clearHistory() {
    stopAudio();
    const QString dbPath = historyDbPath();
    if (QFileInfo::exists(dbPath)) {
        const QString connName = "omarchandy_clr_" + QUuid::createUuid().toString(QUuid::WithoutBraces);
        {
            QSqlDatabase db = QSqlDatabase::addDatabase("QSQLITE", connName);
            db.setDatabaseName(dbPath);
            if (db.open()) {
                QSqlQuery q(db);
                q.exec("DELETE FROM transcription_history");
                db.close();
            }
        }
        QSqlDatabase::removeDatabase(connName);
    }

    QDir recDir(recordingsDirPath());
    for (const QFileInfo &info : recDir.entryInfoList(QDir::Files))
        QFile::remove(info.filePath());

    refreshHistory();
}

void Backend::activateOmarchyDefault() {
    if (!m_liveSystem)
        return;

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc] {
        checkOmarchyDefault();
        QProcess::startDetached("omarchy-restart-hyprctl", {});
        proc->deleteLater();
    });
    connect(proc, &QProcess::errorOccurred, proc, &QObject::deleteLater);
    proc->start("omarchy-dictation-use", {"omarchandy"});
}

void Backend::setModelsForTest(const QVariantList &models) {
    m_models = models;
    updateInstalledFlags();
}

void Backend::setComputeDevicesForTest(const QVariantList &devices) {
    m_computeDevices = devices;
    rebuildComputeTargets();
}

void Backend::loadDemoData() {
    m_daemonRunning = true;
    m_recordingState = "idle";
    m_omarchyDefaultActive = true;
    m_selectedLanguage = "auto";
    m_customWords = {"Omarchy", "Omarchandy", "Hyprland", "Wayland"};

    QVariantMap gpu;
    gpu["index"] = 0;
    gpu["kind"] = "vulkan";
    gpu["name"] = "Vulkan GPU";
    gpu["vram"] = "8192MB";
    gpu["key"] = "[\"vulkan\",\"id\",\"0000:01:00.0\"]";
    QVariantMap cpu;
    cpu["index"] = 1;
    cpu["kind"] = "cpu";
    cpu["name"] = "System CPU";
    cpu["vram"] = "16384MB";
    m_computeDevices = {gpu, cpu};
    rebuildComputeTargets();

    QVariantMap m1;
    m1["id"] = "cohere-transcribe-2.0-nano";
    m1["name"] = "Cohere Transcribe 2 Nano";
    m1["description"] = "Fast, accurate multilingual dictation across 14 languages";
    m1["filename"] = "cohere-transcribe-2.0-nano-Q8_0.gguf";
    m1["sizeMb"] = 503;
    m1["isDownloaded"] = true;
    m1["isRecommended"] = true;
    m1["accuracy"] = 0.76;
    m1["speed"] = 0.98;
    m1["supportsStreaming"] = false;
    m1["languages"] = QStringList{"en", "es", "fr", "de", "pt", "it"};
    m1["supportsSpanish"] = true;

    QVariantMap m2;
    m2["id"] = "cohere-transcribe-2.0";
    m2["name"] = "Cohere Transcribe 2";
    m2["description"] = "High-accuracy multilingual model for GPU hardware";
    m2["filename"] = "cohere-transcribe-2.0-Q8_0.gguf";
    m2["sizeMb"] = 2243;
    m2["isDownloaded"] = false;
    m2["isRecommended"] = false;
    m2["accuracy"] = 0.80;
    m2["speed"] = 0.69;
    m2["supportsStreaming"] = false;
    m2["languages"] = QStringList{"en", "es", "fr", "de", "pt", "it"};
    m2["supportsSpanish"] = true;

    QVariantMap m3;
    m3["id"] = "canary-180m-flash";
    m3["name"] = "Canary 180M Flash";
    m3["description"] = "Compact multilingual model for low-latency dictation";
    m3["filename"] = "canary-180m-flash-Q8_0.gguf";
    m3["sizeMb"] = 208;
    m3["isDownloaded"] = false;
    m3["isRecommended"] = true;
    m3["accuracy"] = 0.67;
    m3["speed"] = 0.98;
    m3["supportsStreaming"] = false;
    m3["languages"] = QStringList{"en", "es", "de", "fr"};
    m3["supportsSpanish"] = true;

    m_models = {m1, m2, m3};
    m_selectedModel = "cohere-transcribe-2.0-nano";
    m_installedModelCount = 1;
    recomputeRecommendations();

    emit daemonChanged();
    emit stateChanged();
    emit omarchyDefaultChanged();
    emit settingsChanged();
}
