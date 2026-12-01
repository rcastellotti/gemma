{
  description = "GEMMA3`";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { nixpkgs, ... }: {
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
            pkgs.python312
          ];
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
