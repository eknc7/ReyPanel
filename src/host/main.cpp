// SPDX-License-Identifier: MIT
#include <QCommandLineParser>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QPixmapCache>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QSGRendererInterface>
#include <QSurfaceFormat>
#include <QTimer>
#include <QTranslator>
#include <QUrl>
#include <cstdio>
#include <cstdlib>
#ifdef __GLIBC__
#include <malloc.h>
#include <unistd.h>
#endif

#include "BackendBridge.h"
#include "IpcServer.h"
#include "RoundedImageProvider.h"
#include "WaylandBridge.h"

namespace {

int runBackendOneshot(const QStringList &extraArgs, bool demoMode)
{
    QProcess proc;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    const QString pyPath = BackendBridge::resolvePythonPath();
    const QString existing = env.value(QStringLiteral("PYTHONPATH"));
    env.insert(QStringLiteral("PYTHONPATH"), existing.isEmpty() ? pyPath : (pyPath + QLatin1Char(':') + existing));
    if (demoMode) {
        env.insert(QStringLiteral("REYPANEL_DEMO"), QStringLiteral("1"));
    }
    proc.setProcessEnvironment(env);
    proc.setProcessChannelMode(QProcess::ForwardedChannels);

    QStringList args{QStringLiteral("-m"), QStringLiteral("reypanel.daemon")};
    args.append(extraArgs);
    if (demoMode && !args.contains(QStringLiteral("--demo"))) {
        args.append(QStringLiteral("--demo"));
    }
    proc.start(QStringLiteral("python3"), args);
    proc.waitForFinished(15000);
    return proc.exitCode();
}

} // namespace

int main(int argc, char *argv[])
{
    // Fast-path headless CLI IPC client (works without Wayland/X11 display & responds in <5ms)
    if (argc >= 2) {
        const QString first = QString::fromLocal8Bit(argv[1]).toLower();
        if (first == QStringLiteral("toggle") || first == QStringLiteral("open")
            || first == QStringLiteral("close") || first == QStringLiteral("tab")
            || first == QStringLiteral("pin") || first == QStringLiteral("status")
            || first == QStringLiteral("settings") || first == QStringLiteral("preview")
            || first == QStringLiteral("pill-mode") || first == QStringLiteral("quit")) {
            QCoreApplication cliApp(argc, argv);
            const QString arg = argc >= 3 ? QString::fromLocal8Bit(argv[2]) : QString();
            QJsonObject req{{QStringLiteral("action"), first}, {QStringLiteral("arg"), arg}};
            QJsonObject reply;
            if (IpcServer::sendCommand(req, &reply)) {
                const QByteArray out = QJsonDocument(reply).toJson(QJsonDocument::Compact);
                std::fprintf(stdout, "%s\n", out.constData());
                return 0;
            }
            if (first == QStringLiteral("status")) {
                std::fprintf(stdout, "{\"ok\":true,\"running\":false}\n");
                return 0;
            }
            if (first == QStringLiteral("close") || first == QStringLiteral("quit")) {
                return 0;
            }
        }
    }

    // Memory optimization before Qt initialization (Plasma 6 & Quickshell best practices):
    // 1. Cap glibc arenas to 2 and disable upward M_MMAP_THRESHOLD creep so freed buffers return to OS immediately.
    setenv("MALLOC_ARENA_MAX", "2", 0);
    setenv("QT_QUICK_CONTROLS_STYLE", "Basic", 0);
#ifdef __GLIBC__
    mallopt(M_TRIM_THRESHOLD, static_cast<int>(5 * sysconf(_SC_PAGESIZE)));
#endif

    // 2. Use Qt6's native CPU raster scenegraph by default (unless user explicitly requests OpenGL/Vulkan).
    //    ReyPanel is pure 2D with compositor-native blur & C++ rounded image masking: avoiding Mesa/LLVM/NVIDIA EGL
    //    cuts RSS by ~140-170 MB and prevents ever waking the laptop's discrete NVIDIA GPU!
    if (qEnvironmentVariableIsEmpty("QT_QUICK_BACKEND") && qEnvironmentVariableIsEmpty("QSG_RHI_BACKEND")) {
        QQuickWindow::setGraphicsApi(QSGRendererInterface::Software);
    } else {
        auto fmt = QSurfaceFormat::defaultFormat();
        fmt.setDepthBufferSize(0);
        fmt.setStencilBufferSize(0);
        fmt.setSamples(0);
        fmt.setAlphaBufferSize(8);
        QSurfaceFormat::setDefaultFormat(fmt);
    }

    // Note: Do NOT force QT_WAYLAND_SHELL_INTEGRATION=layer-shell globally on Qt 6.5+ / LayerShellQt 6.6+.
    // LayerShellQt::Window::get(window) attaches wlr-layer-shell per-window cleanly before show().
    QGuiApplication app(argc, argv);
    QPixmapCache::setCacheLimit(1024);
    app.setApplicationName(QStringLiteral("reypanel"));
    app.setApplicationVersion(QStringLiteral(REYPANEL_VERSION));
    app.setQuitOnLastWindowClosed(false);

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("ReyPanel — Standalone Wayland Control Center"));
    parser.addHelpOption();
    parser.addVersionOption();

    QCommandLineOption optDemo(QStringLiteral("demo"), QStringLiteral("Run in offline anonymized demo mode."));
    QCommandLineOption optPill(QStringLiteral("pill"), QStringLiteral("Show optional top-center trigger pill."));
    QCommandLineOption optDiagnostics(QStringLiteral("diagnostics"), QStringLiteral("Print system, Wayland, and D-Bus diagnostics as JSON and exit."));
    QCommandLineOption optCheckStartup(QStringLiteral("check-startup"), QStringLiteral("Verify offline startup, QML compilation, and backend health, then exit."));
    QCommandLineOption optLang(QStringLiteral("lang"), QStringLiteral("Override UI language (en, tr)."), QStringLiteral("code"));
    parser.addOption(optDemo);
    parser.addOption(optPill);
    parser.addOption(optDiagnostics);
    parser.addOption(optCheckStartup);
    parser.addOption(optLang);
    parser.addPositionalArgument(QStringLiteral("command"), QStringLiteral("IPC command: toggle | open | close | tab <name> | settings | preview <file> | pill-mode <normal|thin|hidden> | pin | status | quit"), QStringLiteral("[command [arg]]"));

    parser.process(app);

    const bool demoMode = parser.isSet(optDemo) || qEnvironmentVariable("REYPANEL_DEMO") == QStringLiteral("1");
    const bool pillMode = parser.isSet(optPill);
    const QStringList pos = parser.positionalArguments();

    // 1. CLI IPC client mode
    if (!pos.isEmpty()) {
        const QString cmd = pos.at(0).toLower();
        const QString arg = pos.size() > 1 ? pos.at(1) : QString();
        if (cmd == QStringLiteral("toggle") || cmd == QStringLiteral("open")
            || cmd == QStringLiteral("close") || cmd == QStringLiteral("tab")
            || cmd == QStringLiteral("pin") || cmd == QStringLiteral("status")
            || cmd == QStringLiteral("settings") || cmd == QStringLiteral("preview")
            || cmd == QStringLiteral("pill-mode") || cmd == QStringLiteral("quit")) {
            QJsonObject req{{QStringLiteral("action"), cmd}, {QStringLiteral("arg"), arg}};
            QJsonObject reply;
            if (IpcServer::sendCommand(req, &reply)) {
                const QByteArray out = QJsonDocument(reply).toJson(QJsonDocument::Compact);
                std::fprintf(stdout, "%s\n", out.constData());
                return 0;
            }
            if (cmd == QStringLiteral("status")) {
                std::fprintf(stdout, "{\"ok\":true,\"running\":false}\n");
                return 0;
            }
            // No running daemon yet: start host and open immediately on toggle/open/tab/settings/preview
            if (cmd == QStringLiteral("close") || cmd == QStringLiteral("quit")) {
                return 0;
            }
        }
    }

    // 2. Diagnostics mode
    if (parser.isSet(optDiagnostics)) {
        WaylandBridge wb;
        wb.probeGlobals();
        QStringList args{QStringLiteral("--diagnostics")};
        args << QStringLiteral("--shell-mode") << wb.shellMode();
        args << QStringLiteral("--blur-protocol") << wb.blurProtocol();
        return runBackendOneshot(args, demoMode);
    }

    // 3. Load Qt Linguist translator (English default, Turkish built-in)
    QTranslator translator;
    QString lang = parser.value(optLang).trimmed().toLower();
    if (lang.isEmpty()) {
        lang = QLocale::system().name().left(2).toLower();
    }
    const QString trDir = BackendBridge::resolveTranslationsDir();
    if (lang == QStringLiteral("tr")) {
        if (translator.load(QStringLiteral("reypanel_tr"), trDir)) {
            app.installTranslator(&translator);
        }
    } else {
        if (translator.load(QStringLiteral("reypanel_en"), trDir)) {
            app.installTranslator(&translator);
        }
    }

    // 4. Single-instance IPC server
    IpcServer ipc;
    if (!parser.isSet(optCheckStartup) && !ipc.listen()) {
        // Already running: toggle existing instance
        QJsonObject reply;
        IpcServer::sendCommand(QJsonObject{{QStringLiteral("action"), QStringLiteral("toggle")}}, &reply);
        return 0;
    }

    WaylandBridge waylandBridge;
    waylandBridge.probeGlobals();

    BackendBridge backend(demoMode, pillMode);
    if (!backend.start()) {
        std::fprintf(stderr, "reypanel: failed to start Python async backend\n");
        return 1;
    }

    QObject::connect(&ipc, &IpcServer::commandReceived, &backend, &BackendBridge::ipcCommand);

    QQmlApplicationEngine engine;
    backend.setQmlEngine(&engine);
    engine.addImageProvider(QStringLiteral("rounded"), new RoundedImageProvider());
    const QString uiDir = BackendBridge::resolveUiDir();
    engine.addImportPath(uiDir);
    engine.rootContext()->setContextProperty(QStringLiteral("waylandBridge"), &waylandBridge);
    engine.rootContext()->setContextProperty(QStringLiteral("backendBridge"), &backend);
    engine.rootContext()->setContextProperty(QStringLiteral("initialAction"), pos.isEmpty() ? QString() : pos.at(0).toLower());
    engine.rootContext()->setContextProperty(QStringLiteral("initialArg"), pos.size() > 1 ? pos.at(1) : QString());

    const QUrl mainQml = QUrl::fromLocalFile(uiDir + QStringLiteral("/MainWindow.qml"));
    engine.load(mainQml);
    if (engine.rootObjects().isEmpty()) {
        std::fprintf(stderr, "reypanel: failed to load %s\n", qPrintable(mainQml.toString()));
        return 2;
    }

    // Configure LayerShellQt BEFORE the root QWindow is ever shown so it has no prior shell integration.
    if (auto *rootWin = qobject_cast<QQuickWindow *>(engine.rootObjects().first())) {
        rootWin->setPersistentGraphics(false);
        rootWin->setPersistentSceneGraph(false);
        waylandBridge.configureWindow(rootWin, true, false);
    }

    // Trim one-time startup allocations back to the OS right after QML bootstrap settles
    QTimer::singleShot(3000, &app, [&backend]() {
        backend.reclaimMemory(nullptr);
    });

    if (parser.isSet(optCheckStartup)) {
        QTimer::singleShot(900, &app, [&]() {
            if (!backend.backendReady()) {
                std::fprintf(stderr, "reypanel: startup check failed (backend not ready)\n");
                app.exit(3);
                return;
            }
            std::fprintf(stdout, "{\"ok\":true,\"check\":\"startup\",\"demo\":%s,\"shell\":\"%s\",\"blur\":\"%s\"}\n",
                         demoMode ? "true" : "false",
                         qPrintable(waylandBridge.shellMode()),
                         qPrintable(waylandBridge.blurProtocol()));
            app.exit(0);
        });
    }

    const int rc = app.exec();
    backend.stop();
    return rc;
}
