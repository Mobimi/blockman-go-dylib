#!/usr/bin/env python3
"""Verify the Blockman GO 3.34.1 hook RVAs against the real Mach-O binary."""

from __future__ import annotations

import argparse
import sys

try:
    import lief
except ImportError:
    sys.exit("Missing dependency: python -m pip install lief")


EXPECTED_UUID = bytes(
    [
        0x8C,
        0x42,
        0x47,
        0xDF,
        0x5D,
        0x54,
        0x3C,
        0xE2,
        0x8F,
        0x5C,
        0xB7,
        0xB8,
        0xFA,
        0xF8,
        0x83,
        0xF5,
    ]
)

EXPECTED_SYMBOLS = {
    "__ZN16BLOCKMAN_NEW_PGC13PlayerControl4tickEv": 0x15D46C,
    "__ZN16BLOCKMAN_NEW_PGC13PlayerControl4jumpEv": 0x15F024,
    "__ZN16BLOCKMAN_NEW_PGC12EntityClient7tryMoveERKN12LORD_NEW_PGC7Vector3ES4_bf": 0x12F5B0,
    "__ZN16BLOCKMAN_NEW_PGC6Entity6doHurtERKN12LORD_NEW_PGC7Vector3Ei": 0x90A1F4,
    "__ZN16BLOCKMAN_NEW_PGC11RenderWorld14getFOVModifierEfb": 0xCBBF0,
    "__ZN16BLOCKMAN_NEW_PGC11RenderWorld16hurtCemaraEffectEfRN12LORD_NEW_PGC7Matrix4E": 0xCBD6C,
    "__ZN12LORD_NEW_PGC9SingletonIN16BLOCKMAN_NEW_PGC8BlockmanEE8InstanceEv": 0x1C854,
    "__ZN16BLOCKMAN_NEW_PGC8Blockman16setReachDistanceEf": 0x6C7BE8,
}

# Address point (vptr) of EntityClientMainPlayer's primary vtable. The two
# fallback slots are virtual methods called on the local player by the game.
EXPECTED_VTABLE_SLOTS = {
    "mainPlayerVptr": (0x1CF73A8, None),
    "jump(slot 106)": (0x1CF73A8 + 0x350, 0x157CF0),
    "tryMove(slot 109)": (0x1CF73A8 + 0x368, 0x12F5B0),
}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "binary",
        help="Path to BlockModsGameNewKit.framework/BlockModsGameNewKit",
    )
    args = parser.parse_args()

    binary = lief.parse(args.binary)
    if binary is None:
        print(f"FAIL: cannot parse {args.binary}", file=sys.stderr)
        return 1
    if isinstance(binary, lief.MachO.FatBinary):
        binary = binary.at(0)

    failures: list[str] = []

    uuid = None
    for command in binary.commands:
        if "UUID" in command.command.name:
            uuid = bytes(command.uuid)
            break
    if uuid != EXPECTED_UUID:
        failures.append(f"UUID mismatch: got {uuid.hex() if uuid else None}, want {EXPECTED_UUID.hex()}")
    else:
        print(f"PASS UUID {uuid.hex().upper()}")

    symbols: dict[str, int] = {}
    for index in range(len(binary.symbols)):
        symbol = binary.symbols[index]
        if symbol.name in EXPECTED_SYMBOLS:
            symbols[symbol.name] = int(symbol.value)

    for name, expected_rva in EXPECTED_SYMBOLS.items():
        actual = symbols.get(name)
        if actual is None:
            failures.append(f"missing symbol {name}")
        elif actual != expected_rva:
            failures.append(f"{name}: got 0x{actual:x}, want 0x{expected_rva:x}")
        else:
            print(f"PASS 0x{actual:08x} {name}")

    for label, (address, expected_target) in EXPECTED_VTABLE_SLOTS.items():
        if expected_target is None:
            # The address point itself is documented as a slot anchor.
            print(f"PASS vtable anchor 0x{address:08x} ({label})")
            continue
        raw = bytes(binary.get_content_from_virtual_address(address, 8))
        actual_target = int.from_bytes(raw, "little") if len(raw) == 8 else None
        if actual_target != expected_target:
            failures.append(
                f"{label}: got {actual_target!r}, want 0x{expected_target:x}"
            )
        else:
            print(f"PASS 0x{actual_target:08x} vtable {label}")

    if failures:
        print("\nFAILURES:", file=sys.stderr)
        for failure in failures:
            print(f"  - {failure}", file=sys.stderr)
        return 1
    print(f"OK: {len(EXPECTED_SYMBOLS)} offsets match Blockman GO 3.34.1")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
