# Contributing

With [devenv](https://devenv.sh/) installed:

```sh
devenv build
devenv test
```

`devenv build` builds the flake checks for the current machine. `devenv test`
checks Nix and Rust formatting, both workflow sets, shell scripts, statix and
deadnix. Use `nix fmt` to format Nix files. To run the builds without devenv:

```sh
nix flake check --no-build --all-systems
nix flake check
```

The checks cover the overlay and template, both Cargo drivers, all six target
presets, custom ABI floors, feature selection, native loading and rejection of
invalid inputs and incompatible artifacts. Add new fixtures under `tests/fixtures`
and add them to Git before running Nix.

## Runtime tests

GitHub Actions and Depot CI build on x86_64 Linux, ARM64 Linux and ARM64
macOS. Fresh runners on all three platforms download the x86_64 Linux
build's binaries and libraries and run `bash tests/runtime.sh dist` without
installing Nix. GitHub Actions also runs the probes on Intel macOS.
Linux runners use Docker to load the musl library in Alpine. macOS runners
verify both signatures before running the binary and loading the library.

To reproduce the runtime test on a matching machine:

```sh
out=$(devenv build outputs.artifacts | jq -er '."outputs.artifacts"')
cp -RL "$out" dist
bash tests/runtime.sh dist
```

CI works without a project cache. To enable one, set `CACHIX_CACHE` as a
repository variable and `CACHIX_AUTH_TOKEN` as a secret. Pull requests never
receive the push token. Depot CI requires its GitHub App to have access to
the repository.

## Triggering Depot CI

From the repository root, use the signed-in Depot CLI to run the local
workflow, including any unpushed changes:

```sh
depot ci run --workflow .depot/workflows/ci.yaml --follow
```

Once Depot has registered the workflow on the default branch, you can
instead dispatch the published version by filename:

```sh
depot ci dispatch --repo sagikazarmark/portable-rust.nix --workflow ci.yaml --ref main
```
