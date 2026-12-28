# Portable Rust binaries and shared libraries

Use `buildRustPackage` when Cargo can drive the build. Use `forTarget` when
a frontend needs to run Cargo itself. Both use the same Rust toolchain,
target definitions, platform tools and installed-artifact checks.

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

## Compiled dependency cache

`cacheDependencies = true;` splits the build into two derivations. The first
compiles a minimal version of the workspace with the same driver, toolchain,
target, profile and features. The second restores the compiled dependencies,
builds the real sources and validates the installed binary or library.
Nixpkgs still handles vendoring. The adapter uses [Crane](https://crane.dev/)
for the dummy workspace and compressed Cargo artifacts.

```nix
let
  args = {
    inherit pname version src cargoLock;
    target = portableRust.targets.aarch64-linux-musl;
  };
  app = portableRust.buildRustPackage (args // { cacheDependencies = true; });
in {
  default = app;
  deps = app.cargoArtifacts;
}
```

In CI, publish the **deps** output as well as the app. It is a build input,
not part of the installed binary's runtime closure. With the packages above,
`nix build --no-link --print-out-paths .#deps | cachix push "$CACHIX_CACHE"`
publishes just the compiled dependencies. A cache that watches all builds
can publish them automatically.

Alternatively, pass `cargoArtifacts = portableRust.buildDepsOnly args;`
explicitly. `cargoArtifacts` takes precedence; `null` disables reuse.
Keep the build settings identical. The cache is opt-in and a cold build
also pays for compiling the dummy project and compressing its `target/`.

Use local sources and a lockfile. Crane inspects the workspace at evaluation
time; pass `dummySrc` for generated or fetched sources, custom layouts or
sources that need extra files. It must contain valid manifests, the matching
lockfile and stub targets. Keep source-specific hooks on the final build and
put compiler settings in `env` or the builder arguments. The dependency
build skips application build/install hooks. The default Cargo target
directory is required.

Other builders can use `portable-rust.lib.makeCargoArtifacts { inherit pkgs; }`
with `{ build, buildDeps, targetDir, prepareDummy }`. `build` and `buildDeps`
are Nixpkgs-style builders. `targetDir` and `prepareDummy` take the project
arguments and return the artifact directory and a shell snippet respectively.
The result exposes `build` and `buildDepsOnly`. The adapter accepts an optional
`craneLib` alongside `pkgs` and does not require the portable toolchain.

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
artifact with `cargo zigbuild --frozen` or `cargo xwin build --frozen` on
Windows targets. It accepts the usual vendoring inputs,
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
| `installPath` | `bin/<bin>` or `lib/lib<libName>.so` (`.dylib` on Darwin); `bin/<bin>.exe` or `lib/<libName>.dll` on Windows, relative to `$out` |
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

## Windows builds

Select `target = portableRust.targets.x86_64-windows-msvc;` or use
`portableRust.mkTarget { arch = "x86_64"; os = "windows"; }`. Both select
Rust's `x86_64-pc-windows-msvc` standard library. Pass Cargo names without
extensions to `bin` and `libName`. A custom `installPath` is used verbatim.

Building this target (including the flake checks) invokes `xwin` with
`--accept-license`. Review the [Microsoft license](https://go.microsoft.com/fwlink/?LinkId=2086102)
before building. Nix fetches the pinned Visual Studio manifest and verifies
the SDK and CRT downloads by hash. Extraction and Cargo builds run offline.
Exclude `xwin-downloads-*` and `xwin-sdk-*` from shared binary caches.
To supply an existing `xwin splat` tree containing `crt/` and `sdk/`, use
`portableRust.overrideScope (_: _: { windowsSdk = mySdk; })`.

The builder uses `clang-cl` for native code and `lld-link` for linking.
It requests a static CRT and checks the PE32+ architecture, EXE/DLL type
and imported DLLs. The default allowlist covers common Windows system DLLs;
`allowedLibraries` replaces it and matches case-insensitively on Windows.
For example, a library using an additional Windows API may need to add its
DLL alongside `kernel32.dll`, `ntdll.dll` and `api-ms-win-core-*.dll`.

## Custom frontends

`forTarget` takes `target`, optional `crateType` and `allowedLibraries`,
`driver` (default `"linker"`) and `extraTargets` (additional Rust standard
libraries, e.g. Wasm). It returns:

- `defaults`, `env`, `nativeBuildInputs`: merge with the caller's derivation.
- `toolchain`, `preBuild`: create a writable `HOME`, then run `preBuild` to
  activate Rust, check the standard libraries and prepare the selected driver.
- `cargoTarget`, `rustflags`: pass these to the frontend. The `linker` driver
  configures the target-specific linker and C tools, leaving Cargo invocation
  to the caller. `zigbuild` supplies the Cargo subcommand and the versioned
  target. On Windows, use `linker` for plain Cargo or `xwin` for `cargo xwin build`.
  Apply `rustflags` to target crates, including the static CRT setting on
  Windows and `-Ctarget-feature=-crt-static` for musl cdylibs.
- `artifactAttrs { path = "$out/server"; release = true; }`: merge the result
  into the derivation. Pass existing `postFixup` and `postInstallCheck` hooks
  to compose them. For custom phases use `stripDebug path` and `checkArtifact path`
  directly.

`mkTarget` distinguishes `rustTarget` (stdlib and Cargo output directory),
`cargoTarget` (Cargo driver), `zigTarget` (Zig with ABI floor, `null` on Windows)
and `configureHost` (Autoconf). `executable` and `sharedLibrary` are filename
suffixes. `libraryPrefix` is empty on Windows and `lib` elsewhere.

Release builds remove debug paths, renew ad hoc Mach-O signatures and reject
Nix store references. Checks inspect CPU, artifact kind and runtime libraries,
plus the ELF interpreter and glibc symbol versions or the macOS deployment
minimum. A custom library list does not relax the loader, ABI or static musl
executable requirements.
