# portable-rust.nix

[![CI](https://img.shields.io/github/actions/workflow/status/sagikazarmark/portable-rust.nix/ci.yaml?style=flat-square)](https://github.com/sagikazarmark/portable-rust.nix/actions/workflows/ci.yaml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/sagikazarmark/portable-rust.nix/badge)](https://scorecard.dev/viewer/?uri=github.com/sagikazarmark/portable-rust.nix)

Cross-compile Rust executables and shared libraries with Nix and Zig.
Build on Linux (x86_64 or ARM64) or macOS (ARM64). Copy the resulting
files to the target machine without installing Nix there.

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

## Existing Cargo project

Add `portable-rust.url = "github:sagikazarmark/portable-rust.nix";` to
your flake inputs. With `pkgs` for the **build machine**:

```nix
{ pkgs, portable-rust }:
let
  portable = portable-rust.lib.makePortableRustPlatform {
    inherit pkgs;
    rustToolchain = (portable-rust.inputs.rust-overlay.lib.mkRustBin { } pkgs).stable.latest.minimal;
  };
in
portable.buildRustPackage {
  pname = "my-cli";
  version = "1.0.0";
  src = ./.;
  cargoLock.lockFile = ./Cargo.lock;
  target = portable.targets.aarch64-linux-glibc;
}
```

The [template](templates/default/flake.nix) shows the overlay interface:
`pkgs.portableRustPlatform` and `pkgs.buildPortableRustPackage`. For a custom
ABI floor use `portable.mkTarget { arch = "aarch64"; glibc = "2.31"; }`.

For a Rust library declaring `crate-type = ["cdylib"]`, set
`crateType = "cdylib";`. The result is `lib/lib<name>.so` or
`lib/lib<name>.dylib`. A musl shared library loads in a musl process.

## How it works

Nixpkgs' `rustPlatform.buildRustPackage` vendors dependencies and runs the
build offline. Rust supplies the target standard library, Zig supplies the
compiler and linker, and LLVM inspects the final artifact. Release outputs
must have no Nix store references. The checks enforce the CPU, loader,
shared libraries and requested ABI floor. They cannot detect dependencies
opened dynamically by your application; test on the systems you support.

Prefer vendored C dependencies. GUI applications, plugins and other software
that relies on system libraries may need their own SDK and runtime packaging.
macOS signatures are ad hoc; developer signing and notarization are separate.

See the [API guide](docs/api.md) for customizing dependencies, building a PHP
extension and using `forTarget` with a frontend that invokes Cargo itself.
See [Contributing](CONTRIBUTING.md) to run the test matrix locally.

## License

[MIT](LICENSE). The target model and Zig setup build on
[ext-php-rs.nix](https://github.com/sagikazarmark/ext-php-rs.nix).
