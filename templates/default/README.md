# A portable Rust CLI

Build `nix build .#x86_64-linux-musl` and copy `result/bin/hello` to a
64-bit Intel or AMD Linux machine. Use `nix flake show` for the other
targets. Update `pname`, `version` and `Cargo.lock` when replacing the example.
