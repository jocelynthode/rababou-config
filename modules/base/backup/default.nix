{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) types mkOption;
in
{
  options.aspects.base.backup = {
    paths = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Paths to include in backups.";
    };

    excludePaths = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Paths to exclude from backups.";
    };
  };

  config = {
    aspects.base.backup = {
      paths = [
        "/backups"
        "/home"
        "/root"
        "/var/lib"
      ];
      excludePaths = [
        "/home/*/.cache"
        "/home/*/.local/state"
        "/root/.cache"
        "/var/lib/containers"
        "/var/lib/postgresql" # Dumped to /backups/postgresql by services.postgresqlBackup
        "/var/lib/systemd/coredump"
      ]
      ++ lib.optionals config.aspects.services.ocurl.enable [
        "/var/lib/ocurl" # Dumped to /backups/ocurl via sqlite3 .backup
      ];
    };

    services.restic.backups.daily = {
      repositoryFile = config.sops.secrets."restic/repository".path;
      passwordFile = config.sops.secrets."restic/password".path;
      environmentFile = config.sops.secrets."restic/env".path;
      user = "root";
      initialize = true;
      inherit (config.aspects.base.backup) paths;
      exclude = config.aspects.base.backup.excludePaths;
      extraBackupArgs = [ "--exclude-caches" ];
      backupPrepareCommand = lib.mkIf config.aspects.services.ocurl.enable ''
        set -e
        if [ -f /var/lib/ocurl/ocurl.sqlite ]; then
          rm -f /var/tmp/ocurl.sqlite.tmp
          ${pkgs.sqlite}/bin/sqlite3 /var/lib/ocurl/ocurl.sqlite \
            ".timeout 30000" \
            ".backup '/var/tmp/ocurl.sqlite.tmp'"
          mkdir -p /backups/ocurl
          mv /var/tmp/ocurl.sqlite.tmp /backups/ocurl/ocurl.sqlite
        fi
      '';
      timerConfig = {
        # Restic backup should run after local backups (e.g. postgresqlBackup-commafeed.timer)
        OnCalendar = "*-*-* 12:00:00";
        Persistent = true;
        RandomizedDelaySec = "1800";
      };
      pruneOpts = [
        "--keep-daily 7"
        "--keep-weekly 4"
        "--keep-monthly 3"
      ];
    };

    systemd.services.restic-backups-daily = {
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
    };

    sops.secrets = {
      "restic/env".sopsFile = ../../../secrets/${config.networking.hostName}/secrets.yaml;
      "restic/password".sopsFile = ../../../secrets/${config.networking.hostName}/secrets.yaml;
      "restic/repository".sopsFile = ../../../secrets/${config.networking.hostName}/secrets.yaml;
    };
  };
}
