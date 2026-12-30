{ config, lib, pkgs, ... }:

let
  cfg = config.xui-pro.base;
in
{
  options.xui-pro.base = {
    user = lib.mkOption {
      type = lib.types.str;
      default = "admin";
      description = "Login user with sudo, root login over SSH is off";
    };
    sshKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Public SSH keys of the login user";
    };
    sshPort = lib.mkOption {
      type = lib.types.port;
      default = 22;
    };
  };

  config = {
    assertions = [
      {
        assertion = cfg.sshKeys != [ ];
        message = "set xui-pro.base.sshKeys, password login over SSH is off";
      }
    ];

    nix.settings = {
      experimental-features = [ "nix-command" "flakes" ];
      trusted-users = [ cfg.user ];
    };
    nix.gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };

    users.users.${cfg.user} = {
      isNormalUser = true;
      extraGroups = [ "wheel" ];
      openssh.authorizedKeys.keys = cfg.sshKeys;
    };
    security.sudo.wheelNeedsPassword = false;

    services.openssh = {
      enable = true;
      ports = [ cfg.sshPort ];
      openFirewall = true;
      settings = {
        PermitRootLogin = "no";
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        X11Forwarding = false;
        MaxAuthTries = 3;
      };
    };

    networking.firewall.enable = true;
    networking.firewall.allowedTCPPorts = [ 80 443 ];

    boot.kernelModules = [ "tcp_bbr" "nf_conntrack" ];
    boot.blacklistedKernelModules = [ "sctp" ];
    boot.kernel.sysctl = {
      "net.core.default_qdisc" = "fq";
      "net.ipv4.tcp_congestion_control" = "bbr";
      "fs.file-max" = 2097152;
      "net.core.rmem_max" = 67108864;
      "net.core.wmem_max" = 67108864;
      "net.ipv4.tcp_rmem" = "4096 131072 67108864";
      "net.ipv4.tcp_wmem" = "4096 16384 67108864";
      "net.ipv4.tcp_notsent_lowat" = 131072;
      "net.ipv4.tcp_mtu_probing" = 1;
      "net.ipv4.tcp_slow_start_after_idle" = 0;
      "net.ipv4.tcp_tw_reuse" = 1;
      "net.ipv4.tcp_fastopen" = 3;
      "net.ipv4.tcp_syncookies" = 1;
      "net.core.somaxconn" = 65535;
      "net.core.netdev_max_backlog" = 65536;
      "net.ipv4.tcp_max_syn_backlog" = 16384;
      "net.ipv4.tcp_keepalive_time" = 120;
      "net.ipv4.tcp_keepalive_intvl" = 30;
      "net.ipv4.tcp_keepalive_probes" = 3;
      "vm.swappiness" = 20;
      "net.netfilter.nf_conntrack_max" = 262144;
      "net.netfilter.nf_conntrack_tcp_timeout_established" = 7200;
      "net.netfilter.nf_conntrack_tcp_timeout_time_wait" = 30;
    };

    zramSwap.enable = true;
    time.timeZone = lib.mkDefault "UTC";

    environment.systemPackages = with pkgs; [
      curl
      jq
      sqlite
      htop
      dig
      netcat-openbsd
      tcpdump
      git
    ];
  };
}
