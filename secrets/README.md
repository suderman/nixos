# NixOS & Home Manager secrets

Sensitive files are age-encrypted using
[agenix](https://github.com/ryantm/agenix) (extended by
[agenix-rekey](https://github.com/oddlama/agenix-rekey)) and decrypted using SSH
ed25519 host keys and age identities deterministically derived from a provided
32-byte hex. This hex is derived from a set of BIP-39 seed words using
[BIP-85](https://coldcard.com/docs/bip85/) and a derivation index number. In
this way, one can recover access to secrets and bootstrap a host on this flake
with seed words safely stored offline.

## Identity model

The repo-specific part is not just agenix itself, but the deterministic identity
chain built on top of it.

- `flake.nix` sets a global `derivationIndex`
- `packages/derive/` deterministically derives 32-byte hex, SSH keys, age
  identities, and public keys
- `packages/agenix/` extends agenix with recovery/bootstrap commands for this
  flake

The practical model is:

- BIP-39 seed words are the root recovery material
- BIP-85 derives a 32-byte hex for this flake and index
- that hex can recreate the same age identity and derived host/user keys
- agenix and agenix-rekey then encrypt secrets to those derived recipients

This means key recovery here is seed-based, not backup-based.

`derivationIndex` is operator-declared recovery metadata. The repository does
not receive the mnemonic and cannot verify that a supplied root came from that
index. Routine rotations normally increment it; changing to a new mnemonic may
reset or reuse it. The actual next generation is proven by its distinct derived
public identities.

The root hex is fleet-global and is deployed to every host so each machine can
derive the identities and credentials it needs. A compromise of that hex on any
host therefore compromises every deterministic host, user, and service identity
derived from it. It must be treated as fleet-wide root key material, not as a
host-local secret.

## Canonical root format

The root stored in `secrets/hex.age` must be exactly 64 lowercase hexadecimal
characters. `agenix import` accepts uppercase input but normalizes it before
writing, and `derive hex` prints the canonical form of a hex, base64 or raw
32-byte root.

Validate the encrypted root without printing it:

```sh
agenix hex --check
```

This requires the interactive passphrase when the master identity is locked.
`nixos generate` runs this check before rewriting any generated identity, and
refuses to proceed if the root is not canonical.

## Derivation schemes

Every identity is a pure function of the root, so the root alone recovers the
fleet. Scheme 2 (v2) has been in use since the rotation of 2026-12-08. Scheme 1
(v1: SHA-256 of the root text and a name, Ed25519 keys, age identities
converted from them) was retired then and `derive` no longer implements it.
`derive id SCHEME KIND SUBJECT SLOT` names every item by scheme; `derive v2`
is the raw interface beneath it.

**v2**. `derive v2 KIND SUBJECT SLOT [LEN] <<<ROOT_HEX`:

- `PRK = HKDF-Extract(salt = "suderman/nixos/identity", IKM = root)` and
  `child(PART) = HKDF-Expand(PRK, info = "v2|KIND|SUBJECT|PART", L = 32)`,
  HKDF-SHA256 as in RFC 5869, with the 32 root bytes as IKM and ASCII strings
  for salt and info.
- `KIND` is `master`, `host`, `user` or `secret`. `SUBJECT` matches
  `[a-z0-9][a-z0-9-]*` (`fleet` for the master); for `secret` it may also
  contain `:._`. `SLOT` matches `[a-z0-9][a-z0-9-]*`. `|` never appears in a
  field, so labels cannot collide.
- `ssh-mldsa44-ed25519`: ML-DSA-44 seed ξ = `child("ssh-mldsa44-ed25519-mldsa44")`
  (FIPS 204 key generation from ξ) and Ed25519 seed =
  `child("ssh-mldsa44-ed25519-ed25519")`. Output is an unencrypted
  `openssh-key-v1` private key (OpenSSH `PROTOCOL.key`) of type
  `ssh-mldsa44-ed25519` with public key `mldsa44_pk ‖ ed25519_pk` (1344 bytes),
  private key `ξ ‖ ed25519_seed` (64 bytes), both check integers `0x5EED5EED`
  and an empty comment, so the file is reproducible byte for byte. This is the
  key format of OpenSSH 10.6 (`ssh-mldsa-eddsa.c`,
  draft-miller-sshm-mldsa44-ed25519-composite-sigs).
- `ssh-ed25519`: Ed25519 seed = `child("ssh-ed25519")`, same container.
- `ssh-ecdsa-p384`:
  `c = HKDF-Expand(PRK, info = "v2|KIND|SUBJECT|ssh-ecdsa-p384", L = 56)`
  read as a big-endian integer, and the NIST P-384 private scalar
  `d = (c mod (n − 1)) + 1`, the extra-bits method of FIPS 186-5 A.2.1 (bias
  below 2⁻⁶⁴). Same container, key type `ecdsa-sha2-nistp384`, public fields
  `"nistp384"` and the uncompressed point, private fields those and `mpint d`.
  For services that accept only NIST curves or RSA; it is not post-quantum.
- `age-mlkem768x25519`: the 32-byte HPKE MLKEM768-X25519 private key =
  `child("age-mlkem768x25519")`, Bech32-encoded with HRP `AGE-SECRET-KEY-PQ-`
  in upper case, the native post-quantum identity of age 1.3.
- Any other slot prints `child(SLOT)` as lowercase hex cut to `LEN` (default
  64), for example `machine-id 32`, `password-salt 16`, or `value 32` for a
  `secret`.

Public keys always come from the upstream tools (`ssh-keygen -y`,
`age-keygen -y`; `derive public` calls them), never from this code, and no
step uses a random number generator. Different kinds, subjects and slots give
unrelated keys.

Test vectors for the public root
`000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f`
(`hosts/dot/test/root.hex`):

| Command                           | Result                                               |
| --------------------------------- | ---------------------------------------------------- |
| `v2 user jon ssh-mldsa44-ed25519` | `SHA256:wCiPqG0WUDp1AO9OC6D9nZZgb0VvJ6PakQoq8P/54xI` |
| `v2 user jon ssh-ed25519`         | `SHA256:OTDAhDx/EHpHxN8Hs/wlMVxRrdtsQBdavcx3KnsZtBA` |
| `v2 user jon ssh-ecdsa-p384`      | `SHA256:fXHEeaSNfapNP6lbB+WQqKkwNsYSqfSj2reuZiwOdsg` |
| `v2 host hub ssh-mldsa44-ed25519` | `SHA256:pPX0GcbnkIk3tUuwunUxFIlw+oTDeK/RwqFkWjXOKTw` |
| `v2 host hub ssh-ed25519`         | `SHA256:EnsRmSI/yjtFl4hRMYjTLg+xuCpaoOzSqIflkPrOc1Q` |
| `v2 host hub machine-id 32`       | `28359b58bb247ec5c294e0546223d0b0`                   |
| `v2 user jon password-salt 16`    | `dd2082e0cd3cba60`                                   |
| `v2 secret mqtt:hub:jon value 32` | `edbd85c352a896e690c88d36e0a27031`                   |

SSH results are `ssh-keygen -l` fingerprints of `derive public`. The age
vectors (SHA-256 of the `age-keygen -y` recipient line) and the rest live in
`packages/derive/test.sh`, which the `identity-tools` check runs against the
deployed `derive`, OpenSSH, age and OpenSSL. That check also confirms that
OpenSSL's HKDF agrees, that OpenSSH signs with a derived hybrid key and
verifies the signature, that hybrid host and user authentication works, and
that age refuses to mix post-quantum and classic recipients.

To add an algorithm, add a slot to `packages/derive/v2.py` with its own
`PART` names, add vectors, and leave existing slots untouched. Change the
`v2` label or KDF only by introducing a new scheme.

## Important files

- `secrets/id_age.age`: passphrase-protected master age identity
- `secrets/id_age.pub`: public recipient for that master identity
- `secrets/hex.age`: the encrypted 32-byte hex used as derivation input

Derived public identities live elsewhere: `hosts/<host>/ssh_host_key.pub`
(hybrid), `hosts/<host>/ssh_host_legacy_key.pub` (Ed25519),
`hosts/<host>/age.pub` (post-quantum), `users/<user>/id_primary.pub` (hybrid),
`users/<user>/id_legacy.pub` (Ed25519), `users/<user>/id_ecdsa.pub` (ECDSA
P-384) and `users/<user>/id_age.pub`
(post-quantum).

These are regenerated by `nixos generate` from the master material.
`derive files SCHEME KIND` and `lib/identities.nix` hold the same table, and
the `identity-tools` check keeps them in step. A host needs one private item
before agenix runs, its age identity (`sshed paths` prints where); its SSH host
keys derive from the root in activation. The `age-stanzas` check rejects any committed ciphertext with a classical
recipient, and during a rotation it rejects a next root with any but a
post-quantum one.

## Secret generation

This flake extends the agenix CLI with
[additional commands](https://github.com/suderman/nixos/tree/main/packages/agenix)
to work with this flake. Additionally, this flake's
[default package](https://github.com/suderman/nixos/tree/main/packages/nixos)
offers a `nixos generate` command to generate derived keys and missing files.

These include:

- Derived SSH public key per host
- Derived SSH public keys per user
- Derived public age identity per user
- RSA Certificate Authority key & certificate
- Rekeyed secrets via agenix

`nixos generate` is broad. It unlocks the master identity, rewrites generated
public identity files, ensures `zones/ca.{crt,age}` exists, and runs
`agenix rekey -a`. The recipient rewrite is immediate across the repository; it
is not a staged or dual-key fleet rollout.

## Rekey / recipient behavior

`secrets/default.nix` provides the shared agenix / agenix-rekey wiring.

- On NixOS, secrets decrypt with the host SSH identity.
- On Home Manager, secrets decrypt with the user's age identity.
- Rekey output is written under `secrets/nixos/<host>` or
  `secrets/home/<host>-<user>`.
- Rekeying uses `/tmp/id_age` or `/tmp/id_age_` as the master identity after
  `agenix unlock`.
  `agenix unlock` fills `/tmp/id_age_` with a copy of `/tmp/id_age` when there is
  no previous master, because age refuses an empty identity file.
- agenix-rekey runs age 1.3 (`agePackage` in `lib/default.nix`), the same
  program hosts decrypt with. Its default, rage, cannot read post-quantum
  identities.

The two rekey operations serve different layers:

- `agenix update-masterkeys` re-encrypts source `rekeyFile` secrets to the
  configured master identities.
- `agenix rekey -a` creates the generated per-host and per-user ciphertext for
  configured target recipients.

Changing a root identity requires both layers. Running only `agenix rekey -a`
does not rotate the master encryption on source secrets.

## CLI usage

To add or edit a secret:

```sh
agenix edit modules/home/users/jon/my-secret.age
```

To rekey (do this after adding, removing or changing access to a secret):

```sh
agenix rekey -a
```

To recover this flake's age identity:

```sh
agenix import
```

`agenix import` is only a bootstrap/recovery command. It takes the BIP-85
32-byte hex and transactionally prepares and validates all three master
artifacts before replacing them. If `secrets/id_age.pub` already exists, the
derived recipient must match it. A different root is refused, while same-root
recovery remains available for damaged or missing encrypted artifacts.

The QR code for index `1` can be found following this path on the COLDCARD Q:

`Advanced/Tools` > `Derive Seeds (BIP-85)` > `32-bytes hex` > `Index Number 1` >

To unlock and relock the age identity:

```sh
agenix unlock
agenix lock
```

After changing recipients or adding/removing `.age` files, rekey with:

```sh
agenix rekey -a
```

## Root rotation

Replacing the root is a fleet-wide, staged change made with `nixos rotation`,
not `agenix import` or `nixos generate`. Hosts receive the next root while they
still trust their current keys, switch to the next keys, and only then drop the
current ones. Follow the [seed rotation runbook](../docs/seed-rotation.org).

While a rotation is in progress, `nixos generate`, `nixos add`, `agenix import`,
and `agenix update-masterkeys` refuse to run. Editing and rekeying secrets still
work.

Never commit plaintext secrets.
