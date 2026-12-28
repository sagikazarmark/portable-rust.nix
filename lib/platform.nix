# Build-side tools only. The caller owns Cargo invocation and installation.
{
  lib,
  stdenv,
  rustPlatform,
  cargoArtifacts,
  rustToolchain ? null,
  rust-bin ? null,
  zig,
  cargo-zigbuild,
  cargo-xwin,
  windowsSdk,
  llvmPackages,
  fetchFromGitHub,
  apple-sdk,
  llvm,
  rcodesign,
  python3,
  writeShellScript,
}:
let
  # 0.24 handles rustc's linker arguments with Zig >= 0.16 on Darwin.
  # Same pin as ext-php-rs.nix until nixpkgs catches up.
  zigbuild =
    let
      pkg = cargo-zigbuild.override { inherit zig; };
    in
    if lib.versionAtLeast pkg.version "0.24" then
      pkg
    else
      pkg.overrideAttrs (
        final: old: {
          version = "0.24.1";
          src = fetchFromGitHub {
            owner = "rust-cross";
            repo = "cargo-zigbuild";
            tag = "v${final.version}";
            hash = "sha256-8kwrI0pPCfFoA9tEsle5X/BBtrHFcfw8cMvStHTYaz4=";
          };
          cargoHash = "sha256-pq09R4V0o99HvcnddaAkY4/0PUtMXL+BRg/nWvO+/GU=";
          # linker_args creates and executes temporary Zig scripts. Concurrent
          # test processes can inherit a writable descriptor and cause ETXTBSY.
          dontUseCargoParallelTests = true;
          preCheck = (old.preCheck or "") + ''
            export HOME=$(mktemp -d)
          '';
        }
      );
  toolchainFor =
    targets:
    let
      rust =
        if rustToolchain != null then
          rustToolchain
        else if rust-bin != null then
          rust-bin.stable.latest.minimal
        else
          throw "portable-rust: pass rustToolchain or apply rust-overlay for ${lib.concatStringsSep ", " targets}";
    in
    if rust ? override && lib.functionArgs rust.override ? targets then
      rust.override { inherit targets; }
    else
      rust;

  forTarget =
    {
      target,
      extraTargets ? [ ],
      crateType ? "bin",
      allowedLibraries ? null,
      driver ? "linker",
    }:
    assert lib.assertMsg (builtins.elem crateType [
      "bin"
      "cdylib"
    ]) "portable-rust: crateType must be bin or cdylib";
    assert lib.assertMsg (
      driver == "linker" || driver == target.cargoDriver
    ) "portable-rust: unsupported driver ${driver} for ${target.name}";
    assert lib.assertMsg (
      allowedLibraries == null
      || (builtins.isList allowedLibraries && lib.all builtins.isString allowedLibraries)
    ) "portable-rust: allowedLibraries must be a list of library patterns";
    let
      inherit (target) rustTarget;
      buildRust = stdenv.buildPlatform.rust;
      sameTriple = buildRust.rustcTarget == rustTarget;
      direct = driver == "linker";
      dynamicMusl = crateType == "cdylib" && target.libc == "musl";
      targets = lib.unique ([ rustTarget ] ++ extraTargets);
      toolchain = toolchainFor targets;
      darwin = target.os == "darwin";
      windows = target.os == "windows";
      suffix = lib.replaceStrings [ "-" ] [ "_" ] rustTarget;
      # Use cargo-zigbuild's compiler driver directly. This preserves the
      # caller's cargo rustc command, including any workspace/linker wrappers.
      compiler =
        command:
        writeShellScript "zig-${command}-${target.name}" ''
          exec ${lib.getExe zigbuild} zig ${command} -- -fno-sanitize=all -target ${lib.escapeShellArg target.zigTarget} "$@"
        '';
      cc = compiler "cc";
      ar = writeShellScript "zig-ar" ''exec ${lib.getExe zig} ar "$@"'';
      clang =
        if windows then
          llvmPackages.libclang
        else
          lib.findFirst (
            p: lib.getName p == "clang"
          ) (throw "portable-rust: cannot find Zig's libclang") zig.buildInputs;
    in
    {
      inherit toolchain target crateType;
      # Use the versioned triple only with cargo-zigbuild. Cargo itself and
      # the directory under target/ always use rustc's unversioned triple.
      cargoTarget = if direct then rustTarget else target.cargoTarget;
      nativeBuildInputs = lib.optional (!direct) (if windows then cargo-xwin else zigbuild);
      rustflags =
        lib.optional dynamicMusl "-Ctarget-feature=-crt-static"
        ++ lib.optionals windows [
          "-Ctarget-feature=+crt-static"
          "-Clink-arg=/Brepro"
          # Don't emit build-local PDB paths or request Microsoft's CRT PDBs.
          "-Clink-arg=/debug:none"
        ];
      defaults = {
        dontCargoUseSystemLibs = true;
        dontPatchELF = true;
        dontStrip = true;
        auditable = false;
      };
      env = {
        # Zig's input is the dev output; the shared library is in lib.
        LIBCLANG_PATH = "${clang.lib or clang}/lib";
      }
      // lib.optionalAttrs (direct && !windows) {
        "CARGO_TARGET_${lib.toUpper suffix}_LINKER" = cc;
        "CC_${suffix}" = cc;
        "CXX_${suffix}" = compiler "c++";
        "AR_${suffix}" = ar;
      }
      // lib.optionalAttrs (direct && windows) {
        "CARGO_TARGET_${lib.toUpper suffix}_LINKER" = "${llvmPackages.lld}/bin/lld-link";
        "CC_${suffix}" = "${llvmPackages.clang-unwrapped}/bin/clang-cl";
        "CXX_${suffix}" = "${llvmPackages.clang-unwrapped}/bin/clang-cl";
        "AR_${suffix}" = "${llvm}/bin/llvm-lib";
        "CFLAGS_${suffix}" = "--target=${rustTarget}";
        "CXXFLAGS_${suffix}" = "--target=${rustTarget} /EHsc";
        INCLUDE = lib.concatMapStringsSep ";" (dir: "${windowsSdk}/${dir}") [
          "crt/include"
          "sdk/include/ucrt"
          "sdk/include/um"
          "sdk/include/shared"
          "sdk/include/winrt"
        ];
        LIB = lib.concatMapStringsSep ";" (dir: "${windowsSdk}/${dir}/${target.arch}") [
          "crt/lib"
          "sdk/lib/um"
          "sdk/lib/ucrt"
        ];
      }
      // lib.optionalAttrs (!sameTriple) {
        # Project .cargo/config.toml can name a non-Nix linker for the
        # build triple. Proc macros and build scripts must still run here.
        "CARGO_TARGET_${buildRust.cargoEnvVarTarget}_LINKER" = "${stdenv.cc}/bin/cc";
      }
      // lib.optionalAttrs (sameTriple && direct) {
        # As in cargo-zigbuild, restrict the target linker to target crates.
        # Even with matching triples, build.rs must run with Nix's loader.
        __CARGO_TEST_CHANNEL_OVERRIDE_DO_NOT_USE_THIS = "nightly";
        CARGO_UNSTABLE_TARGET_APPLIES_TO_HOST = "true";
        CARGO_TARGET_APPLIES_TO_HOST = "false";
      };
      preBuild = ''
        export PATH="${toolchain}/bin:$PATH" RUSTC="${toolchain}/bin/rustc"
        ${lib.optionalString (!windows) ''export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-cache"''}
        ${lib.optionalString (windows && !direct) ''
          export PATH="$PATH:${
            lib.makeBinPath [
              llvmPackages.clang-unwrapped
              llvmPackages.lld
              llvm
            ]
          }"
          # cargo-xwin writes CMake files beside the cache. Only the SDK
          # and CRT trees are read-only; DONE records the installed arches.
          export XWIN_CACHE_DIR="$TMPDIR/cargo-xwin" XWIN_ARCH=${target.arch}
          mkdir -p "$XWIN_CACHE_DIR/xwin"
          ln -s ${windowsSdk}/{crt,sdk} "$XWIN_CACHE_DIR/xwin/"
          echo "$XWIN_ARCH" > "$XWIN_CACHE_DIR/xwin/DONE"
        ''}
        ${lib.optionalString darwin ''
          # Darwin stdenv sets these during setup, overriding derivation env.
          # Select the target SDK and deployment floor after those hooks.
          export SDKROOT=${apple-sdk.src}
          export MACOSX_DEPLOYMENT_TARGET=${lib.escapeShellArg target.macos}
        ''}
        for triple in ${lib.escapeShellArgs targets}; do
          stdlib=("$(rustc --target "$triple" --print target-libdir)"/libstd-*.rlib)
          if [[ ! -f "''${stdlib[0]}" ]]; then
            echo "portable-rust: rustToolchain needs the $triple standard library" >&2
            exit 1
          fi
        done
      '';
    }
    // import ./artifact.nix {
      inherit
        lib
        llvm
        rcodesign
        python3
        target
        crateType
        allowedLibraries
        ;
    };
  build = import ./build-rust-package.nix {
    inherit
      lib
      rustPlatform
      forTarget
      python3
      ;
  };
  builders = cargoArtifacts {
    # The driver explicitly sets CARGO_TARGET_DIR before entering a workspace.
    targetDir = _: "target";
    build = build false;
    buildDeps = build true;
  };
in
import ./targets.nix { inherit lib; }
// {
  inherit forTarget toolchainFor;
  buildRustPackage = builders.build;
  inherit (builders) buildDepsOnly;
}
