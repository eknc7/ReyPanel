# SPDX-License-Identifier: MIT
Name:           reypanel
Version:        0.1.0
Release:        1%{?dist}
Summary:        Standalone Wayland Control Center with one-click HDR/SDR toggle

License:        MIT
URL:            https://github.com/reypanel/reypanel
Source0:        %{url}/archive/refs/tags/v%{version}/%{name}-%{version}.tar.gz

BuildRequires:  cmake >= 3.21
BuildRequires:  gcc-c++
BuildRequires:  pkgconfig
BuildRequires:  pkgconfig(wayland-client)
BuildRequires:  wayland-devel
BuildRequires:  qt6-qtbase-devel
BuildRequires:  qt6-qtdeclarative-devel
BuildRequires:  qt6-qtwayland-devel
BuildRequires:  qt6-qttools-devel
BuildRequires:  layer-shell-qt-devel

Requires:       qt6-qtdeclarative
Requires:       qt6-qtwayland
Requires:       layer-shell-qt
Requires:       python3 >= 3.11
Requires:       python3-dbus-fast
Requires:       python3-psutil

# IMPORTANT: Do NOT add `Requires: power-profiles-daemon`!
# Fedora 41-45+ ships `tuned-ppd` by default, which conflicts with power-profiles-daemon
# while exposing the identical org.freedesktop.UPower.PowerProfiles D-Bus API.
Recommends:     wl-clipboard >= 2.3.0
Suggests:       ddcutil
Suggests:       hyprsunset
Suggests:       wlsunset
Suggests:       grim
Suggests:       slurp

%description
ReyPanel is a standalone Wayland Control Center designed to work alongside your
existing status bar (Waybar, Ashell, Ironbar, KDE Plasma, GNOME) without
replacing your desktop shell. Features one-click HDR/SDR switching across
compositors, multi-monitor brightness presets, event-driven D-Bus controls,
and an offline-first privacy architecture.

%prep
%autosetup -n %{name}-%{version}

%build
%cmake -DCMAKE_BUILD_TYPE=Release
%cmake_build

%check
python3 -m unittest discover -s tests -v

%install
%cmake_install

%files
%license LICENSE
%doc README.md CHANGELOG.md
%{_bindir}/reypanel
%{_datadir}/reypanel/
%{_datadir}/applications/reypanel.desktop
%{_datadir}/icons/hicolor/scalable/apps/reypanel.svg

%changelog
* Mon Dec 28 2026 ReyPanel Contributors <reypanel@users.noreply.github.com> - 0.1.0-1
- Initial v0.1.0 standalone Wayland release
