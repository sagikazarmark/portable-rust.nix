# Frontends like dx invoke cargo rustc themselves. Exercise the build script
# with a matching host triple as well as a genuinely foreign target.
{
  pkgs,
  portableRust,
  probe,
  target,
  nativeTarget,
}:
let
  build =
    args:
    let
      direct = portableRust.forTarget args;
      library = direct.crateType == "cdylib";
      file = if library then "libportable_probe.so" else "portable-probe${args.target.executable}";
    in
    pkgs.rustPlatform.buildRustPackage (
      probe
      // direct.defaults
      // direct.artifactAttrs { path = "$out/${file}"; }
      // {
        inherit (direct) env;
        doCheck = false;
        buildPhase = ''
          export HOME="$TMPDIR/home"
          mkdir -p "$HOME"
          ${direct.preBuild}
          export RUSTFLAGS=${pkgs.lib.escapeShellArg (pkgs.lib.concatStringsSep " " direct.rustflags)}
          cargo rustc --frozen --target ${direct.cargoTarget} --release \
            ${if library then "--lib" else "--bin portable-probe"} \
            --no-default-features --features probe
        '';
        installPhase = ''
          install -Dm755 target/${direct.target.rustTarget}/release/${file} "$out/${file}"
        '';
      }
    );
in
{
  linker = build {
    inherit target;
    extraTargets = [ "wasm32-unknown-unknown" ];
  };
  linkerMuslLibrary = build {
    target = portableRust.targets.aarch64-linux-musl;
    crateType = "cdylib";
  };
  linkerWindows = build { target = portableRust.targets.x86_64-windows-msvc; };
}
// pkgs.lib.optionalAttrs (nativeTarget.rustTarget != target.rustTarget) {
  linkerNative = build { target = nativeTarget; };
}
