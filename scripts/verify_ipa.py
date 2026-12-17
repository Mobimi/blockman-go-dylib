#!/usr/bin/env python3
"""Read-only checks for the packaged Blockman GO IPA."""

from __future__ import annotations

import argparse
import hashlib
import plistlib
import struct
import sys
import tempfile
import zipfile
from pathlib import Path

try:
    import lief
except ImportError:
    sys.exit("Missing dependency: python -m pip install lief")


APP = "Payload/BlockyMods.app"
EXECUTABLE = f"{APP}/BlockyMods"
INFO_PLIST = f"{APP}/Info.plist"
NEWKIT = f"{APP}/Frameworks/BlockModsGameNewKit.framework/BlockModsGameNewKit"
DYLIB_ENTRY = f"{APP}/Frameworks/BlockmanMenu.dylib"
INSTALL_NAME = "@executable_path/Frameworks/BlockmanMenu.dylib"
EXPECTED_VERSION = "3.34.1"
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


def read_uuid(binary: lief.MachO.Binary) -> bytes | None:
    for command in binary.commands:
        if "UUID" in command.command.name:
            return bytes(command.uuid)
    return None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa")
    args = parser.parse_args()

    ipa = Path(args.ipa).resolve()
    failures: list[str] = []

    def check(condition: bool, message: str) -> None:
        print(("PASS " if condition else "FAIL ") + message)
        if not condition:
            failures.append(message)

    with zipfile.ZipFile(ipa) as archive:
        names = set(archive.namelist())
        check(DYLIB_ENTRY in names, "BlockmanMenu.dylib exists in Frameworks")
        info = plistlib.loads(archive.read(INFO_PLIST))
        check(
            str(info.get("CFBundleShortVersionString")) == EXPECTED_VERSION,
            f"Info.plist version is {EXPECTED_VERSION}",
        )

        dylib = archive.read(DYLIB_ENTRY)
        magic, cpu, _, filetype = struct.unpack_from("<IiiI", dylib, 0)
        check(magic == 0xFEEDFACF, "dylib Mach-O magic is 64-bit")
        check((cpu & 0xFFFFFFFF) == 0x0100000C, "dylib architecture is arm64")
        check(filetype == 6, "dylib filetype is MH_DYLIB")

        with tempfile.TemporaryDirectory(prefix="blockman-verify-") as tmp:
            tmp_dir = Path(tmp)
            exec_path = tmp_dir / "BlockyMods"
            newkit_path = tmp_dir / "NewKit"
            exec_path.write_bytes(archive.read(EXECUTABLE))
            newkit_path.write_bytes(archive.read(NEWKIT))

            executable = lief.parse(str(exec_path))
            if isinstance(executable, lief.MachO.FatBinary):
                executable = executable.at(0)
            check(executable is not None, "patched executable parses as Mach-O")
            check(
                executable is not None
                and any(lib.name == INSTALL_NAME for lib in executable.libraries),
                "executable loads BlockmanMenu.dylib via LC_LOAD_DYLIB",
            )

            newkit = lief.parse(str(newkit_path))
            if isinstance(newkit, lief.MachO.FatBinary):
                newkit = newkit.at(0)
            check(
                newkit is not None and read_uuid(newkit) == EXPECTED_UUID,
                "NewKit UUID matches 3.34.1",
            )

    digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
    print(f"SHA-256 {digest}")
    if failures:
        print(f"{len(failures)} check(s) failed", file=sys.stderr)
        return 1
    print("OK: packaged IPA checks passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
