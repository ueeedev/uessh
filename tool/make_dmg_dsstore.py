"""Writes a Finder .DS_Store for the uessh macOS DMG installer.

    python3 tool/make_dmg_dsstore.py \
        --mount /Volumes/uessh \
        --volname uessh \
        --background .background/background.tiff \
        --app uessh.app

Pure Python standard library (zero third-party packages, zero Finder
AppleScript / GUI automation), so it produces the exact same Retina DMG
layout locally and on headless GitHub Actions macOS runners.
"""

from __future__ import annotations

import argparse
import os
import plistlib
import struct
from pathlib import Path

# Classic Mac HFS+ epoch: 1904-01-01 00:00:00 UTC.
MAC_EPOCH_OFFSET = 2082844800

# Window & layout geometry (logical points).
WINDOW_LEFT = 240
WINDOW_TOP = 300
CONTENT_WIDTH = 660
CONTENT_HEIGHT = 390
TITLEBAR_HEIGHT = 28
ICON_SIZE = 160.0
TEXT_SIZE = 14.0
APP_POS = (180, 175)
APPLICATIONS_POS = (480, 175)


def _mac_timestamp(unix_ts: float) -> int:
    return max(0, int(unix_ts) + MAC_EPOCH_OFFSET)


def _encode_macroman(text: str, max_len: int) -> bytes:
    raw = text.encode("mac_roman", errors="replace")[:max_len]
    return bytes([len(raw)]) + raw + b"\x00" * (max_len - len(raw))


def _tlv(tag: int, payload: bytes) -> bytes:
    pad = b"\x00" if (len(payload) % 2) else b""
    return struct.pack(">hH", tag, len(payload)) + payload + pad


def build_alias_v2(mount_dir: Path, volname: str, rel_bg_path: str) -> bytes:
    """Builds a macOS Alias v2 record pointing to [rel_bg_path] on [mount_dir].

    Matches the classic Alias Manager record Finder expects in the `.DS_Store`
    `icvp` dictionary's `backgroundImageAlias` key for HFS+ DMG volumes.
    """
    bg_path = mount_dir / rel_bg_path
    parent_path = bg_path.parent
    vol_st = os.stat(mount_dir)
    parent_st = os.stat(parent_path)
    target_st = os.stat(bg_path)

    vol_ctime = _mac_timestamp(getattr(vol_st, "st_birthtime", vol_st.st_ctime))
    target_ctime = _mac_timestamp(
        getattr(target_st, "st_birthtime", target_st.st_ctime)
    )

    filename = bg_path.name
    parent_name = parent_path.name
    posix_path = "/" + rel_bg_path.lstrip("/")
    hfs_path = volname + ":" + rel_bg_path.lstrip("/").replace("/", ":")

    # Variable-length tagged extras (Mac OS X / HFS+ Unicode + POSIX metadata).
    extras = bytearray()
    # Tag 0: parent directory name (MacRoman)
    extras += _tlv(0, parent_name.encode("mac_roman", errors="replace"))
    # Tag 16: target creation date (UTCDateTime: uint16 hi, uint32 lo, uint16 frac)
    extras += _tlv(16, struct.pack(">HIH", 0, target_ctime, 0))
    # Tag 17: volume creation date (UTCDateTime)
    extras += _tlv(17, struct.pack(">HIH", 0, vol_ctime, 0))
    # Tag 1: parent directory CNID chain (4-byte big-endian inode)
    extras += _tlv(1, struct.pack(">I", parent_st.st_ino & 0xFFFFFFFF))
    # Tag 2: HFS colon path
    extras += _tlv(2, hfs_path.encode("mac_roman", errors="replace"))
    # Tag 14: Unicode target filename (uint16 char count + UTF-16BE)
    u_file = filename.encode("utf-16-be")
    extras += _tlv(14, struct.pack(">H", len(filename)) + u_file)
    # Tag 15: Unicode volume name (uint16 char count + UTF-16BE)
    u_vol = volname.encode("utf-16-be")
    extras += _tlv(15, struct.pack(">H", len(volname)) + u_vol)
    # Tag 18: POSIX path relative to volume root (UTF-8)
    extras += _tlv(18, posix_path.encode("utf-8"))
    # Tag 19: standard macOS volume mount path (never the build temp dir)
    extras += _tlv(19, f"/Volumes/{volname}".encode("utf-8"))
    # Tag -1: end marker
    extras += struct.pack(">hH", -1, 0)

    # Fixed 150-byte Alias v2 header (excluding trailing extras).
    total_len = 150 + len(extras)
    header = bytearray()
    header += b"\x00\x00\x00\x00"  # appinfo (4)
    header += struct.pack(">H", total_len)  # recsize (2)
    header += struct.pack(">H", 2)  # version = 2 (2)
    header += struct.pack(">H", 0)  # kind = file (2)
    header += _encode_macroman(volname, 27)  # volname Pascal str (28)
    header += struct.pack(">I", vol_ctime)  # volume creation date (4)
    header += b"H+"  # HFS+ filesystem type (2)
    header += struct.pack(">H", 5)  # disk type = other/ejectable (2)
    header += struct.pack(">I", parent_st.st_ino & 0xFFFFFFFF)  # parent CNID (4)
    header += _encode_macroman(filename, 63)  # filename Pascal str (64)
    header += struct.pack(">I", target_st.st_ino & 0xFFFFFFFF)  # target CNID (4)
    header += struct.pack(">I", target_ctime)  # target creation date (4)
    header += b"\x00\x00\x00\x00"  # file type (4)
    header += b"\x00\x00\x00\x00"  # file creator (4)
    header += struct.pack(">h", -1)  # nlvl_from (2)
    header += struct.pack(">h", -1)  # nlvl_to (2)
    header += struct.pack(">I", 0x00000D02)  # volattrs (4)
    header += struct.pack(">H", 0)  # volfsid (2)
    header += b"\x00" * 10  # reserved (10)
    assert len(header) == 150, f"expected 150-byte alias header, got {len(header)}"
    return bytes(header + extras)


def _encode_record(name: str, code: bytes, dtype: bytes, value: bytes | int) -> bytes:
    name_utf16 = name.encode("utf-16-be")
    out = bytearray()
    out += struct.pack(">I", len(name))
    out += name_utf16
    out += code
    out += dtype
    if dtype == b"blob":
        assert isinstance(value, (bytes, bytearray))
        out += struct.pack(">I", len(value)) + bytes(value)
    elif dtype in (b"long", b"shor"):
        assert isinstance(value, int)
        out += struct.pack(">I", value)
    elif dtype == b"bool":
        assert isinstance(value, int)
        out += struct.pack(">B", 1 if value else 0)
    else:
        raise ValueError(f"Unsupported DS_Store record type: {dtype!r}")
    return bytes(out)


def _encode_dsstore(records: list[tuple[str, bytes, bytes, bytes | int]]) -> bytes:
    """Serializes sorted `.DS_Store` records into an Apple Buddy-allocator file."""
    # Finder sorts records by case-insensitive filename, then 4-char code.
    sorted_records = sorted(records, key=lambda r: (r[0].lower(), r[1]))

    leaf = bytearray()
    leaf += struct.pack(">II", 0, len(sorted_records))
    for name, code, dtype, value in sorted_records:
        leaf += _encode_record(name, code, dtype, value)

    # Pick power-of-2 leaf block size >= 4096 bytes.
    leaf_pow = 12
    while (1 << leaf_pow) < len(leaf):
        leaf_pow += 1
    leaf_size = 1 << leaf_pow
    leaf_offset = 0x2000
    assert leaf_offset % leaf_size == 0 or leaf_pow <= 13
    if leaf_offset % leaf_size != 0:
        leaf_offset = leaf_size
    total_body_size = leaf_offset + leaf_size

    # Block 0: Buddy root block at 0x0800 (2048 bytes = 2^11).
    root_offset = 0x0800
    root_pow = 11
    root_size = 1 << root_pow

    # Block 1: DSDB superblock at 0x1000 (32 bytes = 2^5).
    dsdb_offset = 0x1000
    dsdb_pow = 5
    dsdb = struct.pack(
        ">IIIII",
        2,  # root B-tree node block ID
        0,  # B-tree height (0 = leaf only)
        len(sorted_records),
        1,  # number of B-tree nodes
        leaf_size,  # page size
    )

    # Build Buddy root block.
    block_addrs = [
        root_offset | root_pow,
        dsdb_offset | dsdb_pow,
        leaf_offset | leaf_pow,
    ]
    root = bytearray()
    root += struct.pack(">II", len(block_addrs), 0)
    for addr in block_addrs:
        root += struct.pack(">I", addr)
    # Pad offset table to a multiple of 256 entries (standard Buddy format).
    root += b"\x00" * ((256 - len(block_addrs)) * 4)
    # Table of contents: 1 entry ("DSDB" -> block 1).
    root += struct.pack(">IB", 1, 4) + b"DSDB" + struct.pack(">I", 1)

    # Free lists for orders 0..31 covering all unallocated aligned chunks.
    free_lists: list[list[int]] = [[] for _ in range(32)]
    # [0x0020 .. 0x0800) free after the 32-byte Buddy header at 0x0000.
    for p in range(5, 11):
        free_lists[p].append(1 << p)
    # [0x1020 .. 0x2000) free after the 32-byte DSDB block at 0x1000.
    for p in range(5, 12):
        free_lists[p].append(0x1000 + (1 << p))
    # Any gap between 0x2000 and leaf_offset (only if leaf_size > 8192).
    cursor = 0x2000
    while cursor < leaf_offset:
        step_pow = 13
        while (cursor % (1 << (step_pow + 1)) == 0) and (
            cursor + (1 << (step_pow + 1)) <= leaf_offset
        ):
            step_pow += 1
        free_lists[step_pow].append(cursor)
        cursor += 1 << step_pow

    for fl in free_lists:
        root += struct.pack(">I", len(fl))
        for off in fl:
            root += struct.pack(">I", off)
    assert len(root) <= root_size, f"Buddy root overflow: {len(root)} > {root_size}"

    # Assemble Buddy body (everything after the 4-byte leading alignment word).
    body = bytearray(total_body_size)
    # 32-byte Buddy header at offset 0.
    body[0:20] = struct.pack(">4sIII", b"Bud1", root_offset, root_size, root_offset)
    body[root_offset : root_offset + len(root)] = root
    body[dsdb_offset : dsdb_offset + len(dsdb)] = dsdb
    body[leaf_offset : leaf_offset + len(leaf)] = leaf

    return struct.pack(">I", 1) + bytes(body)


def write_dmg_dsstore(
    mount_dir: Path,
    volname: str,
    rel_bg_path: str,
    app_bundle_name: str,
) -> Path:
    alias = build_alias_v2(mount_dir, volname, rel_bg_path)

    window_height = CONTENT_HEIGHT + TITLEBAR_HEIGHT
    bwsp = plistlib.dumps(
        {
            "ContainerShowSidebar": False,
            "ShowPathbar": False,
            "ShowSidebar": False,
            "ShowStatusBar": False,
            "ShowTabView": False,
            "ShowToolbar": False,
            "WindowBounds": (
                f"{{{{{WINDOW_LEFT}, {WINDOW_TOP}}}, "
                f"{{{CONTENT_WIDTH}, {window_height}}}}}"
            ),
        },
        fmt=plistlib.FMT_BINARY,
    )

    icvp = plistlib.dumps(
        {
            "arrangeBy": "none",
            "backgroundColorBlue": 0.9686274509803922,
            "backgroundColorGreen": 0.9450980392156862,
            "backgroundColorRed": 0.9450980392156862,
            "backgroundImageAlias": alias,
            "backgroundType": 2,
            "gridOffsetX": 0.0,
            "gridOffsetY": 0.0,
            "gridSpacing": 100.0,
            "iconSize": ICON_SIZE,
            "labelOnBottom": True,
            "showIconPreview": True,
            "showItemInfo": False,
            "textSize": TEXT_SIZE,
            "viewOptionsVersion": 1,
        },
        fmt=plistlib.FMT_BINARY,
    )

    # Legacy Finder window info: (top, left, bottom, right), view='icnv', flags=0.
    fwi0 = struct.pack(
        ">HHHH4sI",
        WINDOW_TOP,
        WINDOW_LEFT,
        WINDOW_TOP + window_height,
        WINDOW_LEFT + CONTENT_WIDTH,
        b"icnv",
        0,
    )

    def iloc(pos: tuple[int, int]) -> bytes:
        # X, Y (uint32 BE) + 8-byte sentinel (0xFFFFFFFF, 0xFFFF0000).
        return struct.pack(">IIII", pos[0], pos[1], 0xFFFFFFFF, 0xFFFF0000)

    records: list[tuple[str, bytes, bytes, bytes | int]] = [
        (".", b"bwsp", b"blob", bwsp),
        (".", b"fwi0", b"blob", fwi0),
        (".", b"fwsw", b"long", 0),
        (".", b"fwvh", b"shor", CONTENT_HEIGHT),
        (".", b"icvp", b"blob", icvp),
        (".", b"vSrn", b"long", 1),
        (app_bundle_name, b"Iloc", b"blob", iloc(APP_POS)),
        ("Applications", b"Iloc", b"blob", iloc(APPLICATIONS_POS)),
    ]

    ds_store_path = mount_dir / ".DS_Store"
    ds_store_path.write_bytes(_encode_dsstore(records))
    return ds_store_path


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mount", required=True, type=Path)
    parser.add_argument("--volname", required=True)
    parser.add_argument("--background", required=True)
    parser.add_argument("--app", default="uessh.app")
    args = parser.parse_args()
    out = write_dmg_dsstore(args.mount, args.volname, args.background, args.app)
    print(f"wrote {out} ({out.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
