{
  description = "GEMMA3`";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.mperf-src = {
    url = "github:tmcgilchrist/mperf";
    flake = false;
  };

  outputs = { self, nixpkgs, mperf-src, ... }:
    let
      darwinSystems = [ "aarch64-darwin" ];
      packageFor = system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        pkgs.stdenv.mkDerivation {
          pname = "mperf";
          version = "0.1.0";
          src = mperf-src;

          dontConfigure = true;

          buildPhase = ''
            runHook preBuild
            $CC -O2 -Wall -Wextra -std=c11 -o mperf mperf.c
            runHook postBuild
          '';

          installPhase = ''
            runHook preInstall
            install -Dm755 mperf "$out/bin/mperf"
            runHook postInstall
          '';

          meta = {
            description = "perf stat-like hardware performance counters for macOS";
            homepage = "https://github.com/tmcgilchrist/mperf";
            license = pkgs.lib.licenses.mit;
            platforms = darwinSystems;
            mainProgram = "mperf";
          };
        };
    in
    {
    packages = nixpkgs.lib.genAttrs darwinSystems (system: {
      default = packageFor system;
      mperf = packageFor system;
    });

    defaultPackage = nixpkgs.lib.genAttrs darwinSystems packageFor;

    devShells = nixpkgs.lib.genAttrs [ "aarch64-darwin" "x86_64-linux" ] (
      system:
      let
        pkgs = import nixpkgs { inherit system; };
      in
      {
        default = pkgs.mkShell {
          packages = [
            pkgs.git
            pkgs.zig
            pkgs.fish
            pkgs.clang-tools
          ] ++ nixpkgs.lib.optionals (builtins.elem system darwinSystems) [ (packageFor system) ];
          shellHook = ''
            if [[ $- == *i* ]]; then
              exec fish
            fi
          '';
        };
      }
    );
  };
}
