{ config, lib, pkgs, ... }:

let
  cfg = config.services.xui-relay;
  cf = cfg.cloudflare;
  nets = if cfg.udp then "tcp,udp" else "tcp";
  xrayConf = pkgs.writeText "xray-relay.json" (builtins.toJSON {
    log.loglevel = "warning";
    inbounds = [
      {
        tag = "in-443";
        listen = "0.0.0.0";
        port = 443;
        protocol = "tunnel";
        settings = { rewriteAddress = "127.0.0.1"; rewritePort = 443; allowedNetwork = nets; };
      }
      {
        tag = "in-80";
        listen = "0.0.0.0";
        port = 80;
        protocol = "tunnel";
        settings = { rewriteAddress = "127.0.0.1"; rewritePort = 80; allowedNetwork = "tcp"; };
      }
    ];
    outbounds = [
      {
        tag = "main";
        protocol = "vless";
        settings = { address = cf.domain; port = 443; id = "@UUID@"; encryption = "none"; };
        streamSettings = {
          network = "xhttp";
          security = "tls";
          tlsSettings = { serverName = cf.domain; fingerprint = "chrome"; };
          xhttpSettings = { path = cf.path; mode = "packet-up"; };
        };
      }
    ];
  });
in
{
  options.services.xui-relay = {
    enable = lib.mkEnableOption "relay that forwards TCP and UDP 443 and TCP 80 to the main server";
    target = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Main server IP for the plain nginx relay, not used with cloudflare.enable";
    };
    udp = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Forward UDP 443 for Hysteria2";
    };
    cloudflare = {
      enable = lib.mkEnableOption "reaching the main server through Cloudflare with xray xhttp instead of its IP";
      domain = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Panel domain of the main server, orange cloud in Cloudflare";
      };
      path = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "xhttp path printed by xui-tools relay tunnel add";
      };
      uuidFile = lib.mkOption {
        type = lib.types.str;
        default = "/var/lib/xui-relay/uuid";
        description = "File with the client UUID printed by xui-tools relay tunnel add, kept out of git and the nix store";
      };
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      assertions = [
        {
          assertion = cf.enable || cfg.target != null;
          message = "services.xui-relay: set target or enable cloudflare";
        }
        {
          assertion = !cf.enable || (cf.domain != "" && lib.hasPrefix "/" cf.path);
          message = "services.xui-relay.cloudflare: set domain and path from xui-tools relay tunnel add";
        }
      ];
      networking.firewall.allowedUDPPorts = lib.optional cfg.udp 443;
      boot.kernel.sysctl = {
        "net.ipv4.ip_local_port_range" = "10240 65535";
        "net.ipv4.tcp_fin_timeout" = 15;
      };
    }

    (lib.mkIf (!cf.enable) {
      services.nginx = {
        enable = true;
        eventsConfig = "worker_connections 16384;";
        appendConfig = "worker_rlimit_nofile 200000;";
        streamConfig = ''
          server {
            listen 443 reuseport;
            proxy_pass ${cfg.target}:443;
            proxy_connect_timeout 5s;
            proxy_timeout 1h;
          }
          server {
            listen 80;
            proxy_pass ${cfg.target}:80;
            proxy_connect_timeout 5s;
            proxy_timeout 60s;
          }
          ${lib.optionalString cfg.udp ''
            server {
              listen 443 udp;
              proxy_pass ${cfg.target}:443;
              proxy_timeout 1h;
            }
          ''}
        '';
      };
      systemd.services.nginx.serviceConfig.LimitNOFILE = 200000;
    })

    (lib.mkIf cf.enable {
      systemd.services.xray-relay = {
        description = "relay to the main server through Cloudflare";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        unitConfig.ConditionPathExists = cf.uuidFile;
        serviceConfig = {
          DynamicUser = true;
          RuntimeDirectory = "xray-relay";
          LoadCredential = "uuid:${cf.uuidFile}";
          AmbientCapabilities = [ "CAP_NET_BIND_SERVICE" ];
          CapabilityBoundingSet = [ "CAP_NET_BIND_SERVICE" ];
          NoNewPrivileges = true;
          LimitNOFILE = 1048576;
          ExecStartPre = pkgs.writeShellScript "xray-relay-conf" ''
            uuid=$(${pkgs.coreutils}/bin/tr -d '[:space:]' < "$CREDENTIALS_DIRECTORY/uuid")
            ${pkgs.gnused}/bin/sed "s/@UUID@/$uuid/" ${xrayConf} > "$RUNTIME_DIRECTORY/config.json"
            ${pkgs.xray}/bin/xray run -test -c "$RUNTIME_DIRECTORY/config.json"
          '';
          ExecStart = "${pkgs.xray}/bin/xray run -c /run/xray-relay/config.json";
          Restart = "on-failure";
          RestartSec = "3s";
        };
      };
    })
  ]);
}
