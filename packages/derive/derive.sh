#! /usr/bin/env bash
set -euo pipefail

# ---------------------------------------------------------------------
# MAIN
# ---------------------------------------------------------------------
main() {

  local cmd="${1-}"
  shift

  # Print the public file table without reading standard input
  if [[ $cmd == files ]]; then
    derive_files "$@"
    return
  fi

  # If standard input is missing, change cmd to help
  local input
  input="$([ -t 0 ] || cat)"
  [[ -z $input ]] && cmd="help"

  case "$cmd" in
  hex | h)
    derive_hex "$@" <<<"$input"
    ;;
  public | p)
    derive_public "$@" <<<"$input"
    ;;
  v2)
    python3 "${path_to_v2_py-}" "$@" <<<"$input"
    ;;
  id)
    derive_id "$@" <<<"$input"
    ;;
  files)
    derive_files "$@"
    ;;
  help | *)
    derive_help
    ;;
  esac

}

# ---------------------------------------------------------------------
# HELP
# ---------------------------------------------------------------------
# The identity table: one scheme-neutral name for every derived item, mapped
# to the commands of a derivation scheme. Scheme 2 is v2 (secrets/README.md).
#   master fleet age          the master age identity
#   host NAME ssh             SSH host key (ML-DSA-44 + Ed25519)
#   host NAME ssh-legacy      Ed25519 host key
#   host NAME age             host age identity (ML-KEM-768 + X25519)
#   host NAME machine-id      /etc/machine-id
#   user NAME ssh|ssh-legacy|age
#   user NAME ssh-ecdsa       ECDSA P-384 key, for services that accept only NIST curves or RSA
#   user NAME password-salt   mkpasswd salt
#   secret SALT value [LEN]   a service value
derive_id() {
  local scheme="${1-}" kind="${2-}" subject="${3-}" slot="${4-}" length="${5-}"
  local input
  input="$(cat)"
  case "$scheme:$kind:$slot" in
  2:master:age | 2:host:age | 2:user:age)
    python3 "${path_to_v2_py-}" "$kind" "$subject" age-mlkem768x25519 <<<"$input"
    ;;
  2:host:ssh | 2:user:ssh)
    python3 "${path_to_v2_py-}" "$kind" "$subject" ssh-mldsa44-ed25519 <<<"$input"
    ;;
  2:host:ssh-legacy | 2:user:ssh-legacy)
    python3 "${path_to_v2_py-}" "$kind" "$subject" ssh-ed25519 <<<"$input"
    ;;
  2:user:ssh-ecdsa) python3 "${path_to_v2_py-}" user "$subject" ssh-ecdsa-p384 <<<"$input" ;;
  2:host:machine-id) python3 "${path_to_v2_py-}" host "$subject" machine-id 32 <<<"$input" ;;
  2:user:password-salt) python3 "${path_to_v2_py-}" user "$subject" password-salt 16 <<<"$input" ;;
  2:secret:value) python3 "${path_to_v2_py-}" secret "$subject" value "${length:-64}" <<<"$input" ;;
  *) false ;;
  esac || {
    echo "derive id: cannot derive '$*'" >&2
    return 1
  }
}

# Public files in hosts/<host>/, users/<user>/ and secrets/, with the slot each
# is derived from. lib/identities.nix holds the same names for Nix; the
# identity-tools check keeps the two in step.
derive_files() {
  case "${1-}:${2-}" in
  2:host) printf '%s\n' "ssh_host_key.pub ssh" "ssh_host_legacy_key.pub ssh-legacy" "age.pub age" ;;
  2:user) printf '%s\n' "id_primary.pub ssh" "id_legacy.pub ssh-legacy" "id_ecdsa.pub ssh-ecdsa" "id_age.pub age" ;;
  2:master) printf '%s\n' "id_age.pub age" ;;
  # The host age identity under the persistent storage path
  2:host-age) printf '%s\n' "etc/age/identity age" ;;
  *)
    echo "derive files: unknown scheme or kind '$*'" >&2
    return 1
    ;;
  esac
}

derive_help() {
  cat <<EOF
Usage: derive FORMAT [ARGS] <<<123

  hex                            canonical 64-character hex of a hex, base64 or 32-byte root
  public [COMMENT]               public half of an age identity or SSH private key
  v2 KIND SUBJECT SLOT [LEN]
  id SCHEME KIND SUBJECT SLOT [LEN]
  files SCHEME KIND              (no input) files of host, user, master or host-age: FILE SLOT
  help
EOF
}

# ---------------------------------------------------------------------
# DERIVE_HEX
# ---------------------------------------------------------------------
derive_hex() {

  # Exit if standard input is missing
  local input
  input="$([ -t 0 ] || cat)"
  [[ -z $input ]] && exit 0

  python3 "${path_to_hex_py-}" <<<"$input"

}

# ---------------------------------------------------------------------
# DERIVE_PUBLIC
# ---------------------------------------------------------------------
derive_public() {

  # Exit if standard input is missing
  local input
  input="$([ -t 0 ] || cat)"
  [[ -z $input ]] && exit 0

  # If age identity detected, extract recipient from secret and output
  if grep -q "AGE-SECRET-KEY" <<<"$input"; then
    age-keygen -y <<<"$input"

  # If ssh ed25519 detected, extract public key from secret and output
  elif grep -q "OPENSSH PRIVATE KEY" <<<"$input"; then
    local comment="${1-}" # optional ssh comment
    xargs <<<"$(ssh-keygen -y -f <(echo "$input") | cut -d ' ' -f 1,2) $comment"

  # Fallback on echoing the input to output
  else
    echo "$input"
  fi

}

main "${@-}"
