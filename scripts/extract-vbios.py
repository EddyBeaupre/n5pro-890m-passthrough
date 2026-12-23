#!/usr/bin/env python3
"""Extract the AMD iGPU VBIOS from the host's ACPI VFCT table.

Usage (as root): python3 extract-vbios.py vbios_890m.bin [vendor:device]
"""
import hashlib
import struct
import sys

VFCT = "/sys/firmware/acpi/tables/VFCT"


def main():
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    out = sys.argv[1]
    wanted = (sys.argv[2] if len(sys.argv) == 3 else "1002:150e").lower()
    try:
        data = open(VFCT, "rb").read()
    except OSError as e:
        sys.exit(f"Cannot read {VFCT}: {e}")

    off = struct.unpack_from("<I", data, 0x34)[0]
    while off + 28 <= len(data):
        bus, dev, fn, ven, did, _, _, _, size = struct.unpack_from("<IIIHHHHII", data, off)
        if size == 0:
            break
        image = data[off + 28:off + 28 + size]
        ident = f"{ven:04x}:{did:04x}"
        print(f"Image found: {bus:02x}:{dev:02x}.{fn} {ident}, {size} bytes")
        if ident == wanted:
            if len(image) != size or image[:2] != b"\x55\xaa" or sum(image) % 256:
                sys.exit("Invalid VBIOS image (size, signature or checksum)")
            with open(out, "wb") as f:
                f.write(image)
            print(f"Written: {out}\nsha256: {hashlib.sha256(image).hexdigest()}")
            return
        off += 28 + size
    sys.exit(f"No {wanted} VBIOS in the VFCT table")


if __name__ == "__main__":
    main()
