{
  lib,
  newScope,
  buildPackages,
  rustPlatform,
  rustToolchain ? null,
  zig,
}:
lib.makeScope newScope (self: {
  inherit rustPlatform rustToolchain zig;
  cargoArtifacts = import ./cargo-artifacts.nix { pkgs = buildPackages; };
  windowsSdk = self.callPackage ./windows-sdk.nix { };
  # Resolve tools through the scope so overrideScope affects both drivers.
  inherit (self.callPackage ./platform.nix { })
    targets
    mkTarget
    toolchainFor
    forTarget
    buildRustPackage
    buildDepsOnly
    ;
})
