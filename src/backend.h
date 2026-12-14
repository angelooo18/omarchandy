#pragma once

#include <QElapsedTimer>
#include <QFile>
#include <QFileSystemWatcher>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QObject>
#include <QProcess>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <memory>

class QEventLoopLocker;

class Backend : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString initialPage READ initialPage WRITE setInitialPage NOTIFY initialPageChanged)
    Q_PROPERTY(bool daemonRunning READ daemonRunning NOTIFY daemonChanged)
    Q_PROPERTY(QString recordingState READ recordingState NOTIFY stateChanged)
    Q_PROPERTY(QString lastTranscript READ lastTranscript NOTIFY stateChanged)
    Q_PROPERTY(QString statusBanner READ statusBanner NOTIFY statusBannerChanged)
    Q_PROPERTY(bool omarchyDefaultActive READ omarchyDefaultActive NOTIFY omarchyDefaultChanged)

    // Handy engine settings
    Q_PROPERTY(QString selectedModel READ selectedModel NOTIFY settingsChanged)
    Q_PROPERTY(QString selectedModelName READ selectedModelName NOTIFY modelsChanged)
    Q_PROPERTY(QString selectedLanguage READ selectedLanguage NOTIFY settingsChanged)
    Q_PROPERTY(bool translateToEnglish READ translateToEnglish NOTIFY settingsChanged)
    Q_PROPERTY(QString selectedMicrophone READ selectedMicrophone NOTIFY settingsChanged)
    Q_PROPERTY(QVariantList microphones READ microphones NOTIFY microphonesChanged)
    Q_PROPERTY(QString computeAccelerator READ computeAccelerator NOTIFY settingsChanged)
    Q_PROPERTY(QString computeDevice READ computeDevice NOTIFY settingsChanged)
    Q_PROPERTY(QVariantList computeDevices READ computeDevices NOTIFY computeDevicesChanged)
    Q_PROPERTY(QVariantList computeTargetOptions READ computeTargetOptions NOTIFY computeDevicesChanged)
    Q_PROPERTY(QString modelUnloadTimeout READ modelUnloadTimeout NOTIFY settingsChanged)
    Q_PROPERTY(bool alwaysOnMicrophone READ alwaysOnMicrophone NOTIFY settingsChanged)
    Q_PROPERTY(bool audioFeedback READ audioFeedback NOTIFY settingsChanged)
    Q_PROPERTY(double audioFeedbackVolume READ audioFeedbackVolume NOTIFY settingsChanged)
    Q_PROPERTY(bool fillerWordRemoval READ fillerWordRemoval NOTIFY settingsChanged)
    Q_PROPERTY(bool appendTrailingSpace READ appendTrailingSpace NOTIFY settingsChanged)
    Q_PROPERTY(bool vadEnabled READ vadEnabled NOTIFY settingsChanged)
    Q_PROPERTY(QStringList customWords READ customWords NOTIFY settingsChanged)
    Q_PROPERTY(double wordCorrectionThreshold READ wordCorrectionThreshold NOTIFY settingsChanged)
    Q_PROPERTY(int historyLimit READ historyLimit NOTIFY settingsChanged)

    // Omarchandy UI & overlay settings
    Q_PROPERTY(bool overlayPill READ overlayPill NOTIFY uiConfigChanged)
    Q_PROPERTY(QString overlayPosition READ overlayPosition NOTIFY uiConfigChanged)
    Q_PROPERTY(bool escapeToCancel READ escapeToCancel NOTIFY uiConfigChanged)
    Q_PROPERTY(QString pasteMode READ pasteMode NOTIFY uiConfigChanged)

    // Models, smart recommendations & download state
    Q_PROPERTY(QVariantList models READ models NOTIFY modelsChanged)
    Q_PROPERTY(bool modelsLoading READ modelsLoading NOTIFY modelsChanged)
    Q_PROPERTY(int installedModelCount READ installedModelCount NOTIFY modelsChanged)
    Q_PROPERTY(QString activeHardwareKind READ activeHardwareKind NOTIFY modelsChanged)
    Q_PROPERTY(QString activeHardwareName READ activeHardwareName NOTIFY modelsChanged)
    Q_PROPERTY(QString downloadingModelId READ downloadingModelId NOTIFY downloadChanged)
    Q_PROPERTY(double downloadProgress READ downloadProgress NOTIFY downloadChanged)
    Q_PROPERTY(QString downloadDetail READ downloadDetail NOTIFY downloadChanged)

    // History & playback
    Q_PROPERTY(QVariantList historyEntries READ historyEntries NOTIFY historyChanged)
    Q_PROPERTY(int playingHistoryId READ playingHistoryId NOTIFY playbackChanged)

public:
    explicit Backend(const QString &handyDataDir = {},
                     const QString &configDir = {},
                     const QString &runtimeDir = {},
                     const QString &omarchyDefaultsDir = {},
                     bool liveSystem = true,
                     QObject *parent = nullptr);
    ~Backend() override;

    QString initialPage() const { return m_initialPage; }
    void setInitialPage(const QString &page);

    bool daemonRunning() const { return m_daemonRunning; }
    QString recordingState() const { return m_recordingState; }
    QString lastTranscript() const { return m_lastTranscript; }
    QString statusBanner() const { return m_statusBanner; }
    bool omarchyDefaultActive() const { return m_omarchyDefaultActive; }

    QString selectedModel() const { return m_selectedModel; }
    QString selectedModelName() const;
    QString selectedLanguage() const { return m_selectedLanguage; }
    bool translateToEnglish() const { return m_translateToEnglish; }
    QString selectedMicrophone() const { return m_selectedMicrophone; }
    QVariantList microphones() const { return m_microphones; }
    QString computeAccelerator() const { return m_computeAccelerator; }
    QString computeDevice() const { return m_computeDevice; }
    QVariantList computeDevices() const { return m_computeDevices; }
    QVariantList computeTargetOptions() const { return m_computeTargetOptions; }
    QString modelUnloadTimeout() const { return m_modelUnloadTimeout; }
    bool alwaysOnMicrophone() const { return m_alwaysOnMicrophone; }
    bool audioFeedback() const { return m_audioFeedback; }
    double audioFeedbackVolume() const { return m_audioFeedbackVolume; }
    bool fillerWordRemoval() const { return m_fillerWordRemoval; }
    bool appendTrailingSpace() const { return m_appendTrailingSpace; }
    bool vadEnabled() const { return m_vadEnabled; }
    QStringList customWords() const { return m_customWords; }
    double wordCorrectionThreshold() const { return m_wordCorrectionThreshold; }
    int historyLimit() const { return m_historyLimit; }

    bool overlayPill() const { return m_overlayPill; }
    QString overlayPosition() const { return m_overlayPosition; }
    bool escapeToCancel() const { return m_escapeToCancel; }
    QString pasteMode() const { return m_pasteMode; }

    QVariantList models() const { return m_models; }
    bool modelsLoading() const { return m_modelsLoading; }
    int installedModelCount() const { return m_installedModelCount; }
    QString activeHardwareKind() const { return m_activeHardwareKind; }
    QString activeHardwareName() const { return m_activeHardwareName; }
    QString downloadingModelId() const { return m_downloadingModelId; }
    double downloadProgress() const { return m_downloadProgress; }
    QString downloadDetail() const { return m_downloadDetail; }

    QVariantList historyEntries() const { return m_historyEntries; }
    int playingHistoryId() const { return m_playingHistoryId; }

    Q_INVOKABLE void refreshAll();
    Q_INVOKABLE void refreshDaemonStatus();
    Q_INVOKABLE void refreshModels();
    Q_INVOKABLE void refreshDevices();
    Q_INVOKABLE void refreshMicrophones();
    Q_INVOKABLE void refreshHistory();

    Q_INVOKABLE void startDaemon();
    Q_INVOKABLE void stopDaemon();
    Q_INVOKABLE void restartDaemon();
    Q_INVOKABLE void toggleDictation();
    Q_INVOKABLE void cancelDictation();

    Q_INVOKABLE void selectModel(const QString &modelId);
    Q_INVOKABLE void downloadModel(const QString &modelId);
    Q_INVOKABLE void cancelDownload();
    Q_INVOKABLE void deleteModel(const QString &modelId);

    Q_INVOKABLE void setSelectedLanguage(const QString &lang);
    Q_INVOKABLE void setTranslateToEnglish(bool enabled);
    Q_INVOKABLE void setSelectedMicrophone(const QString &mic);
    Q_INVOKABLE void selectComputeTarget(const QString &accelerator, const QString &gpuDevice);
    Q_INVOKABLE void setModelUnloadTimeout(const QString &timeout);
    Q_INVOKABLE void setAlwaysOnMicrophone(bool enabled);
    Q_INVOKABLE void setAudioFeedback(bool enabled);
    Q_INVOKABLE void setAudioFeedbackVolume(double volume);
    Q_INVOKABLE void setFillerWordRemoval(bool enabled);
    Q_INVOKABLE void setAppendTrailingSpace(bool enabled);
    Q_INVOKABLE void setVadEnabled(bool enabled);
    Q_INVOKABLE void setWordCorrectionThreshold(double threshold);
    Q_INVOKABLE void setHistoryLimit(int limit);

    Q_INVOKABLE void addCustomWord(const QString &word);
    Q_INVOKABLE void removeCustomWord(const QString &word);

    Q_INVOKABLE void setOverlayPill(bool enabled);
    Q_INVOKABLE void setOverlayPosition(const QString &position);
    Q_INVOKABLE void setEscapeToCancel(bool enabled);
    Q_INVOKABLE void setPasteMode(const QString &mode);

    Q_INVOKABLE void copyText(const QString &text);
    Q_INVOKABLE void playHistoryAudio(int id, const QString &fileName);
    Q_INVOKABLE void stopAudio();
    Q_INVOKABLE void deleteHistoryEntry(int id, const QString &fileName);
    Q_INVOKABLE void clearHistory();
    Q_INVOKABLE void activateOmarchyDefault();
    Q_INVOKABLE void clearStatusBanner();

    // Exposed for deterministic testing and privacy-safe documentation captures.
    void setModelsForTest(const QVariantList &models);
    void setComputeDevicesForTest(const QVariantList &devices);
    void loadDemoData();

signals:
    void initialPageChanged();
    void daemonChanged();
    void stateChanged();
    void statusBannerChanged();
    void omarchyDefaultChanged();
    void settingsChanged();
    void microphonesChanged();
    void computeDevicesChanged();
    void uiConfigChanged();
    void modelsChanged();
    void downloadChanged();
    void historyChanged();
    void playbackChanged();

private:
    void loadHandySettings();
    bool saveHandySettings();
    void loadUiConfig();
    bool saveUiConfig();
    void loadRuntimeState();
    void checkOmarchyDefault();
    void setupWatchers();
    void scheduleDaemonRestart();
    void notifyShellConfigChanged();
    void rebuildComputeTargets();
    void recomputeRecommendations();
    void updateInstalledFlags();
    void showBanner(const QString &message);
    bool isModelFilePresent(const QString &filename) const;
    QString handySettingsPath() const;
    QString uiConfigPath() const;
    QString runtimeStatePath() const;
    QString historyDbPath() const;
    QString modelsDirPath() const;
    QString recordingsDirPath() const;

    QString m_handyDataDir;
    QString m_configDir;
    QString m_runtimeDir;
    QString m_omarchyDefaultsDir;
    bool m_liveSystem = true;

    QString m_initialPage = "general";
    bool m_daemonRunning = false;
    QString m_recordingState = "idle";
    QString m_lastTranscript;
    QString m_statusBanner;
    bool m_omarchyDefaultActive = false;

    QJsonObject m_rawHandyRoot;
    QString m_selectedModel;
    QString m_selectedLanguage = "auto";
    bool m_translateToEnglish = false;
    QString m_selectedMicrophone;
    QVariantList m_microphones;
    QString m_computeAccelerator = "auto";
    QString m_computeDevice;
    QVariantList m_computeDevices;
    QVariantList m_computeTargetOptions;
    QString m_modelUnloadTimeout = "min15";
    bool m_alwaysOnMicrophone = true;
    bool m_audioFeedback = true;
    double m_audioFeedbackVolume = 0.65;
    bool m_fillerWordRemoval = true;
    bool m_appendTrailingSpace = false;
    bool m_vadEnabled = true;
    QStringList m_customWords;
    double m_wordCorrectionThreshold = 0.18;
    int m_historyLimit = 50;

    bool m_overlayPill = true;
    QString m_overlayPosition = "bottom";
    bool m_escapeToCancel = true;
    QString m_pasteMode = "universal";

    QVariantList m_models;
    bool m_modelsLoading = false;
    int m_installedModelCount = 0;
    QString m_activeHardwareKind = "cpu";
    QString m_activeHardwareName = "CPU";

    QNetworkAccessManager m_network;
    QNetworkReply *m_downloadReply = nullptr;
    QFile m_downloadFile;
    QString m_downloadingModelId;
    QString m_downloadingFilename;
    double m_downloadProgress = 0.0;
    QString m_downloadDetail;
    QElapsedTimer m_downloadTimer;
    std::unique_ptr<QEventLoopLocker> m_downloadLocker;

    QVariantList m_historyEntries;
    QProcess *m_audioPlayer = nullptr;
    int m_playingHistoryId = -1;

    QFileSystemWatcher m_watcher;
    QTimer m_restartDebounce;
    QTimer m_bannerTimer;
};
