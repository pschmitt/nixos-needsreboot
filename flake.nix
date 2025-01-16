{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs, ... }:
    let
      # helpers for producing system-specific outputs
      supportedSystems = [
        "aarch64-linux"
        "riscv64-linux"
        "x86_64-linux"
      ];
      forEachSupportedSystem = f: nixpkgs.lib.genAttrs supportedSystems (system: f {
        pkgs = import nixpkgs { inherit system; };
      });
    in
    {
      packages = forEachSupportedSystem ({ pkgs, ... }: {
        default = pkgs.writeShellApplication rec {
          name = "nixos-needsreboot";

          runtimeInputs = [pkgs.coreutils];

          text = builtins.readFile ./${name}.sh;

          meta = with nixpkgs.lib; {
            license = licenses.gpl2Only;
            mainProgram = name;
          };
        };
      });
    };
}
