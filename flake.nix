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
      streamFor = system:
        let
          pkgs = import nixpkgs { inherit system; };
          streamSrc = pkgs.fetchurl {
            url = "https://www.cs.virginia.edu/stream/FTP/Code/stream.c";
            hash = "sha256-pSuuXhdb6j94MhEq+cCFratHEX99LOIZFlN5hJIxaSs=";
          };
        in
        pkgs.stdenv.mkDerivation {
          pname = "stream";
          version = "5.10";
          dontUnpack = true;
          buildPhase = ''
            runHook preBuild
            cp ${streamSrc} stream.c
            cp ${./scripts/stream_qos_main.c} stream_qos_main.c
            $CC -O3 -std=gnu11 -DSTREAM_ARRAY_SIZE=32000000 -DNTIMES=20 -I. stream_qos_main.c -o stream
            runHook postBuild
          '';
          installPhase = ''
            runHook preInstall
            install -Dm755 stream "$out/bin/stream"
            runHook postInstall
          '';
          meta = {
            description = "STREAM sustainable memory bandwidth benchmark";
            homepage = "https://www.cs.virginia.edu/stream/";
            mainProgram = "stream";
          };
        };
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
      stream = streamFor system;
    });

    defaultPackage = nixpkgs.lib.genAttrs darwinSystems packageFor;

    devShells = nixpkgs.lib.genAttrs [ "aarch64-darwin" "x86_64-linux" ] (
      system:
      let
        pkgs = import nixpkgs { inherit system; };
        stream = streamFor system;
        python = pkgs.python3.withPackages (ps: with ps; [
          ipykernel
          matplotlib
          numpy
          pandas
        ]);
      in
      {
        default = pkgs.mkShell {
          packages = [
            pkgs.git
            pkgs.zig
            pkgs.fish
            pkgs.clang-tools
            stream
            python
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
