// SPDX-License-Identifier: MIT
#include "BackendBridge.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QPixmapCache>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTextStream>
#include <QTimer>
#ifdef __GLIBC__
#include <malloc.h>
#endif

namespace {

QString normalizeLangCode(const QString &raw)
{
    QString s = raw.trimmed().toLower();
    if (s.isEmpty() || s == QStringLiteral("auto") || s == QStringLiteral("system")) {
        return QStringLiteral("auto");
    }
    s.replace(QLatin1Char('-'), QLatin1Char('_'));
    const int sep = s.indexOf(QLatin1Char('_'));
    if (sep > 0) {
        s = s.left(sep);
    }
    const int dot = s.indexOf(QLatin1Char('.'));
    if (dot > 0) {
        s = s.left(dot);
    }
    if (s == QStringLiteral("c") || s == QStringLiteral("posix")) {
        return QStringLiteral("en");
    }
    return s;
}

bool dirHasQmFiles(const QString &dirPath)
{
    const QDir d(dirPath);
    if (!d.exists()) {
        return false;
    }
    return !d.entryList(QStringList{QStringLiteral("reypanel_*.qm")}, QDir::Files).isEmpty();
}

} // namespace

BackendBridge::BackendBridge(bool demoMode, bool pillMode, QObject *parent)
    : QObject(parent)
    , m_demoMode(demoMode)
    , m_pillMode(pillMode)
    , m_systemLanguage(detectSystemLanguage())
{
    populateAvailableLanguages();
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
    const QString envPath = qEnvironmentVariable("REYPANEL_TRANSLATIONS_DIR").trimmed();
    if (!envPath.isEmpty() && dirHasQmFiles(envPath)) {
        return envPath;
    }
    const QString buildDir = QStringLiteral(REYPANEL_BUILD_DIR);
    if (dirHasQmFiles(buildDir)) {
        return buildDir;
    }
    const QString srcTr = QStringLiteral(REYPANEL_SOURCE_DIR "/translations");
    if (dirHasQmFiles(srcTr)) {
        return srcTr;
    }
    return QStringLiteral(REYPANEL_INSTALL_DATADIR "/translations");
}

QString BackendBridge::detectSystemLanguage()
{
    const QLocale sys = QLocale::system();
    const QStringList uiLangs = sys.uiLanguages();
    for (const QString &entry : uiLangs) {
        const QString norm = normalizeLangCode(entry);
        if (!norm.isEmpty() && norm != QStringLiteral("auto")) {
            return norm;
        }
    }
    const QString name = normalizeLangCode(sys.name());
    return (name.isEmpty() || name == QStringLiteral("auto")) ? QStringLiteral("en") : name;
}

QString BackendBridge::readConfiguredLanguage()
{
    const QString cfgHome = qEnvironmentVariable("XDG_CONFIG_HOME").trimmed();
    const QString cfgDir = (!cfgHome.isEmpty() && QDir::isAbsolutePath(cfgHome))
        ? (cfgHome + QStringLiteral("/reypanel"))
        : (QDir::homePath() + QStringLiteral("/.config/reypanel"));
    QFile f(cfgDir + QStringLiteral("/config.toml"));
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return QStringLiteral("auto");
    }

    QTextStream in(&f);
    bool inGeneral = false;
    static const QRegularExpression reLang(QStringLiteral(R"re(^\s*language\s*=\s*"([^"]+)")re"));
    while (!in.atEnd()) {
        const QString line = in.readLine().trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#'))) {
            continue;
        }
        if (line.startsWith(QLatin1Char('['))) {
            inGeneral = (line == QStringLiteral("[general]"));
            continue;
        }
        if (inGeneral) {
            const QRegularExpressionMatch m = reLang.match(line);
            if (m.hasMatch()) {
                return normalizeLangCode(m.captured(1));
            }
        }
    }
    return QStringLiteral("auto");
}

void BackendBridge::populateAvailableLanguages()
{
    struct LangEntry {
        const char *code;
        const char *nativeLabel;
    };
    static const LangEntry kCatalog[] = {
        {"auto", "Auto"},
        {"en", "EN"},
        {"tr", "TR"},
        {"de", "DE"},
        {"fr", "FR"},
        {"es", "ES"},
        {"pt", "PT"},
        {"it", "IT"},
        {"ru", "RU"},
        {"ja", "JA"},
        {"ko", "KO"},
        {"zh", "ZH"},
    };
    m_availableLanguages.clear();
    for (const auto &entry : kCatalog) {
        QVariantMap item;
        item.insert(QStringLiteral("code"), QString::fromLatin1(entry.code));
        item.insert(QStringLiteral("label"), QString::fromLatin1(entry.nativeLabel));
        m_availableLanguages.append(item);
    }
}

void BackendBridge::initTranslator(const QString &cliOverride)
{
    QString initial = normalizeLangCode(cliOverride);
    if (cliOverride.trimmed().isEmpty()) {
        initial = readConfiguredLanguage();
    }
    applyLanguage(initial);
}

bool BackendBridge::applyLanguage(const QString &code)
{
    const QString configured = normalizeLangCode(code);
    const QString target = (configured == QStringLiteral("auto")) ? m_systemLanguage : configured;
    const QString trDir = resolveTranslationsDir();

    if (m_translatorInstalled) {
        QCoreApplication::removeTranslator(&m_translator);
        m_translatorInstalled = false;
    }

    QString resolvedLang = QStringLiteral("en");
    bool loaded = false;

    if (target != QStringLiteral("en")) {
        // Try full system locale name first (e.g. zh_CN / pt_BR) when in auto mode
        if (configured == QStringLiteral("auto")) {
            const QString sysFull = QLocale::system().name();
            if (m_translator.load(QStringLiteral("reypanel_") + sysFull, trDir)) {
                loaded = true;
                resolvedLang = target;
            }
        }
        if (!loaded && m_translator.load(QStringLiteral("reypanel_") + target, trDir)) {
            loaded = true;
            resolvedLang = target;
        }
    }

    if (!loaded) {
        if (m_translator.load(QStringLiteral("reypanel_en"), trDir)) {
            loaded = true;
        }
        resolvedLang = QStringLiteral("en");
    }

    if (loaded) {
        QCoreApplication::installTranslator(&m_translator);
        m_translatorInstalled = true;
    }

    const bool changed = (m_configuredLanguage != configured) || (m_activeLanguage != resolvedLang);
    m_configuredLanguage = configured;
    m_activeLanguage = resolvedLang;

    if (m_engine) {
        m_engine->retranslate();
    }
    if (changed) {
        emit languageChanged();
    }
    return loaded || (resolvedLang == QStringLiteral("en"));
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
