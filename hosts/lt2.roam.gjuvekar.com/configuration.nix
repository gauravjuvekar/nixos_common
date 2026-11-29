{ pkgs, ... }: {
  imports = [
    ./hardware-configuration.nix
    ./snapper.nix
  ];

  nixpkgs.config.allowUnfree = true;

  hostinfo = {
    isRemotelyAccessible = false;
    useNixRemoteBuilder = true;
    isLaptop = true;
    hostname = "lt2";
    domainname = "roam.gjuvekar.com";
    primaryUsername = "gaurav";
  };

  usageinfo = {
    devLangs = [
      "cxx"
      "python"
      "rust"
    ];
    devTools = [
      "db"
    ];
    cadTools = [
      "2d"
    ];
  };

  networking.hostName = "lt2";
  networking.domain = "roam.gjuvekar.com";

  time.timeZone = "America/Los_Angeles";

  programs.gnupg.agent = {
    enable = true;
    enableSSHSupport = true;
    pinentryPackage = pkgs.pinentry-curses;
  };

  programs.captive-browser.interface = "wlp0s20f3";

  networking.nameservers = [
    "1.1.1.1#cloudflare-dns.com"
    "8.8.8.8#dns.google"
    "2606:4700:4700::1111#cloudflare-dns.com"
    "2001:4860:4860::8888#dns.google"
  ];

  services.resolved = {
    enable = true;
    settings.Resolve.DNSOverTLS = true;
  };

  services.gnome.gnome-keyring.enable = true;

  system.copySystemConfiguration = false;

  age.rekey.hostPubkey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAax1ZKIUjYddougXLZ2HSU+6s17YLg6N+cFq3DN+kQ0 root@nixos";

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It's perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "26.05"; # Did you read the comment?
}
