{
  config,
  lib,
  ...
}:
let
  port = 8083;
in
{
  options.aspects.services.ocurl.enable = lib.mkEnableOption "ocurl";

  config = lib.mkIf config.aspects.services.ocurl.enable {
    virtualisation.oci-containers.containers.ocurl = {
      image = "docker.brulhart.me/ocurl:latest";
      ports = [ "127.0.0.1:${toString port}:80" ];
      volumes = [ "/var/lib/ocurl:/data" ];

      # The private registry auth file is rendered from the sops secret
      # `ocurlRegistryAuth`, whose value must be base64("username:password").
      extraOptions = [
        "--authfile=${config.sops.templates."ocurl-auth.json".path}"
      ];
    };

    # UID/GID 33 is the user the app runs as inside the container.
    systemd.tmpfiles.rules = [
      "d /var/lib/ocurl 0770 33 33 -"
    ];

    services.nginx.virtualHosts = {
      "ocurl.net" = {
        forceSSL = true;
        useACMEHost = "rababou.ch";
        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString port}";
          proxyWebsockets = true;
        };
      };

      "www.ocurl.net" = {
        forceSSL = true;
        useACMEHost = "rababou.ch";
        globalRedirect = "ocurl.net";
      };
    };

    aspects.services.acme.certDomains = [
      "ocurl.net"
      "www.ocurl.net"
    ];

    sops.secrets.ocurlRegistryAuth = {
      sopsFile = ../../../secrets/${config.networking.hostName}/secrets.yaml;
      restartUnits = [ "podman-ocurl.service" ];
    };

    sops.templates."ocurl-auth.json".content = ''
      {
        "auths": {
          "docker.brulhart.me": {
            "auth": "${config.sops.placeholder.ocurlRegistryAuth}"
          }
        }
      }
    '';
  };
}
