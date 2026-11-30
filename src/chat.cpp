#include "chat.h"

#include <QClipboard>
#include <QDateTime>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSaveFile>
#include <QStandardPaths>

namespace {

const char *summaryRequest =
    "Write a handover summary of this conversation so it can continue in a fresh chat that has no other "
    "context. Cover: the goal, the key decisions and constraints, the current state of any code (include "
    "the latest complete version of code still being worked on, in fenced code blocks), and what was about "
    "to happen next. Be concise. No greeting and no remarks about the summary itself.";

const char *carryOverPreface = "Summary of the previous conversation, to continue from:\n\n";

} // namespace

Chat::Chat(const QUrl &server, const QString &chatDirectory, QObject *parent)
    : QAbstractListModel(parent), m_server(server),
      m_directory(!chatDirectory.isEmpty() ? chatDirectory
                  : QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/fopencode/chats") {
    m_model = m_settings.value("model").toString();
    m_think = m_settings.value("think", true).toBool();
    m_flushTimer.setSingleShot(true);
    m_flushTimer.setInterval(100);
    connect(&m_flushTimer, &QTimer::timeout, this, &Chat::flush);
}

int Chat::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : m_messages.size(); }

QVariant Chat::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() >= m_messages.size())
        return {};
    const Message &m = m_messages.at(index.row());
    switch (role) {
    case RoleRole: return m.role;
    case ContentRole: return m.role == "system" ? m.content.mid(QString(carryOverPreface).size()) : m.content;
    case ThinkingRole: return m.thinking;
    case ThinkingTokensRole: return m.thinkingTokens;
    case StreamingRole: return m.streaming;
    }
    return {};
}

QHash<int, QByteArray> Chat::roleNames() const {
    return {{RoleRole, "author"}, {ContentRole, "content"}, {ThinkingRole, "thinking"},
            {ThinkingTokensRole, "thinkingTokens"}, {StreamingRole, "streaming"}};
}

void Chat::setModel(const QString &model) {
    if (model == m_model)
        return;
    m_model = model;
    m_settings.setValue("model", model);
    m_contextSize = 0;
    emit modelChanged();
    emit statsChanged();
    if (!m_models.isEmpty())
        preload();
}

void Chat::setThink(bool think) {
    if (think == m_think)
        return;
    m_think = think;
    m_settings.setValue("think", think);
    emit thinkChanged();
}

void Chat::setPhase(const QString &phase) {
    if (phase == m_phase)
        return;
    m_phase = phase;
    emit stateChanged();
}

void Chat::setError(const QString &error) {
    m_error = error;
    emit stateChanged();
}

void Chat::refreshModels() {
    auto *reply = m_network.get(QNetworkRequest(m_server.resolved(QUrl("/api/tags"))));
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            setError(tr("Can't reach Ollama at %1. Is the ollama service running?").arg(m_server.authority()));
            return;
        }
        QStringList names;
        for (const auto &entry : QJsonDocument::fromJson(reply->readAll()).object().value("models").toArray())
            names << entry.toObject().value("name").toString();
        m_models = names;
        emit modelsChanged();
        if (names.isEmpty())
            setError(tr("Ollama has no models. Pull one with: ollama pull <model>"));
        else if (!m_error.isEmpty() && !busy())
            setError({});
        if (!names.contains(m_model) && !names.isEmpty())
            setModel(names.first());
        else
            preload();
    });
}

// The context window is whatever the server loaded the model with, which
// only /api/ps reports. Before the model is loaded the size is unknown.
void Chat::refreshContextSize() {
    auto *reply = m_network.get(QNetworkRequest(m_server.resolved(QUrl("/api/ps"))));
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        reply->deleteLater();
        for (const auto &entry : QJsonDocument::fromJson(reply->readAll()).object().value("models").toArray()) {
            const QJsonObject o = entry.toObject();
            if (o.value("name").toString() == m_model && o.value("context_length").toInt() > 0) {
                m_contextSize = o.value("context_length").toInt();
                emit statsChanged();
            }
        }
    });
}

// A generate request with no prompt loads the model and nothing else.
// keep_alive -1 keeps it loaded until told otherwise, so a reply never waits
// for the model to come back from disk after a pause.
void Chat::preload() {
    if (m_model.isEmpty())
        return;
    if (!m_loadedModel.isEmpty() && m_loadedModel != m_model)
        release();
    if (m_preload)
        m_preload->abort();

    QNetworkRequest request(m_server.resolved(QUrl("/api/generate")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    request.setTransferTimeout(0);
    const QJsonObject body{{"model", m_model}, {"keep_alive", -1}};
    m_preload = m_network.post(request, QJsonDocument(body).toJson(QJsonDocument::Compact));
    const QString model = m_model;
    emit stateChanged();
    connect(m_preload, &QNetworkReply::finished, this, [this, reply = m_preload.data(), model] {
        reply->deleteLater();
        if (m_preload == reply)
            m_preload = nullptr;
        if (reply->error() == QNetworkReply::NoError) {
            m_loadedModel = model;
            refreshContextSize();
        } else if (reply->error() != QNetworkReply::OperationCanceledError) {
            const QString message = QJsonDocument::fromJson(reply->readAll()).object().value("error").toString();
            setError(tr("Couldn't load %1: %2").arg(model, message.isEmpty() ? reply->errorString() : message));
        }
        emit stateChanged();
    });
}

// Gives the model back to Ollama's default idle timeout (five minutes)
// rather than unloading it at once, so reopening the window soon after is
// still quick. Waits briefly, because it runs as the app quits.
void Chat::release() {
    if (m_loadedModel.isEmpty())
        return;
    QNetworkRequest request(m_server.resolved(QUrl("/api/generate")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    request.setTransferTimeout(2000);
    const QJsonObject body{{"model", m_loadedModel}, {"keep_alive", "5m"}};
    QNetworkReply *reply = m_network.post(request, QJsonDocument(body).toJson(QJsonDocument::Compact));
    QEventLoop loop;
    connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    loop.exec();
    reply->deleteLater();
    m_loadedModel.clear();
}

bool Chat::unsaved() const {
    // A saved chat saves itself after every reply, and stopping a reply
    // finishes it, so only a chat that was never saved can be lost.
    if (!m_id.isEmpty())
        return false;
    for (const auto &m : m_messages)
        if (m.role == "user")
            return true;
    return false;
}

void Chat::beginTurn(const QString &text) {
    setError({});
    beginInsertRows({}, m_messages.size(), m_messages.size() + 1);
    m_messages.append({"user", text, {}, 0, false});
    m_messages.append({"assistant", {}, {}, 0, true});
    endInsertRows();

    // The exact prompt size only arrives with the last chunk, so until then
    // the counter guesses: the previous total plus about four characters a
    // token for the new message.
    m_promptBase = m_contextUsed + text.size() / 4 + 8;
    m_replyTokens = 0;
    m_tokensPerSecond = 0;
    m_contextUsed = m_promptBase;
    m_contextEstimated = true;
    m_pending.clear();
    m_clock.invalidate();
    setPhase("waiting");
    emit savedChanged();
    emit statsChanged();
}

void Chat::post(const QJsonArray &messages, bool think) {
    QNetworkRequest request(m_server.resolved(QUrl("/api/chat")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    request.setTransferTimeout(0);
    const QJsonObject body{{"model", m_model}, {"messages", messages}, {"stream", true},
                           {"think", think}, {"keep_alive", -1}};
    m_reply = m_network.post(request, QJsonDocument(body).toJson(QJsonDocument::Compact));
    emit stateChanged();

    connect(m_reply, &QNetworkReply::readyRead, this, [this] { if (m_reply) ingest(m_reply->readAll()); });
    connect(m_reply, &QNetworkReply::finished, this, [this] {
        QNetworkReply *reply = m_reply;
        if (!reply)
            return;
        ingest(reply->readAll());
        if (reply->error() == QNetworkReply::ConnectionRefusedError || reply->error() == QNetworkReply::HostNotFoundError)
            setError(tr("Can't reach Ollama at %1. Is the ollama service running?").arg(m_server.authority()));
        else if (reply->error() != QNetworkReply::NoError && reply->error() != QNetworkReply::OperationCanceledError)
            setError(tr("Ollama stopped the reply: %1").arg(reply->errorString()));
        m_reply = nullptr;
        reply->deleteLater();
        finishTurn();
    });
}

void Chat::send(const QString &text) {
    const QString trimmed = text.trimmed();
    if (trimmed.isEmpty() || busy() || m_model.isEmpty())
        return;
    m_summary.clear();
    beginTurn(trimmed);

    // Earlier replies go back without their thinking, as the model's chat
    // template expects; the thinking would only fill the context.
    QJsonArray history;
    for (int i = 0; i < m_messages.size() - 1; ++i)
        history.append(QJsonObject{{"role", m_messages[i].role}, {"content", m_messages[i].content}});
    post(history, m_think);
}

void Chat::beginSummary() {
    setError({});
    m_summarizing = true;
    m_summary.clear();
    m_replyTokens = 0;
    m_tokensPerSecond = 0;
    m_pending.clear();
    m_clock.invalidate();
    setPhase("summarizing");
    emit statsChanged();
}

void Chat::prepareTransfer() {
    if (busy() || m_model.isEmpty() || m_messages.isEmpty())
        return;
    beginSummary();
    QJsonArray history;
    for (const auto &m : m_messages)
        if (!m.content.isEmpty())
            history.append(QJsonObject{{"role", m.role}, {"content", m.content}});
    history.append(QJsonObject{{"role", "user"}, {"content", summaryRequest}});
    // Thinking off: a summary needs no reasoning, and it has to fit in what
    // is left of a nearly full context.
    post(history, false);
}

void Chat::applyTransfer() {
    if (m_summary.isEmpty())
        return;
    const QString summary = m_summary.trimmed();
    const QString previous = title();
    const int summaryTokens = m_replyTokens;
    clear();
    m_title = tr("Continued: %1").arg(previous);
    beginInsertRows({}, 0, 0);
    m_messages.append({"system", QString(carryOverPreface) + summary, {}, 0, false});
    endInsertRows();
    m_contextUsed = summaryTokens + 40;
    m_contextEstimated = true;
    emit statsChanged();
    emit savedChanged();
}

void Chat::cancelTransfer() {
    if (m_summarizing)
        stop();
    m_summary.clear();
    emit stateChanged();
}

void Chat::ingest(const QByteArray &bytes) {
    m_pending += bytes;
    int newline;
    while ((newline = m_pending.indexOf('\n')) >= 0) {
        const QByteArray line = m_pending.left(newline).trimmed();
        m_pending.remove(0, newline + 1);
        if (!line.isEmpty())
            handleLine(line);
    }
}

void Chat::handleLine(const QByteArray &line) {
    const QJsonObject o = QJsonDocument::fromJson(line).object();
    if (o.contains("error")) {
        setError(o.value("error").toString());
        return;
    }
    const QJsonObject message = o.value("message").toObject();
    const QString thinking = message.value("thinking").toString();
    const QString content = message.value("content").toString();

    if (!thinking.isEmpty() || !content.isEmpty()) {
        if (!m_clock.isValid())
            m_clock.start();
        // Ollama streams one token per chunk, so chunks count tokens until
        // the final chunk gives the exact figure.
        ++m_replyTokens;
        if (m_clock.elapsed() > 500)
            m_tokensPerSecond = m_replyTokens * 1000.0 / m_clock.elapsed();
    }

    // A handover summary is collected out of sight; the chat stays as it is
    // until the user moves to the new one.
    if (m_summarizing) {
        m_summary += content;
        if (o.value("done").toBool()) {
            if (o.value("eval_count").toInt() > 0)
                m_replyTokens = o.value("eval_count").toInt();
            if (o.value("done_reason").toString() == "length") {
                m_summary.clear();
                setError(tr("The summary didn't fit in the context. Delete some of the chat or start a new one."));
            }
        }
        if (!m_flushTimer.isActive())
            m_flushTimer.start();
        return;
    }

    if (m_messages.isEmpty() || !m_messages.last().streaming)
        return;
    Message &m = m_messages.last();
    if (!thinking.isEmpty() || !content.isEmpty())
        m_contextUsed = m_promptBase + m_replyTokens;
    if (!thinking.isEmpty()) {
        m.thinking += thinking;
        ++m.thinkingTokens;
        setPhase("thinking");
    }
    if (!content.isEmpty()) {
        m.content += content;
        setPhase("writing");
    }

    if (o.value("done").toBool()) {
        const int prompt = o.value("prompt_eval_count").toInt();
        const int generated = o.value("eval_count").toInt();
        const double seconds = o.value("eval_duration").toDouble() / 1e9;
        if (generated > 0) {
            m_replyTokens = generated;
            if (seconds > 0)
                m_tokensPerSecond = generated / seconds;
        }
        if (prompt > 0) {
            m_contextUsed = prompt + m_replyTokens;
            m_contextEstimated = false;
        }
        if (o.value("done_reason").toString() == "length")
            setError(tr("The context is full, so the reply was cut off. Use Transfer to carry on in a new chat."));
    }

    m_dirty = true;
    if (!m_flushTimer.isActive())
        m_flushTimer.start();
}

void Chat::flush() {
    if (m_dirty && !m_messages.isEmpty()) {
        const QModelIndex last = index(m_messages.size() - 1);
        emit dataChanged(last, last, {ContentRole, ThinkingRole, ThinkingTokensRole, StreamingRole});
    }
    m_dirty = false;
    emit statsChanged();
}

void Chat::finishTurn() {
    if (!m_messages.isEmpty() && m_messages.last().streaming) {
        m_messages.last().streaming = false;
        m_dirty = true;
    }
    m_flushTimer.stop();
    flush();
    const bool summarized = m_summarizing;
    m_summarizing = false;
    if (summarized && m_summary.trimmed().isEmpty())
        m_summary.clear();
    setPhase({});
    emit stateChanged();
    if (summarized && !m_summary.isEmpty())
        emit transferPrepared();
    if (m_contextSize == 0)
        refreshContextSize();
    // A saved chat stays saved: each finished reply is written straight away.
    if (!summarized && saved())
        save();
}

void Chat::stop() {
    // Closing the connection is how Ollama is told to stop generating.
    if (m_reply)
        m_reply->abort();
}

void Chat::clear() {
    stop();
    beginResetModel();
    m_messages.clear();
    endResetModel();
    m_id.clear();
    m_title.clear();
    m_created.clear();
    m_summary.clear();
    m_replyTokens = 0;
    m_tokensPerSecond = 0;
    m_contextUsed = 0;
    m_contextEstimated = false;
    setError({});
    emit statsChanged();
    emit savedChanged();
}

void Chat::copy(const QString &text) const {
    QGuiApplication::clipboard()->setText(text);
}

QString Chat::title() const {
    if (!m_title.isEmpty())
        return m_title;
    for (const auto &m : m_messages)
        if (m.role == "user") {
            QString line = m.content.section('\n', 0, 0).simplified();
            return line.size() > 60 ? line.left(59) + "…" : line;
        }
    return tr("Untitled chat");
}

QString Chat::pathFor(const QString &id) const { return m_directory + "/" + id + ".json"; }

// Written beside the target and renamed over it, so a crash mid-save never
// leaves a half-written chat.
bool Chat::save() {
    if (m_messages.isEmpty())
        return false;
    if (!QDir().mkpath(m_directory)) {
        setError(tr("Couldn't create %1").arg(m_directory));
        return false;
    }
    const QString now = QDateTime::currentDateTime().toString(Qt::ISODate);
    const bool first = m_id.isEmpty();
    if (first) {
        m_id = QDateTime::currentDateTime().toString("yyyyMMdd-HHmmss-zzz");
        m_created = now;
    }
    QJsonArray messages;
    for (const auto &m : m_messages) {
        QJsonObject o{{"role", m.role}, {"content", m.content}};
        if (!m.thinking.isEmpty()) {
            o.insert("thinking", m.thinking);
            o.insert("thinkingTokens", m.thinkingTokens);
        }
        messages.append(o);
    }
    const QJsonObject document{{"title", title()}, {"model", m_model}, {"created", m_created}, {"updated", now},
                               {"contextUsed", m_contextUsed}, {"messages", messages}};
    QSaveFile file(pathFor(m_id));
    if (!file.open(QIODevice::WriteOnly) || file.write(QJsonDocument(document).toJson()) < 0 || !file.commit()) {
        setError(tr("Couldn't save the chat: %1").arg(file.errorString()));
        if (first)
            m_id.clear();
        return false;
    }
    emit savedChanged();
    emit historyChanged();
    return true;
}

bool Chat::open(const QString &id) {
    QFile file(pathFor(id));
    if (busy() || !file.open(QIODevice::ReadOnly)) {
        setError(tr("Couldn't open that chat."));
        return false;
    }
    const QJsonObject document = QJsonDocument::fromJson(file.readAll()).object();
    clear();
    beginResetModel();
    for (const auto &value : document.value("messages").toArray()) {
        const QJsonObject o = value.toObject();
        m_messages.append({o.value("role").toString(), o.value("content").toString(), o.value("thinking").toString(),
                           o.value("thinkingTokens").toInt(), false});
    }
    endResetModel();
    m_id = id;
    // Only a carried-over chat keeps a title of its own; others are named
    // after their first message.
    if (!m_messages.isEmpty() && m_messages.first().role == "system")
        m_title = document.value("title").toString();
    m_created = document.value("created").toString();
    m_contextUsed = document.value("contextUsed").toInt();
    m_contextEstimated = true;
    const QString model = document.value("model").toString();
    if (!model.isEmpty() && (m_models.isEmpty() || m_models.contains(model)))
        setModel(model);
    emit statsChanged();
    emit savedChanged();
    return true;
}

bool Chat::remove(const QString &id) {
    if (!QFile::remove(pathFor(id)))
        return false;
    // Deleting the chat on screen leaves it open, just no longer saved.
    if (id == m_id) {
        m_id.clear();
        m_created.clear();
        emit savedChanged();
    }
    emit historyChanged();
    return true;
}

QVariantList Chat::history() const {
    QVariantList chats;
    QDir directory(m_directory);
    for (const auto &info : directory.entryInfoList({"*.json"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly) || file.size() > 64 * 1024 * 1024)
            continue;
        const QJsonObject o = QJsonDocument::fromJson(file.readAll()).object();
        chats.append(QVariantMap{{"id", info.completeBaseName()},
                                 {"title", o.value("title").toString().left(120)},
                                 {"model", o.value("model").toString()},
                                 {"updated", QDateTime::fromString(o.value("updated").toString(), Qt::ISODate)}});
    }
    std::sort(chats.begin(), chats.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("updated").toDateTime() > b.toMap().value("updated").toDateTime();
    });
    return chats;
}
