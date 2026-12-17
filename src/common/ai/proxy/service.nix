# One socket-activated proxy process for all jails; Unix permissions control access.
{
  pkgs,
  allowedDomains,
}:
let
  inherit (pkgs) lib;
  proxy = pkgs.callPackage ./package.nix { };
  configFile = pkgs.writeText "ai-proxy.json" (
    assert lib.assertMsg (lib.all (
      domain: domain != "*." && !(lib.hasInfix "*" (lib.removePrefix "*." domain))
    ) allowedDomains) "allowedDomains supports wildcards only as a leading *. before a domain";
    builtins.toJSON {
      fdName = "ai";
      inherit allowedDomains;
    }
  );
in
{
  inherit proxy configFile;
  sockets.ai-proxy = {
    Unit.Description = "Shared restricted AI proxy socket";
    Socket = {
      ListenStream = "%t/ai-proxy/http.sock";
      SocketMode = "0600";
      DirectoryMode = "0700";
      RemoveOnStop = true;
      FileDescriptorName = "ai";
    };
    Install.WantedBy = [ "sockets.target" ];
  };
  services = {
    ai-proxy = {
      Unit = {
        Description = "Shared socket-activated proxy for restricted AI jails";
        Requires = [ "ai-proxy.socket" ];
        After = [ "ai-proxy.socket" ];
      };
      Service = {
        Type = "notify";
        ExecStart = "${lib.getExe proxy} -config ${configFile}";
        TimeoutStartSec = 10;
        Restart = "on-failure";
        UMask = "0077";
        NoNewPrivileges = true;
      };
    };
  };
}
