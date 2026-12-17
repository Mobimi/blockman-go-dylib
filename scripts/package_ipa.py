#!/usr/bin/env python3
"""Inject BlockmanMenu.dylib into a local, unmodified Blockman GO 3.34.1 IPA.

The game IPA is intentionally not redistributed. The output is unsigned and
must be signed by the installer (Sideloadly/AltStore/Esign/TrollStore etc.).
"""

from __future__ import annotations

import argparse
import hashlib
import os
import plistlib
import shutil
import struct
import sys
import tempfile
import zipfile
from pathlib import Path

try:
    import lief
except ImportError:
    sys.exit("Missing dependency: python -m pip install lief")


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
APP = "Payload/BlockyMods.app"
EXECUTABLE = f"{APP}/BlockyMods"
INFO_PLIST = f"{APP}/Info.plist"
NEWKIT = f"{APP}/Frameworks/BlockModsGameNewKit.framework/BlockModsGameNewKit"
DYLIB_ENTRY = f"{APP}/Frameworks/BlockmanMenu.dylib"
INSTALL_NAME = "@executable_path/Frameworks/BlockmanMenu.dylib"
ARM64_MAGIC = 0xFEEDFACF
ARM64_CPU = 0x0100000C
DYLIB_FILETYPE = 6


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def read_uuid(binary_path: Path) -> bytes | None:
    binary = lief.parse(str(binary_path))
    if binary is None:
        return None
    if isinstance(binary, lief.MachO.FatBinary):
        binary = binary.at(0)
    for command in binary.commands:
        if "UUID" in command.command.name:
            return bytes(command.uuid)
    return None


def require(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(f"FAIL: {message}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ipa", required=True, help="Unmodified Blockman GO IPA")
    parser.add_argument("--dylib", required=True, help="Compiled BlockmanMenu.dylib")
    parser.add_argument("--out", required=True, help="Output IPA (will be unsigned)")
    parser.add_argument("--force", action="store_true", help="Overwrite --out")
    args = parser.parse_args()

    input_ipa = Path(args.ipa).resolve()
    dylib_path = Path(args.dylib).resolve()
    output_ipa = Path(args.out).resolve()
    require(input_ipa.is_file(), f"input IPA not found: {input_ipa}")
    require(dylib_path.is_file(), f"dylib not found: {dylib_path}")
    require(input_ipa != output_ipa, "--out must differ from --ipa")
    require(
        not output_ipa.exists() or args.force,
        f"output exists (pass --force): {output_ipa}",
    )

    dylib_bytes = dylib_path.read_bytes()
    magic, cpu, _, filetype = struct.unpack_from("<IiiI", dylib_bytes, 0)
    require(magic == ARM64_MAGIC, "dylib is not a 64-bit Mach-O")
    require((cpu & 0xFFFFFFFF) == ARM64_CPU, "dylib is not arm64")
    require(filetype == DYLIB_FILETYPE, "dylib is not MH_DYLIB")

    output_ipa.parent.mkdir(parents=True, exist_ok=True)
    temp_output = output_ipa.with_suffix(output_ipa.suffix + ".tmp")

    with zipfile.ZipFile(input_ipa) as zin:
        names = set(zin.namelist())
        require(EXECUTABLE in names, f"missing {EXECUTABLE}")
        require(INFO_PLIST in names, f"missing {INFO_PLIST}")
        require(NEWKIT in names, f"missing {NEWKIT}")

        info = plistlib.loads(zin.read(INFO_PLIST))
        version = str(info.get("CFBundleShortVersionString", ""))
        require(
            version == EXPECTED_VERSION,
            f"game version is {version!r}; expected {EXPECTED_VERSION!r}",
        )

        with tempfile.TemporaryDirectory(prefix="blockman-package-") as tmp:
            tmp_dir = Path(tmp)
            original_exec = tmp_dir / "BlockyMods.original"
            patched_exec = tmp_dir / "BlockyMods.patched"
            newkit_path = tmp_dir / "BlockModsGameNewKit"
            original_exec.write_bytes(zin.read(EXECUTABLE))
            newkit_path.write_bytes(zin.read(NEWKIT))

            uuid = read_uuid(newkit_path)
            require(
                uuid == EXPECTED_UUID,
                "NewKit UUID does not match Blockman GO 3.34.1",
            )

            binary = lief.parse(str(original_exec))
            require(binary is not None, "LIEF could not parse BlockyMods")
            if isinstance(binary, lief.MachO.FatBinary):
                require(len(binary) == 1, "unexpected universal executable")
                binary = binary.at(0)
            require(
                not any(lib.name == INSTALL_NAME for lib in binary.libraries),
                "input IPA already contains BlockmanMenu.dylib",
            )
            result = binary.add_library(INSTALL_NAME)
            require(result is not None, "LIEF failed to add LC_LOAD_DYLIB")
            # The original signature covered the old load commands. Removing it
            # makes clear that the installer must re-sign the whole IPA.
            try:
                binary.remove_signature()
            except Exception:
                pass
            binary.write(str(patched_exec))

            check = lief.parse(str(patched_exec))
            require(check is not None, "LIEF could not re-open patched executable")
            if isinstance(check, lief.MachO.FatBinary):
                check = check.at(0)
            require(
                any(lib.name == INSTALL_NAME for lib in check.libraries),
                "patched executable lacks BlockmanMenu LC_LOAD_DYLIB",
            )
            require(
                check.entrypoint == binary.entrypoint,
                "entrypoint changed while patching",
            )
            require(
                check.header.file_type == binary.header.file_type,
                "Mach-O file type changed while patching",
            )

            patched_exec_bytes = patched_exec.read_bytes()

        with zipfile.ZipFile(temp_output, "w", compression=zipfile.ZIP_DEFLATED) as zout:
            for item in zin.infolist():
                name = item.filename
                if (
                    name == EXECUTABLE
                    or name == DYLIB_ENTRY
                    or name.startswith(f"{APP}/_CodeSignature/")
                ):
                    continue
                data = zin.read(name)
                new_item = zipfile.ZipInfo(name, date_time=item.date_time)
                new_item.compress_type = item.compress_type
                new_item.external_attr = item.external_attr
                new_item.internal_attr = item.internal_attr
                new_item.create_system = item.create_system
                zout.writestr(new_item, data)

            new_item = zipfile.ZipInfo(EXECUTABLE, date_time=(2026, 12, 17, 0, 0, 0))
            new_item.compress_type = zipfile.ZIP_DEFLATED
            zout.writestr(new_item, patched_exec_bytes)

            new_item = zipfile.ZipInfo(DYLIB_ENTRY, date_time=(2026, 12, 17, 0, 0, 0))
            new_item.compress_type = zipfile.ZIP_DEFLATED
            zout.writestr(new_item, dylib_bytes)

    os.replace(temp_output, output_ipa)
    print(f"Wrote {output_ipa}")
    print(f"SHA-256 {sha256(output_ipa)}")
    print("Unsigned output: re-sign it with your installer before installing.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
