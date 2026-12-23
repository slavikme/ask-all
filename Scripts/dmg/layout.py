#!/usr/bin/env python3
"""Writes the .DS_Store that gives the disk image its look.

Finder keeps a folder's window size, background and icon places in this file. Writing it directly
avoids scripting Finder, which needs a permission and doesn't work on a build server.

The format is a small file system ("buddy allocator") holding a B-tree. All records fit in one node here.
Run: layout.py <volume> <background alias> <app name>
"""
import plistlib
import struct
import sys
from pathlib import Path

NODE_SIZE = 4096


def record(name: str, code: bytes, kind: bytes, value: bytes) -> tuple:
    body = struct.pack(">I", len(name.encode("utf-16-be")) // 2) + name.encode("utf-16-be") + code + kind + value
    return (name.lower(), code), body


def blob(value: bytes) -> bytes:
    return struct.pack(">I", len(value)) + value


def place(name: str, x: int, y: int) -> tuple:
    return record(name, b"Iloc", b"blob", blob(struct.pack(">IIII", x, y, 0xFFFFFFFF, 0xFFFF0000)))


def ds_store(records: list) -> bytes:
    bodies = [body for _, body in sorted(records)]
    node = struct.pack(">II", 0, len(bodies)) + b"".join(bodies)
    if len(node) > NODE_SIZE:
        raise SystemExit("The layout no longer fits in one node.")

    # Blocks: 0 is the allocator's own table, 1 the tree's header, 2 the only node.
    blocks = [(2048, 11), (32, 5), (4096, 12)]  # offset, log2(size)
    header = struct.pack(">IIIII", 2, 0, len(bodies), 1, NODE_SIZE)
    table = struct.pack(">II", len(blocks), 0)
    table += b"".join(struct.pack(">I", offset | power) for offset, power in blocks).ljust(256 * 4, b"\0")
    table += struct.pack(">I", 1) + b"\x04DSDB" + struct.pack(">I", 1)
    free = {power: 1 << power for power in range(6, 31) if power not in (11, 12)}
    for power in range(32):
        table += struct.pack(">II", 1, free[power]) if power in free else struct.pack(">I", 0)

    data = bytearray(4096 + NODE_SIZE)
    data[0:32] = b"Bud1" + struct.pack(">III", 2048, 2048, 2048) + bytes.fromhex("0000100c0000008700002 00b00000000".replace(" ", ""))
    data[32:32 + len(header)] = header
    data[2048:2048 + len(table)] = table
    data[4096:4096 + len(node)] = node
    return struct.pack(">I", 1) + bytes(data)


def main() -> None:
    volume, alias, app = Path(sys.argv[1]), Path(sys.argv[2]).read_bytes(), sys.argv[3]
    window = {
        "ContainerShowSidebar": False, "ShowPathbar": False, "ShowSidebar": False, "ShowStatusBar": False,
        "ShowTabView": False, "ShowToolbar": False, "SidebarWidth": 0,
        "WindowBounds": "{{240, 160}, {660, 468}}",  # 28 points of title bar above the 440 point picture
    }
    view = {
        "viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": alias,
        "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
        "arrangeBy": "none", "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0,
        "iconSize": 128.0, "textSize": 13.0, "labelOnBottom": True, "showIconPreview": False, "showItemInfo": False,
        "scrollPositionX": 0.0, "scrollPositionY": 0.0,
    }
    binary = lambda value: blob(plistlib.dumps(value, fmt=plistlib.FMT_BINARY))
    records = [
        record(".", b"bwsp", b"blob", binary(window)),
        record(".", b"icvl", b"type", b"icnv"),
        record(".", b"icvp", b"blob", binary(view)),
        record(".", b"vSrn", b"long", struct.pack(">I", 1)),
        # Icon centres, from the top. They match the points in background.swift.
        place(app, 170, 226), place("Applications", 490, 226),
        # Out of sight for people who show hidden files.
        place(".background.tiff", 170, 900), place(".DS_Store", 490, 900), place(".VolumeIcon.icns", 330, 900), place(".fseventsd", 650, 900),
    ]
    (volume / ".DS_Store").write_bytes(ds_store(records))


main()
