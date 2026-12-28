# Shared by portable-rust, dioxus and workers. Only force Crane for cached builds,
# including when the caller uses callPackage without flakes.
{
  pkgs,
  craneLib ? import (builtins.fetchTarball {
    url = "https://github.com/ipetkov/crane/archive/692f7e9ef2ece8125b466f66f2af532b3edaed0d.tar.gz";
    sha256 = "sha256-lWhBbBvC05/xwivKBBiM2YNizpmgqCgyOIzomvRuwxs=";
  }) { inherit pkgs; },
}:
{
  build,
  buildDeps ? build,
  prepareDummy ? _: "",
  targetDir ? args: if args.cargoRoot or null == null then "target" else "${args.cargoRoot}/target",
}:
let
  inherit (pkgs) lib;
  options = [
    "cacheDependencies"
    "cargoArtifacts"
    "dummySrc"
  ];
  # mkDummySrc only copies a lock at the source root. Nixpkgs checks the
  # workspace's own lock, which may be nested below it.
  dummy =
    args:
    let
      root = args.cargoRoot or null;
      lock =
        args.cargoLock.lockFile or (
          if args ? cargoLock.lockFileContents then
            pkgs.writeText "Cargo.lock" args.cargoLock.lockFileContents
          else
            builtins.path {
              name = "Cargo.lock";
              # Read from the checkout, not a filtered store path that
              # doesn't exist yet during `nix flake check --no-build`.
              path = "${toString (args.src.origSrc or args.src)}/${root}/Cargo.lock";
            }
        );
    in
    craneLib.mkDummySrc {
      inherit (args) src;
      extraDummyScript = lib.optionalString (root != null) ''
        rm -f "$out"/${lib.escapeShellArg root}/Cargo.lock
        cp ${lock} "$out"/${lib.escapeShellArg root}/Cargo.lock
      '';
    };
  buildDepsOnly = lib.extendMkDerivation {
    constructDrv = buildDeps;
    # Application hooks may reference real sources, generated assets or
    # executables that don't exist during the dependency build.
    excludeDrvArgNames = options ++ [
      "buildPhase"
      "preBuild"
      "postBuild"
      "preInstall"
      "postInstall"
      "preFixup"
      "postFixup"
      "preInstallCheck"
      "postInstallCheck"
      "outputs"
    ];
    extendDrvArgs =
      _: args:
      {
        name = if args ? name then "${args.name}-deps" else "${args.pname}-deps-${args.version}";
        src = args.dummySrc or (dummy args);
        preBuild = lib.optionalString (!(args ? dummySrc)) (prepareDummy args);
        nativeBuildInputs = (args.nativeBuildInputs or [ ]) ++ [
          pkgs.zstd
          craneLib.installCargoArtifactsHook
        ];
        doCheck = false;
        doInstallCheck = false;
        dontFixup = true;
        installPhase = ''
          dir=${lib.escapeShellArg (targetDir args)}
          test -d "$dir"
          prepareAndInstallCargoArtifactsDir "$out" "$dir"
        '';
      }
      # With cargoHash, Nixpkgs derives the vendor directory from the build
      # name. Keep its path identical in Cargo fingerprints and panic locations.
      // lib.optionalAttrs (args.cargoHash or null != null && args.cargoDepsName or null == null) {
        cargoDepsName = args.name or "${args.pname}-${args.version}";
      };
  };
in
{
  inherit buildDepsOnly;
  build = lib.extendMkDerivation {
    constructDrv = build;
    excludeDrvArgNames = options;
    extendDrvArgs =
      _: args:
      let
        artifacts =
          args.cargoArtifacts or (if args.cacheDependencies or false then buildDepsOnly args else null);
      in
      lib.optionalAttrs (artifacts != null) {
        nativeBuildInputs = (args.nativeBuildInputs or [ ]) ++ [
          pkgs.zstd
          craneLib.inheritCargoArtifactsHook
        ];
        passthru = (args.passthru or { }) // {
          cargoArtifacts = artifacts;
        };
        # cargoSetupHook makes a writable copy without preserving mtimes.
        # Match Crane's archive epoch before applying any real vendor patches.
        prePatch = ''
          if [[ -z ''${cargoVendorDir:-} && -d ''${cargoDepsCopy:-} ]]; then
            find "$cargoDepsCopy" -type f -exec touch -d @1 {} +
          fi
        ''
        + (args.prePatch or "");
        preBuild = ''
          # Cargo target paths need not end in .rs. Refresh all local inputs
          # before extraction, excluding any in-tree vendor directory.
          prune=()
          if [[ -n ''${cargoVendorDir:-} ]]; then
            prune=(-samefile "''${cargoRoot:+$cargoRoot/}$cargoVendorDir" -prune -o)
          fi
          find . "''${prune[@]}" -type f -exec touch {} +
          inheritCargoArtifacts ${artifacts} ${lib.escapeShellArg (targetDir args)}
        ''
        + (args.preBuild or "");
      };
  };
}
