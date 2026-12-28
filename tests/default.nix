{
  pkgs,
  portable-rust,
  rust-overlay,
}:
let
  inherit (pkgs) lib;
  inherit (pkgs.stdenv.hostPlatform) system isDarwin;
  inherit (portable-rust.lib) makePortableRustPlatform mkTarget targets;
  rustToolchain = (rust-overlay.lib.mkRustBin { } pkgs).stable.latest.minimal;
  portableRust = (makePortableRustPlatform { inherit pkgs; }).overrideScope (
    _: _: {
      inherit rustToolchain;
    }
  );
  probe = {
    pname = "portable-probe";
    version = "0.1.0";
    src = ./fixtures/probe;
    cargoLock.lockFile = ./fixtures/probe/Cargo.lock;
    buildFeatures = [ "probe" ];
    buildNoDefaultFeatures = true;
  };
  build = args: portableRust.buildRustPackage (probe // args);
  publish = system == "x86_64-linux";
  workspace = import ./workspace.nix { inherit pkgs portableRust; };
  matrix = builtins.mapAttrs (_: target: {
    binary = build { inherit target; };
    module = build (
      {
        inherit target;
        crateType = "cdylib";
        # Empty RUSTFLAGS on Linux must not override musl's dynamic CRT setting.
        RUSTFLAGS = lib.optional (target.os == "darwin") "-Clink-arg=-Wl,-install_name,probe.so";
        # Reproduce Darwin stdenv's build-host defaults even on Linux.
        postConfigure = lib.optionalString (target.os == "darwin" && !isDarwin) ''
          export MACOSX_DEPLOYMENT_TARGET=14.0 SDKROOT=/invalid/host-sdk
        '';
      }
      // lib.optionalAttrs (target.os != "windows") {
        installPath = "lib/extensions/probe.so";
      }
    );
  }) targets;
  native = matrix.${if isDarwin then system else "${system}-glibc"};
  probeArgs = probe // {
    inherit (native.binary) target;
  };
  probeDeps = portableRust.buildDepsOnly probeArgs;
  cachedProbe = portableRust.buildRustPackage (probeArgs // { cargoArtifacts = probeDeps; });
  # Changing a local build script must invalidate the application, not its
  # dependencies. The runtime check below also requires the real script to run.
  withoutScript = portableRust.buildRustPackage (
    probeArgs
    // {
      cacheDependencies = true;
      # Let Crane compose its filter on the original tree: flake check
      # --no-build does not materialize intermediate builtins.path results.
      src = lib.cleanSourceWith {
        inherit (probe) src;
        name = "probe";
        filter = path: _: baseNameOf path != "build.rs";
      };
    }
  );
  windows = matrix.x86_64-windows-msvc;
  windowsCheck = portableRust.forTarget {
    target = targets.x86_64-windows-msvc;
    allowedLibraries = [ ];
  };
  restricted = portableRust.forTarget {
    inherit (native.module) target;
    crateType = "cdylib";
    allowedLibraries = [ ];
  };
  wrongKind = portableRust.forTarget { inherit (native.module) target; };
  older = portableRust.forTarget {
    target = mkTarget {
      arch = "x86_64";
      glibc = "2.12";
    };
  };
  wrongArch = portableRust.forTarget { target = targets.aarch64-linux-glibc; };
  target = mkTarget {
    arch = "aarch64";
    glibc = "2.31";
  };
  direct = portableRust.forTarget { inherit target; };
  fails = x: !(builtins.tryEval x).success;
  template = (import ../templates/default/flake.nix).outputs {
    inherit portable-rust rust-overlay;
    inherit (portable-rust.inputs) nixpkgs;
  };
in
{
  evaluation =
    assert withoutScript.outPath != cachedProbe.outPath;
    assert withoutScript.cargoArtifacts.outPath == probeDeps.outPath;
    assert
      (portableRust.buildDepsOnly (probeArgs // { buildFeatures = [ ]; })).outPath != probeDeps.outPath;
    assert targets.x86_64-windows-msvc.rustTarget == "x86_64-pc-windows-msvc";
    assert fails (mkTarget {
      arch = "aarch64";
      os = "windows";
    });
    assert fails (mkTarget {
      arch = "x86_64";
      os = "windows";
      libc = "glibc";
    });
    assert target.cargoTarget == "aarch64-unknown-linux-gnu.2.31";
    assert direct.cargoTarget == "aarch64-unknown-linux-gnu";
    assert
      (
        (build {
          inherit target;
          pname = "old-name";
        }).overrideAttrs
          { inherit (probe) pname; }
      ).drvPath == (build { inherit target; }).drvPath;
    assert (pkgs.callPackage ../. { }).targets == targets;
    assert fails (mkTarget {
      arch = "armv7";
    });
    assert fails (mkTarget {
      arch = "aarch64";
      os = "darwin";
      libc = "musl";
    });
    assert fails (mkTarget {
      arch = "x86_64";
      glibc = "latest";
    });
    assert fails
      (build {
        inherit target;
        crateType = "rlib";
      }).drvPath;
    assert fails
      (build {
        inherit target;
        installPath = "../unowned";
      }).drvPath;
    assert fails
      (build {
        inherit target;
        crateType = "cdylib";
        bin = "foo";
      }).drvPath;
    assert fails (
      portableRust.forTarget {
        inherit target;
        allowedLibraries = "all";
      }
    );
    pkgs.runCommand "evaluate-portable-rust" { } "touch $out";
  template = template.packages.${system}.x86_64-linux-musl;
  windows = pkgs.runCommand "validate-windows-probes" { } ''
    if ( ${windowsCheck.checkArtifact "${windows.module}/lib/portable_probe.dll"} ) 2>log; then
      echo "Accepted a DLL as a Windows executable" >&2
      exit 1
    fi
    grep -F 'expected a Windows executable' log
    if ( ${windowsCheck.checkArtifact "${windows.binary}/bin/portable-probe.exe"} ) 2>log; then
      echo "The empty allowlist accepted a Windows import" >&2
      exit 1
    fi
    grep -F 'unexpected library:' log
    touch "$out"
  '';
  # Copy actual bytes. GitHub's artifact transport doesn't preserve symlinks
  # or executable bits. tests/runtime.sh restores the latter on the runner.
  artifacts = pkgs.runCommand "portable-rust-artifacts" { allowedReferences = [ ]; } (
    lib.concatMapAttrsStringSep "\n" (name: pair: ''
      install -Dm755 ${pair.binary}/${pair.binary.installPath} "$out/${name}/probe${pair.binary.target.executable}"
      install -Dm755 ${pair.module}/${pair.module.installPath} "$out/${name}/probe${
        if pair.module.target.os == "windows" then ".dll" else ".so"
      }"
    '') matrix
    + lib.optionalString publish (
      lib.concatMapAttrsStringSep "\n" (name: app: ''
        install -Dm755 ${app}/${app.installPath} "$out/${name}/ledger${app.target.executable}"
      '') workspace.apps
    )
  );
  runtime = pkgs.runCommand "load-native-library" { } ''
    ${
      if isDarwin then
        # Compare what the signed Mach-O executables do, not their signatures.
        ''
          ${native.binary}/${native.binary.installPath} | grep -Fx ${native.binary.target.rustTarget}
          ${cachedProbe}/${cachedProbe.installPath} | grep -Fx ${native.binary.target.rustTarget}
        ''
      else
        "cmp ${native.binary}/${native.binary.installPath} ${cachedProbe}/${cachedProbe.installPath}"
    }
    ${pkgs.python3}/bin/python3 ${./load.py} ${native.module}/${native.module.installPath}
    ${lib.optionalString (!isDarwin) ''
      ${matrix."${system}-musl".binary}/bin/portable-probe | grep -Fx ${
        targets."${system}-musl".rustTarget
      }
    ''}
    touch "$out"
  '';
  validation = pkgs.runCommand "reject-incompatible-artifacts" { } ''
    if ( ${restricted.checkArtifact "${native.module}/${native.module.installPath}"} ) 2>log; then
      echo "The empty allowlist accepted a system dependency" >&2
      exit 1
    fi
    grep -F 'unexpected library:' log
    if ( ${wrongKind.checkArtifact "${native.module}/${native.module.installPath}"} ) 2>log; then
      echo "Accepted a library as a binary" >&2
      exit 1
    fi
    grep -Ei 'expected .*exec' log
    if ( ${older.checkArtifact "${matrix.x86_64-linux-glibc.binary}/bin/portable-probe"} ) 2>log; then
      echo "Accepted a binary that requires newer glibc symbols" >&2
      exit 1
    fi
    grep -F 'incompatible glibc' log
    if ( ${wrongArch.checkArtifact "${matrix.x86_64-linux-glibc.binary}/bin/portable-probe"} ) 2>log; then
      echo "Accepted an x86_64 executable as ARM64" >&2
      exit 1
    fi
    grep -F 'expected aarch64' log
    touch "$out"
  '';
}
// import ./linker.nix {
  inherit
    pkgs
    portableRust
    probe
    target
    ;
  nativeTarget = native.binary.target;
}
// import ./options.nix { inherit pkgs portableRust probe; }
// lib.optionalAttrs publish {
  # With matching manifests and store timestamps Cargo can consider a
  # custom dummy executable fresh. Cargo target paths need no .rs suffix.
  customDummy =
    let
      source =
        message:
        pkgs.runCommand "probe" { } ''
          mkdir "$out"
          cp ${probe.cargoLock.lockFile} "$out/Cargo.lock"
          cat > "$out/Cargo.toml" <<'EOF'
          [package]
          name = "portable-probe"
          version = "0.1.0"
          edition = "2021"

          [[bin]]
          name = "portable-probe"
          path = "entry"
          EOF
          echo 'fn main() { println!("${message}"); }' > "$out/entry"
        '';
      app = portableRust.buildRustPackage {
        inherit (probe) pname version cargoLock;
        target = targets.x86_64-linux-musl;
        src = source "REAL";
        dummySrc = source "STUB";
        cacheDependencies = true;
      };
    in
    pkgs.runCommand "check-custom-dummy" { } ''
      ${app}/${app.installPath} | grep -Fx REAL
      touch "$out"
    '';
  inherit (workspace) reproducibility macosDeployment;
  php = import ./php.nix { inherit pkgs portableRust; };
}
