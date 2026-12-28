# Build one Cargo target, keeping buildRustPackage's vendoring and phase hooks.
{
  lib,
  rustPlatform,
  forTarget,
  python3,
}:
depsOnly:
lib.extendMkDerivation {
  constructDrv = rustPlatform.buildRustPackage;
  excludeDrvArgNames = [
    "target"
    "crateType"
    "allowedLibraries"
    "cargoPackage"
    "bin"
    "libName"
    "installPath"
  ];
  extendDrvArgs =
    finalAttrs:
    {
      target,
      crateType ? "bin",
      allowedLibraries ? null,
      cargoPackage ? finalAttrs.pname,
      bin ? cargoPackage,
      libName ? lib.replaceStrings [ "-" ] [ "_" ] cargoPackage,
      buildType ? "release",
      cargoRoot ? null,
      buildAndTestSubdir ? cargoRoot,
      nativeBuildInputs ? [ ],
      env ? { },
      passthru ? { },
      ...
    }@args:
    let
      build = forTarget {
        inherit target crateType allowedLibraries;
        driver = target.cargoDriver;
      };
      windows = target.cargoDriver == "xwin";
      targetFlags = "CARGO_TARGET_${
        lib.toUpper (lib.replaceStrings [ "-" ] [ "_" ] target.rustTarget)
      }_RUSTFLAGS";
      # Cargo gives encoded flags precedence over xwin's target rustflags.
      # A target array merges with xwin's flags and preserves spaces inside
      # individual arguments, which a conversion to RUSTFLAGS would lose.
      xwinEncodedFlags = ''
        if [[ -n $CARGO_ENCODED_RUSTFLAGS ]]; then
          callerFlags=$(${python3}/bin/python3 -c '
        import json, os
        print(json.dumps(os.environ["CARGO_ENCODED_RUSTFLAGS"].split("\x1f"), ensure_ascii=False))
        ')
          flags+=("--config=target.${target.rustTarget}.rustflags=$callerFlags")
        fi
        unset CARGO_ENCODED_RUSTFLAGS
        export RUSTFLAGS=${lib.escapeShellArg (lib.concatStringsSep " " build.rustflags)}
      '';
      library = crateType == "cdylib";
      file =
        if library then
          "${target.libraryPrefix}${libName}${target.sharedLibrary}"
        else
          "${bin}${target.executable}";
      profile =
        if
          builtins.elem buildType [
            "dev"
            "debug"
          ]
        then
          "debug"
        else
          buildType;
      source = "target/${target.rustTarget}/${profile}/${file}";
      # The path can depend on finalAttrs.pname. Validate the value, not
      # the attribute set that must exist before finalAttrs can be read.
      dest =
        let
          path = args.installPath or (if library then "lib/${file}" else "bin/${file}");
        in
        assert lib.assertMsg (
          builtins.match "[a-zA-Z0-9_+.-]+(/[a-zA-Z0-9_+.-]+)*" path != null
          && !builtins.elem ".." (lib.splitString "/" path)
        ) "portable-rust: installPath must be relative to the output";
        path;
      select =
        if library then
          [ "--lib" ]
        else
          [
            "--bin"
            bin
          ];
    in
    assert lib.assertMsg (
      if library then !(args ? bin) else !(args ? libName)
    ) "portable-rust: use bin for a binary and libName for a cdylib";
    build.defaults
    // lib.optionalAttrs (!depsOnly) (
      build.artifactAttrs {
        path = "$out/${dest}";
        release = profile != "debug";
        postFixup = args.postFixup or "";
        postInstallCheck = args.postInstallCheck or "";
      }
    )
    // {
      inherit buildAndTestSubdir;
      nativeBuildInputs = build.nativeBuildInputs ++ nativeBuildInputs;
      env = build.env // env;
      doCheck = args.doCheck or false;
      buildPhase =
        args.buildPhase or ''
          export HOME="$TMPDIR/home"
          mkdir -p "$HOME"
          ${build.preBuild}
          runHook preBuild
          (
            export CARGO_TARGET_DIR="$PWD/target"
            ${lib.optionalString (buildAndTestSubdir != null) "cd ${lib.escapeShellArg buildAndTestSubdir}"}
            flags=(--frozen -j "$NIX_BUILD_CORES" --target ${lib.escapeShellArg build.cargoTarget}
              --package ${lib.escapeShellArg cargoPackage} ${lib.escapeShellArgs select})
            if [[ "$cargoBuildType" != debug ]]; then
              flags+=(--profile "$cargoBuildType")
            fi
            if [[ -n ''${cargoBuildNoDefaultFeatures:-} ]]; then
              flags+=(--no-default-features)
            fi
            if [[ -n ''${cargoBuildFeatures:-} ]]; then
              flags+=("--features=$(concatStringsSep "," cargoBuildFeatures)")
            fi
            ${lib.optionalString (build.rustflags != [ ]) ''
              # Even an empty RUSTFLAGS (e.g. RUSTFLAGS = []) overrides
              # Cargo target config. Append to whichever source Cargo reads.
              if [[ -v CARGO_ENCODED_RUSTFLAGS ]]; then
                ${
                  if windows then
                    xwinEncodedFlags
                  else
                    lib.concatMapStringsSep "\n" (flag: ''
                      if [[ -n $CARGO_ENCODED_RUSTFLAGS ]]; then
                        CARGO_ENCODED_RUSTFLAGS+=$'\x1f'
                      fi
                      export CARGO_ENCODED_RUSTFLAGS+=${lib.escapeShellArg flag}
                    '') build.rustflags
                }
              elif [[ -v RUSTFLAGS ]]; then
                export RUSTFLAGS="$RUSTFLAGS ${lib.concatStringsSep " " build.rustflags}"
              else
                ${
                  if windows then
                    # xwin needs to see +crt-static before Cargo reads --config
                    # to select the matching CMake runtime and UCRT libraries.
                    ''export ${targetFlags}+=" ${lib.concatStringsSep " " build.rustflags}"''
                  else
                    "flags+=(${lib.escapeShellArg "--config=target.${target.rustTarget}.rustflags=${builtins.toJSON build.rustflags}"})"
                }
              fi
            ''}
            concatTo flags cargoBuildFlags
            cargo ${if windows then "xwin build" else "zigbuild"} "''${flags[@]}"
          )
          runHook postBuild
        '';
      installPhase =
        args.installPhase or ''
          runHook preInstall
          install -Dm755 ${lib.escapeShellArg source} "$out/${dest}"
          runHook postInstall
        '';
      passthru = passthru // {
        inherit target crateType;
        installPath = dest;
      };
    };
}
