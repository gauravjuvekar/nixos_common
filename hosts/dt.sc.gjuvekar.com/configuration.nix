{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./audio.nix
    ./hardware-configuration.nix
    ./snapper.nix
  ];

  nixpkgs.config.allowUnfree = true;
  networking.hostName = "dt";
  networking.domain = "sc.gjuvekar.com";

  hostinfo = {
    isLaptop = false;
    isLocalGraphical = true;
    isRemotelyAccessible = true;
    isNixRemoteBuilder = true;
    isWindowsMultiboot = true;
    hostname = "dt";
    domainname = "sc.gjuvekar.com";
    primaryUsername = "gaurav";
  };

  usageinfo = {
    devLangs = [
      "cxx"
      "python"
      "rust"
    ];
    devTools = [
      "binary"
      "containers"
      "crosscompile"
      "db"
      "memory"
      "network"
      "perf"
    ];
    cadTools = [
      "2d"
      "3d"
      "eda"
      "gis"
    ];
  };

  time.timeZone = "America/Los_Angeles";

  services.xserver.videoDrivers = [ "nvidia" ];
  boot.kernelPackages = pkgs.linuxPackages_latest;
  hardware.nvidia = {
    open = true;
    modesetting.enable = true;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.production;
  };

  programs.gnupg.agent = {
    enable = true;
    enableSSHSupport = true;
    pinentryPackage = pkgs.pinentry-curses;
  };

  services.gnome.gnome-keyring.enable = true;

  system.copySystemConfiguration = false;

  age.rekey.hostPubkey = lib.removeSuffix "\n" (builtins.readFile ../../keys/dt.sc.gjuvekar.com.pub);

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It's perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "26.11"; # Did you read the comment?
}
