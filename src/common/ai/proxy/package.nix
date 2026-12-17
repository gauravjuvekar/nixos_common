{
  lib,
  buildGoModule,
}:
buildGoModule {
  pname = "ai-proxy";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./go.mod
      ./main.go
      ./main_test.go
    ];
  };

  vendorHash = null;
  env.CGO_ENABLED = 0;

  meta = {
    description = "Socket-activated HTTPS CONNECT allowlist proxy for restricted AI jails";
    platforms = lib.platforms.linux;
    mainProgram = "ai-proxy";
  };
}
