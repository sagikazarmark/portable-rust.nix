{ lib }:
{
  inherit (import ./targets.nix { inherit lib; }) targets mkTarget;
  makePortableRustPlatform =
    { pkgs, ... }@args: pkgs.buildPackages.callPackage ./. (removeAttrs args [ "pkgs" ]);
}
