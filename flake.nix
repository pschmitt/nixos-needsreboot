{
  description = "Tell whether a NixOS machine needs a reboot, and why";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forEachSystem = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forEachSystem (pkgs: {
        default = pkgs.writeShellApplication {
          name = "nixos-needsreboot";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.jq
          ];
          text = builtins.readFile ./nixos-needsreboot.sh;
          meta = {
            description = "Tell whether a NixOS machine needs a reboot, and why";
            homepage = "https://github.com/pschmitt/nixos-needsreboot";
            license = nixpkgs.lib.licenses.gpl2Only;
            mainProgram = "nixos-needsreboot";
          };
        };
      });

      checks = forEachSystem (
        pkgs:
        let
          package = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        in
        {
          build = package;
          tests =
            pkgs.runCommand "nixos-needsreboot-tests"
              {
                nativeBuildInputs = [
                  pkgs.jq
                  pkgs.shellcheck
                ];
              }
              ''
                shellcheck ${./tests/run.sh}
                bash ${./tests/run.sh} ${nixpkgs.lib.getExe package}
                touch $out
              '';
        }
      );

      formatter = forEachSystem (pkgs: pkgs.nixfmt);
    };
}
