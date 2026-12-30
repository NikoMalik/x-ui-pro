{ lib, modulesPath, ... }:

{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
  ] ++ lib.optional (builtins.pathExists ./main-hardware.nix) ./main-hardware.nix;

  networking.hostName = "main";
  disko.devices.disk.main.device = "/dev/sda";

  xui-pro.base = {
    user = "admin";
    sshPort = 2222;
    sshKeys = [
      "ssh-ed25519 AAAA... put your public key here"
    ];
  };

  services.xui-pro = {
    enable = true;
    domain = "panel.example.com";
    realityDomain = "r.example.com";
    hysteria = true;
    timeLocation = "UTC";
  };

  system.stateVersion = "26.11";
}
