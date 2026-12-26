{ pkgs, inputs, ... }:
{
  outputs = inputs.portable-rust.checks.${pkgs.stdenv.hostPlatform.system};
  packages = with pkgs; [
    actionlint
    deadnix
    nixfmt-tree
    rustfmt
    shellcheck
    statix
  ];
  scripts.lint.exec = ''
    set -euo pipefail
    treefmt --ci
    actionlint .github/workflows/*.yaml .depot/workflows/*.yaml
    shellcheck tests/*.sh
    git ls-files -z '*.rs' | xargs -0 rustfmt --edition 2021 --check
    statix check .
    deadnix --fail .
  '';
  enterTest = "lint";
}
