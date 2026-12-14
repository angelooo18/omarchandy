// omarchandy — Omarchy-native voice dictation frontend for the local Handy engine.

#include <QCommandLineOption>
#include <QCommandLineParser>
#include <QGuiApplication>
#include <QIcon>
#include <QKeySequence>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>
#include <QUrl>

#include "backend.h"
#include "theme.h"
#include "translator.h"

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationName("omarchandy");
    app.setApplicationVersion("0.1.0");

    // Matches the window to omarchandy.desktop, so the compositor (Wayland app_id)
    // and the launcher pick up the installed icon.
    app.setDesktopFileName("omarchandy");
    app.setWindowIcon(QIcon::fromTheme("omarchandy", QIcon(":/omarchandy.svg")));

    QCommandLineParser parser;
    parser.setApplicationDescription("Omarchandy — Local voice dictation powered by Handy");
    parser.addHelpOption();
    parser.addVersionOption();
    QCommandLineOption pageOption(QStringList{"p", "page"},
                                  "Initial page to open (general, models, vocabulary, history, shortcuts).",
                                  "page", "general");
    parser.addOption(pageOption);
    parser.process(app);

    QQuickStyle::setStyle("Material");

    Translator translator;
    app.installTranslator(&translator);

    const bool demoMode = qEnvironmentVariableIntValue("OMARCHY_LOOK_DEMO") == 1;
    Theme theme(demoMode ? QString("/nonexistent-demo-theme") : QString());
    Backend backend({}, {}, {}, {}, !demoMode);
    if (demoMode)
        backend.loadDemoData();
    const QString page = parser.value(pageOption).trimmed().toLower();
    if (!page.isEmpty())
        backend.setInitialPage(page);

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    // `omarchy agent look app` runs the app offscreen with these set.
    if (const QString shot = qEnvironmentVariable("OMARCHY_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OMARCHY_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()); window && size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        const QStringList keys = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(800 + i * 300, &app, [&engine, key = QKeySequence(keys[i])] {
                for (QObject *shortcut : engine.rootObjects().constFirst()->findChildren<QObject *>()) {
                    if (qstrcmp(shortcut->metaObject()->className(), "QQuickShortcut") == 0
                        && shortcut->property("enabled").toBool()
                        && QKeySequence(shortcut->property("sequence").toString()) == key) {
                        QMetaObject::invokeMethod(shortcut, "activated");
                        break;
                    }
                }
            });
        }
        const int delay = qEnvironmentVariableIsSet("OMARCHY_LOOK_DELAY_MS") ? qEnvironmentVariableIntValue("OMARCHY_LOOK_DELAY_MS") : 1500;
        QTimer::singleShot(800 + keys.size() * 300 + delay, &app, [&engine, shot] {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()))
                window->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}
