{ config, lib, pkgs, ... }:

let
  cfg = config.services.xui-relay;
  cf = cfg.cloudflare;
  ge = cfg.geoExit;
  exitConf = pkgs.writeText "xray-exit.json" (builtins.toJSON {
    log.loglevel = "warning";
    inbounds = [
      {
        listen = "0.0.0.0";
        port = ge.port;
        protocol = "vless";
        settings = { clients = [ { id = "@UUID@"; flow = "xtls-rprx-vision"; } ]; decryption = "none"; };
        streamSettings = {
          network = "tcp";
          security = "reality";
          realitySettings = { target = "${ge.sni}:443"; serverNames = [ ge.sni ]; privateKey = "@PRIV@"; shortIds = [ "@SID@" ]; };
        };
      }
    ];
    outbounds = [ { tag = "direct"; protocol = "freedom"; } ];
  });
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
    geoExit = {
      enable = lib.mkEnableOption "exit for country traffic from the main server, see patch_geoexit.sh";
      mainIp = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Main server IP, only it can reach the exit port";
      };
      port = lib.mkOption {
        type = lib.types.port;
        default = 8443;
      };
      sni = lib.mkOption {
        type = lib.types.str;
        default = "ya.ru";
        description = "Site REALITY looks like, needs TLS 1.3 and h2";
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

    (lib.mkIf ge.enable {
      assertions = [
        {
          assertion = builtins.match "[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+" ge.mainIp != null;
          message = "services.xui-relay.geoExit: set mainIp";
        }
        {
          assertion = !(ge.port == 443 || ge.port == 80);
          message = "services.xui-relay.geoExit: port 80 and 443 are taken by the relay";
        }
      ];
      networking.firewall.extraCommands = "iptables -A nixos-fw -p tcp -s ${ge.mainIp} --dport ${toString ge.port} -j nixos-fw-accept";
      systemd.services.xray-exit = {
        description = "xray exit for country traffic from the main server";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          DynamicUser = true;
          StateDirectory = "xray-exit";
          StateDirectoryMode = "0700";
          RuntimeDirectory = "xray-exit";
          NoNewPrivileges = true;
          PrivateDevices = true;
          LimitNOFILE = 1048576;
          ExecStartPre = pkgs.writeShellScript "xray-exit-conf" ''
            set -e
            cd "$STATE_DIRECTORY"
            [ -s uuid ] || ${pkgs.xray}/bin/xray uuid > uuid
            [ -s private ] || ${pkgs.xray}/bin/xray x25519 | ${pkgs.gawk}/bin/awk '/^Private/{print $NF; exit}' > private
            [ -s sid ] || ${pkgs.openssl}/bin/openssl rand -hex 8 > sid
            uuid=$(cat uuid); priv=$(cat private); sid=$(cat sid)
            pbk=$(${pkgs.xray}/bin/xray x25519 -i "$priv" | ${pkgs.gawk}/bin/awk '/^(Password|Public)/{print $NF; exit}')
            ${pkgs.gnused}/bin/sed "s/@UUID@/$uuid/; s/@PRIV@/$priv/; s/@SID@/$sid/" ${exitConf} > "$RUNTIME_DIRECTORY/config.json"
            ${pkgs.xray}/bin/xray run -test -c "$RUNTIME_DIRECTORY/config.json"
            echo "sudo bash patch_geoexit.sh main -relay_ip RELAY_IP -port ${toString ge.port} -uuid $uuid -pbk $pbk -sid $sid -sni ${ge.sni} -countries ru -name ru" > main-command
            chmod 600 main-command
          '';
          ExecStart = "${pkgs.xray}/bin/xray run -c /run/xray-exit/config.json";
          Restart = "on-failure";
          RestartSec = "3s";
        };
      };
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
          PrivateDevices = true;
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
