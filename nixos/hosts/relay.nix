{ lib, modulesPath, ... }:

{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
  ] ++ lib.optional (builtins.pathExists ./relay-hardware.nix) ./relay-hardware.nix;

  networking.hostName = "relay";
  disko.devices.disk.main.device = "/dev/sda";

  xui-pro.base = {
    user = "admin";
    sshPort = 2222;
    sshKeys = [
      "ssh-ed25519 AAAA... put your public key here"
    ];
  };

  services.xui-relay = {
    enable = true;
    target = "203.0.113.10";
    udp = true;
    cloudflare = {
      enable = false;
      domain = "panel.example.com";
      path = "/AbCdEf1234";
    };
    geoExit = {
      enable = false;
      mainIp = "203.0.113.10";
    };
  };

  system.stateVersion = "26.11";
}
