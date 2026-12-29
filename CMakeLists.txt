# SPDX-License-Identifier: MIT
cmake_minimum_required(VERSION 3.21)
project(reypanel VERSION 0.1.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
# Required only for QPlatformNativeInterface::nativeResourceForWindow("surface", window)
# to attach ext-background-effect-v1 blur to wl_surface on Qt 6.5–6.10.
set(QT_NO_PRIVATE_MODULE_WARNING ON)

include(GNUInstallDirs)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Qml Quick Network LinguistTools)
find_package(Qt6 QUIET COMPONENTS WaylandClient GuiPrivate)
find_package(LayerShellQt QUIET)
find_package(PkgConfig REQUIRED)
pkg_check_modules(WAYLAND_CLIENT REQUIRED IMPORTED_TARGET wayland-client)
pkg_check_modules(WAYLAND_PROTOCOLS QUIET wayland-protocols)
find_program(WAYLAND_SCANNER wayland-scanner REQUIRED)

set(PROTO_OUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/protocols")
file(MAKE_DIRECTORY "${PROTO_OUT_DIR}")

function(generate_wayland_protocol XML_FILE BASENAME)
    set(HDR "${PROTO_OUT_DIR}/${BASENAME}-client-protocol.h")
    set(SRC "${PROTO_OUT_DIR}/${BASENAME}-client-protocol.c")
    add_custom_command(
        OUTPUT "${HDR}"
        COMMAND "${WAYLAND_SCANNER}" client-header "${XML_FILE}" "${HDR}"
        DEPENDS "${XML_FILE}"
        COMMENT "Generating Wayland client header for ${BASENAME}"
    )
    add_custom_command(
        OUTPUT "${SRC}"
        COMMAND "${WAYLAND_SCANNER}" private-code "${XML_FILE}" "${SRC}"
        DEPENDS "${XML_FILE}"
        COMMENT "Generating Wayland protocol glue for ${BASENAME}"
    )
    set(GENERATED_PROTO_SOURCES ${GENERATED_PROTO_SOURCES} "${SRC}" "${HDR}" PARENT_SCOPE)
endfunction()

# Prefer upstream system wayland-protocols XML when available; fallback to vendored MIT copy
set(EXT_BG_XML "${CMAKE_CURRENT_SOURCE_DIR}/protocols/ext-background-effect-v1.xml")
set(XDG_SHELL_XML "")
if(WAYLAND_PROTOCOLS_FOUND)
    pkg_get_variable(WP_DATADIR wayland-protocols pkgdatadir)
    if(EXISTS "${WP_DATADIR}/staging/ext-background-effect/ext-background-effect-v1.xml")
        set(EXT_BG_XML "${WP_DATADIR}/staging/ext-background-effect/ext-background-effect-v1.xml")
    endif()
    if(EXISTS "${WP_DATADIR}/stable/xdg-shell/xdg-shell.xml")
        set(XDG_SHELL_XML "${WP_DATADIR}/stable/xdg-shell/xdg-shell.xml")
    endif()
endif()

generate_wayland_protocol("${EXT_BG_XML}" "ext-background-effect-v1")
generate_wayland_protocol(
    "${CMAKE_CURRENT_SOURCE_DIR}/protocols/kde-blur.xml"
    "kde-blur"
)
generate_wayland_protocol(
    "${CMAKE_CURRENT_SOURCE_DIR}/protocols/wlr-layer-shell-unstable-v1.xml"
    "wlr-layer-shell-unstable-v1"
)
if(XDG_SHELL_XML)
    generate_wayland_protocol("${XDG_SHELL_XML}" "xdg-shell")
    set(HAS_SYSTEM_XDG_SHELL 1)
endif()

# Compile Qt Linguist translations (11 languages; auto-detected from OS locale)
set(TS_FILES
    "${CMAKE_CURRENT_SOURCE_DIR}/translations/reypanel_en.ts"
    "${CMAKE_CURRENT_SOURCE_DIR}/translations/reypanel_tr.ts"
    "${CMAKE_CURRENT_SOURCE_DIR}/translations/reypanel_de.ts"
    "${CMAKE_CURRENT_SOURCE_DIR}/translations/reypanel_fr.ts"
    "${CMAKE_CURRENT_SOURCE_DIR}/translations/reypanel_es.ts"
    "${CMAKE_CURRENT_SOURCE_DIR}/translations/reypanel_pt.ts"
    "${CMAKE_CURRENT_SOURCE_DIR}/translations/reypanel_it.ts"
    "${CMAKE_CURRENT_SOURCE_DIR}/translations/reypanel_ru.ts"
    "${CMAKE_CURRENT_SOURCE_DIR}/translations/reypanel_ja.ts"
    "${CMAKE_CURRENT_SOURCE_DIR}/translations/reypanel_ko.ts"
    "${CMAKE_CURRENT_SOURCE_DIR}/translations/reypanel_zh.ts"
)
qt6_add_translation(QM_FILES ${TS_FILES})
add_custom_target(reypanel_translations ALL DEPENDS ${QM_FILES})

add_executable(reypanel
    src/host/main.cpp
    src/host/WaylandBridge.h
    src/host/WaylandBridge.cpp
    src/host/IpcServer.h
    src/host/IpcServer.cpp
    src/host/BackendBridge.h
    src/host/BackendBridge.cpp
    src/host/RoundedImageProvider.h
    src/host/RoundedImageProvider.cpp
    ${GENERATED_PROTO_SOURCES}
)

target_include_directories(reypanel PRIVATE
    "${PROTO_OUT_DIR}"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/host"
)

target_compile_definitions(reypanel PRIVATE
    REYPANEL_VERSION="${PROJECT_VERSION}"
    REYPANEL_INSTALL_DATADIR="${CMAKE_INSTALL_FULL_DATADIR}/reypanel"
    REYPANEL_SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}"
    REYPANEL_BUILD_DIR="${CMAKE_CURRENT_BINARY_DIR}"
)

if(HAS_SYSTEM_XDG_SHELL)
    target_compile_definitions(reypanel PRIVATE HAVE_SYSTEM_XDG_SHELL=1)
endif()

target_link_libraries(reypanel PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
    Qt6::Network
    PkgConfig::WAYLAND_CLIENT
)

if(TARGET Qt6::GuiPrivate)
    target_link_libraries(reypanel PRIVATE Qt6::GuiPrivate)
    target_compile_definitions(reypanel PRIVATE HAVE_QT6_GUI_PRIVATE=1)
endif()

if(TARGET Qt6::WaylandClient)
    target_link_libraries(reypanel PRIVATE Qt6::WaylandClient)
    target_compile_definitions(reypanel PRIVATE HAVE_QT6_WAYLAND_CLIENT=1)
endif()

if(TARGET LayerShellQt::Interface)
    target_link_libraries(reypanel PRIVATE LayerShellQt::Interface)
    target_compile_definitions(reypanel PRIVATE HAVE_LAYERSHELLQT=1)
endif()

# Configure desktop entry & systemd user unit templates
configure_file(
    "${CMAKE_CURRENT_SOURCE_DIR}/data/applications/reypanel.desktop.in"
    "${CMAKE_CURRENT_BINARY_DIR}/reypanel.desktop"
    @ONLY
)
configure_file(
    "${CMAKE_CURRENT_SOURCE_DIR}/data/systemd/reypanel.service.in"
    "${CMAKE_CURRENT_BINARY_DIR}/reypanel.service"
    @ONLY
)

# Install rules
install(TARGETS reypanel RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
install(DIRECTORY ui DESTINATION "${CMAKE_INSTALL_DATADIR}/reypanel")
install(DIRECTORY src/reypanel DESTINATION "${CMAKE_INSTALL_DATADIR}/reypanel/python"
    PATTERN "__pycache__" EXCLUDE
    PATTERN "*.pyc" EXCLUDE
)
install(DIRECTORY templates DESTINATION "${CMAKE_INSTALL_DATADIR}/reypanel")
install(FILES ${QM_FILES} DESTINATION "${CMAKE_INSTALL_DATADIR}/reypanel/translations")
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/reypanel.desktop" DESTINATION "${CMAKE_INSTALL_DATADIR}/applications")
install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/data/icons/hicolor/scalable/apps/reypanel.svg" DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps")
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/reypanel.service" DESTINATION "${CMAKE_INSTALL_DATADIR}/reypanel/systemd")
