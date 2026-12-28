# Build the heavier workspace only on the Linux runner that publishes artifacts.
{ pkgs, portableRust }:
let
  inherit (portableRust) mkTarget targets buildRustPackage;
  common = {
    pname = "ledger-release";
    version = "0.1.0";
    src = pkgs.lib.fileset.toSource {
      root = ./fixtures;
      fileset = ./fixtures/workspace;
    };
    cargoRoot = "workspace";
    cargoPackage = "ledger-cli";
    bin = "ledger";
    buildType = "dist";
    cargoBuildFlags = [ "--features=json" ];
    installPath = "libexec/ledger";
  };
  locked = common // {
    cargoLock.lockFile = ./fixtures/workspace/Cargo.lock;
  };
  glibc = mkTarget {
    arch = "x86_64";
    glibc = "2.31";
  };
  darwin = mkTarget {
    arch = "aarch64";
    os = "darwin";
    macos = "12.0";
  };
  apps = {
    x86_64-linux-glibc = buildRustPackage (locked // { target = glibc; });
    aarch64-linux-musl = buildRustPackage (
      common
      // {
        target = targets.aarch64-linux-musl;
        cacheDependencies = true;
        cargoHash = "sha256-OCj06LZNhM0SD7/SWyyDiKi+9MhDupoUmvaBRuSCRPw=";
        buildAndTestSubdir = "workspace/cli";
      }
    );
    aarch64-darwin = buildRustPackage (locked // { target = darwin; });
    x86_64-windows-msvc = buildRustPackage (locked // { target = targets.x86_64-windows-msvc; });
  };
  # A distinct derivation forces a second build with a different output path.
  # Keep the vendor layout identical: Rust embeds it in panic locations.
  rebuilt = buildRustPackage (
    locked
    // {
      target = glibc;
      cacheDependencies = true;
      preBuild = ''
        test -n "$(find target/${glibc.rustTarget}/dist -name 'libserde-*.rlib' -print -quit)"
        touch before-build
      '';
      postBuild = ''
        test -z "$(find target -name 'libserde-*.rlib' -newer before-build -print -quit)"
      '';
    }
  );
  defaultDarwin = portableRust.forTarget { target = targets.aarch64-darwin; };
in
{
  inherit apps;
  reproducibility =
    assert apps.x86_64-linux-glibc.drvPath != rebuilt.drvPath;
    assert
      apps.aarch64-linux-musl.cargoDeps.outPath
      == apps.aarch64-linux-musl.cargoArtifacts.cargoDeps.outPath;
    pkgs.runCommand "compare-ledger-builds" { } ''
      cmp ${apps.x86_64-linux-glibc}/${common.installPath} ${rebuilt}/${common.installPath}
      touch "$out"
    '';
  # The normal install check accepts anything at or below 12.0. Also verify
  # that requesting 12.0 actually changed the default deployment target.
  macosDeployment = pkgs.runCommand "check-macos-deployment" { } ''
    if ( ${defaultDarwin.checkArtifact "${apps.aarch64-darwin}/${common.installPath}"} ) 2>log; then
      echo "The macOS 12 binary passed the macOS 11 check" >&2
      exit 1
    fi
    grep -F 'minimum macOS 12.0 exceeds requested 11.0' log
    touch "$out"
  '';
}
