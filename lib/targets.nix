{ lib }:
let
  defaultLibc = {
    linux = "glibc";
    darwin = "bsdlibc";
    windows = "msvc";
  };
  # Rust names the standard library, Zig additionally needs the ABI floor.
  mkTarget =
    {
      arch,
      os ? "linux",
      libc ? defaultLibc.${os} or "glibc",
      glibc ? "2.28",
      macos ? "11.0",
    }:
    let
      darwin = os == "darwin";
      windows = os == "windows";
      abi = if libc == "musl" then "musl" else "gnu";
      floor = lib.optionalString (libc == "glibc") ".${glibc}";
      system = "${arch}-${os}";
      platforms = {
        linux = {
          rustTarget = "${arch}-unknown-linux-${abi}";
          zigTarget = "${arch}-linux-${abi}${floor}";
          sharedLibrary = ".so";
        };
        darwin = {
          rustTarget = "${arch}-apple-darwin";
          zigTarget = "${arch}-macos.${macos}";
          sharedLibrary = ".dylib";
        };
        windows = {
          rustTarget = "${arch}-pc-windows-msvc";
          zigTarget = null;
          sharedLibrary = ".dll";
        };
      };
      inherit (platforms.${os}) rustTarget;
      version = v: builtins.isString v && builtins.match "[0-9]+\\.[0-9]+(\\.[0-9]+)?" v != null;
    in
    assert lib.assertMsg (builtins.elem arch [
      "x86_64"
      "aarch64"
    ]) "mkTarget: unsupported architecture ${arch}";
    assert lib.assertMsg (
      !windows || arch == "x86_64"
    ) "mkTarget: unsupported Windows architecture ${arch}";
    assert lib.assertMsg (
      defaultLibc ? ${os} && (libc == defaultLibc.${os} || (os == "linux" && libc == "musl"))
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
      cargoDriver = if windows then "xwin" else "zigbuild";
      inherit (platforms.${os}) zigTarget sharedLibrary;
      configureHost = if darwin || windows then rustTarget else "${arch}-linux-${abi}";
      executable = lib.optionalString windows ".exe";
      libraryPrefix = lib.optionalString (!windows) "lib";
    };
  presets =
    arch:
    [
      (mkTarget { inherit arch; })
      (mkTarget {
        inherit arch;
        libc = "musl";
      })
      (mkTarget {
        inherit arch;
        os = "darwin";
      })
    ]
    ++ lib.optional (arch == "x86_64") (mkTarget {
      inherit arch;
      os = "windows";
    });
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
