{
  description = "A portable Rust CLI";
  inputs = {
    portable-rust.url = "github:sagikazarmark/portable-rust.nix";
    nixpkgs.follows = "portable-rust/nixpkgs";
    rust-overlay.follows = "portable-rust/rust-overlay";
  };
  outputs =
    {
      nixpkgs,
      portable-rust,
      rust-overlay,
      ...
    }:
    {
      packages = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ] (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system}.appendOverlays [
            rust-overlay.overlays.default
            portable-rust.overlays.default
          ];
        in
        builtins.mapAttrs (
          _: target:
          pkgs.buildPortableRustPackage {
            inherit target;
            pname = "hello";
            version = "0.1.0";
            src = pkgs.lib.cleanSource ./.;
            cargoLock.lockFile = ./Cargo.lock;
          }
        ) pkgs.portableRustPlatform.targets
      );
    };
}
