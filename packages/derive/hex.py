#!/usr/bin/env python3
"""
Parse input data into a 32-byte key, printed as lowercase hex.

Supported input formats:
- Base64 string
- Hex string
- Raw text (32 bytes are used as they are; other lengths are hashed)
"""

from __future__ import annotations

import sys
import base64
import hashlib
import binascii
import re


def parse_input(input_data: str) -> bytes:
    """
    Parse input into a 32-byte key.

    Args:
        input_data: Input string (Base64, hex, or raw text).

    Returns:
        32-byte key.

    Raises:
        ValueError: If the input cannot be parsed.
    """
    try:
        # Equivalent 32-byte hex inputs must not diverge by letter casing.
        if re.fullmatch(r"[0-9a-fA-F]{64}", input_data):
            input_data = input_data.lower()

        # Base64 decode
        try:
            data_bytes = base64.b64decode(input_data, validate=True)
            if len(data_bytes) == 32:
                return data_bytes
        except (binascii.Error, ValueError):
            pass

        # Hex decode
        try:
            data_bytes = binascii.unhexlify(input_data)
            if len(data_bytes) == 32:
                return data_bytes
        except (binascii.Error, ValueError):
            pass

        # UTF-8 encode
        data_bytes = input_data.encode("utf-8")

        # Exactly 32 bytes are used directly; anything else is hashed
        if len(data_bytes) == 32:
            return data_bytes
        return hashlib.sha256(data_bytes).digest()

    except Exception as err:
        raise ValueError(f"Could not parse input data: {err}") from err


def main() -> None:
    """Read stdin, output the 32-byte key as hex."""
    input_data = sys.stdin.read().strip()

    if not input_data:
        print("Error: No input data provided on standard input", file=sys.stderr)
        sys.exit(1)

    try:
        key_bytes = parse_input(input_data)
        print(binascii.hexlify(key_bytes).decode("utf-8"), end="")
    except ValueError as err:
        print(f"Error: {err}", file=sys.stderr)
        sys.exit(1)
    except Exception as err:
        print(f"Unexpected error: {err}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
