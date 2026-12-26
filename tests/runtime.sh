#!/usr/bin/env bash
# Run Linux-built artifacts on a clean runner, without installing Nix.
set -euo pipefail
dir=${1:?path to the downloaded artifacts}
arch=$(uname -m)

check_ledger() {
  local cli=$1/ledger
  chmod +x "$cli"
  "$cli" --account "cash box" 17 25 | grep -Fx '{"account":"cash box","balance":42}'
  if "$cli" --account invalid 1 not-a-number 2>/dev/null; then
    echo "Expected the CLI to reject a non-numeric amount" >&2
    exit 1
  fi
}

if [[ $(uname -s) == Darwin ]]; then
  if [[ $arch == arm64 ]]; then arch=aarch64; fi
  app="$dir/$arch-darwin"
  chmod +x "$app/probe"
  codesign --verify --strict "$app/probe"
  codesign --verify --strict "$app/probe.so"
  "$app/probe" | grep -Fx "$arch-apple-darwin"
  python3 tests/load.py "$app/probe.so"
  if [[ $arch == aarch64 ]]; then
    codesign --verify --strict "$app/ledger"
    check_ledger "$app"
  fi
else
  app="$dir/$arch-linux-glibc"
  chmod +x "$app/probe"
  "$app/probe" | grep -Fx "$arch-unknown-linux-gnu"
  python3 tests/load.py "$app/probe.so"
  if [[ $arch == x86_64 ]]; then check_ledger "$app"; fi
  app="$dir/$arch-linux-musl"
  chmod +x "$app/probe"
  "$app/probe" | grep -Fx "$arch-unknown-linux-musl"
  if [[ $arch == aarch64 ]]; then check_ledger "$app"; fi
  # An Alpine process supplies musl for dlopen; glibc Python cannot.
  docker run --rm -v "$(realpath "$app"):/app:ro" -i docker.io/library/python:3.13-alpine \
    python - /app/probe.so < tests/load.py
fi
