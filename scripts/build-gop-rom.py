#!/usr/bin/env python3
"""Build a UEFI PCI option ROM from the x64 AMD GOP driver found in the BIOS.

Usage: python3 build-gop-rom.py F8NAB.BIN.dump AMDGopDriver_890m.rom
The .dump folder is created by: uefiextract F8NAB.BIN all
"""
import hashlib
import os
import re
import struct
import sys

MARKER = "AMD GOP X64".encode("utf-16le")
VENDOR, DEVICE = 0x1002, 0x1640     # HDMI audio function, which carries the ROM
HEADER = 0xC0
PCIR = 0x1C


def is_x64_efi(d):
    if d[:2] != b"MZ" or len(d) < 0x40:
        return False
    pe = struct.unpack_from("<I", d, 0x3C)[0]
    return d[pe:pe + 4] == b"PE\0\0" and struct.unpack_from("<H", d, pe + 4)[0] == 0x8664


def find_gop(root):
    found = {}
    for folder, _, files in os.walk(root):
        for name in files:
            path = os.path.join(folder, name)
            if not 0x1000 < os.path.getsize(path) < 4 << 20:
                continue
            with open(path, "rb") as f:
                d = f.read()
            if is_x64_efi(d) and MARKER in d:
                found[hashlib.sha256(d).hexdigest()] = d
    return list(found.values())


def build(pe):
    blocks = (HEADER + len(pe) + 511) // 512
    h = bytearray(HEADER)
    # EFI header: signature, size, 0x0EF1, subsystem 0x0B, x64, uncompressed
    struct.pack_into("<HHIHHH", h, 0, 0xAA55, blocks, 0x0EF1, 0x0B, 0x8664, 0)
    struct.pack_into("<HH", h, 0x16, HEADER, PCIR)
    struct.pack_into("<4sHHHHB3sHHBBH", h, PCIR, b"PCIR", VENDOR, DEVICE, 0, 0x1C, 3,
                     b"\0\0\x03", blocks, 0, 3, 0x80, 0)
    return (bytes(h) + pe).ljust(blocks * 512, b"\xff")


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    drivers = find_gop(sys.argv[1])
    if len(drivers) != 1:
        sys.exit(f"{len(drivers)} x64 GOP driver(s) found, expected 1")
    pe = drivers[0]
    m = re.search(rb"(?:[ -~]\0)*A\0M\0D\0 \0G\0O\0P\0(?:[ -~]\0)+", pe)
    print("Driver:", m.group().decode("utf-16le") if m else "unknown version")
    rom = build(pe)
    with open(sys.argv[2], "wb") as f:
        f.write(rom)
    print(f"Written: {sys.argv[2]}, {len(rom)} bytes\nsha256: {hashlib.sha256(rom).hexdigest()}")


if __name__ == "__main__":
    main()
