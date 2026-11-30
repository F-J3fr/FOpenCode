#include "chat.h"

#include <QClipboard>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>

Chat::Chat(const QUrl &server, QObject *parent) : QAbstractListModel(parent), m_server(server) {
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
    case ContentRole: return m.content;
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
    refreshContextSize();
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
            refreshContextSize();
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
    emit statsChanged();
}

void Chat::send(const QString &text) {
    const QString trimmed = text.trimmed();
    if (trimmed.isEmpty() || busy() || m_model.isEmpty())
        return;
    beginTurn(trimmed);

    // Earlier replies go back without their thinking, as the model's chat
    // template expects; the thinking would only fill the context.
    QJsonArray history;
    for (int i = 0; i < m_messages.size() - 1; ++i)
        history.append(QJsonObject{{"role", m_messages[i].role}, {"content", m_messages[i].content}});

    QNetworkRequest request(m_server.resolved(QUrl("/api/chat")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    request.setTransferTimeout(0);
    const QJsonObject body{{"model", m_model}, {"messages", history}, {"stream", true}, {"think", m_think}};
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
    if (m_messages.isEmpty() || !m_messages.last().streaming)
        return;
    Message &m = m_messages.last();
    const QJsonObject message = o.value("message").toObject();
    const QString thinking = message.value("thinking").toString();
    const QString content = message.value("content").toString();

    if (!thinking.isEmpty() || !content.isEmpty()) {
        if (!m_clock.isValid())
            m_clock.start();
        // Ollama streams one token per chunk, so chunks count tokens until
        // the final chunk gives the exact figure.
        ++m_replyTokens;
        m_contextUsed = m_promptBase + m_replyTokens;
        if (m_clock.elapsed() > 500)
            m_tokensPerSecond = m_replyTokens * 1000.0 / m_clock.elapsed();
    }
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
            setError(tr("The context is full, so the reply was cut off. Start a new chat with Ctrl+N."));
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
    setPhase({});
    emit stateChanged();
    if (m_contextSize == 0)
        refreshContextSize();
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
    m_replyTokens = 0;
    m_tokensPerSecond = 0;
    m_contextUsed = 0;
    m_contextEstimated = false;
    setError({});
    emit statsChanged();
}

void Chat::copy(const QString &text) const {
    QGuiApplication::clipboard()->setText(text);
}
