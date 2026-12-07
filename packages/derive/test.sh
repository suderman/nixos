#!/usr/bin/env bash
set -euo pipefail

derive_bin="${DERIVE_BIN:-derive}"
root="000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"
root_upper="${root^^}"
base64_root="AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8="
raw_32="abcdefghijklmnopqrstuvwxyzABCDEF"

derive_hex() {
  local input="$1"
  shift
  printf '%s' "$input" | "$derive_bin" hex "$@"
}

assert_equal() {
  local expected="$1"
  local actual="$2"
  local description="$3"
  if [[ $actual != "$expected" ]]; then
    printf 'FAIL: %s\nexpected: %s\nactual:   %s\n' "$description" "$expected" "$actual" >&2
    return 1
  fi
}

assert_equal "$root" "$(derive_hex "$root")" "lowercase hex remains unchanged"
assert_equal "$root" "$(derive_hex "$root_upper")" "uppercase hex is canonicalized"
assert_equal \
  "cac50d5a0cd712abca377a4163ba871e1c433b4a8be3113e9e4dcd2cbf9dbec0" \
  "$(derive_hex "$root" host)" \
  "lowercase salted v1 vector remains unchanged"
assert_equal \
  "$(derive_hex "$root" host)" \
  "$(derive_hex "$root_upper" host)" \
  "hex casing does not change salted derivation"
assert_equal "$root" "$(derive_hex "$base64_root")" "base64 decoding remains unchanged"
assert_equal \
  "54be0cce7bfdf169c66f09551325d08b4ddb64040715db501a0c90e6dc4abb4e" \
  "$(derive_hex "$base64_root" host)" \
  "salted base64 text derivation remains unchanged"
assert_equal \
  "6162636465666768696a6b6c6d6e6f707172737475767778797a414243444546" \
  "$(derive_hex "$raw_32")" \
  "32-byte raw input remains unchanged"
assert_equal \
  "1d9b77c0ba81c3da59e8883489ff42ab8c3f168e708900b831b1315816e70aac" \
  "$(derive_hex "$raw_32" host)" \
  "salted raw text derivation remains unchanged"

# ---------------------------------------------------------------------
# Derivation scheme v2 (secrets/README.md). The vectors below use the public
# test root; a dependency update that changes any of them must fail here.
# ---------------------------------------------------------------------
work="$(mktemp -d)"
trap 'kill "$(cat "$work/sshd.pid" 2>/dev/null)" 2>/dev/null || true; rm -rf "$work"' EXIT
umask 077

v2() { printf '%s' "$root" | "$derive_bin" v2 "$@"; }
fingerprint() { ssh-keygen -lf <(printf '%s\n' "$1" | "$derive_bin" public) | cut -d ' ' -f 2; }
recipient_hash() { printf '%s\n' "$1" | "$derive_bin" public | sha256sum | cut -d ' ' -f 1; }

assert_vector() {
  local expected="$1" kind="$2" subject="$3" slot="$4" length="${5-}" key actual
  key="$(v2 "$kind" "$subject" "$slot" ${length:+"$length"})"
  case "$slot" in
  ssh-*) actual="$(fingerprint "$key")" ;;
  age-*) actual="$(recipient_hash "$key")" ;;
  *) actual="$key" ;;
  esac
  assert_equal "$expected" "$actual" "v2 vector $kind $subject $slot $length"
}

assert_vector 5d3398cd3597149c98f56c102d53e3f3fd6603d9d48d9f27edc8946f235323da master fleet age-mlkem768x25519
assert_vector 45c6e16f5f5d63fd5de8afc1aab344ac43aa4ce84d2b9392df303d83471215f9 host hub age-mlkem768x25519
assert_vector SHA256:pPX0GcbnkIk3tUuwunUxFIlw+oTDeK/RwqFkWjXOKTw host hub ssh-mldsa44-ed25519
assert_vector SHA256:EnsRmSI/yjtFl4hRMYjTLg+xuCpaoOzSqIflkPrOc1Q host hub ssh-ed25519
assert_vector SHA256:wCiPqG0WUDp1AO9OC6D9nZZgb0VvJ6PakQoq8P/54xI user jon ssh-mldsa44-ed25519
assert_vector SHA256:OTDAhDx/EHpHxN8Hs/wlMVxRrdtsQBdavcx3KnsZtBA user jon ssh-ed25519
assert_vector c2851786e3b824c4490091834c663b315798f2143c7a4b26a7915d990c1a487a user jon age-mlkem768x25519
assert_vector 28359b58bb247ec5c294e0546223d0b0 host hub machine-id 32
assert_vector dd2082e0cd3cba60 user jon password-salt 16
assert_vector edbd85c352a896e690c88d36e0a27031 secret mqtt:hub:jon value 32
assert_equal \
  f2e025b5729bd4a915a8c2cb83597809a2a2796c4da652f6163d694e7332c904 \
  "$(v2 user jon ssh-mldsa44-ed25519 | sha256sum | cut -d ' ' -f 1)" \
  "v2 hybrid private key file is byte-for-byte reproducible"
assert_equal "$(v2 user jon ssh-ed25519)" "$(printf '%s' "${root^^}" | "$derive_bin" v2 user jon ssh-ed25519)" \
  "v2 accepts uppercase roots as the same root"

# The KDF is plain RFC 5869 HKDF-SHA256; an independent implementation agrees.
assert_equal \
  "$(v2 host hub machine-id)" \
  "$(openssl kdf -keylen 32 -kdfopt digest:SHA256 -kdfopt "hexkey:$root" \
    -kdfopt salt:suderman/nixos/identity -kdfopt 'info:v2|host|hub|machine-id' HKDF |
    tr -d ':' | tr 'A-F' 'a-f')" \
  "v2 child matches OpenSSL's HKDF"

# Domain separation: every kind, subject and slot gives a different key, and
# v2 never reproduces a v1 identity.
declare -A seen=()
for spec in "master fleet" "host hub" "host jon" "user jon" "user hub" "user june"; do
  read -r kind subject <<<"$spec"
  for slot in ssh-mldsa44-ed25519 ssh-ed25519 age-mlkem768x25519; do
    public="$(v2 "$kind" "$subject" "$slot" | "$derive_bin" public | cut -d ' ' -f 1,2)"
    [[ -z ${seen[$public]-} ]] || {
      printf 'FAIL: %s %s %s repeats %s\n' "$kind" "$subject" "$slot" "${seen[$public]}" >&2
      exit 1
    }
    seen[$public]="$kind $subject $slot"
  done
done
v1_jon="$(derive_hex "$root" jon | "$derive_bin" ssh | "$derive_bin" public)"
[[ -z ${seen[$v1_jon]-} ]] || {
  echo "FAIL: v2 reproduces the v1 jon key" >&2
  exit 1
}
[[ $(v2 host hub machine-id 32) != "$(derive_hex "$root" hub 32)" ]] ||
  {
    echo "FAIL: v2 machine-id equals v1" >&2
    exit 1
  }
[[ $(v2 host hub ssh-ed25519 | "$derive_bin" public) != "$(v2 host hub ssh-mldsa44-ed25519 |
  ssh-keygen -y -f /dev/stdin 2>/dev/null)" ]]

# Malformed input is refused with a non-zero exit.
assert_rejected() {
  local input="$1" description="$2"
  shift 2
  if printf '%s' "$input" | "$derive_bin" v2 "$@" >/dev/null 2>&1; then
    printf 'FAIL: accepted %s\n' "$description" >&2
    return 1
  fi
}
assert_rejected "$root" "an unknown kind" device hub ssh-ed25519
assert_rejected "$root" "an uppercase subject" host Hub ssh-ed25519
assert_rejected "$root" "a separator in the subject" host 'hub|x' ssh-ed25519
assert_rejected "$root" "a colon outside secret subjects" host hub:x ssh-ed25519
assert_rejected "$root" "a length on a key slot" host hub ssh-ed25519 16
assert_rejected "$root" "a length over 64" host hub machine-id 65
assert_rejected "$root" "a zero length" host hub machine-id 0
assert_rejected "${root:1}" "a short root" host hub ssh-ed25519
assert_rejected "${root}00" "a long root" host hub ssh-ed25519
assert_rejected "$base64_root" "a base64 root" host hub ssh-ed25519
assert_rejected "$root" "a missing slot" host hub

# Upstream parsers accept the keys, and OpenSSH's own ML-DSA code agrees with
# the public key computed here: it re-expands the seed to sign.
cd "$work"
v2 user jon ssh-mldsa44-ed25519 >id_primary
v2 user jon ssh-ed25519 >id_legacy
v2 host hub ssh-mldsa44-ed25519 >host_key
v2 host hub ssh-ed25519 >host_legacy_key
v2 user jon age-mlkem768x25519 >id_age
for key in id_primary id_legacy host_key host_legacy_key; do
  ssh-keygen -y -f "$key" >"$key.pub"
done
echo message >message
ssh-keygen -Y sign -f id_primary -n test message >/dev/null 2>&1
printf 'jon %s\n' "$(<id_primary.pub)" >allowed_signers
ssh-keygen -Y verify -f allowed_signers -I jon -n test -s message.sig <message >/dev/null
cp id_primary protected
ssh-keygen -p -f protected -P '' -N test-passphrase >/dev/null
cmp -s <(ssh-keygen -y -P test-passphrase -f protected) id_primary.pub

# age: the PQ identity round-trips, and the recipient refuses classic company.
age-keygen -y id_age >id_age.pub
grep -q '^age1pq1' id_age.pub
[[ $(echo secret | age -e -R id_age.pub | age -d -i id_age) == secret ]]
age-keygen -o classic 2>/dev/null
if echo secret | age -e -R id_age.pub -r "$(age-keygen -y classic)" >/dev/null 2>&1; then
  echo "FAIL: age mixed post-quantum and classic recipients" >&2
  exit 1
fi

# OpenSSH: hybrid host and user authentication, legacy keys refused where
# only hybrid keys are trusted, and no host-key downgrade once only the hybrid
# host key is known.
if command -v sshd >/dev/null && sshd_bin="$(command -v sshd)"; then
  port=$((20000 + RANDOM % 20000))
  cp id_primary.pub authorized_keys
  cat >sshd_config <<CONFIG
Port $port
ListenAddress 127.0.0.1
HostKey $work/host_legacy_key
HostKey $work/host_key
AuthorizedKeysFile $work/authorized_keys
PasswordAuthentication no
KbdInteractiveAuthentication no
StrictModes no
PidFile $work/sshd.pid
CONFIG
  # The Nix sandbox's build user has no usable shell, which sshd refuses;
  # give sshd a passwd entry with one.
  if [[ -n ${NSS_WRAPPER_LIB-} ]]; then
    printf '%s:x:%s:%s::%s:%s\n' "$(id -un)" "$(id -u)" "$(id -g)" "$work" "$(command -v bash)" >passwd
    printf '%s:x:%s:\n' "$(id -gn)" "$(id -g)" >group
    sshd_bin="env LD_PRELOAD=$NSS_WRAPPER_LIB NSS_WRAPPER_PASSWD=$work/passwd NSS_WRAPPER_GROUP=$work/group $sshd_bin"
  fi
  $sshd_bin -f sshd_config -E "$work/sshd.log"
  for _ in $(seq 50); do
    [[ -s sshd.pid ]] && break
    sleep 0.1
  done
  printf '[127.0.0.1]:%s %s\n' "$port" "$(<host_key.pub)" >known_hybrid
  {
    printf '[127.0.0.1]:%s %s\n' "$port" "$(<host_legacy_key.pub)"
    cat known_hybrid
  } >known_both
  ssh_try() {
    # ssh keeps the first value given for an option, so callers' options go first.
    ssh -F /dev/null "$@" -p "$port" -o BatchMode=yes -o IdentitiesOnly=yes -o ControlMaster=no \
      -o StrictHostKeyChecking=yes -v 127.0.0.1 true 2>&1
  }
  out="$(ssh_try -o UserKnownHostsFile=known_hybrid -i id_primary)" || {
    printf 'FAIL: hybrid login\n%s\n' "$out" >&2
    cat sshd.log >&2
    exit 1
  }
  grep -q 'kex: algorithm: mlkem768x25519-sha256' <<<"$out"
  grep -q 'Server host key: ssh-mldsa44-ed25519' <<<"$out"
  grep -q 'Authenticated to' <<<"$out"
  out="$(ssh_try -o UserKnownHostsFile=known_both -o HostKeyAlgorithms=ssh-mldsa44-ed25519 -i id_primary)"
  grep -q 'Server host key: ssh-mldsa44-ed25519' <<<"$out"
  if ssh_try -o UserKnownHostsFile=known_hybrid -i id_legacy | grep -q 'Authenticated to'; then
    echo "FAIL: a legacy user key passed a hybrid-only authorized_keys" >&2
    exit 1
  fi
  kill "$(<sshd.pid)"
  sed -i "/host_key$/d" sshd_config
  rm -f sshd.pid
  $sshd_bin -f sshd_config -E "$work/sshd.log"
  for _ in $(seq 50); do
    [[ -s sshd.pid ]] && break
    sleep 0.1
  done
  if ssh_try -o UserKnownHostsFile=known_hybrid -o StrictHostKeyChecking=accept-new -i id_primary |
    grep -q 'Authenticated to'; then
    echo "FAIL: client accepted an Ed25519-only server whose hybrid key is known" >&2
    exit 1
  fi
fi
cd - >/dev/null

# The identity table (derive id): scheme 1 reproduces today's v1 pipelines
# and scheme 2 maps onto v2. v1 SSH files carry random check integers, so SSH
# slots compare public keys.
id_matches() {
  local description="$1" expected="$2"
  shift 2
  local actual
  actual="$(printf '%s' "$root" | "$derive_bin" id "$@")"
  if [[ $1 == 1 && $4 =~ ^ssh || $1 == 1 && $2 == host && $4 == age ]]; then
    actual="$(printf '%s\n' "$actual" | "$derive_bin" public)"
  fi
  assert_equal "$expected" "$actual" "derive id $*: $description"
}
id_matches "v1 host key" "$(derive_hex "$root" hub | "$derive_bin" ssh | "$derive_bin" public)" 1 host hub ssh
id_matches "v1 host key" "$(derive_hex "$root" hub | "$derive_bin" ssh | "$derive_bin" public)" 1 host hub ssh-legacy
id_matches "v1 host age is the host key" "$(derive_hex "$root" hub | "$derive_bin" ssh | "$derive_bin" public)" 1 host hub age
id_matches "v1 user key" "$(derive_hex "$root" jon | "$derive_bin" ssh | "$derive_bin" public)" 1 user jon ssh
id_matches "v1 user age" "$(derive_hex "$root" jon | "$derive_bin" age)" 1 user jon age
id_matches "v1 master" "$(printf '%s' "$root" | "$derive_bin" age)" 1 master fleet age
id_matches "v1 machine-id" "$(derive_hex "$root" hub 32)" 1 host hub machine-id
id_matches "v1 password salt" "${root:0:16}" 1 user jon password-salt
id_matches "v1 value" "$(printf '%s' "$root" | "$derive_bin" hex mqtt:hub:jon 32)" 1 secret mqtt:hub:jon value 32
id_matches "v2 host key" "$(v2 host hub ssh-mldsa44-ed25519)" 2 host hub ssh
id_matches "v2 legacy host key" "$(v2 host hub ssh-ed25519)" 2 host hub ssh-legacy
id_matches "v2 host age" "$(v2 host hub age-mlkem768x25519)" 2 host hub age
id_matches "v2 user key" "$(v2 user jon ssh-mldsa44-ed25519)" 2 user jon ssh
id_matches "v2 master" "$(v2 master fleet age-mlkem768x25519)" 2 master fleet age
id_matches "v2 machine-id" "$(v2 host hub machine-id 32)" 2 host hub machine-id
id_matches "v2 password salt" "$(v2 user jon password-salt 16)" 2 user jon password-salt
id_matches "v2 value" "$(v2 secret mqtt:hub:jon value 32)" 2 secret mqtt:hub:jon value 32
for bad in "3 host hub ssh" "1 master other age" "1 host hub password-salt" "2 user jon machine-id" "1 device hub ssh"; do
  # shellcheck disable=SC2086
  if printf '%s' "$root" | "$derive_bin" id $bad >/dev/null 2>&1; then
    printf 'FAIL: derive id accepted %s\n' "$bad" >&2
    exit 1
  fi
done
