// SPDX-License-Identifier: MIT
#include "WaylandBridge.h"

#include <QEvent>
#include <QGuiApplication>
#include <QPlatformSurfaceEvent>
#include <QScreen>
#include <cstring>
#ifdef HAVE_QT6_GUI_PRIVATE
#include <qpa/qplatformnativeinterface.h>
#endif

#include <wayland-client.h>
#include "ext-background-effect-v1-client-protocol.h"
#include "kde-blur-client-protocol.h"
#define namespace wl_namespace
#include "wlr-layer-shell-unstable-v1-client-protocol.h"
#undef namespace

#ifndef HAVE_SYSTEM_XDG_SHELL
extern "C" {
extern const struct wl_interface xdg_popup_interface = {
    "xdg_popup", 1, 0, nullptr, 0, nullptr
};
}
#endif

#ifdef HAVE_LAYERSHELLQT
#include <LayerShellQt/Window>
#endif

static const wl_registry_listener kRegistryListener = {
    WaylandBridge::handleGlobal,
    WaylandBridge::handleGlobalRemove,
};

static const ext_background_effect_manager_v1_listener kBgManagerListener = {
    WaylandBridge::handleBgCapabilities,
};

WaylandBridge::WaylandBridge(QObject *parent)
    : QObject(parent)
{
    m_isWayland = QGuiApplication::platformName().startsWith(QStringLiteral("wayland"));
}

WaylandBridge::~WaylandBridge()
{
    const auto windows = m_blurStates.keys();
    for (QWindow *w : windows) {
        cleanupBlurForWindow(w);
    }
    m_blurStates.clear();
    if (m_bgManager) {
        ext_background_effect_manager_v1_destroy(m_bgManager);
        m_bgManager = nullptr;
    }
    if (m_kdeBlurManager) {
        org_kde_kwin_blur_manager_destroy(m_kdeBlurManager);
        m_kdeBlurManager = nullptr;
    }
    if (m_compositor) {
        wl_compositor_destroy(m_compositor);
        m_compositor = nullptr;
    }
    if (m_registry) {
        wl_registry_destroy(m_registry);
        m_registry = nullptr;
    }
}

QString WaylandBridge::blurProtocol() const
{
    if (m_hasBackgroundEffect && m_blurCapable) {
        return QStringLiteral("ext-background-effect-v1");
    }
    if (m_hasKdeBlur) {
        return QStringLiteral("org_kde_kwin_blur_manager");
    }
    return QStringLiteral("translucent-fallback");
}

QString WaylandBridge::shellMode() const
{
    if (!m_isWayland) {
        return QStringLiteral("floating-window");
    }
#ifdef HAVE_LAYERSHELLQT
    return m_hasLayerShell ? QStringLiteral("wlr-layer-shell-v1") : QStringLiteral("xdg-shell-fallback");
#else
    return QStringLiteral("xdg-shell-fallback");
#endif
}

void WaylandBridge::handleGlobal(void *data, wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    auto *self = static_cast<WaylandBridge *>(data);
    if (std::strcmp(interface, wl_compositor_interface.name) == 0 && !self->m_compositor) {
        self->m_compositor = static_cast<wl_compositor *>(
            wl_registry_bind(registry, name, &wl_compositor_interface, std::min(version, 4u))
        );
    } else if (std::strcmp(interface, zwlr_layer_shell_v1_interface.name) == 0) {
        self->m_hasLayerShell = true;
    } else if (std::strcmp(interface, ext_background_effect_manager_v1_interface.name) == 0 && !self->m_bgManager) {
        self->m_hasBackgroundEffect = true;
        self->m_bgManager = static_cast<ext_background_effect_manager_v1 *>(
            wl_registry_bind(registry, name, &ext_background_effect_manager_v1_interface, 1)
        );
        if (self->m_bgManager) {
            ext_background_effect_manager_v1_add_listener(self->m_bgManager, &kBgManagerListener, self);
        }
    } else if (std::strcmp(interface, org_kde_kwin_blur_manager_interface.name) == 0 && !self->m_kdeBlurManager) {
        self->m_hasKdeBlur = true;
        self->m_kdeBlurManager = static_cast<org_kde_kwin_blur_manager *>(
            wl_registry_bind(registry, name, &org_kde_kwin_blur_manager_interface, 1)
        );
    }
}

void WaylandBridge::handleGlobalRemove(void *, wl_registry *, uint32_t)
{
}

void WaylandBridge::handleBgCapabilities(void *data, ext_background_effect_manager_v1 *, uint32_t flags)
{
    auto *self = static_cast<WaylandBridge *>(data);
    self->m_blurCapable = (flags & EXT_BACKGROUND_EFFECT_MANAGER_V1_CAPABILITY_BLUR) != 0;
}

void WaylandBridge::probeGlobals()
{
    if (!m_isWayland) {
        emit capabilitiesChanged();
        return;
    }
    auto *waylandApp = qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>();
    if (!waylandApp) {
        emit capabilitiesChanged();
        return;
    }
    m_display = waylandApp->display();
    if (!m_display) {
        emit capabilitiesChanged();
        return;
    }
    if (!m_registry) {
        m_registry = wl_display_get_registry(m_display);
        wl_registry_add_listener(m_registry, &kRegistryListener, this);
        wl_display_roundtrip(m_display);
        // Second roundtrip to receive ext_background_effect_manager_v1.capabilities
        if (m_bgManager) {
            wl_display_roundtrip(m_display);
        }
    }
    emit capabilitiesChanged();
}

void WaylandBridge::configureWindow(QWindow *window, bool topFlush, bool keyboardExclusive)
{
    if (!window) {
        return;
    }

    if (!m_filteredWindows.contains(window)) {
        m_filteredWindows.insert(window);
        window->installEventFilter(this);
        connect(window, &QObject::destroyed, this, [this, window]() {
            cleanupBlurForWindow(window);
            m_blurStates.remove(window);
            m_layerConfigured.remove(window);
            m_filteredWindows.remove(window);
            recomputeBlurActiveFlag();
        });
    }

    if (m_isWayland && m_hasLayerShell) {
#ifdef HAVE_LAYERSHELLQT
        const bool alreadyAttached = m_layerConfigured.contains(window);
        bool shouldReshow = false;

        if (!alreadyAttached) {
            // LayerShellQt requires the QWindow to have NO existing shell integration yet.
            // If Qt already created a platform surface, close & destroy it cleanly before attaching.
            if (window->isVisible()) {
                shouldReshow = true;
                window->close();
            }
            if (window->handle() != nullptr) {
                window->destroy();
            }
        }

        if (auto *lsWin = LayerShellQt::Window::get(window)) {
            lsWin->setLayer(LayerShellQt::Window::LayerOverlay);
            lsWin->setAnchors(LayerShellQt::Window::AnchorTop);
            lsWin->setExclusiveZone(topFlush ? -1 : 0);
            lsWin->setScope(QStringLiteral("reypanel"));
            lsWin->setWantsToBeOnActiveScreen(true);
            lsWin->setKeyboardInteractivity(
                keyboardExclusive
                    ? LayerShellQt::Window::KeyboardInteractivityExclusive
                    : LayerShellQt::Window::KeyboardInteractivityOnDemand
            );
            m_layerConfigured.insert(window);
        }

        if (shouldReshow) {
            window->show();
        }
        return;
#else
        Q_UNUSED(topFlush)
        Q_UNUSED(keyboardExclusive)
#endif
    }

    // Universal fallback (GNOME Mutter xdg-shell or non-layer-shell environments):
    // Frameless top-centered floating window without crashing.
    window->setFlags(Qt::FramelessWindowHint | Qt::WindowStaysOnTopHint | Qt::Tool);
    if (QScreen *screen = QGuiApplication::primaryScreen()) {
        const QRect geo = screen->geometry();
        const int targetX = geo.x() + (geo.width() - window->width()) / 2;
        const int targetY = geo.y();
        window->setPosition(targetX, targetY);
    }
}

void WaylandBridge::setKeyboardExclusive(QWindow *window, bool exclusive)
{
    if (!window || !m_isWayland || !m_hasLayerShell || !m_layerConfigured.contains(window)) {
        return;
    }
#ifdef HAVE_LAYERSHELLQT
    if (auto *lsWin = LayerShellQt::Window::get(window)) {
        lsWin->setKeyboardInteractivity(
            exclusive
                ? LayerShellQt::Window::KeyboardInteractivityExclusive
                : LayerShellQt::Window::KeyboardInteractivityOnDemand
        );
    }
#else
    Q_UNUSED(exclusive)
#endif
}

bool WaylandBridge::eventFilter(QObject *watched, QEvent *event)
{
    auto *window = qobject_cast<QWindow *>(watched);
    if (!window) {
        return QObject::eventFilter(watched, event);
    }

    switch (event->type()) {
    case QEvent::PlatformSurface: {
        auto *pse = static_cast<QPlatformSurfaceEvent *>(event);
        if (pse->surfaceEventType() == QPlatformSurfaceEvent::SurfaceAboutToBeDestroyed) {
            cleanupBlurForWindow(window);
            recomputeBlurActiveFlag();
        }
        break;
    }
    case QEvent::Expose:
    case QEvent::Resize:
    case QEvent::Show:
        if (window->isExposed() && m_blurStates.contains(window)) {
            applyBlurForWindow(window);
        }
        break;
    case QEvent::Hide:
        cleanupBlurForWindow(window);
        recomputeBlurActiveFlag();
        break;
    case QEvent::Enter:
        emit windowPointerEntered(window);
        break;
    case QEvent::Leave:
        emit windowPointerLeft(window);
        break;
    default:
        break;
    }

    return QObject::eventFilter(watched, event);
}

void WaylandBridge::cleanupBlurForWindow(QWindow *window)
{
    auto it = m_blurStates.find(window);
    if (it != m_blurStates.end()) {
        if (it->bgSurface) {
            ext_background_effect_surface_v1_destroy(it->bgSurface);
            it->bgSurface = nullptr;
        }
        if (it->kdeBlur) {
            org_kde_kwin_blur_release(it->kdeBlur);
            it->kdeBlur = nullptr;
        }
        it->wlSurface = nullptr;
    }
}

void WaylandBridge::recomputeBlurActiveFlag()
{
    bool anyActive = false;
    for (auto it = m_blurStates.cbegin(); it != m_blurStates.cend(); ++it) {
        if (it->enabled && (it->bgSurface != nullptr || it->kdeBlur != nullptr)) {
            anyActive = true;
            break;
        }
    }
    if (m_nativeBlurActive != anyActive) {
        m_nativeBlurActive = anyActive;
        emit nativeBlurActiveChanged();
    }
}

void WaylandBridge::applyBlurForWindow(QWindow *window)
{
    auto it = m_blurStates.find(window);
    if (it == m_blurStates.end()) {
        return;
    }

    const bool canExtBg = m_hasBackgroundEffect && m_blurCapable && m_bgManager;
    const bool canKdeBlur = m_hasKdeBlur && m_kdeBlurManager;
    if (!window || !m_isWayland || (!canExtBg && !canKdeBlur) || !m_compositor) {
        cleanupBlurForWindow(window);
        recomputeBlurActiveFlag();
        return;
    }

#ifdef HAVE_QT6_GUI_PRIVATE
    if (!window->isExposed() || window->handle() == nullptr) {
        return;
    }
    auto *pni = QGuiApplication::platformNativeInterface();
    if (!pni) {
        return;
    }
    auto *surface = static_cast<wl_surface *>(pni->nativeResourceForWindow(QByteArrayLiteral("surface"), window));
    if (!surface) {
        return;
    }

    // If wl_surface was recreated (e.g. after hide/show), drop old blur objects first
    if (it->wlSurface != surface) {
        if (it->bgSurface) {
            ext_background_effect_surface_v1_destroy(it->bgSurface);
            it->bgSurface = nullptr;
        }
        if (it->kdeBlur) {
            org_kde_kwin_blur_release(it->kdeBlur);
            it->kdeBlur = nullptr;
        }
        it->wlSurface = surface;
    }

    const int maxW = std::max(0, window->width() - it->insetX * 2);
    const int maxH = std::max(0, window->height() - it->insetY);
    const int w = (it->width > 0 && it->width <= maxW) ? it->width : maxW;
    const int h = (it->height > 0 && it->height <= maxH) ? it->height : maxH;

    // Approximate top-flush rounded-bottom silhouette inside wl_region so blur never bleeds past rounded corners
    auto buildRoundedNotchRegion = [&](wl_region *region) {
        const int r = std::min(16, std::min(w / 4, h / 2));
        if (r > 2 && h > r * 2 && w > r * 2) {
            wl_region_add(region, it->insetX, it->insetY, w, h - r);
            wl_region_add(region, it->insetX + r / 2, it->insetY + h - r, w - r, r / 2);
            wl_region_add(region, it->insetX + r, it->insetY + h - r / 2, w - r * 2, r - r / 2);
        } else {
            wl_region_add(region, it->insetX, it->insetY, w, h);
        }
    };

    if (canExtBg) {
        if (!it->bgSurface) {
            it->bgSurface = ext_background_effect_manager_v1_get_background_effect(m_bgManager, surface);
        }
        if (it->bgSurface) {
            if (it->enabled && w > 0 && h > 0) {
                wl_region *region = wl_compositor_create_region(m_compositor);
                buildRoundedNotchRegion(region);
                ext_background_effect_surface_v1_set_blur_region(it->bgSurface, region);
                wl_region_destroy(region);
            } else {
                ext_background_effect_surface_v1_set_blur_region(it->bgSurface, nullptr);
            }
            wl_surface_commit(surface);
        }
    } else if (canKdeBlur) {
        if (it->enabled && w > 0 && h > 0) {
            if (!it->kdeBlur) {
                it->kdeBlur = org_kde_kwin_blur_manager_create(m_kdeBlurManager, surface);
            }
            wl_region *region = wl_compositor_create_region(m_compositor);
            buildRoundedNotchRegion(region);
            org_kde_kwin_blur_set_region(it->kdeBlur, region);
            wl_region_destroy(region);
            org_kde_kwin_blur_commit(it->kdeBlur);
            wl_surface_commit(surface);
        } else {
            if (it->kdeBlur) {
                org_kde_kwin_blur_release(it->kdeBlur);
                it->kdeBlur = nullptr;
            }
            org_kde_kwin_blur_manager_unset(m_kdeBlurManager, surface);
            wl_surface_commit(surface);
        }
    }
#endif

    recomputeBlurActiveFlag();
}

void WaylandBridge::updateBlurRegion(QWindow *window, bool enable, int insetX, int insetY, int width, int height)
{
    if (!window) {
        return;
    }

    if (!m_filteredWindows.contains(window)) {
        m_filteredWindows.insert(window);
        window->installEventFilter(this);
    }

    BlurState &st = m_blurStates[window];
    st.enabled = enable;
    st.insetX = insetX;
    st.insetY = insetY;
    st.width = width;
    st.height = height;

    applyBlurForWindow(window);
}
