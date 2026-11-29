{ pkgs }:
pkgs.mkShellNoCC {
  packages = with pkgs; [
    openssh
    pam_u2f
    yubikey-manager
  ];

  PKCS11_PROVIDER = "${pkgs.yubico-piv-tool.out}/lib/libykcs11.so";

  shellHook = ''
    export PAMU2FCFG_ORIGIN="pam://$(${pkgs.inetutils}/bin/hostname -f)"
  '';
}
