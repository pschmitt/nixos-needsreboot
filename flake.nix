{
  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
  };

  outputs = { self, nixpkgs, ... }:
    let
      # helpers for producing system-specific outputs
      supportedSystems = nixpkgs.lib.systems.flakeExposed;
      forEachSystem = f: nixpkgs.lib.genAttrs supportedSystems (system: f {
        pkgs = nixpkgs.legacyPackages.${system};
      });
    in
    {
      packages = forEachSystem ({ pkgs, ... }: {
        default = pkgs.writeShellApplication rec {
          name = "nixos-needsreboot";

          runtimeInputs = [ pkgs.coreutils ];

          text = builtins.readFile ./${name}.sh;

          meta = with nixpkgs.lib; {
            license = licenses.gpl2Only;
            mainProgram = name;
          };
        };
      });

      formatter = forEachSystem ({ pkgs }: pkgs.nixpkgs-fmt);

      checks = forEachSystem ({ pkgs }: {
        build = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        formatting = pkgs.runCommandLocal "fmt-check"
          {
            src = ./.;
            nativeBuildInputs = [ pkgs.nixpkgs-fmt ];
          } ''
          cd "$src"
          nixpkgs-fmt --check .
          mkdir $out
        '';
      });
    };
}
