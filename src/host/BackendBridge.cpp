// SPDX-License-Identifier: MIT
#include "BackendBridge.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPixmapCache>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QTimer>
#ifdef __GLIBC__
#include <malloc.h>
#endif

BackendBridge::BackendBridge(bool demoMode, bool pillMode, QObject *parent)
    : QObject(parent)
    , m_demoMode(demoMode)
    , m_pillMode(pillMode)
{
    connect(&m_proc, &QProcess::readyReadStandardOutput, this, &BackendBridge::onReadyReadStdout);
    connect(&m_proc, &QProcess::finished, this, &BackendBridge::onProcessFinished);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, &BackendBridge::onWatchedFileChanged);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &BackendBridge::onWatchedFileChanged);
}

BackendBridge::~BackendBridge()
{
    stop();
}

QString BackendBridge::resolvePythonPath()
{
    const QString envPath = qEnvironmentVariable("REYPANEL_PYTHON_DIR").trimmed();
    if (!envPath.isEmpty() && QDir(envPath).exists()) {
        return envPath;
    }
    const QString srcCandidate = QStringLiteral(REYPANEL_SOURCE_DIR "/src");
    if (QDir(srcCandidate + QStringLiteral("/reypanel")).exists()) {
        return srcCandidate;
    }
    const QString installed = QStringLiteral(REYPANEL_INSTALL_DATADIR "/python");
    if (QDir(installed + QStringLiteral("/reypanel")).exists()) {
        return installed;
    }
    return srcCandidate;
}

QString BackendBridge::resolveUiDir()
{
    const QString envPath = qEnvironmentVariable("REYPANEL_UI_DIR").trimmed();
    if (!envPath.isEmpty() && QDir(envPath).exists()) {
        return envPath;
    }
    const QString srcCandidate = QStringLiteral(REYPANEL_SOURCE_DIR "/ui");
    if (QFileInfo::exists(srcCandidate + QStringLiteral("/MainWindow.qml"))) {
        return srcCandidate;
    }
    return QStringLiteral(REYPANEL_INSTALL_DATADIR "/ui");
}

QString BackendBridge::resolveTranslationsDir()
{
    const QString buildDir = QStringLiteral(REYPANEL_BUILD_DIR);
    if (QFileInfo::exists(buildDir + QStringLiteral("/reypanel_tr.qm"))) {
        return buildDir;
    }
    return QStringLiteral(REYPANEL_INSTALL_DATADIR "/translations");
}

void BackendBridge::setupConfigWatcher()
{
    const QString cfgHome = qEnvironmentVariable("XDG_CONFIG_HOME").trimmed();
    const QString cfgDir = (!cfgHome.isEmpty() && QDir::isAbsolutePath(cfgHome))
        ? (cfgHome + QStringLiteral("/reypanel"))
        : (QDir::homePath() + QStringLiteral("/.config/reypanel"));

    if (QDir(cfgDir).exists()) {
        m_watcher.addPath(cfgDir);
    }
    const QString cfgFile = cfgDir + QStringLiteral("/config.toml");
    const QString colFile = cfgDir + QStringLiteral("/colors.toml");
    if (QFileInfo::exists(cfgFile)) {
        m_watcher.addPath(cfgFile);
    }
    if (QFileInfo::exists(colFile)) {
        m_watcher.addPath(colFile);
    }
}

bool BackendBridge::start()
{
    setupConfigWatcher();

    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    const QString pyPath = resolvePythonPath();
    const QString existing = env.value(QStringLiteral("PYTHONPATH"));
    env.insert(QStringLiteral("PYTHONPATH"), existing.isEmpty() ? pyPath : (pyPath + QLatin1Char(':') + existing));
    env.insert(QStringLiteral("PYTHONUNBUFFERED"), QStringLiteral("1"));
    env.insert(QStringLiteral("PYTHONOPTIMIZE"), QStringLiteral("1"));
    env.insert(QStringLiteral("MALLOC_ARENA_MAX"), QStringLiteral("2"));
    if (m_demoMode) {
        env.insert(QStringLiteral("REYPANEL_DEMO"), QStringLiteral("1"));
    }

    m_proc.setProcessEnvironment(env);
    m_proc.setProcessChannelMode(QProcess::SeparateChannels);

    QStringList args{QStringLiteral("-m"), QStringLiteral("reypanel.daemon")};
    if (m_demoMode) {
        args.append(QStringLiteral("--demo"));
    }
    m_proc.start(QStringLiteral("python3"), args);
    return m_proc.waitForStarted(3000);
}

void BackendBridge::stop()
{
    if (m_proc.state() != QProcess::NotRunning) {
        m_proc.closeWriteChannel();
        if (!m_proc.waitForFinished(1200)) {
            m_proc.terminate();
            if (!m_proc.waitForFinished(800)) {
                m_proc.kill();
            }
        }
    }
}

int BackendBridge::call(const QString &method, const QVariantMap &params)
{
    if (m_proc.state() != QProcess::Running) {
        return -1;
    }
    const int reqId = m_nextId++;
    m_pendingMethods.insert(reqId, method);

    QJsonObject req;
    req.insert(QStringLiteral("id"), reqId);
    req.insert(QStringLiteral("method"), method);
    req.insert(QStringLiteral("params"), QJsonObject::fromVariantMap(params));

    QByteArray line = QJsonDocument(req).toJson(QJsonDocument::Compact);
    line.append('\n');
    m_proc.write(line);
    return reqId;
}

void BackendBridge::requestReloadConfig()
{
    call(QStringLiteral("config.reload"));
}

void BackendBridge::reclaimMemory(QWindow *hiddenWindow)
{
    if (auto *qw = qobject_cast<QQuickWindow *>(hiddenWindow)) {
        if (!qw->isVisible()) {
            qw->releaseResources();
        }
    }
    if (m_engine) {
        m_engine->collectGarbage();
        m_engine->trimComponentCache();
    }
    QPixmapCache::clear();
#ifdef __GLIBC__
    malloc_trim(0);
#endif
}

void BackendBridge::quitApp()
{
    stop();
    QCoreApplication::quit();
}

void BackendBridge::onWatchedFileChanged(const QString &path)
{
    // Re-add path in case editor saved atomically via rename
    QTimer::singleShot(120, this, [this, path]() {
        if (QFileInfo::exists(path) && !m_watcher.files().contains(path) && !m_watcher.directories().contains(path)) {
            m_watcher.addPath(path);
        }
        requestReloadConfig();
    });
}

void BackendBridge::onReadyReadStdout()
{
    m_buffer.append(m_proc.readAllStandardOutput());
    int nl = -1;
    while ((nl = m_buffer.indexOf('\n')) != -1) {
        const QByteArray line = m_buffer.left(nl).trimmed();
        m_buffer.remove(0, nl + 1);
        if (line.isEmpty()) {
            continue;
        }
        const QJsonDocument doc = QJsonDocument::fromJson(line);
        if (!doc.isObject()) {
            continue;
        }
        const QJsonObject obj = doc.object();
        if (obj.contains(QStringLiteral("event"))) {
            const QString ev = obj.value(QStringLiteral("event")).toString();
            const QVariantMap payload = obj.value(QStringLiteral("data")).toObject().toVariantMap();
            if (ev == QStringLiteral("ready") && !m_ready) {
                m_ready = true;
                emit backendReadyChanged();
            }
            emit eventReceived(ev, payload);
        } else if (obj.contains(QStringLiteral("id"))) {
            const int id = obj.value(QStringLiteral("id")).toInt();
            const QString method = m_pendingMethods.take(id);
            const QVariantMap res = obj.value(QStringLiteral("result")).toObject().toVariantMap();
            emit responseReceived(id, method, res);
        }
    }
}

void BackendBridge::onProcessFinished(int, QProcess::ExitStatus)
{
    if (m_ready) {
        m_ready = false;
        emit backendReadyChanged();
    }
}
