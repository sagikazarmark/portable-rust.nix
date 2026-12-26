{
  pkgs,
  portableRust,
  probe,
}:
let
  # This is the build machine's normal Rust installation. Unlike rust-overlay,
  # it cannot add a musl standard library on demand.
  hostOnly = portableRust.overrideScope (
    _: _: {
      rustToolchain = pkgs.symlinkJoin {
        name = "host-only-rust";
        paths = [
          pkgs.cargo
          pkgs.rustc
        ];
      };
    }
  );
  musl = portableRust.targets.x86_64-linux-musl;
  # A non-default Cargo library name and the builder's default install path.
  # Exercise hook composition across the build, install and validation phases.
  library = portableRust.buildRustPackage (
    probe
    // {
      target = musl;
      crateType = "cdylib";
      libName = "probe_api";
      postPatch = ''
        substituteInPlace Cargo.toml --replace-fail '[lib]' $'[lib]\nname = "probe_api"'
        echo '#[cfg(not(probe_api))] compile_error!("missing caller rustflags");' >> src/lib.rs
      '';
      preBuild = ''
        export CARGO_ENCODED_RUSTFLAGS=$'--check-cfg=cfg(probe_api)\x1f--cfg\x1fprobe_api'
      '';
      postBuild = ''
        test -s target/${musl.rustTarget}/release/libprobe_api.so
        echo built > phases
      '';
      preInstall = "echo installing >> phases";
      postInstall = "echo installed >> phases";
      postFixup = "echo fixed >> phases";
      postInstallCheck = ''cp phases "$out/phases"'';
    }
  );
in
{
  options = pkgs.runCommand "check-builder-options" { } ''
    printf '%s\n' built installing installed fixed | diff - ${library}/phases
    test -s ${library}/lib/libprobe_api.so
    touch "$out"
  '';
  missingStdlib = pkgs.testers.testBuildFailure' {
    # The failure tester saves the log, which contains Nix store paths.
    drv = (hostOnly.buildRustPackage (probe // { target = musl; })).overrideAttrs {
      allowedReferences = null;
    };
    expectedBuilderLogEntries = [
      "portable-rust: rustToolchain needs the ${musl.rustTarget} standard library"
    ];
  };
}
