# SPDX-License-Identifier: MIT
{
  description = "ReyPanel — Standalone Wayland Control Center with one-click HDR/SDR toggle";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      supportedSystems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs supportedSystems;
    in {
      packages = forAllSystems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          pythonEnv = pkgs.python312.withPackages (ps: [
            ps.dbus-fast
            ps.psutil
          ]);
        in {
          default = pkgs.stdenv.mkDerivation {
            pname = "reypanel";
            version = "0.1.0";
            src = self;

            nativeBuildInputs = [
              pkgs.cmake
              pkgs.pkg-config
              pkgs.wayland-scanner
              pkgs.qt6.wrapQtAppsHook
              pkgs.qt6.qttools
            ];

            buildInputs = [
              pkgs.qt6.qtbase
              pkgs.qt6.qtdeclarative
              pkgs.qt6.qtwayland
              pkgs.kdePackages.layer-shell-qt
              pkgs.wayland
              pythonEnv
            ];

            qtWrapperArgs = [
              "--prefix PATH : ${pkgs.lib.makeBinPath [ pythonEnv ]}"
              "--set REYPANEL_PYTHON_DIR $out/share/reypanel/python"
              "--set REYPANEL_UI_DIR $out/share/reypanel/ui"
            ];

            meta = with pkgs.lib; {
              description = "Standalone Wayland Control Center with one-click HDR/SDR toggle";
              license = licenses.mit;
              platforms = platforms.linux;
              mainProgram = "reypanel";
            };
          };
          reypanel = self.packages.${system}.default;
        });

      apps = forAllSystems (system: {
        default = {
          type = "app";
          program = "${self.packages.${system}.default}/bin/reypanel";
        };
      });

      devShells = forAllSystems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in {
          default = pkgs.mkShell {
            packages = [
              pkgs.cmake
              pkgs.pkg-config
              pkgs.wayland-scanner
              pkgs.wayland
              pkgs.qt6.qtbase
              pkgs.qt6.qtdeclarative
              pkgs.qt6.qtwayland
              pkgs.qt6.qttools
              pkgs.kdePackages.layer-shell-qt
              (pkgs.python312.withPackages (ps: [ ps.dbus-fast ps.psutil ps.pytest ]))
            ];
          };
        });

      homeManagerModules.default = import ./nix/hm-module.nix self;
    };
}
