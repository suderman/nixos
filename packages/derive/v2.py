#!/usr/bin/env python3
"""
Derivation scheme v2: labelled HKDF children of the 32-byte fleet root.

    derive v2 KIND SUBJECT SLOT [LEN] <<<ROOT_HEX

ROOT_HEX is 64 hexadecimal characters (case-insensitive). The scheme is
specified in secrets/README.md; this file is one implementation of it.

    PRK   = HKDF-Extract(salt="suderman/nixos/identity", IKM=root)   (SHA-256)
    child = HKDF-Expand(PRK, info="v2|KIND|SUBJECT|PART", L=32)

Key slots produce a private key in its native format:

    ssh-mldsa44-ed25519  OpenSSH private key; PARTs ssh-mldsa44-ed25519-mldsa44
                         (FIPS 204 seed xi) and ssh-mldsa44-ed25519-ed25519
                         (RFC 8032 seed); sk = xi || seed
    ssh-ed25519          OpenSSH private key; PART ssh-ed25519
    ssh-ecdsa-p384       OpenSSH private key; PART ssh-ecdsa-p384, 56 bytes c,
                         private scalar d = (c mod (n - 1)) + 1 (FIPS 186-5 A.2.1)
    age-mlkem768x25519   AGE-SECRET-KEY-PQ-1...; PART age-mlkem768x25519

Any other SLOT prints the child (PART = SLOT) as lowercase hex, cut to LEN
characters (default 64).
"""

from __future__ import annotations

import base64
import re
import struct
import sys

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, mldsa
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

SALT = b"suderman/nixos/identity"
KINDS = {"master", "host", "user", "secret"}
NAME = re.compile(r"[a-z0-9][a-z0-9-]*")
SECRET_NAME = re.compile(r"[a-z0-9][a-z0-9:._-]*")
SLOT = re.compile(r"[a-z0-9][a-z0-9-]*")
ROOT = re.compile(r"[0-9a-fA-F]{64}")

# Fixed check integers keep the private key file byte-for-byte reproducible.
# OpenSSH only requires the two values to match.
CHECK = 0x5EED5EED
BECH32 = "qpzry9x8gf2tvdw0s3jn54khce6mua7l"


def child(root: bytes, kind: str, subject: str, part: str, length: int = 32) -> bytes:
    info = f"v2|{kind}|{subject}|{part}".encode("ascii")
    return HKDF(algorithm=hashes.SHA256(), length=length, salt=SALT, info=info).derive(
        root
    )


def string(data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + data


def mpint(value: int) -> bytes:
    """RFC 4251 mpint of a positive integer."""
    return string(value.to_bytes(value.bit_length() // 8 + 1, "big"))


def openssh_private_key(keytype: bytes, public: bytes, secret: bytes) -> str:
    """Unencrypted openssh-key-v1 container for a key of one public and one secret string."""
    return openssh_container(keytype, string(public), string(public) + string(secret))


def openssh_container(
    keytype: bytes, public_fields: bytes, private_fields: bytes
) -> str:
    """Unencrypted openssh-key-v1 container (OpenSSH PROTOCOL.key), empty comment.

    public_fields and private_fields are the key type's encoded fields after its name.
    """
    private = struct.pack(">II", CHECK, CHECK)
    private += string(keytype) + private_fields + string(b"")
    private += bytes(range(1, 1 + (-len(private) % 8)))
    blob = b"openssh-key-v1\0" + string(b"none") + string(b"none") + string(b"")
    blob += (
        struct.pack(">I", 1) + string(string(keytype) + public_fields) + string(private)
    )
    text = base64.b64encode(blob).decode("ascii")
    lines = [text[i : i + 70] for i in range(0, len(text), 70)]
    return (
        "-----BEGIN OPENSSH PRIVATE KEY-----\n"
        + "\n".join(lines)
        + "\n-----END OPENSSH PRIVATE KEY-----\n"
    )


def ed25519_public(seed: bytes) -> bytes:
    return (
        ed25519.Ed25519PrivateKey.from_private_bytes(seed)
        .public_key()
        .public_bytes_raw()
    )


def ssh_mldsa44_ed25519(root: bytes, kind: str, subject: str) -> str:
    xi = child(root, kind, subject, "ssh-mldsa44-ed25519-mldsa44")
    seed = child(root, kind, subject, "ssh-mldsa44-ed25519-ed25519")
    mldsa_public = (
        mldsa.MLDSA44PrivateKey.from_seed_bytes(xi).public_key().public_bytes_raw()
    )
    return openssh_private_key(
        b"ssh-mldsa44-ed25519", mldsa_public + ed25519_public(seed), xi + seed
    )


def ssh_ed25519(root: bytes, kind: str, subject: str) -> str:
    seed = child(root, kind, subject, "ssh-ed25519")
    public = ed25519_public(seed)
    return openssh_private_key(b"ssh-ed25519", public, seed + public)


# Order of the NIST P-384 base point (FIPS 186-5, SEC 2)
P384_ORDER = int(
    "ffffffffffffffffffffffffffffffffffffffffffffffffc7634d81f4372ddf"
    "581a0db248b0a77aecec196accc52973",
    16,
)


def ssh_ecdsa_p384(root: bytes, kind: str, subject: str) -> str:
    # 384 + 64 bits reduced into [1, n - 1], so the bias is below 2^-64.
    c = int.from_bytes(child(root, kind, subject, "ssh-ecdsa-p384", 56), "big")
    d = c % (P384_ORDER - 1) + 1
    point = (
        ec.derive_private_key(d, ec.SECP384R1())
        .public_key()
        .public_bytes(
            serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint
        )
    )
    public = string(b"nistp384") + string(point)
    return openssh_container(b"ecdsa-sha2-nistp384", public, public + mpint(d))


def bech32(hrp: str, data: bytes) -> str:
    """BIP 173 Bech32 without the 90-character limit, as age uses it."""

    def polymod(values: list[int]) -> int:
        generator = [0x3B6A57B2, 0x26508E6D, 0x1EA119FA, 0x3D4233DD, 0x2A1462B3]
        check = 1
        for value in values:
            top = check >> 25
            check = (check & 0x1FFFFFF) << 5 ^ value
            for i in range(5):
                check ^= generator[i] if (top >> i) & 1 else 0
        return check

    hrp = hrp.lower()
    words, acc, bits = [], 0, 0
    for byte in data:
        acc, bits = (acc << 8) | byte, bits + 8
        while bits >= 5:
            bits -= 5
            words.append((acc >> bits) & 31)
    if bits:
        words.append((acc << (5 - bits)) & 31)
    expanded = [ord(c) >> 5 for c in hrp] + [0] + [ord(c) & 31 for c in hrp]
    checksum = polymod(expanded + words + [0] * 6) ^ 1
    words += [(checksum >> 5 * (5 - i)) & 31 for i in range(6)]
    return hrp + "1" + "".join(BECH32[w] for w in words)


def age_mlkem768x25519(root: bytes, kind: str, subject: str) -> str:
    seed = child(root, kind, subject, "age-mlkem768x25519")
    return bech32("AGE-SECRET-KEY-PQ-", seed).upper() + "\n"


KEYS = {
    "ssh-mldsa44-ed25519": ssh_mldsa44_ed25519,
    "ssh-ed25519": ssh_ed25519,
    "ssh-ecdsa-p384": ssh_ecdsa_p384,
    "age-mlkem768x25519": age_mlkem768x25519,
}


def fail(message: str) -> None:
    print(f"Error: {message}", file=sys.stderr)
    sys.exit(1)


def main() -> None:
    args = sys.argv[1:]
    if len(args) not in (3, 4):
        fail("usage: derive v2 KIND SUBJECT SLOT [LEN] <<<ROOT_HEX")
    kind, subject, slot = args[:3]
    if kind not in KINDS:
        fail(f"unknown kind {kind!r}")
    if not (SECRET_NAME if kind == "secret" else NAME).fullmatch(subject):
        fail(f"invalid subject {subject!r}")
    if not SLOT.fullmatch(slot):
        fail(f"invalid slot {slot!r}")
    text = sys.stdin.read().strip()
    if not ROOT.fullmatch(text):
        fail("expected a 64-character hexadecimal root on standard input")
    root = bytes.fromhex(text)

    if slot in KEYS:
        if len(args) == 4:
            fail(f"{slot} takes no length")
        sys.stdout.write(KEYS[slot](root, kind, subject))
        return

    length = 64
    if len(args) == 4:
        if not re.fullmatch(r"[1-9][0-9]*", args[3]) or int(args[3]) > 64:
            fail("LEN must be between 1 and 64")
        length = int(args[3])
    sys.stdout.write(child(root, kind, subject, slot).hex()[:length])


if __name__ == "__main__":
    main()
