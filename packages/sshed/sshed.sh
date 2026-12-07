#! /usr/bin/env bash
set -euo pipefail

# Pretty output
gum_exit() { gum style --foreground=196 "✖ $*" && return 1; }
gum_warn() { gum style --foreground=124 "✖ $*"; }
gum_info() { gum style --foreground=29 "➜ $*"; }
gum_head() { gum style --foreground=99 "$*"; }
gum_show() { gum style --foreground=177 "    $*"; }

# List subdirectories for given directory
dirs() { find "$1" -mindepth 1 -maxdepth 1 -type d -printf '%f\n'; }

# ---------------------------------------------------------------------
# MAIN
# ---------------------------------------------------------------------
main() {

  local cmd="${1-}"
  shift

  case "$cmd" in
  import | i)
    sshed_import "$@"
    ;;
  receive | r)
    sshed_receive "$@"
    ;;
  send | s)
    sshed_send "$@"
    ;;
  verify | v)
    sshed_verify "$@"
    ;;
  verify-pair | vp)
    sshed_verify_pair "$@"
    ;;
  paths | p)
    sshed_paths "$@"
    ;;
  help | *)
    sshed_help
    ;;
  esac

}

# ---------------------------------------------------------------------
# HELP
# ---------------------------------------------------------------------
sshed_help() {
  cat <<EOF
Usage: sshed COMMAND

  import PRIVATE PUBLIC HOST   Derive HOST's age identity from a typed root
  receive PRIVATE PUBLIC       Wait on port 12345 for an identity from sshed send
  send [HOST] [IP]             Send HOST's age identity to IP over netcat
  paths STORAGE HOSTDIR        Print the host age identity's private and public paths
  verify [DIR]
  verify-pair PRIVATE PUBLIC
  help

The host age identity is the one private item a host needs before agenix
runs: the SSH host key in derivation scheme 1, the post-quantum age identity
in scheme 2. Everything else is derived from the decrypted root.
EOF
}

# Derivation scheme of the fleet root (flake.nix derivationScheme)
scheme="${derivation_scheme:-1}"

# ---------------------------------------------------------------------
# PATHS
# ---------------------------------------------------------------------
sshed_paths() {
  local storage="${1-}" hostdir="${2-}"
  [[ -n $storage && -n $hostdir ]] || gum_exit "Usage: sshed paths STORAGE HOSTDIR"
  local private public
  private="$(derive files "$scheme" host-age | cut -d ' ' -f 1)"
  public="$(derive files "$scheme" host | grep ' age$' | cut -d ' ' -f 1 || true)"
  # Scheme 1 has no separate age file: the SSH host key is the age identity.
  [[ -n $public ]] || public="$(derive files "$scheme" host | head -n 1 | cut -d ' ' -f 1)"
  printf '%s\n%s\n' "$storage/$private" "$hostdir/$public"
}

# Install a verified private identity next to its public file
sshed_install() {
  local candidate="$1" private="$2" public="$3"
  if sshed_verify_pair "$candidate" "$public"; then
    mkdir -p "$(dirname "$private")"
    [[ $public -ef $private.pub ]] || cp -f "$public" "$private.pub"
    mv -f "$candidate" "$private"
    chmod 600 "$private"
    return 0
  fi
  rm -f "$candidate"
  return 1
}

# ---------------------------------------------------------------------
# IMPORT
# ---------------------------------------------------------------------
sshed_import() {

  local private="${1-}" public="${2-}" host="${3-}"
  [[ -n $private && -n $public && -n $host ]] || gum_exit "Usage: sshed import PRIVATE PUBLIC HOST"
  [[ -e $public ]] || gum_exit "$public missing"
  mkdir -p "$(dirname "$private")"

  # Loop until the derived identity matches the public file
  local candidate
  while true; do
    candidate="$(umask 077 && mktemp "$private.tmp.XXXXXX")"
    gum input --password --placeholder "Enter 32-byte hex" | xargs |
      derive id "$scheme" host "$host" age >"$candidate" || true
    sshed_install "$candidate" "$private" "$public" && break
    sleep 1
  done

}

# ---------------------------------------------------------------------
# RECEIVE
# ---------------------------------------------------------------------
sshed_receive() {

  local private="${1-}" public="${2-}"
  [[ -n $private && -n $public ]] || gum_exit "Usage: sshed receive PRIVATE PUBLIC"
  [[ -e $public ]] || gum_exit "$public missing"
  mkdir -p "$(dirname "$private")"

  # Open port for netcat (if running as root)
  [[ "$(id -u)" == "0" ]] &&
    iptables -A INPUT -p tcp --dport 12345 -j ACCEPT

  # Demonstrate command to enter on client
  gum_info "sshed send $(hostname) $(ipaddr lan)"

  # Loop until the received identity matches the public file
  local candidate
  while true; do
    candidate="$(umask 077 && mktemp "$private.tmp.XXXXXX")"
    nc -l -N 12345 >"$candidate"
    sshed_install "$candidate" "$private" "$public" && break
    sleep 1
  done

}

# ---------------------------------------------------------------------
# SEND
# ---------------------------------------------------------------------
sshed_send() {

  # Ensure directories exist
  [[ ! -d ./hosts ]] && gum_exit "./hosts directory missing"

  # Get IP address and test with ping
  input_ip() {
    local ip="" last_ip="" ips="" search=""
    ip="$(gum input --value="192.168.")"
    while :; do
      last_ip="$ip"
      if ping -c1 -w1 "$ip" >/dev/null 2>&1; then
        echo "$ip"
        return 0
      else
        [[ -n $ip ]] && search="-s $ip" || search=""
        [[ $ip != "$last_ip" ]] && ips="$ip $ips"
        ips="$(echo "${ips} ${ip}" | tr ' ' '\n' | sort | uniq | xargs)"
        # shellcheck disable=SC2086
        ip="$(smenu -m "Retrying IP address" -q -d -a i:3,b c:3,br $search -x 10 <<<"[new] $ips [cancel]")"
        [[ $ip == "[cancel]" ]] && return 1
        [[ $ip == "[new]" ]] && ip="$(gum input --value="$last_ip")"
      fi
    done
  }

  # Ensure host is provided
  local host="${1-}"
  if [[ -z $host ]]; then
    # shellcheck disable=SC2046
    host="$(gum choose --header="Host to send its identity to:" $(dirs hosts | grep -v iso))"
  fi
  [[ -z $host ]] && gum_exit "Missing host name"

  # Ensure IP is provided
  local ip="${2-}"
  if [[ -z $ip ]]; then
    gum_head "IP address of that host:"
    ip="$(input_ip)"
  fi
  [[ -z $ip ]] && gum_exit "Missing destination IP address"

  # Send the host's age identity to the provided IP address
  agenix hex |
    derive id "$scheme" host "$host" age |
    nc -N "$ip" 12345

}

# ---------------------------------------------------------------------
# VERIFY
# ---------------------------------------------------------------------
sshed_verify() {

  local dir="${1:-$(pwd)}"

  # Determine which key pair to check
  if [[ -f "$dir/ssh_host_ed25519_key" ]]; then
    local private_key_file="$dir/ssh_host_ed25519_key"
    local public_key_file="$dir/ssh_host_ed25519_key.pub"
  elif [[ -f "$dir/id_ed25519" ]]; then
    local private_key_file="$dir/id_ed25519"
    local public_key_file="$dir/id_ed25519.pub"
  else
    gum_exit "[sshed] no valid ed25519 key pair found in $dir"
  fi

  sshed_verify_pair "$private_key_file" "$public_key_file"

}

# ---------------------------------------------------------------------
# VERIFY PAIR
# ---------------------------------------------------------------------
sshed_verify_pair() {

  local private_key_file="${1-}"
  local public_key_file="${2-}"

  # Ensure private key exists
  [[ -n $private_key_file && -f $private_key_file ]] ||
    gum_exit "[sshed] $private_key_file missing"

  # Ensure public key exists
  [[ -n $public_key_file && -f $public_key_file ]] ||
    gum_exit "[sshed] $public_key_file missing"

  # Expected public identity: an age recipient, or an SSH key type and key
  # without its comment. Comment lines are ignored.
  local expected
  expected="$({ grep -v '^#' "$public_key_file" || true; } | head -n 1 | cut -d ' ' -f 1,2 | xargs)"

  # Public identity derived from the private key (age-keygen -y or ssh-keygen -y)
  local derived
  derived="$({ derive public <"$private_key_file" 2>/dev/null || true; } | cut -d ' ' -f 1,2 | xargs)"

  # Only accept identity types this fleet derives
  case "$expected" in
  "ssh-ed25519 "* | "ssh-mldsa44-ed25519 "* | age1*) ;;
  *)
    gum_warn "[sshed] $public_key_file holds no supported public identity"
    return 1
    ;;
  esac

  # Ensure key pair actually matches
  if [[ -n $derived && $expected == "$derived" ]]; then
    gum_info "[sshed] $private_key_file valid match"
  else
    gum_warn "[sshed] $private_key_file invalid match"
    return 1
  fi

}

main "${@-}"
