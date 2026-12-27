{
  config,
  lib,
  moduleContext,
  osConfig ? null,
  pkgs,
  ...
}:
let
  hostinfo =
    {
      home-manager = osConfig.hostinfo;
      nixos-system = config.hostinfo;
    }
    ."${moduleContext}";
in
{
  config =
    {
      "home-manager" = {
        home.packages = lib.lists.flatten (
          lib.lists.optionals hostinfo.isLocalGraphical [
            pkgs.baobab
          ]
          ++ lib.lists.optionals hostinfo.isLocalInteractive [
            pkgs.dust
            (pkgs.fclones.overrideAttrs (old: {
              # Non-ioctl reflink crosstests call listxattr, which fails with EOPNOTSUPP on
              # build directories that support reflinks without xattrs (no nixpkgs/upstream issue).
              checkFlags = (old.checkFlags or [ ]) ++ [
                "--skip=reflink::test::test_reflink_command_fills_file_with_content_not_ioctl_linux"
                "--skip=reflink::test::test_reflink_command_works_with_files_too_large_anyos"
              ];
            }))
          ]
        );
      };

      "nixos-system" = {
      };
    }
    ."${moduleContext}";
}
