{
  lib,
  pkgs,
  modulesPath,
  ...
}:
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  # This Pi 4 already boots via UEFI and GRUB, not the NixOS SD-image loader.
  boot.loader.grub = {
    enable = true;
    device = "nodev";
    efiSupport = true;
    efiInstallAsRemovable = true;
    configurationLimit = 10;
  };
  boot.loader.efi = {
    canTouchEfiVariables = lib.mkForce false;
    efiSysMountPoint = "/boot/esp";
  };
  # Keep MD RAID disabled for the existing nested LVM layout.
  boot.swraid.enable = lib.mkForce false;

  boot.kernelPackages = pkgs.linuxPackages_latest;
  # Work around Linux 7.4 CPU 0 soft lockup when hci_uart binds to BCM2836:00 (serial0-0).
  boot.blacklistedKernelModules = [ "hci_uart" ];
  boot.initrd.availableKernelModules = [
    "vc4"
    "bcm2835_dma"
    "i2c_bcm2835"
    "usb_storage"
    "xhci_pci"
    "uas"
    "usbhid"
    "sd_mod"
    # SD key device, including the ACPI/UEFI SDHCI path.
    "sdhci"
    "sdhci_pci"
    "sdhci_acpi"
    "sdhci_iproc"
    "sdhci_pltfm"
    "mmc_block"
    # Wired recovery networking on this Pi 4.
    "genet"
    "broadcom"
  ];
  boot.initrd.kernelModules = [
    "dm-snapshot"
    "dm-integrity"
    "dm-raid"
  ];
  # The existing LUKS key derivation takes about 24 seconds on this Pi.
  boot.initrd.systemd.settings.Manager.DefaultDeviceTimeoutSec = lib.mkForce "90s";
  boot.initrd.services.lvm.enable = true;
  # The shared LVM module preserves scan_lvs = 1 in both boot stages.
  boot.supportedFilesystems = [ "btrfs" ];

  # The LV exists, but swap is disabled in the running configuration.
  swapDevices = lib.mkForce [ ];
  # Without swap (and with no slices opted in), systemd-oomd only logs a
  # degraded-mode warning. Keep its policy user for systemd's org.freedesktop.oom1.conf.
  systemd.oomd.enable = false;
  users.users.systemd-oom = {
    isSystemUser = true;
    group = "systemd-oom";
  };
  users.groups.systemd-oom = { };
  hardware.enableRedistributableFirmware = true;
  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";
  # UEFI/ACPI on the Pi 4 exposes no cpufreq interface, so cpupower always fails.
  powerManagement.cpuFreqGovernor = null;
}
