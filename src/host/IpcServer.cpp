// SPDX-License-Identifier: MIT
#include "IpcServer.h"

#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QLocalSocket>
#include <unistd.h>

IpcServer::IpcServer(QObject *parent)
    : QObject(parent)
{
    connect(&m_server, &QLocalServer::newConnection, this, &IpcServer::onNewConnection);
}

IpcServer::~IpcServer()
{
    m_server.close();
}

QString IpcServer::socketPath()
{
    const QString runtimeDir = qEnvironmentVariable("XDG_RUNTIME_DIR").trimmed();
    if (!runtimeDir.isEmpty() && QDir::isAbsolutePath(runtimeDir)) {
        return runtimeDir + QStringLiteral("/reypanel.sock");
    }
    const QString fallback = QStringLiteral("/tmp/reypanel-%1").arg(static_cast<qulonglong>(::getuid()));
    QDir().mkpath(fallback);
    return fallback + QStringLiteral("/reypanel.sock");
}

bool IpcServer::sendCommand(const QJsonObject &cmd, QJsonObject *replyOut, int timeoutMs)
{
    QLocalSocket sock;
    sock.connectToServer(socketPath());
    if (!sock.waitForConnected(timeoutMs)) {
        return false;
    }

    QByteArray payload = QJsonDocument(cmd).toJson(QJsonDocument::Compact);
    payload.append('\n');
    sock.write(payload);
    sock.flush();
    if (sock.bytesToWrite() > 0 && !sock.waitForBytesWritten(timeoutMs)) {
        return false;
    }

    if (sock.waitForReadyRead(timeoutMs)) {
        const QByteArray resp = sock.readAll().trimmed();
        if (replyOut && !resp.isEmpty()) {
            const QJsonDocument doc = QJsonDocument::fromJson(resp);
            if (doc.isObject()) {
                *replyOut = doc.object();
            }
        }
    }
    sock.disconnectFromServer();
    return true;
}

bool IpcServer::listen()
{
    const QString path = socketPath();
    // Clean stale socket if no live server answers
    QJsonObject probe;
    if (QFile::exists(path)) {
        if (sendCommand(QJsonObject{{QStringLiteral("action"), QStringLiteral("ping")}}, &probe, 250)) {
            return false; // Another instance is already running
        }
        QLocalServer::removeServer(path);
    }
    return m_server.listen(path);
}

void IpcServer::onNewConnection()
{
    while (QLocalSocket *client = m_server.nextPendingConnection()) {
        connect(client, &QLocalSocket::readyRead, this, [this, client]() {
            const QByteArray raw = client->readAll().trimmed();
            const QJsonDocument doc = QJsonDocument::fromJson(raw);
            QJsonObject reply{{QStringLiteral("ok"), true}};
            if (doc.isObject()) {
                const QJsonObject obj = doc.object();
                const QString action = obj.value(QStringLiteral("action")).toString();
                const QString arg = obj.value(QStringLiteral("arg")).toString();
                if (action == QStringLiteral("ping") || action == QStringLiteral("status")) {
                    reply.insert(QStringLiteral("running"), true);
                    reply.insert(QStringLiteral("version"), QStringLiteral(REYPANEL_VERSION));
                } else {
                    emit commandReceived(action, arg);
                }
            } else {
                reply.insert(QStringLiteral("ok"), false);
            }
            QByteArray out = QJsonDocument(reply).toJson(QJsonDocument::Compact);
            out.append('\n');
            client->write(out);
            client->flush();
            client->disconnectFromServer();
        });
        connect(client, &QLocalSocket::disconnected, client, &QLocalSocket::deleteLater);
    }
}
