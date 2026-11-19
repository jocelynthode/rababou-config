{
  config,
  lib,
  pkgs-unstable,
  ...
}:
{
  options.aspects.services.continuwuity.enable = lib.mkEnableOption "continuwuity";

  config = lib.mkIf config.aspects.services.continuwuity.enable {

    networking.firewall = {
      allowedTCPPorts = [
        config.services.livekit.settings.rtc.tcp_port
      ];
      allowedUDPPorts = [
        config.services.livekit.settings.turn.udp_port
      ];
      allowedUDPPortRanges = [
        {
          from = config.services.livekit.settings.turn.relay_range_start;
          to = config.services.livekit.settings.turn.relay_range_end;
        }
        {
          from = config.services.livekit.settings.rtc.port_range_start;
          to = config.services.livekit.settings.rtc.port_range_end;
        }
      ];
    };

    # Restrict room creation only to rababou.ch
    systemd.services.lk-jwt-service.environment.LIVEKIT_FULL_ACCESS_HOMESERVERS = "rababou.ch";

    services = {
      livekit = {
        enable = true;
        # uses LoadCredentials from systemd
        keyFile = config.sops.secrets.livekit.path;
        settings = {
          port = 7880;
          bind_addresses = [ "" ];
          rtc = {
            tcp_port = 7881;
            port_range_start = 50100;
            port_range_end = 50200;
            use_external_ip = true;
            enable_loopback_candidate = false;
          };
          room = {
            auto_create = false;
          };
          turn = {
            enabled = true;
            udp_port = 3478;
            relay_range_start = 50300;
            relay_range_end = 50400;
            domain = "livekit.rababou.ch";
          };
        };
      };

      lk-jwt-service = {
        enable = true;
        port = 8081;
        keyFile = config.sops.secrets.livekit.path;
        livekitUrl = "wss://livekit.rababou.ch";
      };

      nginx = {
        virtualHosts = {
          "matrix.rababou.ch" = {
            http2 = false; # CVE-2026-123007
            onlySSL = true;
            useACMEHost = "rababou.ch";
            extraConfig = ''
              client_max_body_size 50m;

              access_log /var/log/nginx/continuwuity.access.log;
              error_log /var/log/nginx/continuwuity.error.log;
            '';
            locations."/" = {
              proxyPass = "http://127.0.0.1:${toString (lib.head config.services.matrix-continuwuity.settings.global.port)}";
            };
          };
          "chat.rababou.ch" = {
            http2 = false; # CVE-2026-123007
            onlySSL = true;
            useACMEHost = "rababou.ch";
            extraConfig = ''
              client_max_body_size 50m;

              access_log /var/log/nginx/sable.access.log;
              error_log /var/log/nginx/sable.error.log;

              # Dont break site reload since it's an SPA
              try_files $uri $uri/ /index.html;
            '';
            root = pkgs-unstable.sable.override {
              conf = {
                defaultHomeserver = 0;
                homeserverList = [
                  "rababou.ch"
                ];
                allowCustomHomeservers = false;
                featuredCommunities = {
                  openAsDefault = true;
                  spaces = [
                    "#community:rababou.ch"
                  ];
                };
                hashRouter = {
                  enabled = false;
                  basename = "/";
                };
                settingsDefaults = {
                  hour24Clock = true;
                };
              };
            };
          };

          # Allow the use of @username:rababou.ch instead of :matrix.rababou.ch
          "rababou.ch" = {
            http2 = false; # CVE-2026-123007
            locations = {
              "/.well-known/matrix/" = {
                proxyPass = "http://127.0.0.1:${toString (lib.head config.services.matrix-continuwuity.settings.global.port)}";
              };
            };
          };
          "livekit.rababou.ch" = {
            http2 = false; # CVE-2026-123007
            onlySSL = true;
            useACMEHost = "rababou.ch";
            extraConfig = ''
              access_log /var/log/nginx/livekit.access.log;
              error_log /var/log/nginx/livekit.error.log;
            '';
            locations = {
              "~ ^/(sfu/get|healthz|get_token)" = {
                proxyPass = "http://127.0.0.1:${toString config.services.lk-jwt-service.port}$request_uri";
                extraConfig = ''
                  proxy_buffering off;
                '';
              };
              "/" = {
                proxyPass = "http://127.0.0.1:${toString config.services.livekit.settings.port}$request_uri";
                proxyWebsockets = true;
                extraConfig = ''
                  proxy_buffering off;
                '';
              };
            };
          };
        };
      };

      matrix-continuwuity = {
        enable = true;
        package = pkgs-unstable.matrix-continuwuity;
        settings.global = {
          server_name = "rababou.ch";
          port = [ 6167 ];
          allow_announcements_check = true;
          max_request_size = 52428800;
          allow_encryption = false;
          allow_federation = true;
          forbidden_remote_server_names = [ ".*" ];
          new_user_displayname_suffix = "";
          allow_registration = false;
          allow_room_creation = false;
          url_preview_domain_contains_allowlist = [ "*" ];
          require_auth_for_profile_requests = true;
          auto_join_rooms = [ "#community:rababou.ch" ];
          forget_forced_upon_leave = true;
          trusted_servers = [ ];
          well_known = {
            client = "https://matrix.rababou.ch";
            server = "matrix.rababou.ch:443";
            support_email = "foobar@example.com";
          };
          matrix_rtc = {
            foci = [
              {
                type = "livekit";
                livekit_service_url = "https://livekit.rababou.ch";
              }
            ];
          };
        };
      };

      mautrix-discord = {
        enable = true;
        environmentFile = config.sops.secrets.mautrixDoublePuppet.path;
        settings = {
          homeserver = {
            address = "http://localhost:${toString config.services.matrix-continuwuity.settings.global.port}";
            domain = config.services.matrix-continuwuity.settings.global.server_name;
          };

          bridge = {
            double_puppet_server_map = {
              "rababou.ch" = "http://127.0.0.1:6167";
            };
            double_puppet_allow_discovery = false;
            login_shared_secret_map = {
              # Substituted by mautrix-discord-registration.service when building config.yaml
              "rababou.ch" = "as_token:$MAUTRIX_DOUBLEPUPPET";
            };
            backfill = {
              forward_limits = {
                # Initial backfill (when creating portal). 0 means backfill is disabled.
                # A special unlimited value is not supported, you must set a limit. Initial backfill will
                # fetch all messages first before backfilling anything, so high limits can take a lot of time.
                initial = {
                  dm = 10;
                  channel = 10;
                  thread = 10;
                };
                # Missed message backfill (on startup).
                # 0 means backfill is disabled, -1 means fetch all messages since last bridged message.
                # When using unlimited backfill (-1), messages are backfilled as they are fetched.
                # With limits, all messages up to the limit are fetched first and backfilled afterwards.
                missed = {
                  dm = -1;
                  channel = -1;
                  thread = -1;
                };
              };
            };
            permissions = {
              "*" = "relay";
              "rababou.ch" = "user";
              "@conduit:rababou.ch" = "admin";
              "@tekila:rababou.ch" = "admin";
            };
          };
        };
      };
    };

    # For mautrix-discord
    nixpkgs.config.permittedInsecurePackages = [
      "olm-3.2.16"
    ];

    aspects.services.acme.certDomains = [
      "matrix.rababou.ch"
      "chat.rababou.ch"
      "livekit.rababou.ch"
    ];

    sops.secrets = {
      livekit = {
        sopsFile = ../../../secrets/${config.networking.hostName}/secrets.yaml;
        restartUnits = [
          "livekit.service"
          "lk-jwt-service.service"
        ];
      };
      mautrixDoublePuppet = {
        sopsFile = ../../../secrets/${config.networking.hostName}/secrets.yaml;
        restartUnits = [
          "mautrix-discord-registration.service"
          "mautrix-discord.service"
        ];
      };
    };
  };
}
