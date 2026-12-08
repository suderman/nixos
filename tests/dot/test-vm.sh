#!/usr/bin/env bash
# Run from nix develop. Uses KVM, 32 GiB sparse disk, dummy secrets, loopback SSH only.
set -euo pipefail
export DOT_TEST_REPO
DOT_TEST_REPO=$(git rev-parse --show-toplevel)
cd "$DOT_TEST_REPO"
test -w /dev/kvm
# DOT_TEST_SCHEME selects the derivation scheme under test (default 1).
export DOT_TEST_SCHEME="${DOT_TEST_SCHEME:-1}"
fixture='let f = builtins.getFlake ("git+file://" + builtins.getEnv "DOT_TEST_REPO"); p = f.nixosConfigurations.dot.pkgs; in import (f + /tests/dot/vm-fixture.nix) {flake=f; pkgs=p; lib=p.lib; scheme=builtins.fromJSON (builtins.getEnv "DOT_TEST_SCHEME");}'
nix build --impure --expr "builtins.attrValues ($fixture)" --no-link
paths=$(nix eval --impure --json --expr "builtins.mapAttrs (_: v: toString v) ($fixture)")
python=$(jq -r '.tools + "/bin/python3"' <<<"$paths")
exec "$python" tests/dot/test-vm.py "$paths"
