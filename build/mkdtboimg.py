#!/usr/bin/env python3
"""Write an Android DTBO table holding the given device-tree blobs, in order.

Usage: mkdtboimg.py <output> <blob.dtbo>...

The format is AOSP's "DTB/DTBO partitions" layout: a 32-byte big-endian header
(magic 0xd7b7ab1e), one 32-byte entry per blob, then the blobs. Entry id, rev and
custom words stay zero, as in LineageOS's own kebab recovery_dtbo; ABL picks an
overlay by the qcom,msm-id and qcom,board-id inside each blob.
"""
import struct
import sys

MAGIC = 0xD7B7AB1E
FDT_MAGIC = 0xD00DFEED
HEADER_SIZE = 32
ENTRY_SIZE = 32
PAGE_SIZE = 4096
VERSION = 0


def main(argv):
    if len(argv) < 3:
        sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
        return 2
    out, paths = argv[1], argv[2:]
    blobs = []
    for p in paths:
        with open(p, "rb") as f:
            b = f.read()
        if len(b) < 8 or struct.unpack(">I", b[:4])[0] != FDT_MAGIC:
            sys.stderr.write(f"{p}: not a flattened device tree\n")
            return 1
        # The FDT header's totalsize is the blob's size; trailing bytes would be lost.
        if struct.unpack(">I", b[4:8])[0] != len(b):
            sys.stderr.write(f"{p}: size does not match its FDT header\n")
            return 1
        blobs.append(b)

    offset = HEADER_SIZE + ENTRY_SIZE * len(blobs)
    entries = b""
    for b in blobs:
        entries += struct.pack(">8I", len(b), offset, 0, 0, 0, 0, 0, 0)
        offset += len(b)
    total = offset
    header = struct.pack(
        ">8I", MAGIC, total, HEADER_SIZE, ENTRY_SIZE, len(blobs), HEADER_SIZE,
        PAGE_SIZE, VERSION,
    )
    with open(out, "wb") as f:
        f.write(header + entries + b"".join(blobs))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
