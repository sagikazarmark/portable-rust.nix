# Portable Rust binaries and shared libraries

Use `buildRustPackage` when Cargo can drive the build. Use `forTarget` when
a frontend needs to run Cargo itself. Both use the same Rust toolchain,
target definitions, Zig version and installed-artifact checks.

```nix
let
  portableRust = portable-rust.lib.makePortableRustPlatform { inherit pkgs rustToolchain; };
in
portableRust.buildRustPackage {
  inherit pname version src cargoLock;
  target = portableRust.targets.aarch64-linux-musl;
}
```

Use the package set **for the build machine**. Without flakes, use
`pkgs.callPackage ./path/to/portable-rust.nix { inherit rustToolchain; }`.
Supply `rustPlatform` to change the underlying
Nixpkgs builder. `rustToolchain` supplies the actual `cargo` and `rustc`; it
defaults to rust-overlay's stable minimal toolchain if `pkgs.rust-bin` exists.
Toolchains without a `targets` override must already contain the target stdlib.
The result is a Nixpkgs scope. For example, use
`portableRust.overrideScope (_: _: { zig = myZig; })` to change Zig for both
the Cargo builder and the low-level linker setup.

## What belongs here?

| Concern | Dioxus | [ext-php-rs.nix](https://github.com/sagikazarmark/ext-php-rs.nix/tree/879af563e1298dafe40bb465896f55a0a8b6dfaf/lib/build-extension) |
| --- | --- | --- |
| Cargo invocation | `dx` invokes `cargo rustc` and intercepts linking | `cargo zigbuild` configures bindgen and CMake |
| Artifact | `bin`, installed with its assets | `cdylib`, loaded into another process |
| musl | Static executable, no interpreter | Dynamic CRT, `libc.so` allowed |
| macOS | Re-sign after asset edits | Allow unresolved Zend symbols and set the module install name |
| Consumer responsibilities | CLI versions, Wasm, assets and layout | PHP headers/stubs, thread safety, Zend flags, bindings and PHP load tests |

Target selection, compilers, the SDK, ABI checks and final stripping belong
here. The PHP example below shows the integration boundary; the upstream
project still has its own implementation.

## Cargo builder

`buildRustPackage` extends `rustPlatform.buildRustPackage`. It builds one
artifact with `cargo zigbuild --frozen`. It accepts the usual vendoring inputs,
`buildAndTestSubdir`, `buildType`, `buildFeatures`, `buildNoDefaultFeatures`,
`cargoBuildFlags` and phase hooks. `doCheck` defaults to false because the
target may not run on the build machine.

| Option | Default |
| --- | --- |
| `target` | Required: a preset or `mkTarget` result |
| `cargoPackage` | `pname` |
| `crateType` | `"bin"` or set `"cdylib"` for a crate declaring that type in `Cargo.toml` |
| `bin` | Cargo package name (binary only) |
| `libName` | Cargo package name with hyphens replaced by underscores (cdylib only) |
| `installPath` | `bin/<bin>` or `lib/lib<libName>.so` (`.dylib` on Darwin), relative to `$out` |
| `allowedLibraries` | `null` selects platform defaults; a list of shell-style patterns **replaces** them |

For example, given an ext-php-rs project and `phpPlatform` from ext-php-rs.nix:

```nix
let
  target = portableRust.targets.x86_64-linux-glibc;
  headers = phpPlatform.mkPhpHeaders {
    inherit php target;
    ztsSupport = false;
  };
in
portableRust.buildRustPackage {
  inherit pname version src cargoLock target;
  crateType = "cdylib";
  installPath = "lib/php/extensions/${pname}.so";
  env.PHP = "${headers}/bin/php";
  env.PHP_CONFIG = "${headers}/bin/php-config";
  RUSTFLAGS = pkgs.lib.optionals (target.os == "darwin") [
    "-Clink-arg=-undefined"
    "-Clink-arg=dynamic_lookup"
    "-Clink-arg=-Wl,-install_name,${pname}.so"
  ];
}
```

## Custom frontends

`forTarget` takes `target`, optional `crateType` and `allowedLibraries`,
`driver` (default `"linker"`) and `extraTargets` (additional Rust standard
libraries, e.g. Wasm). It returns:

- `defaults`, `env`, `nativeBuildInputs`: merge with the caller's derivation.
- `toolchain`, `preBuild`: create a writable `HOME`, then run `preBuild` to
  activate Rust, check the standard libraries and set the Zig cache directory.
- `cargoTarget`, `rustflags`: pass these to the frontend. The `linker` driver
  configures the target-specific linker and C tools, leaving Cargo invocation
  to the caller. `zigbuild` supplies the Cargo subcommand and the versioned
  target. For musl cdylibs, apply `-Ctarget-feature=-crt-static` to target crates.
- `artifactAttrs { path = "$out/server"; release = true; }`: merge the result
  into the derivation. Pass existing `postFixup` and `postInstallCheck` hooks
  to compose them. For custom phases use `stripDebug path` and `checkArtifact path`
  directly.

`mkTarget` distinguishes `rustTarget` (stdlib and Cargo output directory),
`cargoTarget` (zigbuild), `zigTarget` (Zig with ABI floor) and `configureHost`
(Autoconf). `sharedLibrary` is the target's `.so` or `.dylib` suffix.

Release builds remove debug paths, renew ad hoc Mach-O signatures and reject
Nix store references. Checks inspect CPU, artifact kind and runtime libraries,
plus the ELF interpreter and glibc symbol versions or the macOS deployment
minimum. A custom library list does not relax the loader, ABI or static musl
executable requirements.
