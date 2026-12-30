#!/usr/bin/env python3
"""Subset an LVGL 8 font (lv_font_conv's C output, uncompressed) to some code points.

    tools/font_subset.py <in.c> <out.c> <font name> <code points>

The code points are comma-separated, each a number (0x.. or decimal) or a range
(a-b). The glyphs kept are copied byte for byte (bitmaps, metrics, kerning
classes); only the glyphs left out, and the cmap entries that reached them, go.
The firmware's regular fonts are LVGL's built-in Montserrat cut down this way
(csource/icap_font_*.c): every glyph but the FontAwesome symbols the UI doesn't
show. To regenerate them, from the repo root:

    for s in 14 18 28; do
      python3 tools/font_subset.py vendor/lvgl/src/font/lv_font_montserrat_$s.c \\
        csource/icap_font_$s.c montserrat_$s "$(python3 tools/font_subset.py --keep)"
    done
    python3 tools/font_compress.py csource/icap_font_28.c

The 28 is kept compressed (tools/font_compress.py: the same pixels, 5.6 KB
less, drawn a little slower); the 14 and 18 draw most of the screen's text,
so they stay plain (compressed, 2.6 KB less, everything drawn ~4% slower).
"""
import re
import sys

# What the firmware keeps of LVGL's Montserrat: everything the built-in fonts
# have outside the FontAwesome symbols (ASCII, the degree sign, the bullet),
# which is all user text can use, and the symbols ui/lvgl.nim names (LV_SYMBOL_*).
KEEP = "0x20-0x7E,0xB0,0x2022," + ",".join([
    "0xF00C",  # OK
    "0xF013",  # SETTINGS
    "0xF053",  # LEFT
    "0xF054",  # RIGHT
    "0xF078",  # DOWN
    "0xF0E7",  # CHARGE
    "0xF287",  # USB
    "0xF8A2",  # NEW_LINE
])


def parse_points(spec):
    out = set()
    for part in spec.split(","):
        part = part.strip()
        if not part:
            continue
        if "-" in part:
            a, b = part.split("-")
            out.update(range(int(a, 0), int(b, 0) + 1))
        else:
            out.add(int(part, 0))
    return out


def array_block(src, decl):
    """(start, end, body) of `decl ... = { body };`."""
    m = re.search(re.escape(decl) + r"\[\]\s*=\s*\{", src)
    if not m:
        raise SystemExit("no array " + decl)
    end = src.index("};", m.end())
    return m.end(), end, src[m.end():end]


def numbers(body):
    body = re.sub(r"/\*.*?\*/", "", body, flags=re.S)
    return [int(x, 0) for x in re.findall(r"-?(?:0x[0-9a-fA-F]+|\d+)", body)]


def main():
    if sys.argv[1:] == ["--keep"]:
        print(KEEP)
        return
    src_path, out_path, name, spec = sys.argv[1:5]
    keep = parse_points(spec)
    src = open(src_path).read()
    if "glyph_id_ofs_list = NULL" not in src or "LV_FONT_FMT_TXT_CMAP_FORMAT0_FULL" in src:
        raise SystemExit("only FORMAT0_TINY / SPARSE_TINY cmaps are handled")
    if re.search(r"\.bitmap_format\s*=\s*[1-9]", src):
        raise SystemExit("compressed fonts aren't handled")

    # The glyphs: id 0 is reserved, then each cmap's code points in order.
    cmap_re = re.compile(
        r"\.range_start = (\d+), \.range_length = (\d+), \.glyph_id_start = (\d+),\s*"
        r"\.unicode_list = (\w+), \.glyph_id_ofs_list = NULL, \.list_length = (\d+), \.type = (\w+)")
    cmaps = [list(m.groups()) + [m.span()] for m in cmap_re.finditer(src)]
    glyph_cp = {}                                   # old glyph id -> code point
    for start, length, gid0, ulist, n, typ, _ in cmaps:
        start, length, gid0 = int(start), int(length), int(gid0)
        if typ == "LV_FONT_FMT_TXT_CMAP_FORMAT0_TINY":
            for k in range(length):
                glyph_cp[gid0 + k] = start + k
        elif typ == "LV_FONT_FMT_TXT_CMAP_SPARSE_TINY":
            _, _, body = array_block(src, "static const uint16_t " + ulist)
            for k, ofs in enumerate(numbers(body)):
                glyph_cp[gid0 + k] = start + ofs
        else:
            raise SystemExit("cmap type " + typ)
    kept = [0] + [g for g in sorted(glyph_cp) if glyph_cp[g] in keep]
    new_id = {g: i for i, g in enumerate(kept)}
    missing = keep - {glyph_cp[g] for g in kept[1:]}
    if missing:
        raise SystemExit("not in the font: " + ", ".join(hex(c) for c in sorted(missing)))

    out = src
    edits = []                                      # (start, end, text), applied from the end

    # Bitmaps and descriptions.
    dsc_re = re.compile(r"\{\.bitmap_index = (\d+), \.adv_w = (-?\d+), \.box_w = (\d+), \.box_h = (\d+), "
                        r"\.ofs_x = (-?\d+), \.ofs_y = (-?\d+)\}")
    ds, de, dbody = array_block(src, "static const lv_font_fmt_txt_glyph_dsc_t glyph_dsc")
    dscs = [tuple(int(x) for x in m.groups()) for m in dsc_re.finditer(dbody)]
    bpp = int(re.search(r"\.bpp = (\d+)", src).group(1))
    bs, be, bbody = array_block(src, "static LV_ATTRIBUTE_LARGE_CONST const uint8_t glyph_bitmap")
    bitmap = numbers(bbody)
    new_bitmap_lines, new_dsc_lines, pos = [], [], 0
    for g in kept:
        idx, adv, bw, bh, ox, oy = dscs[g]
        size = (bw * bh * bpp + 7) // 8
        if g == 0:
            new_dsc_lines.append("    {.bitmap_index = 0, .adv_w = 0, .box_w = 0, .box_h = 0, .ofs_x = 0, .ofs_y = 0} /* id = 0 reserved */")
            continue
        data = bitmap[idx:idx + size]
        new_bitmap_lines.append("\n    /* U+%04X */" % glyph_cp[g])
        for k in range(0, len(data), 8):
            new_bitmap_lines.append("    " + " ".join("0x%x," % b for b in data[k:k + 8]))
        new_dsc_lines.append("    {.bitmap_index = %d, .adv_w = %d, .box_w = %d, .box_h = %d, .ofs_x = %d, .ofs_y = %d}"
                             % (pos, adv, bw, bh, ox, oy))
        pos += size
    edits.append((bs, be, "\n".join(new_bitmap_lines) + "\n"))
    edits.append((ds, de, "\n" + ",\n".join(new_dsc_lines) + "\n"))

    # Character maps: the same ranges, each listing only what's kept.
    for start, length, gid0, ulist, n, typ, span in cmaps:
        start, gid0 = int(start), int(gid0)
        ids = [g for g in kept[1:] if g in range(gid0, gid0 + (int(length) if ulist == "NULL" else int(n)))]
        if not ids:
            raise SystemExit("a cmap would be empty")
        new_start = new_id[ids[0]]
        if typ == "LV_FONT_FMT_TXT_CMAP_FORMAT0_TINY":
            if [glyph_cp[g] for g in ids] != list(range(start, start + int(length))):
                raise SystemExit("a FORMAT0 range would need splitting")
            text = ".range_start = %d, .range_length = %s, .glyph_id_start = %d,\n        .unicode_list = NULL, .glyph_id_ofs_list = NULL, .list_length = 0, .type = %s" % (
                start, length, new_start, typ)
        else:
            ofs = [glyph_cp[g] - start for g in ids]
            us, ue, _ = array_block(src, "static const uint16_t " + ulist)
            edits.append((us, ue, "\n" + "".join(
                ("    " if k % 8 == 0 else " ") + "0x%x," % o + ("\n" if k % 8 == 7 or k == len(ofs) - 1 else "")
                for k, o in enumerate(ofs))))
            text = ".range_start = %d, .range_length = %d, .glyph_id_start = %d,\n        .unicode_list = %s, .glyph_id_ofs_list = NULL, .list_length = %d, .type = %s" % (
                start, ofs[-1] + 1, new_start, ulist, len(ofs), typ)
        edits.append((span[0], span[1], text))

    # Kerning classes, by glyph id.
    for decl in ("static const uint8_t kern_left_class_mapping", "static const uint8_t kern_right_class_mapping"):
        if decl + "[]" not in src:
            continue
        ks, ke, kbody = array_block(src, decl)
        classes = numbers(kbody)
        sub = [classes[g] for g in kept]
        edits.append((ks, ke, "\n" + "".join(
            ("    " if k % 8 == 0 else " ") + "%d," % c + ("\n" if k % 8 == 7 or k == len(sub) - 1 else "")
            for k, c in enumerate(sub))))
    if "kern_pair" in src or "kern_pairs" in src:
        raise SystemExit("pair kerning isn't handled")

    for s, e, text in sorted(edits, reverse=True):
        out = out[:s] + text + out[e:]

    # The font's name, its guard, and a note on where it came from.
    old = re.search(r"^(?:const )?lv_font_t (\w+) = \{", src, re.M).group(1)
    guard = re.search(r"#ifndef (LV_FONT_\w+)", src).group(1)
    head_end = out.index("*/") + 2                 # lv_font_conv's header (its options) stays as it was
    body = re.sub(r"\b%s\b" % old, name, out[head_end:])
    out = out[:head_end] + re.sub(r"\b%s\b" % guard, name.upper(), body)
    out = out.replace('#include "../../lvgl.h"', '#include "lvgl/lvgl.h"')     # built from csource/
    note = ("/* iCap'n: %s, cut down by tools/font_subset.py to %d of its %d glyphs:\n"
            " * %s */\n\n" % (src_path.split("/")[-1], len(kept) - 1, len(glyph_cp), spec))
    open(out_path, "w").write(note + out)
    print("%s: %d of %d glyphs, bitmap %d -> %d bytes" % (out_path, len(kept) - 1, len(glyph_cp), len(bitmap), pos))


if __name__ == "__main__":
    main()
