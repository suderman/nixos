# Committed ciphertext may only use the recipient types the derivation scheme
# allows. Reads age headers only; decrypts nothing.
#
# - secrets/rotation/next/hex.age, the next root during a rotation, is always
#   encrypted to post-quantum recipients alone (mlkem768x25519).
# - Under scheme 2 every committed .age file carries only mlkem768x25519 or
#   scrypt (passphrase) stanzas, so archived copies of the public repository
#   do not fall to a future attack on X25519.
{
  pkgs,
  flake,
  ...
}:
pkgs.runCommand "age-stanzas-check" {
  scheme = toString flake.derivationScheme;
  src = ../.;
} ''
  stanzas() {
    # Header lines up to the MAC; "-> TYPE args" per recipient. rage adds
    # random "*-grease" stanzas that are not recipients.
    sed -n '1,/^---/p' "$1" | sed -n 's/^-> \([^ ]*\).*/\1/p' | grep -v -- '-grease$' | sort -u || true
  }
  status=0
  cd "$src"
  while IFS= read -r -d "" file; do
    head -c 21 "$file" | grep -q '^age-encryption.org/v1' || continue
    types="$(stanzas "$file" | tr '\n' ' ')"
    case "$file" in
    ./secrets/rotation/next/hex.age) allowed="mlkem768x25519" ;;
    *) [[ $scheme == 2 ]] || continue; allowed="mlkem768x25519 scrypt" ;;
    esac
    for type in $types; do
      if [[ " $allowed " != *" $type "* ]]; then
        echo "$file: $type recipient not allowed under scheme $scheme" >&2
        status=1
      fi
    done
  done < <(find . -name '*.age' -type f -print0)
  ((status == 0))
  touch "$out"
''
