#!/usr/bin/env bash
set -euo pipefail

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

current_root=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f
next_root=202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f

derive_key_pair() {
  local root="$1" name="$2"
  derive hex alpha <<<"$root" | derive ssh >"$work_dir/$name"
  derive public <"$work_dir/$name" >"$work_dir/$name.pub"
}

derive_key_pair "$current_root" current
derive_key_pair "$next_root" next

"$SSHED_BIN" verify-pair "$work_dir/current" "$work_dir/current.pub"
"$SSHED_BIN" verify-pair "$work_dir/next" "$work_dir/next.pub"

if "$SSHED_BIN" verify-pair "$work_dir/current" "$work_dir/next.pub"; then
  echo "sshed accepted a mismatched explicit key pair" >&2
  exit 1
fi

mkdir "$work_dir/directory"
cp "$work_dir/current" "$work_dir/directory/id_ed25519"
cp "$work_dir/current.pub" "$work_dir/directory/id_ed25519.pub"
"$SSHED_BIN" verify "$work_dir/directory"

# Derivation v2 identities: hybrid SSH, legacy SSH and post-quantum age.
for slot in ssh-mldsa44-ed25519 ssh-ed25519 age-mlkem768x25519; do
  for root in current next; do
    root_hex="${root}_root"
    derive v2 host alpha "$slot" <<<"${!root_hex}" >"$work_dir/$root-$slot"
    derive public <"$work_dir/$root-$slot" >"$work_dir/$root-$slot.pub"
  done
  "$SSHED_BIN" verify-pair "$work_dir/current-$slot" "$work_dir/current-$slot.pub"
  if "$SSHED_BIN" verify-pair "$work_dir/current-$slot" "$work_dir/next-$slot.pub"; then
    echo "sshed accepted a mismatched $slot pair" >&2
    exit 1
  fi
done

# A comment line above an age recipient is ignored, as in age-keygen output.
{
  echo "# public key"
  cat "$work_dir/current-age-mlkem768x25519.pub"
} >"$work_dir/commented.pub"
"$SSHED_BIN" verify-pair "$work_dir/current-age-mlkem768x25519" "$work_dir/commented.pub"

# An empty placeholder key never verifies, and unsupported types are refused.
: >"$work_dir/empty"
if "$SSHED_BIN" verify-pair "$work_dir/empty" "$work_dir/current.pub"; then
  echo "sshed accepted an empty private key" >&2
  exit 1
fi
ssh-keygen -q -t ecdsa -N "" -f "$work_dir/ecdsa"
if "$SSHED_BIN" verify-pair "$work_dir/ecdsa" "$work_dir/ecdsa.pub"; then
  echo "sshed accepted an unsupported key type" >&2
  exit 1
fi

echo "sshed explicit pair tests passed"
