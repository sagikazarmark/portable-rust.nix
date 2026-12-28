# portable-rust.nix

[![CI](https://img.shields.io/github/actions/workflow/status/sagikazarmark/portable-rust.nix/ci.yaml?style=flat-square)](https://github.com/sagikazarmark/portable-rust.nix/actions/workflows/ci.yaml)
[![OpenSSF Scorecard](https://api.securityscorecards.dev/projects/github.com/sagikazarmark/portable-rust.nix/badge?style=flat-square)](https://securityscorecards.dev/viewer/?uri=github.com/sagikazarmark/portable-rust.nix)

Build Rust binaries and shared libraries with Nix. Run them anywhere without Nix.

Cross-compile for Linux, macOS and Windows from Linux (x86_64 or ARM64)
or macOS (ARM64).

## Try it

```sh
nix flake init -t github:sagikazarmark/portable-rust.nix
nix build .#x86_64-linux-musl
```

`result/bin/hello` is a static Linux executable. Change the build attribute
to select a different CPU, OS or C library:

| Target | x86_64 | ARM64 |
| --- | --- | --- |
| Linux, glibc 2.28+ | `x86_64-linux-glibc` | `aarch64-linux-glibc` |
| Linux, musl | `x86_64-linux-musl` | `aarch64-linux-musl` |
| macOS 11.0+ | `x86_64-darwin` | `aarch64-darwin` |
| Windows, MSVC | `x86_64-windows-msvc` | — |

For Windows, `nix build .#x86_64-windows-msvc` produces `result/bin/hello.exe`
with the MSVC runtime linked statically. Building this target uses `xwin`
with `--accept-license` for the [Microsoft SDK and CRT](https://go.microsoft.com/fwlink/?LinkId=2086102).
See [Windows builds](docs/api.md#windows-builds) for SDK and cache details.

## Existing Cargo project

Add `portable-rust.url = "github:sagikazarmark/portable-rust.nix";` to
your flake inputs. With `pkgs` for the **build machine**:

```nix
{ pkgs, portable-rust }:
let
  portableRust = portable-rust.lib.makePortableRustPlatform {
    inherit pkgs;
    rustToolchain = (portable-rust.inputs.rust-overlay.lib.mkRustBin { } pkgs).stable.latest.minimal;
  };
in
portableRust.buildRustPackage {
  pname = "my-cli";
  version = "1.0.0";
  src = ./.;
  cargoLock.lockFile = ./Cargo.lock;
  target = portableRust.targets.aarch64-linux-glibc;
}
```

The [template](templates/default/flake.nix) shows the overlay interface:
`pkgs.portableRustPlatform` and `pkgs.buildPortableRustPackage`. For a custom
ABI floor use `portableRust.mkTarget { arch = "aarch64"; glibc = "2.31"; }`.

For a Rust library declaring `crate-type = ["cdylib"]`, set
`crateType = "cdylib";`. The result is `lib/lib<name>.so`, `lib/lib<name>.dylib`
or `lib/<name>.dll`. A musl shared library loads in a musl process.

Set `cacheDependencies = true;` to [cache compiled Cargo dependencies](docs/api.md#compiled-dependency-cache)
separately for each target, for example on ephemeral CI runners using Cachix.

## How it works

Nixpkgs' `rustPlatform.buildRustPackage` vendors dependencies and runs the
build offline. Rust supplies the target standard library. Linux and macOS
use `cargo-zigbuild`; Windows uses `cargo-xwin`, Clang and LLD.
LLVM inspects the final artifact. Release outputs
must have no Nix store references. The checks enforce the CPU, loader,
shared libraries and requested ABI floor. They cannot detect dependencies
opened dynamically by your application; test on the systems you support.

Prefer vendored C dependencies. GUI applications, plugins and other software
that relies on system libraries may need their own SDK and runtime packaging.
macOS signatures are ad hoc; developer signing and notarization are separate.

See the [API guide](docs/api.md) for customizing dependencies, building a PHP
extension and using `forTarget` with a frontend that invokes Cargo itself.

## License

[MIT](LICENSE). The target model and Zig setup build on
[ext-php-rs.nix](https://github.com/sagikazarmark/ext-php-rs.nix).
