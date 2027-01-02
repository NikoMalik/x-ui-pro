{ config, lib, pkgs, ... }:

let
  cfg = config.services.xui-pro;
  xui = pkgs.callPackage ../pkgs/3x-ui.nix { };
  sub2singbox = pkgs.callPackage ../pkgs/sub2sing-box.nix { };
  xuiTools = pkgs.callPackage ../pkgs/xui-tools.nix { };
  xrayBin =
    if cfg.singboxCompat then "${pkgs.callPackage ../pkgs/xray-singbox-compat.nix { }}/bin/xray"
    else "${xui}/share/x-ui/bin/xray-linux-amd64";
  panelNames = [ cfg.domain ] ++ cfg.extraNames;
  siteConf = name: builtins.replaceStrings [ "@DOMAIN@" ] [ name ] (builtins.readFile ../nginx/site.conf);
  vhost = name: port: proxyProtocol: extra: {
    enableACME = true;
    forceSSL = true;
    http2 = true;
    listen = [
      { addr = "0.0.0.0"; port = 80; }
      { addr = "127.0.0.1"; inherit port proxyProtocol; ssl = true; }
    ];
    extraConfig = siteConf name + extra;
    locations."/".tryFiles = "$uri $uri/ =404";
  };
  panelVhost = name: vhost name 7443 true ''
    real_ip_header proxy_protocol;
    set_real_ip_from 127.0.0.1;
    include /var/lib/xui-pro/nginx/panel*.conf;
  '';
in
{
  options.services.xui-pro = {
    enable = lib.mkEnableOption "3x-ui panel behind nginx with REALITY, ws, trojan-gRPC, xhttp and Hysteria2";
    domain = lib.mkOption {
      type = lib.types.str;
      description = "Panel and subscription domain, A record to this server";
    };
    realityDomain = lib.mkOption {
      type = lib.types.str;
      description = "REALITY domain, A record to this server, grey cloud in Cloudflare";
    };
    extraNames = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "More names for the panel site and subscription, for example a subdomain pointing to a relay";
    };
    acmeEmail = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    hysteria = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Hysteria2 inbound on UDP 443";
    };
    clash = lib.mkOption {
      type = lib.types.enum [ "0" "1" "2" "3" "no" ];
      default = "no";
      description = "Clash template for the web sub page, same as -clash of x-ui-pro.sh";
    };
    websub = lib.mkOption {
      type = lib.types.enum [ 0 1 ];
      default = 0;
      description = "Web sub page, 0 modern, 1 classic";
    };
    singboxCompat = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Use xray 26.6.27 instead of the one bundled with 3x-ui, newer xray rejects REALITY from sing-box clients";
    };
    timeLocation = lib.mkOption {
      type = lib.types.str;
      default = "UTC";
      description = "Panel time zone, for example Europe/Berlin";
    };
  };

  config = lib.mkIf cfg.enable {
    security.acme = {
      acceptTerms = true;
      defaults.email = cfg.acmeEmail;
      certs = lib.genAttrs (panelNames ++ [ cfg.realityDomain ]) (_: {
        reloadServices = [ "x-ui" ];
      });
    };

    services.nginx = {
      enable = true;
      eventsConfig = ''
        worker_connections 16384;
        multi_accept on;
        use epoll;
      '';
      appendConfig = ''
        worker_rlimit_nofile 200000;
        worker_shutdown_timeout 30s;
      '';
      commonHttpConfig = ''
        keepalive_requests 100000;
        http2_max_concurrent_streams 512;
        ssl_session_cache shared:SSL:20m;
        ssl_session_timeout 1d;
        ssl_session_tickets off;
        open_file_cache max=200000 inactive=20s;
        open_file_cache_valid 30s;
        open_file_cache_min_uses 2;
        open_file_cache_errors on;
      '';
      streamConfig = ''
        map $ssl_preread_server_name $sni_name {
          hostnames;
          ${cfg.realityDomain} xray;
          ${lib.concatMapStrings (n: "${n} www;\n") panelNames}
          default xray;
        }
        upstream xray {
          server 127.0.0.1:8443;
        }
        upstream www {
          server 127.0.0.1:7443;
        }
        server {
          listen 443;
          proxy_protocol on;
          proxy_pass $sni_name;
          ssl_preread on;
          proxy_timeout 1h;
          proxy_connect_timeout 5s;
        }
      '';
      virtualHosts = lib.genAttrs panelNames panelVhost // {
        ${cfg.realityDomain} = vhost cfg.realityDomain 9443 false "";
      };
    };
    systemd.services.nginx = {
      after = [ "xui-pro-init.service" ];
      wants = [ "xui-pro-init.service" ];
      serviceConfig.LimitNOFILE = 200000;
    };

    systemd.tmpfiles.rules = [
      "d /usr/local/x-ui 0755 root root -"
      "d /usr/local/x-ui/bin 0755 root root -"
      "L+ /usr/local/x-ui/x-ui - - - - ${xui}/bin/x-ui"
      "d /var/log/x-ui 0750 root root -"
      "d /var/www 0755 root root -"
      "d /var/www/html 0755 root root -"
    ];

    systemd.services.xui-pro-init = {
      description = "first boot setup of 3x-ui inbounds, panel paths and nginx locations";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      before = [ "x-ui.service" ];
      unitConfig.ConditionPathExists = "!/var/lib/xui-pro/done";
      path = with pkgs; [ xui xuiTools bash coreutils gnugrep gnused gawk findutils iproute2 curl jq sqlite openssl unzip perl python3 shadow ];
      environment = {
        XUI_DOMAIN = cfg.domain;
        XUI_REALITY_DOMAIN = cfg.realityDomain;
        XUI_HYSTERIA = if cfg.hysteria then "y" else "n";
        XUI_CLASH = cfg.clash;
        XUI_WEBSUB = toString cfg.websub;
        XUI_TIME_LOCATION = cfg.timeLocation;
        XUI_SHARE = "${xui}/share/x-ui";
        XUI_BIN_FOLDER = "/usr/local/x-ui/bin";
      };
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.bash}/bin/bash ${../xui-init.sh}";
      };
      wantedBy = [ "multi-user.target" ];
    };

    systemd.services.x-ui = {
      description = "3x-ui panel";
      after = [ "network-online.target" "xui-pro-init.service" ] ++ map (n: "acme-${n}.service") (panelNames ++ [ cfg.realityDomain ]);
      wants = [ "network-online.target" ] ++ map (n: "acme-${n}.service") (panelNames ++ [ cfg.realityDomain ]);
      requires = [ "xui-pro-init.service" ];
      wantedBy = [ "multi-user.target" ];
      path = with pkgs; [ iproute2 ];
      environment = {
        XRAY_VMESS_AEAD_FORCED = "false";
        XUI_BIN_FOLDER = "/usr/local/x-ui/bin";
        XUI_DB_FOLDER = "/etc/x-ui";
        XUI_LOG_FOLDER = "/var/log/x-ui";
      };
      preStart = ''
        install -m 755 ${xrayBin} /usr/local/x-ui/bin/xray-linux-amd64
        for f in geoip.dat geosite.dat; do
          [ -e /usr/local/x-ui/bin/$f ] || install -m 644 ${xui}/share/x-ui/bin/$f /usr/local/x-ui/bin/$f
        done
      '';
      serviceConfig = {
        WorkingDirectory = "/usr/local/x-ui";
        ExecStart = "${xui}/bin/x-ui";
        ExecReload = "${pkgs.coreutils}/bin/kill -USR1 $MAINPID";
        Restart = "on-failure";
        RestartSec = "5s";
        KillMode = "mixed";
        LimitNOFILE = 1048576;
      };
    };

    systemd.services.sub2sing-box = {
      description = "sub2sing-box converter for the web sub page";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        DynamicUser = true;
        ExecStart = "${sub2singbox}/bin/sub2sing-box server --bind 127.0.0.1 --port 8080";
        Restart = "on-failure";
      };
    };

    networking.firewall.allowedUDPPorts = lib.optional cfg.hysteria 443;

    environment.systemPackages = [ xui xuiTools pkgs.unzip pkgs.python3 pkgs.perl pkgs.openssl ];
  };
}
