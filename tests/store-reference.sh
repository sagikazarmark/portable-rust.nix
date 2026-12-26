#!/usr/bin/env bash
# Nix checks allowedReferences after the builder exits. An in-sandbox
# testBuildFailure cannot observe that failure, so run this from the checkout.
set -euo pipefail

log=$(mktemp)
trap 'rm -f "$log"' EXIT

# The interpolations below belong to Nix, not Bash.
# shellcheck disable=SC2016
if nix build --no-link --impure --expr '
  let
    flake = builtins.getFlake (toString ./.);
    forbidden = builtins.toFile "forbidden-runtime-dependency" "leak";
  in
  flake.checks.${builtins.currentSystem}.template.overrideAttrs {
    postInstall = "echo ${forbidden} > $out/leaked-path";
  }
' >"$log" 2>&1; then
  echo "Nix accepted a release with a store reference" >&2
  exit 1
fi

if ! grep -qi 'forbidden-runtime-dependency' "$log" || ! grep -Eqi 'forbidden (reference|path)|not allowed to refer' "$log"; then
  cat "$log" >&2
  exit 1
fi
