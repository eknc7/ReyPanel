# SPDX-License-Identifier: MIT
self:
{ config, lib, pkgs, ... }:
let
  cfg = config.programs.reypanel;
  tomlFormat = pkgs.formats.toml { };
in {
  options.programs.reypanel = {
    enable = lib.mkEnableOption "ReyPanel standalone Wayland Control Center";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.system}.default;
      description = "The ReyPanel package to install.";
    };

    pillMode = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Show the optional top-center trigger pill.";
    };

    systemd.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run ReyPanel as a systemd user service on graphical-session.target.";
    };

    settings = lib.mkOption {
      type = tomlFormat.type;
      default = { };
      description = ''
        Configuration written to $XDG_CONFIG_HOME/reypanel/config.toml.
        ReyPanel safely treats /nix/store symlinks as read-only and never crashes on save.
      '';
    };

    colors = lib.mkOption {
      type = tomlFormat.type;
      default = { };
      description = "Optional color theme overrides written to $XDG_CONFIG_HOME/reypanel/colors.toml.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];

    xdg.configFile."reypanel/config.toml" = lib.mkIf (cfg.settings != { }) {
      source = tomlFormat.generate "reypanel-config.toml" cfg.settings;
    };

    xdg.configFile."reypanel/colors.toml" = lib.mkIf (cfg.colors != { }) {
      source = tomlFormat.generate "reypanel-colors.toml" cfg.colors;
    };

    systemd.user.services.reypanel = lib.mkIf cfg.systemd.enable {
      Unit = {
        Description = "ReyPanel Wayland Control Center";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "${cfg.package}/bin/reypanel${lib.optionalString cfg.pillMode " --pill"}";
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install = {
        WantedBy = [ "graphical-session.target" ];
      };
    };
  };
}
