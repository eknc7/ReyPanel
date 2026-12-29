# Contributing to ReyPanel

Thank you for your interest in contributing to ReyPanel!

## Development Setup

1. Install Qt 6 development packages, `cmake`, `wayland-scanner`, `libwayland-dev`, `python3`, `python3-dbus-fast`, and `python3-psutil`.
2. Build in Release or Debug mode:
   ```bash
   cmake -B build -DCMAKE_BUILD_TYPE=Debug
   cmake --build build -j"$(nproc)"
   ```
3. Run tests and static checks before opening a PR:
   ```bash
   python3 -m unittest discover -s tests -v
   /usr/lib/qt6/bin/qmllint -I ui --unqualified disable --unused-imports disable ui/*.qml ui/components/*.qml ui/tabs/*.qml
   QT_QPA_PLATFORM=offscreen unshare -r -n -- ./build/reypanel --check-startup --demo
   ```

## Architectural Rules
- **MIT License Compliance:** Never introduce GPL-only dependencies (e.g., PyQt6, `org.kde.plasma.private.*`). Add `SPDX-License-Identifier: MIT` to all new source files.
- **Zero Shell Execution:** Use `reypanel.core.cmd` (`shell=False`, `LC_ALL=C`). Never concatenate shell strings or pass secrets on the command line.
- **Offline-First:** Any feature making network requests must be gated behind `[online]` in `config.toml` and disabled by default.
- **Compositor Tolerance:** Never crash when a D-Bus service or Wayland protocol is missing; gracefully disable or hide the control.

## Translations (i18n)
Source strings in QML are always **English** (`qsTr()`). Never build UI sentences with `+` concatenation; use `.arg()` and `%n` pluralization.

To update translation files:
```bash
/usr/lib/qt6/bin/lupdate ui/ -ts translations/reypanel_en.ts translations/reypanel_tr.ts
/usr/lib/qt6/bin/lrelease translations/*.ts
```

## AI-Assisted Pull Requests
AI-assisted contributions are welcome provided that:
1. You disclose significant AI assistance in the PR description.
2. You have personally read, tested, and understood every line you submit, and can explain design decisions during review.
