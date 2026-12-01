{
  description = "GEMMA3`";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    uv2nix.url = "github:pyproject-nix/uv2nix";
    pyproject-nix.url = "github:pyproject-nix/pyproject.nix";
    pyproject-nix.inputs.nixpkgs.follows = "nixpkgs";
    pyproject-build-systems.url = "github:pyproject-nix/build-system-pkgs";
    pyproject-build-systems.inputs.nixpkgs.follows = "nixpkgs";
    pyproject-build-systems.inputs.pyproject-nix.follows = "pyproject-nix";
  };

  outputs = { nixpkgs, uv2nix, pyproject-nix, pyproject-build-systems, ... }:
  let
    inherit (nixpkgs) lib;
  in {
    devShells = nixpkgs.lib.genAttrs [ "aarch64-darwin" "x86_64-linux" ] (
      system:
      let
        pkgs = import nixpkgs { inherit system; };
        coremlPython = if system == "aarch64-darwin" then
          let
            workspace = uv2nix.lib.workspace.loadWorkspace { workspaceRoot = ./.; };
            overlay = workspace.mkPyprojectOverlay { sourcePreference = "wheel"; };
            python = pkgs.python312;
            pythonBase = pkgs.callPackage pyproject-nix.build.packages { inherit python; };
            pythonSet = pythonBase.overrideScope (lib.composeManyExtensions [
              pyproject-build-systems.overlays.wheel
              overlay
            ]);
          in [ (pythonSet.mkVirtualEnv "gemma-coreml-env" workspace.deps.default) ]
        else [ ];
        python = if system == "aarch64-darwin" then [ ] else [ pkgs.python312 ];
      in
      {
        default = pkgs.mkShell {
          packages = coremlPython ++ [
            pkgs.git
            pkgs.zig
            pkgs.fish
            pkgs.clang-tools
          ] ++ python;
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
