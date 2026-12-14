#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "theme.h"
#include "translator.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

} // namespace

class OmarchandyTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void backendPersistsHandyAndUiSettings() {
        QTemporaryDir handyDir, cfgDir, runDir, defDir;
        QVERIFY(write(handyDir.filePath("settings_store.json"),
                      R"({"settings":{"selected_language":"en","custom_words":["Omarchy"]}})"));
        QVERIFY(write(defDir.filePath("dictation"), "omarchandy\n"));

        Backend backend(handyDir.path(), cfgDir.path(), runDir.path(), defDir.path(), false);
        QCOMPARE(backend.selectedLanguage(), QString("en"));
        QVERIFY(backend.omarchyDefaultActive());
        QCOMPARE(backend.customWords(), QStringList{"Omarchy"});

        backend.setSelectedLanguage("es");
        backend.addCustomWord("Omarchandy");
        backend.selectComputeTarget("gpu", "[\"vulkan\",\"id\",\"0000:01:00.0\"]");
        backend.setOverlayPosition("top");
        backend.setPasteMode("clipboard");

        // Reload into a fresh instance to verify atomic persistence and headless invariants.
        Backend reloaded(handyDir.path(), cfgDir.path(), runDir.path(), defDir.path(), false);
        QCOMPARE(reloaded.selectedLanguage(), QString("es"));
        QCOMPARE(reloaded.customWords(), QStringList({"Omarchy", "Omarchandy"}));
        QCOMPARE(reloaded.computeAccelerator(), QString("gpu"));
        QCOMPARE(reloaded.computeDevice(), QString("[\"vulkan\",\"id\",\"0000:01:00.0\"]"));
        QCOMPARE(reloaded.overlayPosition(), QString("top"));
        QCOMPARE(reloaded.pasteMode(), QString("clipboard"));

        // Verify Handy headless invariants and GPU device key were persisted.
        const QJsonObject root = readCatalog(handyDir.filePath("settings_store.json"));
        const QJsonObject s = root.value("settings").toObject();
        QCOMPARE(s.value("overlay_style").toString(), QString("none"));
        QCOMPARE(s.value("show_tray_icon").toBool(true), false);
        QCOMPARE(s.value("paste_method").toString(), QString("external_script"));
        QCOMPARE(s.value("transcribe_accelerator").toString(), QString("gpu"));
        QCOMPARE(s.value("transcribe_gpu_device").toString(), QString("[\"vulkan\",\"id\",\"0000:01:00.0\"]"));
    }

    void recommendationsAdaptToLanguageAndHardware() {
        QTemporaryDir handyDir, cfgDir, runDir, defDir;
        Backend backend(handyDir.path(), cfgDir.path(), runDir.path(), defDir.path(), false);

        QVariantMap gpu;
        gpu["index"] = 0;
        gpu["kind"] = "vulkan";
        gpu["name"] = "Discrete Vulkan GPU";
        gpu["vram"] = "8192MB";
        gpu["key"] = "[\"vulkan\",\"id\",\"0000:01:00.0\"]";
        backend.setComputeDevicesForTest({gpu});

        QVariantMap enOnly;
        enOnly["id"] = "parakeet-en";
        enOnly["name"] = "Parakeet EN";
        enOnly["filename"] = "parakeet-en.gguf";
        enOnly["sizeMb"] = 697;
        enOnly["accuracy"] = 0.77;
        enOnly["speed"] = 0.96;
        enOnly["languages"] = QStringList{"en"};
        enOnly["supportsSpanish"] = false;

        QVariantMap esHeavy;
        esHeavy["id"] = "cohere-2";
        esHeavy["name"] = "Cohere 2";
        esHeavy["filename"] = "cohere-2.gguf";
        esHeavy["sizeMb"] = 2243;
        esHeavy["accuracy"] = 0.80;
        esHeavy["speed"] = 0.69;
        esHeavy["languages"] = QStringList{"en", "es", "fr", "de"};
        esHeavy["supportsSpanish"] = true;

        QVariantMap esFast;
        esFast["id"] = "canary-flash";
        esFast["name"] = "Canary Flash";
        esFast["filename"] = "canary-flash.gguf";
        esFast["sizeMb"] = 208;
        esFast["accuracy"] = 0.67;
        esFast["speed"] = 0.98;
        esFast["languages"] = QStringList{"en", "es", "fr", "de"};
        esFast["supportsSpanish"] = true;

        backend.setModelsForTest({enOnly, esHeavy, esFast});
        backend.setSelectedLanguage("es");

        // On GPU + Spanish: English-only model is excluded; high-accuracy Cohere 2 fits GPU.
        QCOMPARE(backend.activeHardwareKind(), QString("gpu_high"));
        bool enRecommended = false;
        bool enSupportsSel = false;
        bool heavyRecommended = false;
        bool heavySupportsSel = false;
        for (const QVariant &v : backend.models()) {
            const QVariantMap m = v.toMap();
            if (m["id"] == "parakeet-en") {
                enRecommended = m["recommendedForUser"].toBool();
                enSupportsSel = m["supportsSelectedLanguage"].toBool();
            }
            if (m["id"] == "cohere-2") {
                heavyRecommended = m["recommendedForUser"].toBool();
                heavySupportsSel = m["supportsSelectedLanguage"].toBool();
            }
        }
        QVERIFY(!enRecommended);
        QVERIFY(!enSupportsSel);
        QVERIFY(heavyRecommended);
        QVERIFY(heavySupportsSel);

        // Switching selected language to English flips supportsSelectedLanguage dynamically.
        backend.setSelectedLanguage("en");
        for (const QVariant &v : backend.models()) {
            const QVariantMap m = v.toMap();
            if (m["id"] == "parakeet-en")
                enSupportsSel = m["supportsSelectedLanguage"].toBool();
        }
        QVERIFY(enSupportsSel);
        backend.setSelectedLanguage("es");

        // Switching to CPU drops heavy 2.2 GB model and promotes fast 208 MB model.
        backend.selectComputeTarget("cpu", "");
        QCOMPARE(backend.activeHardwareKind(), QString("cpu"));
        bool heavyOnCpu = false;
        QString fastBadge;
        for (const QVariant &v : backend.models()) {
            const QVariantMap m = v.toMap();
            if (m["id"] == "cohere-2") heavyOnCpu = m["recommendedForUser"].toBool();
            if (m["id"] == "canary-flash") fastBadge = m["recommendBadge"].toString();
        }
        QVERIFY(!heavyOnCpu);
        QCOMPARE(fastBadge, QString("best"));
    }

    void backendReadsAndDeletesHistoryFromSqlite() {
        QTemporaryDir handyDir, cfgDir, runDir, defDir;
        const QString dbPath = handyDir.filePath("history.db");
        {
            QSqlDatabase db = QSqlDatabase::addDatabase("QSQLITE", "test_seed_hist");
            db.setDatabaseName(dbPath);
            QVERIFY(db.open());
            QSqlQuery q(db);
            QVERIFY(q.exec("CREATE TABLE transcription_history ("
                           "id INTEGER PRIMARY KEY AUTOINCREMENT, file_name TEXT, timestamp INTEGER, "
                           "saved BOOLEAN, title TEXT, transcription_text TEXT, post_processed_text TEXT, "
                           "language TEXT)"));
            QVERIFY(q.exec("INSERT INTO transcription_history "
                           "(file_name, timestamp, saved, title, transcription_text, language) "
                           "VALUES ('clip1.wav', 1765660000, 1, 'Note', 'Hola Omarchandy', 'es')"));
            db.close();
        }
        QSqlDatabase::removeDatabase("test_seed_hist");

        Backend backend(handyDir.path(), cfgDir.path(), runDir.path(), defDir.path(), false);
        QCOMPARE(backend.historyEntries().size(), 1);
        QCOMPARE(backend.historyEntries().first().toMap().value("text").toString(), QString("Hola Omarchandy"));

        backend.deleteHistoryEntry(1, "clip1.wav");
        QCOMPARE(backend.historyEntries().size(), 0);
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void windowLoadsAndAnswersTheKeyboard() {
        QTemporaryDir dir, handyDir, cfgDir, runDir, defDir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(handyDir.path(), cfgDir.path(), runDir.path(), defDir.path(), false);

        QVariantMap sampleModel;
        sampleModel["id"] = "canary-180m-flash";
        sampleModel["name"] = "Canary 180M Flash";
        sampleModel["description"] = "Tiny, fast multilingual model";
        sampleModel["filename"] = "canary-180m-flash-Q8_0.gguf";
        sampleModel["sizeMb"] = 208;
        sampleModel["isDownloaded"] = true;
        sampleModel["isRecommended"] = true;
        sampleModel["accuracy"] = 0.67;
        sampleModel["speed"] = 0.98;
        sampleModel["supportsStreaming"] = false;
        sampleModel["supportsSpanish"] = true;
        backend.setModelsForTest({sampleModel});
        backend.selectModel("canary-180m-flash");

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        // Verify sidebar active model label reflects selected model.
        auto *activeModel = item(window->contentItem(), "activeModelLabel");
        QVERIFY(activeModel);
        QCOMPARE(activeModel->property("text").toString(), QString("Canary 180M Flash"));

        // Verify highlighted primary button uses theme.accentForeground.
        auto *button = item(window->contentItem(), "dictateButton");
        QVERIFY(button);
        QCOMPARE(button->property("contentItem").value<QQuickItem *>()->property("color").value<QColor>(),
                 theme.accentForeground());

        // Switch sections with number shortcuts 1..5.
        auto *pages = item(window->contentItem(), "pages");
        QVERIFY(pages);
        QTest::keyClick(window, '2');
        QCOMPARE(pages->property("currentIndex").toInt(), 1);
        QTest::keyClick(window, '5');
        QCOMPARE(pages->property("currentIndex").toInt(), 4);
        QTest::keyClick(window, '1');
        QCOMPARE(pages->property("currentIndex").toInt(), 0);

        // Help overlay opens on ? and closes on Escape.
        auto *help = window->findChild<QObject *>("help");
        QVERIFY(help);
        QTest::keyClick(window, '?');
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(OmarchandyTests)
#include "omarchandy_tests.moc"
