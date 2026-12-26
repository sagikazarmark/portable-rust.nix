{
  lib,
  newScope,
  rustPlatform,
  rustToolchain ? null,
  zig,
}:
lib.makeScope newScope (self: {
  inherit rustPlatform rustToolchain zig;
  # Resolve tools through the scope so overrideScope affects both drivers.
  inherit (self.callPackage ./platform.nix { })
    targets
    mkTarget
    toolchainFor
    forTarget
    buildRustPackage
    ;
})
