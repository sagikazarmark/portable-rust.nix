{ lib }:
let
  # Rust names the standard library, Zig additionally needs the ABI floor.
  mkTarget =
    {
      arch,
      os ? "linux",
      libc ? if os == "darwin" then "bsdlibc" else "glibc",
      glibc ? "2.28",
      macos ? "11.0",
    }:
    let
      darwin = os == "darwin";
      abi = if libc == "musl" then "musl" else "gnu";
      floor = lib.optionalString (libc == "glibc") ".${glibc}";
      system = "${arch}-${os}";
      rustTarget = if darwin then "${arch}-apple-darwin" else "${arch}-unknown-linux-${abi}";
      version = v: builtins.isString v && builtins.match "[0-9]+\\.[0-9]+(\\.[0-9]+)?" v != null;
    in
    assert lib.assertMsg (builtins.elem arch [
      "x86_64"
      "aarch64"
    ]) "mkTarget: unsupported architecture ${arch}";
    assert lib.assertMsg (
      if darwin then
        libc == "bsdlibc"
      else
        os == "linux"
        && builtins.elem libc [
          "glibc"
          "musl"
        ]
    ) "mkTarget: incompatible OS and libc: ${os}/${libc}";
    assert lib.assertMsg (libc != "glibc" || version glibc) "mkTarget: invalid glibc version";
    assert lib.assertMsg (!darwin || version macos) "mkTarget: invalid macOS version";
    {
      inherit
        arch
        os
        libc
        system
        rustTarget
        ;
      name = if darwin then system else "${system}-${libc}";
      glibc = if libc == "glibc" then glibc else null;
      macos = if darwin then macos else null;
      cargoTarget = rustTarget + floor;
      zigTarget = if darwin then "${arch}-macos.${macos}" else "${arch}-linux-${abi}${floor}";
      configureHost = if darwin then rustTarget else "${arch}-linux-${abi}";
      sharedLibrary = if darwin then ".dylib" else ".so";
    };
  presets = arch: [
    (mkTarget { inherit arch; })
    (mkTarget {
      inherit arch;
      libc = "musl";
    })
    (mkTarget {
      inherit arch;
      os = "darwin";
    })
  ];
in
{
  inherit mkTarget;
  targets = lib.listToAttrs (
    map (t: lib.nameValuePair t.name t) (
      lib.concatMap presets [
        "x86_64"
        "aarch64"
      ]
    )
  );
}
