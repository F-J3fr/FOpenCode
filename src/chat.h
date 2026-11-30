#pragma once

#include <QAbstractListModel>
#include <QElapsedTimer>
#include <QNetworkAccessManager>
#include <QPointer>
#include <QSettings>
#include <QTimer>
#include <QUrl>
#include <QVariantList>

class QNetworkReply;

// One conversation with a local Ollama server, streamed from /api/chat.
// Rows are the messages; the counters describe the current or last reply.
// Chats are kept on disk only when the user saves them.
class Chat : public QAbstractListModel {
    Q_OBJECT
    Q_PROPERTY(QStringList models READ models NOTIFY modelsChanged)
    Q_PROPERTY(QString model READ model WRITE setModel NOTIFY modelChanged)
    Q_PROPERTY(bool think READ think WRITE setThink NOTIFY thinkChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY stateChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY stateChanged)
    Q_PROPERTY(QString phase READ phase NOTIFY stateChanged)
    Q_PROPERTY(QString error READ error NOTIFY stateChanged)
    Q_PROPERTY(int replyTokens READ replyTokens NOTIFY statsChanged)
    Q_PROPERTY(double tokensPerSecond READ tokensPerSecond NOTIFY statsChanged)
    Q_PROPERTY(int contextUsed READ contextUsed NOTIFY statsChanged)
    Q_PROPERTY(int contextSize READ contextSize NOTIFY statsChanged)
    Q_PROPERTY(bool contextEstimated READ contextEstimated NOTIFY statsChanged)
    Q_PROPERTY(bool saved READ saved NOTIFY savedChanged)
    Q_PROPERTY(bool unsaved READ unsaved NOTIFY savedChanged)
    Q_PROPERTY(QString chatId READ chatId NOTIFY savedChanged)
    Q_PROPERTY(QVariantList history READ history NOTIFY historyChanged)
    Q_PROPERTY(bool transferReady READ transferReady NOTIFY stateChanged)

public:
    enum Role { RoleRole = Qt::UserRole + 1, ContentRole, ThinkingRole, ThinkingTokensRole, StreamingRole };

    explicit Chat(const QUrl &server = QUrl("http://127.0.0.1:11434"), const QString &chatDirectory = {},
                  QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QStringList models() const { return m_models; }
    QString model() const { return m_model; }
    void setModel(const QString &model);
    bool think() const { return m_think; }
    void setThink(bool think);
    bool busy() const { return m_reply != nullptr; }
    bool loading() const { return m_preload != nullptr; }
    QString phase() const { return m_phase; }
    QString error() const { return m_error; }
    int replyTokens() const { return m_replyTokens; }
    double tokensPerSecond() const { return m_tokensPerSecond; }
    int contextUsed() const { return m_contextUsed; }
    int contextSize() const { return m_contextSize; }
    bool contextEstimated() const { return m_contextEstimated; }
    bool saved() const { return !m_id.isEmpty(); }
    bool unsaved() const;
    QString chatId() const { return m_id; }
    QVariantList history() const;
    bool transferReady() const { return !m_summary.isEmpty() && !busy(); }

    Q_INVOKABLE void send(const QString &text);
    Q_INVOKABLE void stop();
    Q_INVOKABLE void clear();
    Q_INVOKABLE void refreshModels();
    Q_INVOKABLE void copy(const QString &text) const;

    // Saving, reopening, and deleting chats.
    Q_INVOKABLE bool save();
    Q_INVOKABLE bool open(const QString &id);
    Q_INVOKABLE bool remove(const QString &id);

    // Handing a long chat over to a fresh one: the model summarizes the
    // conversation, then a new chat starts from that summary.
    Q_INVOKABLE void prepareTransfer();
    Q_INVOKABLE void applyTransfer();
    Q_INVOKABLE void cancelTransfer();

    // Pins the model in memory while the window is open, and hands it back
    // to Ollama's normal idle timeout when the window closes.
    void preload();
    void release();

    // The parts of a turn that need no network, public so tests can drive a
    // reply line by line.
    void beginTurn(const QString &text);
    void ingest(const QByteArray &bytes);
    void finishTurn();
    void beginSummary();

signals:
    void modelsChanged();
    void modelChanged();
    void thinkChanged();
    void stateChanged();
    void statsChanged();
    void savedChanged();
    void historyChanged();
    void transferPrepared();

private:
    struct Message {
        QString role, content, thinking;
        int thinkingTokens = 0;
        bool streaming = false;
    };

    void post(const QJsonArray &messages, bool think);
    void handleLine(const QByteArray &line);
    void flush();
    void setPhase(const QString &phase);
    void setError(const QString &error);
    void refreshContextSize();
    QString title() const;
    QString pathFor(const QString &id) const;

    QUrl m_server;
    QString m_directory;
    QNetworkAccessManager m_network;
    QPointer<QNetworkReply> m_reply, m_preload;
    QSettings m_settings;
    QList<Message> m_messages;
    QStringList m_models;
    QString m_model, m_loadedModel, m_phase, m_error;
    QByteArray m_pending;
    bool m_think = true;
    bool m_dirty = false;

    // The saved chat this is, if any.
    QString m_id, m_title, m_created;

    // A handover summary being written, or written and waiting to be used.
    bool m_summarizing = false;
    QString m_summary;

    int m_replyTokens = 0, m_contextUsed = 0, m_contextSize = 0, m_promptBase = 0;
    double m_tokensPerSecond = 0;
    bool m_contextEstimated = false;
    QElapsedTimer m_clock;

    // Tokens arrive one at a time; repainting the window for each would cost
    // CPU the model needs, so the view is told about them at most ten times a
    // second.
    QTimer m_flushTimer;
};
