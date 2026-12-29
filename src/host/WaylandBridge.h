// SPDX-License-Identifier: MIT
#pragma once

#include <QHash>
#include <QObject>
#include <QSet>
#include <QString>
#include <QWindow>

struct wl_display;
struct wl_compositor;
struct wl_registry;
struct wl_surface;
struct ext_background_effect_manager_v1;
struct ext_background_effect_surface_v1;
struct org_kde_kwin_blur_manager;
struct org_kde_kwin_blur;

class WaylandBridge : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool isWayland READ isWayland CONSTANT)
    Q_PROPERTY(bool hasLayerShell READ hasLayerShell NOTIFY capabilitiesChanged)
    Q_PROPERTY(bool hasBackgroundEffect READ hasBackgroundEffect NOTIFY capabilitiesChanged)
    Q_PROPERTY(bool nativeBlurActive READ nativeBlurActive NOTIFY nativeBlurActiveChanged)
    Q_PROPERTY(QString blurProtocol READ blurProtocol NOTIFY capabilitiesChanged)
    Q_PROPERTY(QString shellMode READ shellMode NOTIFY capabilitiesChanged)

public:
    explicit WaylandBridge(QObject *parent = nullptr);
    ~WaylandBridge() override;

    bool isWayland() const { return m_isWayland; }
    bool hasLayerShell() const { return m_hasLayerShell; }
    bool hasBackgroundEffect() const { return m_hasBackgroundEffect; }
    bool nativeBlurActive() const { return m_nativeBlurActive; }
    QString blurProtocol() const;
    QString shellMode() const;

    Q_INVOKABLE void probeGlobals();
    Q_INVOKABLE void configureWindow(QWindow *window, bool topFlush, bool keyboardExclusive);
    Q_INVOKABLE void updateBlurRegion(QWindow *window, bool enable, int insetX, int insetY, int width, int height);
    Q_INVOKABLE void setKeyboardExclusive(QWindow *window, bool exclusive);

    bool eventFilter(QObject *watched, QEvent *event) override;

    static void handleGlobal(void *data, wl_registry *registry, uint32_t name, const char *interface, uint32_t version);
    static void handleGlobalRemove(void *data, wl_registry *registry, uint32_t name);
    static void handleBgCapabilities(void *data, ext_background_effect_manager_v1 *manager, uint32_t flags);

signals:
    void capabilitiesChanged();
    void nativeBlurActiveChanged();
    void windowPointerEntered(QWindow *window);
    void windowPointerLeft(QWindow *window);

private:
    struct BlurState {
        bool enabled = false;
        int insetX = 0;
        int insetY = 0;
        int width = 0;
        int height = 0;
        wl_surface *wlSurface = nullptr;
        ext_background_effect_surface_v1 *bgSurface = nullptr;
        org_kde_kwin_blur *kdeBlur = nullptr;
    };

    void applyBlurForWindow(QWindow *window);
    void cleanupBlurForWindow(QWindow *window);
    void recomputeBlurActiveFlag();

    bool m_isWayland = false;
    bool m_hasLayerShell = false;
    bool m_hasBackgroundEffect = false;
    bool m_hasKdeBlur = false;
    bool m_blurCapable = false;
    bool m_nativeBlurActive = false;

    wl_display *m_display = nullptr;
    wl_registry *m_registry = nullptr;
    wl_compositor *m_compositor = nullptr;
    ext_background_effect_manager_v1 *m_bgManager = nullptr;
    org_kde_kwin_blur_manager *m_kdeBlurManager = nullptr;

    QSet<QWindow *> m_layerConfigured;
    QSet<QWindow *> m_filteredWindows;
    QHash<QWindow *, BlurState> m_blurStates;
};
