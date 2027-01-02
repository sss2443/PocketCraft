#!/usr/bin/env python3
"""PocketCraft 应用图标生成器：把 16x16 像素草方块按最近邻放大到 1024x1024。

纯 zlib + struct 手写 PNG，不依赖 Pillow，也不经过任何生图模型——图就是下面这几行像素。
用法：python3 Tools/make_icon.py <输出路径>
"""

import struct
import sys
import zlib

SIZE = 1024
GRID = 16
CELL = SIZE // GRID

PALETTE = [
    (20, 24, 30),     # 0 深底/描边
    (84, 148, 61),    # 1 草 暗
    (107, 179, 77),   # 2 草 亮
    (115, 77, 43),    # 3 土 暗
    (140, 97, 56),    # 4 土 亮
    (89, 59, 33),     # 5 土 最深
]

PATTERN = [
    "0000000000000000",
    "0122112211221100",
    "0211221122112210",
    "0112111221112210",
    "0211221121122110",
    "0122112211221120",
    "0033433343343344",
    "0043343433443343",
    "0034333433433433",
    "0035333533535335",
    "0043343343343334",
    "0034334334334334",
    "0053343433434335",
    "0043344334334433",
    "0034334334334333",
    "0000000000000000",
]


def build_rows():
    rows = []
    for gy in range(GRID):
        codes = PATTERN[gy]
        line = bytearray()
        for gx in range(GRID):
            color = PALETTE[int(codes[gx], 16)]
            line.extend(bytes(color) * CELL)
        for _ in range(CELL):
            rows.append(bytes(line))
    return rows


def chunk(tag, payload):
    return (
        struct.pack(">I", len(payload))
        + tag
        + payload
        + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)
    )


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "icon-1024.png"

    raw = bytearray()
    for row in build_rows():
        raw.append(0)  # 每行用 filter 0
        raw.extend(row)

    ihdr = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)
    data = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + chunk(b"IEND", b"")
    )

    with open(out, "wb") as handle:
        handle.write(data)
    print("wrote %s (%d bytes)" % (out, len(data)))


if __name__ == "__main__":
    main()
