#!/usr/bin/env python3
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
"""Check that a built panel's icon font has every icon the panel's code names.

    python gui/tool/check_icons.py PANEL_DIR [FLUTTER_ROOT]

A release build keeps of the icon font only the icons the code uses. Flutter
has been seen to leave an older build's font in place: the panel then came up
with blanks where the newer icons should be. This reads the icons named in
gui/lib (Icons.name), their code points from the Flutter SDK's icons.dart, and
the font's character map, and fails if one is missing.
"""
import os
import re
import shutil
import struct
import sys


def cmap_codepoints(path):
    """The code points an OpenType font maps, from its cmap table (formats 4 and 12)."""
    data = open(path, "rb").read()
    num_tables = struct.unpack(">H", data[4:6])[0]
    cmap = None
    for i in range(num_tables):
        tag, _, offset, length = struct.unpack(">4sIII", data[12 + 16 * i:28 + 16 * i])
        if tag == b"cmap":
            cmap = data[offset:offset + length]
    if cmap is None:
        raise SystemExit("check_icons: %s has no cmap table" % path)
    points = set()
    for i in range(struct.unpack(">H", cmap[2:4])[0]):
        sub = cmap[struct.unpack(">I", cmap[8 + 8 * i:12 + 8 * i])[0]:]
        fmt = struct.unpack(">H", sub[0:2])[0]
        if fmt == 4:
            seg = struct.unpack(">H", sub[6:8])[0] // 2
            ends = struct.unpack(">%dH" % seg, sub[14:14 + 2 * seg])
            starts = struct.unpack(">%dH" % seg, sub[16 + 2 * seg:16 + 4 * seg])
            for s, e in zip(starts, ends):
                if s != 0xFFFF:
                    points.update(range(s, e + 1))
        elif fmt == 12:
            for g in range(struct.unpack(">I", sub[12:16])[0]):
                s, e, _ = struct.unpack(">III", sub[16 + 12 * g:28 + 12 * g])
                points.update(range(s, e + 1))
    return points


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    panel = sys.argv[1]
    root = sys.argv[2] if len(sys.argv) > 2 else os.environ.get("FLUTTER_ROOT", "")
    if not root:
        flutter = shutil.which("flutter")
        if flutter:
            root = os.path.dirname(os.path.dirname(os.path.realpath(flutter)))
    icons_dart = os.path.join(root, "packages", "flutter", "lib", "src", "material", "icons.dart")
    if not os.path.isfile(icons_dart):
        raise SystemExit("check_icons: no Flutter SDK found (give its root, or set FLUTTER_ROOT)")
    code = dict(re.findall(r"static const IconData (\w+) =\s*IconData\(\s*(0x[0-9a-fA-F]+)", open(icons_dart, encoding="utf-8").read()))

    lib = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib")
    used = {}
    for name in sorted(os.listdir(lib)):
        if name.endswith(".dart"):
            for icon in re.findall(r"\bIcons\.(\w+)", open(os.path.join(lib, name), encoding="utf-8").read()):
                used.setdefault(icon, name)
    font = os.path.join(panel, "data", "flutter_assets", "fonts", "MaterialIcons-Regular.otf")
    if not os.path.isfile(font):
        raise SystemExit("check_icons: no icon font at %s" % font)
    have = cmap_codepoints(font)
    unknown = [i for i in used if i not in code]
    missing = [i for i in used if i in code and int(code[i], 16) not in have]
    if unknown:
        raise SystemExit("check_icons: icons.dart does not have: %s" % ", ".join(sorted(unknown)))
    if missing:
        raise SystemExit("check_icons: %s lacks %d of the %d icons the panel uses (%s): it is an older build's font; "
                         "run `flutter clean` in gui/ and build the panel again"
                         % (font, len(missing), len(used), ", ".join("%s in %s" % (i, used[i]) for i in sorted(missing))))
    print("check_icons: the panel's font has all %d icons the code names (%d glyphs)" % (len(used), len(have)))


if __name__ == "__main__":
    main()
