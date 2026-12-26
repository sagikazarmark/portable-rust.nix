#!/usr/bin/env bash
# Run Linux-built artifacts on a clean runner, without installing Nix.
set -euo pipefail
dir=${1:?path to the downloaded artifacts}
arch=$(uname -m)
if [[ $(uname -s) == Darwin ]]; then
  if [[ $arch == arm64 ]]; then arch=aarch64; fi
  app="$dir/$arch-darwin"
  chmod +x "$app/probe"
  codesign --verify --strict "$app/probe"
  codesign --verify --strict "$app/probe.so"
  "$app/probe" | grep -Fx "$arch-apple-darwin"
  python3 tests/load.py "$app/probe.so"
else
  app="$dir/$arch-linux-glibc"
  chmod +x "$app/probe"
  "$app/probe" | grep -Fx "$arch-unknown-linux-gnu"
  python3 tests/load.py "$app/probe.so"
  app="$dir/$arch-linux-musl"
  chmod +x "$app/probe"
  "$app/probe" | grep -Fx "$arch-unknown-linux-musl"
  # An Alpine process supplies musl for dlopen; glibc Python cannot.
  docker run --rm -v "$(realpath "$app"):/app:ro" -i docker.io/library/python:3.13-alpine \
    python - /app/probe.so < tests/load.py
fi
