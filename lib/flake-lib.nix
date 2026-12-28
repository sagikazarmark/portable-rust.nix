{ lib }:
{
  inherit (import ./targets.nix { inherit lib; }) targets mkTarget;
  makeCargoArtifacts = import ./cargo-artifacts.nix;
  makePortableRustPlatform =
    { pkgs, ... }@args: pkgs.buildPackages.callPackage ./. (removeAttrs args [ "pkgs" ]);
}
