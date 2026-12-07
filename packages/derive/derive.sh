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
  age | a)
    derive_age "$@" <<<"$input"
    ;;
  hex | h)
    derive_hex "$@" <<<"$input"
    ;;
  public | p)
    derive_public "$@" <<<"$input"
    ;;
  ssh | s)
    derive_ssh "$@" <<<"$input"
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
# to the commands of derivation scheme 1 (v1, Ed25519) or 2 (v2, hybrid).
#   master fleet age          the master age identity
#   host NAME ssh             SSH host key (scheme 2: ML-DSA-44 + Ed25519)
#   host NAME ssh-legacy      Ed25519 host key (scheme 1: the same key as ssh)
#   host NAME age             host age identity (scheme 1: the SSH host key)
#   host NAME machine-id      /etc/machine-id
#   user NAME ssh|ssh-legacy|age
#   user NAME password-salt   mkpasswd salt (scheme 1: the root's first 16 chars)
#   secret SALT value [LEN]   a service value
derive_id() {
  local scheme="${1-}" kind="${2-}" subject="${3-}" slot="${4-}" length="${5-}"
  local input
  input="$(cat)"
  case "$scheme:$kind:$slot" in
  1:master:age) [[ $subject == fleet ]] && derive_age <<<"$input" ;;
  1:host:ssh | 1:host:ssh-legacy | 1:host:age | 1:user:ssh | 1:user:ssh-legacy)
    derive_hex "$subject" <<<"$input" | derive_ssh
    ;;
  1:user:age) derive_hex "$subject" <<<"$input" | derive_age ;;
  1:host:machine-id) derive_hex "$subject" 32 <<<"$input" ;;
  1:user:password-salt) cut -c 1-16 <<<"$input" ;;
  1:secret:value) derive_hex "$subject" "$length" <<<"$input" ;;
  2:master:age | 2:host:age | 2:user:age)
    python3 "${path_to_v2_py-}" "$kind" "$subject" age-mlkem768x25519 <<<"$input"
    ;;
  2:host:ssh | 2:user:ssh)
    python3 "${path_to_v2_py-}" "$kind" "$subject" ssh-mldsa44-ed25519 <<<"$input"
    ;;
  2:host:ssh-legacy | 2:user:ssh-legacy)
    python3 "${path_to_v2_py-}" "$kind" "$subject" ssh-ed25519 <<<"$input"
    ;;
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
  1:host) printf '%s\n' "ssh_host_ed25519_key.pub ssh" ;;
  1:user) printf '%s\n' "id_ed25519.pub ssh" "id_age.pub age" ;;
  2:host) printf '%s\n' "ssh_host_key.pub ssh" "ssh_host_legacy_key.pub ssh-legacy" "age.pub age" ;;
  2:user) printf '%s\n' "id_primary.pub ssh" "id_legacy.pub ssh-legacy" "id_age.pub age" ;;
  1:master | 2:master) printf '%s\n' "id_age.pub age" ;;
  # The host age identity under the persistent storage path
  1:host-age) printf '%s\n' "etc/ssh/ssh_host_ed25519_key age" ;;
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

  age
  hex [SALT] [LEN]
  public [COMMENT]
  ssh [PASSPHRASE]
  v2 KIND SUBJECT SLOT [LEN]
  id SCHEME KIND SUBJECT SLOT [LEN]
  files SCHEME KIND              (no input) files of host, user, master or host-age: FILE SLOT
  help
EOF
}

# ---------------------------------------------------------------------
# DERIVE_AGE
# ---------------------------------------------------------------------
derive_age() {

  # Exit if standard input is missing
  local input
  input="$([ -t 0 ] || cat)"
  [[ -z $input ]] && exit 0

  # Use derive ssh (this package) to generate ssh key from input
  local ssh
  ssh="$(derive_ssh <<<"$input")"
  [[ -z $ssh ]] && exit 0

  # Use https://github.com/Mic92/ssh-to-age to generate age from ssh key
  local age
  age="$(ssh-to-age -private-key <<<"$ssh")"
  [[ -z $age ]] && exit 0

  # Use derive public (this package) to generate formatted identity and output
  echo "# imported from: $(derive_public <<<"$ssh")"
  echo "# public key: $(derive_public <<<"$age")"
  echo "$age"

}

# ---------------------------------------------------------------------
# DERIVE_HEX
# ---------------------------------------------------------------------
derive_hex() {

  # Exit if standard input is missing
  local input
  input="$([ -t 0 ] || cat)"
  [[ -z $input ]] && exit 0

  local salt="${1-}" # optional salt, optional character length (default 64)
  local len="${2:-64}" && [[ $len =~ ^[0-9]+$ ]] && ((len >= 1)) || len=""
  if [[ -z $salt ]]; then
    python3 "${path_to_hex_py-}" <<<"$input"
  else
    python3 "${path_to_hex_py-}" "$salt" <<<"$input" | cut -c 1-"$len"
  fi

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

# ---------------------------------------------------------------------
# DERIVE_SSH
# ---------------------------------------------------------------------
derive_ssh() {

  # Exit if standard input is missing
  local input
  input="$([ -t 0 ] || cat)"
  [[ -z $input ]] && exit 0

  local passphrase="${1-}" # optional passphrase
  if [[ -z $passphrase ]]; then
    python3 "${path_to_ssh_py-}" <<<"$input"
  else
    local key
    key="$(mktemp)" # write key to tmp file so passphrase can be added
    python3 "${path_to_ssh_py-}" <<<"$input" >"$key"
    ssh-keygen -p -f "$key" -P "" -N "$passphrase" >/dev/null 2>&1
    cat "$key"
    shred -u "$key" # delete tmp key after sending to stdout
  fi

}

main "${@-}"
