// SPDX-License-Identifier: MIT
#pragma once

#include <QObject>
#include <QProcess>
#include <QFileSystemWatcher>
#include <QVariantMap>
#include <QString>

class QQmlEngine;
class QWindow;

class BackendBridge : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool demoMode READ demoMode CONSTANT)
    Q_PROPERTY(bool pillMode READ pillMode CONSTANT)
    Q_PROPERTY(bool backendReady READ backendReady NOTIFY backendReadyChanged)

public:
    explicit BackendBridge(bool demoMode, bool pillMode, QObject *parent = nullptr);
    ~BackendBridge() override;

    bool demoMode() const { return m_demoMode; }
    bool pillMode() const { return m_pillMode; }
    bool backendReady() const { return m_ready; }

    static QString resolvePythonPath();
    static QString resolveUiDir();
    static QString resolveTranslationsDir();

    bool start();
    void stop();
    void setQmlEngine(QQmlEngine *engine) { m_engine = engine; }

    Q_INVOKABLE int call(const QString &method, const QVariantMap &params = QVariantMap());
    Q_INVOKABLE void requestReloadConfig();
    Q_INVOKABLE void reclaimMemory(QWindow *hiddenWindow = nullptr);
    Q_INVOKABLE void quitApp();

signals:
    void backendReadyChanged();
    void responseReceived(int requestId, const QString &method, const QVariantMap &result);
    void eventReceived(const QString &eventName, const QVariantMap &payload);
    void ipcCommand(const QString &action, const QString &arg);

private slots:
    void onReadyReadStdout();
    void onProcessFinished(int exitCode, QProcess::ExitStatus status);
    void onWatchedFileChanged(const QString &path);

private:
    void setupConfigWatcher();

    bool m_demoMode = false;
    bool m_pillMode = false;
    bool m_ready = false;
    int m_nextId = 1;
    QProcess m_proc;
    QByteArray m_buffer;
    QHash<int, QString> m_pendingMethods;
    QFileSystemWatcher m_watcher;
    QQmlEngine *m_engine = nullptr;
};
