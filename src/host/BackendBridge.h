// SPDX-License-Identifier: MIT
#pragma once

#include <QObject>
#include <QProcess>
#include <QFileSystemWatcher>
#include <QTranslator>
#include <QVariantList>
#include <QVariantMap>
#include <QString>

class QQmlEngine;
class QWindow;

class BackendBridge : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool demoMode READ demoMode CONSTANT)
    Q_PROPERTY(bool pillMode READ pillMode CONSTANT)
    Q_PROPERTY(bool backendReady READ backendReady NOTIFY backendReadyChanged)
    Q_PROPERTY(QString configuredLanguage READ configuredLanguage NOTIFY languageChanged)
    Q_PROPERTY(QString activeLanguage READ activeLanguage NOTIFY languageChanged)
    Q_PROPERTY(QString systemLanguage READ systemLanguage CONSTANT)
    Q_PROPERTY(QVariantList availableLanguages READ availableLanguages CONSTANT)

public:
    explicit BackendBridge(bool demoMode, bool pillMode, QObject *parent = nullptr);
    ~BackendBridge() override;

    bool demoMode() const { return m_demoMode; }
    bool pillMode() const { return m_pillMode; }
    bool backendReady() const { return m_ready; }
    QString configuredLanguage() const { return m_configuredLanguage; }
    QString activeLanguage() const { return m_activeLanguage; }
    QString systemLanguage() const { return m_systemLanguage; }
    QVariantList availableLanguages() const { return m_availableLanguages; }

    static QString resolvePythonPath();
    static QString resolveUiDir();
    static QString resolveTranslationsDir();
    static QString detectSystemLanguage();
    static QString readConfiguredLanguage();

    bool start();
    void stop();
    void setQmlEngine(QQmlEngine *engine) { m_engine = engine; }
    void initTranslator(const QString &cliOverride = QString());

    Q_INVOKABLE bool applyLanguage(const QString &code);
    Q_INVOKABLE int call(const QString &method, const QVariantMap &params = QVariantMap());
    Q_INVOKABLE void requestReloadConfig();
    Q_INVOKABLE void reclaimMemory(QWindow *hiddenWindow = nullptr);
    Q_INVOKABLE void quitApp();

signals:
    void backendReadyChanged();
    void languageChanged();
    void responseReceived(int requestId, const QString &method, const QVariantMap &result);
    void eventReceived(const QString &eventName, const QVariantMap &payload);
    void ipcCommand(const QString &action, const QString &arg);

private slots:
    void onReadyReadStdout();
    void onProcessFinished(int exitCode, QProcess::ExitStatus status);
    void onWatchedFileChanged(const QString &path);

private:
    void setupConfigWatcher();
    void populateAvailableLanguages();

    bool m_demoMode = false;
    bool m_pillMode = false;
    bool m_ready = false;
    int m_nextId = 1;
    QProcess m_proc;
    QByteArray m_buffer;
    QHash<int, QString> m_pendingMethods;
    QFileSystemWatcher m_watcher;
    QQmlEngine *m_engine = nullptr;

    QTranslator m_translator;
    bool m_translatorInstalled = false;
    QString m_systemLanguage;
    QString m_configuredLanguage = QStringLiteral("auto");
    QString m_activeLanguage = QStringLiteral("en");
    QVariantList m_availableLanguages;
};
