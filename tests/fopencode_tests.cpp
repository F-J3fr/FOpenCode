#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QtTest>

#include "chat.h"
#include "theme.h"
#include "translator.h"

class FOpenCodeTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase()
    {
        // Keep the tests away from the real app's remembered model.
        QCoreApplication::setOrganizationName("fopencode-tests");
    }

    void streamsThinkingThenContent()
    {
        Chat chat(QUrl("http://127.0.0.1:1"));
        chat.beginTurn("hello");
        QCOMPARE(chat.rowCount(), 2);
        QVERIFY(chat.contextEstimated());

        // A line split across two network reads is put back together.
        chat.ingest(R"({"message":{"role":"assistant","content":"","thinking":"Hm"},"done":false})" "\n"
                    R"({"message":{"role":"assistant","content":"","thin)");
        chat.ingest(R"(king":"m."},"done":false})" "\n");
        QCOMPARE(chat.phase(), QString("thinking"));
        chat.ingest(R"({"message":{"role":"assistant","content":"Hi"},"done":false})" "\n"
                    R"({"message":{"role":"assistant","content":" there"},"done":false})" "\n");
        QCOMPARE(chat.phase(), QString("writing"));
        QCOMPARE(chat.replyTokens(), 4);

        const QModelIndex reply = chat.index(1);
        QCOMPARE(chat.data(reply, Chat::ThinkingRole).toString(), QString("Hmm."));
        QCOMPARE(chat.data(reply, Chat::ThinkingTokensRole).toInt(), 2);
        QCOMPARE(chat.data(reply, Chat::ContentRole).toString(), QString("Hi there"));
        QVERIFY(chat.data(reply, Chat::StreamingRole).toBool());

        chat.ingest(R"({"message":{"role":"assistant","content":""},"done":true,"done_reason":"stop",)"
                    R"("prompt_eval_count":20,"eval_count":5,"eval_duration":500000000})" "\n");
        chat.finishTurn();
        QCOMPARE(chat.replyTokens(), 5);
        QCOMPARE(chat.contextUsed(), 25);
        QVERIFY(!chat.contextEstimated());
        QCOMPARE(chat.tokensPerSecond(), 10.0);
        QVERIFY(!chat.data(reply, Chat::StreamingRole).toBool());
        QVERIFY(chat.error().isEmpty());
        QVERIFY(chat.phase().isEmpty());
    }

    void reportsAFullContext()
    {
        Chat chat(QUrl("http://127.0.0.1:1"));
        chat.beginTurn("write code");
        chat.ingest(R"({"message":{"role":"assistant","content":"","thinking":"x"},"done":true,)"
                    R"("done_reason":"length","prompt_eval_count":30,"eval_count":4066})" "\n");
        chat.finishTurn();
        QVERIFY(chat.error().contains("context is full"));
        QCOMPARE(chat.contextUsed(), 4096);
    }

    void reportsServerErrors()
    {
        Chat chat(QUrl("http://127.0.0.1:1"));
        chat.beginTurn("hi");
        chat.ingest(R"({"error":"model not found"})" "\n");
        QCOMPARE(chat.error(), QString("model not found"));
    }

    void clearStartsOver()
    {
        Chat chat(QUrl("http://127.0.0.1:1"));
        chat.beginTurn("hi");
        chat.finishTurn();
        chat.clear();
        QCOMPARE(chat.rowCount(), 0);
        QCOMPARE(chat.contextUsed(), 0);
    }

    void savesOnlyWhenAsked()
    {
        QTemporaryDir dir;
        Chat chat(QUrl("http://127.0.0.1:1"), dir.path());
        QVERIFY(!chat.unsaved());
        replyTo(chat, "How do I reverse a list?", "Use reversed().");
        QVERIFY(chat.unsaved());
        QVERIFY(chat.history().isEmpty());

        QVERIFY(chat.save());
        QVERIFY(chat.saved());
        QVERIFY(!chat.unsaved());
        const QVariantList history = chat.history();
        QCOMPARE(history.size(), 1);
        QCOMPARE(history.first().toMap().value("title").toString(), QString("How do I reverse a list?"));
    }

    void savedChatsKeepSavingAndReopen()
    {
        QTemporaryDir dir;
        Chat chat(QUrl("http://127.0.0.1:1"), dir.path());
        replyTo(chat, "first", "one");
        QVERIFY(chat.save());
        const QString id = chat.chatId();
        replyTo(chat, "second", "two");

        Chat other(QUrl("http://127.0.0.1:1"), dir.path());
        QVERIFY(other.open(id));
        QCOMPARE(other.rowCount(), 4);
        QCOMPARE(other.data(other.index(3), Chat::ContentRole).toString(), QString("two"));
        QCOMPARE(other.data(other.index(1), Chat::ThinkingRole).toString(), QString("hm"));
        QVERIFY(other.saved());
    }

    void deletingTheOpenChatLeavesItOnScreen()
    {
        QTemporaryDir dir;
        Chat chat(QUrl("http://127.0.0.1:1"), dir.path());
        replyTo(chat, "hi", "hello");
        QVERIFY(chat.save());
        QVERIFY(chat.remove(chat.chatId()));
        QVERIFY(chat.history().isEmpty());
        QVERIFY(!chat.saved());
        QVERIFY(chat.unsaved());
        QCOMPARE(chat.rowCount(), 2);
    }

    void transferStartsFromASummary()
    {
        QTemporaryDir dir;
        Chat chat(QUrl("http://127.0.0.1:1"), dir.path());
        replyTo(chat, "Build a parser", "Here is a parser.");
        QSignalSpy prepared(&chat, &Chat::transferPrepared);

        chat.beginSummary();
        QCOMPARE(chat.phase(), QString("summarizing"));
        chat.ingest(R"({"message":{"role":"assistant","content":"Goal: a parser."},"done":false})" "\n"
                    R"({"message":{"role":"assistant","content":""},"done":true,"done_reason":"stop","eval_count":6})" "\n");
        // The summary is written out of sight; the chat itself is unchanged.
        QCOMPARE(chat.rowCount(), 2);
        chat.finishTurn();
        QCOMPARE(prepared.count(), 1);
        QVERIFY(chat.transferReady());

        chat.applyTransfer();
        QCOMPARE(chat.rowCount(), 1);
        QCOMPARE(chat.data(chat.index(0), Chat::RoleRole).toString(), QString("system"));
        QCOMPARE(chat.data(chat.index(0), Chat::ContentRole).toString(), QString("Goal: a parser."));
        QVERIFY(!chat.unsaved());
        QVERIFY(!chat.saved());
        QVERIFY(chat.contextUsed() < 100);

        replyTo(chat, "Add tests", "Done.");
        QVERIFY(chat.save());
        QCOMPARE(chat.history().first().toMap().value("title").toString(), QString("Continued: Build a parser"));
    }

    void transferThatDoesNotFitIsReported()
    {
        QTemporaryDir dir;
        Chat chat(QUrl("http://127.0.0.1:1"), dir.path());
        replyTo(chat, "hi", "hello");
        QSignalSpy prepared(&chat, &Chat::transferPrepared);
        chat.beginSummary();
        chat.ingest(R"({"message":{"content":"partial"},"done":true,"done_reason":"length","eval_count":9})" "\n");
        chat.finishTurn();
        QCOMPARE(prepared.count(), 0);
        QVERIFY(!chat.transferReady());
        QVERIFY(chat.error().contains("didn't fit"));
        QCOMPARE(chat.rowCount(), 2);
    }

    void themeFallsBack()
    {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QString("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QString("black"));
    }

    void themeReadsAccent()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        QFile colors(dir.path() + "/theme/colors.toml");
        QVERIFY(colors.open(QIODevice::WriteOnly));
        colors.write("accent = \"#112233\"\n");
        colors.close();

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QString("#112233"));
        QCOMPARE(theme.accentForeground(), QString("white"));
    }

    void themeFollowsHyprlandRounding()
    {
        QTemporaryDir dir;
        const QString response = dir.filePath("response.json"), command = dir.filePath("hyprctl");
        auto write = [](const QString &path, const QByteArray &data) {
            QFile file(path);
            return file.open(QIODevice::WriteOnly) && file.write(data) == data.size();
        };
        QVERIFY(write(command, "#!/bin/sh\ncat '" + response.toUtf8() + "'\n"));
        QVERIFY(QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        QVERIFY(write(response, "{\"int\":0}"));

        Theme theme(dir.path(), nullptr, command);
        QCOMPARE(theme.radius(), 0);
        QVERIFY(write(response, "{\"int\":6}"));
        QTRY_COMPARE(theme.radius(), 6);
    }

    void translatorFallsBackToEnglish()
    {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile()
    {
        QTemporaryDir dir;
        write(dir.path() + "/language", "pt-BR\n");
        write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})");
        write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})");

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorPicksPluralForms()
    {
        QTemporaryDir dir;
        write(dir.path() + "/language", "ru\n");
        write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"}})");
        write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})");

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        QCOMPARE(Translator::pluralCategory("ar", 11), QString("many"));
        QCOMPARE(Translator::pluralCategory("ja", 1), QString("other"));
    }

private:
    static void replyTo(Chat &chat, const QString &question, const QString &answer)
    {
        chat.beginTurn(question);
        const QJsonObject thinking{{"message", QJsonObject{{"thinking", "hm"}}}, {"done", false}};
        const QJsonObject done{{"message", QJsonObject{{"content", answer}}}, {"done", true},
                               {"done_reason", "stop"}, {"prompt_eval_count", 10}, {"eval_count", 2}};
        chat.ingest(QJsonDocument(thinking).toJson(QJsonDocument::Compact) + "\n"
                    + QJsonDocument(done).toJson(QJsonDocument::Compact) + "\n");
        chat.finishTurn();
    }

    static void write(const QString &path, const QByteArray &contents)
    {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(contents);
    }
};

QTEST_MAIN(FOpenCodeTests)
#include "fopencode_tests.moc"
