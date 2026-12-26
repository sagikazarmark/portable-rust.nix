{
  description = "Cross-compile portable Rust executables and shared libraries for Linux and macOS with Nix and Zig";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.rust-overlay = {
    url = "github:oxalica/rust-overlay";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nixpkgs,
      rust-overlay,
    }:
    let
      eachSystem = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
    in
    {
      lib = import ./lib/flake-lib.nix { inherit (nixpkgs) lib; };
      overlays.default = final: _: {
        portableRustPlatform = self.lib.makePortableRustPlatform { pkgs = final; };
        buildPortableRustPackage = final.portableRustPlatform.buildRustPackage;
      };
      formatter = eachSystem (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
      templates.default = {
        path = ./templates/default;
        description = "Build a Rust executable for Linux and macOS";
      };
      checks = eachSystem (
        system:
        import ./tests {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit rust-overlay;
          portable-rust = self;
        }
      );
    };
}
