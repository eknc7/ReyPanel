// SPDX-License-Identifier: MIT
#pragma once

#include <QObject>
#include <QLocalServer>
#include <QJsonObject>
#include <QString>

class IpcServer : public QObject {
    Q_OBJECT

public:
    explicit IpcServer(QObject *parent = nullptr);
    ~IpcServer() override;

    static QString socketPath();
    static bool sendCommand(const QJsonObject &cmd, QJsonObject *replyOut = nullptr, int timeoutMs = 1500);

    bool listen();

signals:
    void commandReceived(const QString &action, const QString &arg);

private slots:
    void onNewConnection();

private:
    QLocalServer m_server;
};
