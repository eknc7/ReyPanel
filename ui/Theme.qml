// SPDX-License-Identifier: MIT
pragma Singleton
import QtQuick

QtObject {
    id: theme

    property color surface: "#06070a"
    property color surfaceAlt: "#0c0e14"
    property color cardBg: "#12ffffff"
    property color cardHover: "#1effffff"
    property color cardBorder: "#1bffffff"
    property color pillBg: "#fa000000"

    property color textPrimary: "#f5f5f7"
    property color textSecondary: "#c7c7cc"
    property color textMuted: "#98989d"
    property color textDim: "#6e6e73"

    property color accent: "#19e3eb"
    property color accentSoft: "#2c19e3eb"
    property color accentCyan: "#64e8f8"
    property color warning: "#ff9f0a"
    property color danger: "#ff453a"
    property color success: "#30d158"
    property color purple: "#bf5af2"
    property color notesAccent: "#ffd60a"

    function applyColors(map) {
        if (!map)
            return;
        if (map.surface) surface = map.surface;
        if (map.surface_alt) surfaceAlt = map.surface_alt;
        if (map.card_bg) cardBg = map.card_bg;
        if (map.card_hover) cardHover = map.card_hover;
        if (map.card_border) cardBorder = map.card_border;
        if (map.pill_bg) pillBg = map.pill_bg;
        if (map.text_primary) textPrimary = map.text_primary;
        if (map.text_secondary) textSecondary = map.text_secondary;
        if (map.text_muted) textMuted = map.text_muted;
        if (map.text_dim) textDim = map.text_dim;
        if (map.accent) accent = map.accent;
        if (map.accent_soft) accentSoft = map.accent_soft;
        if (map.accent_cyan) accentCyan = map.accent_cyan;
        if (map.warning) warning = map.warning;
        if (map.danger) danger = map.danger;
        if (map.success) success = map.success;
        if (map.purple) purple = map.purple;
        if (map.notes_accent) notesAccent = map.notes_accent;
    }

    function withAlpha(col, alpha) {
        const c = Qt.color(col);
        return Qt.rgba(c.r, c.g, c.b, alpha);
    }
}
