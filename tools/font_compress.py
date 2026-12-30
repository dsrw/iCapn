#!/usr/bin/env python3
"""Compress an LVGL 8 font's bitmaps (lv_font_conv's C output, uncompressed) in place.

    tools/font_compress.py <font.c>...

The glyphs' pixels are unchanged: each glyph is read from the plain bitmap,
prefiltered (each row XORed with the one above) and run-length coded as
lv_font_conv does without --no-compress (its lib/font/compress.js, ported
here), and `.bitmap_format` becomes 1 (LV_FONT_FMT_TXT_COMPRESSED, which
`LV_USE_FONT_COMPRESSED` draws). Every glyph is decoded again the way LVGL's
lv_font_fmt_txt.c does (ported here too) and must come back bit for bit, or
nothing is written. The firmware's bold 28 and 40 came compressed from
lv_font_conv (FIRMWARE-CHANGES 101); the regular 28 is the subset of LVGL's
Montserrat (tools/font_subset.py, which takes only plain fonts), compressed
with this after it:

    python3 tools/font_compress.py csource/icap_font_28.c
"""
import re
import sys

RLE_SKIP_COUNT = 1
RLE_BIT_COLLAPSED_COUNT = 10
RLE_COUNTER_BITS = 6
RLE_COUNTER_MAX = (1 << RLE_COUNTER_BITS) - 1
RLE_MAX_REPEATS = RLE_COUNTER_MAX + RLE_BIT_COLLAPSED_COUNT + 1


class Bits:
    """Big-endian bit writer (lv_font_conv's BitStream with bigEndian)."""
    def __init__(self):
        self.out, self.n = bytearray(), 0

    def write(self, v, bits):
        for k in range(bits - 1, -1, -1):
            if self.n % 8 == 0:
                self.out.append(0)
            if (v >> k) & 1:
                self.out[-1] |= 0x80 >> (self.n % 8)
            self.n += 1


def compress(pixels, bpp):
    """compress.js: the flat (prefiltered) pixels, run-length coded."""
    bs = Bits()
    off = 0
    while off < len(pixels):
        p = pixels[off]
        same = 1
        while off + same < len(pixels) and pixels[off + same] == p:
            same += 1
        same = min(same, RLE_MAX_REPEATS + RLE_SKIP_COUNT)
        off += same
        if same <= RLE_SKIP_COUNT:
            for _ in range(same):
                bs.write(p, bpp)
            continue
        for _ in range(RLE_SKIP_COUNT):
            bs.write(p, bpp)
        same -= RLE_SKIP_COUNT
        if same <= RLE_BIT_COLLAPSED_COUNT:
            bs.write(p, bpp)
            for i in range(same):
                bs.write(1 if i < same - 1 else 0, 1)
            continue
        same -= RLE_BIT_COLLAPSED_COUNT + 1
        bs.write(p, bpp)
        for _ in range(RLE_BIT_COLLAPSED_COUNT + 1):
            bs.write(1, 1)
        bs.write(same, RLE_COUNTER_BITS)
    return bytes(bs.out)


def get_bits(data, pos, n):
    """lv_font_fmt_txt.c's get_bits (reading past the end gives 0s)."""
    v = 0
    for k in range(n):
        byte = data[(pos + k) >> 3] if (pos + k) >> 3 < len(data) else 0
        v = (v << 1) | ((byte >> (7 - ((pos + k) & 7))) & 1)
    return v


def decompress(data, w, h, bpp):
    """lv_font_fmt_txt.c's decompress (prefilter on): the glyph's pixels, flat."""
    state, rdp, prev, cnt = 'single', 0, 0, 0
    def rle_next():
        nonlocal state, rdp, prev, cnt
        if state == 'single':
            ret = get_bits(data, rdp, bpp)
            if rdp != 0 and prev == ret:
                cnt, state = 0, 'repeat'
            prev = ret
            rdp += bpp
        elif state == 'repeat':
            v = get_bits(data, rdp, 1)
            cnt += 1
            rdp += 1
            if v == 1:
                ret = prev
                if cnt == 11:
                    cnt = get_bits(data, rdp, 6)
                    rdp += 6
                    if cnt != 0:
                        state = 'counter'
                    else:
                        ret = get_bits(data, rdp, bpp)
                        prev = ret
                        rdp += bpp
                        state = 'single'
            else:
                ret = get_bits(data, rdp, bpp)
                prev = ret
                rdp += bpp
                state = 'single'
        else:
            ret = prev
            cnt -= 1
            if cnt == 0:
                ret = get_bits(data, rdp, bpp)
                prev = ret
                rdp += bpp
                state = 'single'
        return ret
    out, line = [], None
    for y in range(h):
        row = [rle_next() for _ in range(w)]
        line = row if line is None else [a ^ b for a, b in zip(row, line)]
        out += line
    return out


def array_block(src, decl):
    m = re.search(re.escape(decl) + r"\[\]\s*=\s*\{", src)
    if not m:
        raise SystemExit("no array " + decl)
    return m.end(), src.index("};", m.end())


def numbers(body):
    body = re.sub(r"/\*.*?\*/", "", body, flags=re.S)
    return [int(x, 0) for x in re.findall(r"0x[0-9a-fA-F]+|\d+", body)]


def compress_file(path):
    src = open(path).read()
    if not re.search(r"\.bitmap_format\s*=\s*0", src):
        raise SystemExit(path + ": not a plain font")
    bpp = int(re.search(r"\.bpp = (\d+)", src).group(1))
    dsc_re = re.compile(r"\{\.bitmap_index = (\d+), \.adv_w = (-?\d+), \.box_w = (\d+), \.box_h = (\d+), "
                        r"\.ofs_x = (-?\d+), \.ofs_y = (-?\d+)\}")
    ds, de = array_block(src, "static const lv_font_fmt_txt_glyph_dsc_t glyph_dsc")
    bs, be = array_block(src, "static LV_ATTRIBUTE_LARGE_CONST const uint8_t glyph_bitmap")
    bitmap = numbers(src[bs:be])
    labels = re.findall(r"/\* (U\+[0-9A-F]+.*?)\*/", src[bs:be])
    dscs = list(dsc_re.finditer(src[ds:de]))
    if len(labels) != len(dscs) - 1:
        raise SystemExit(path + ": the bitmap's glyph labels don't match the glyphs")
    new_bitmap, new_dsc, pos = [], [dscs[0].group(0)], 0       # (id 0 is reserved)
    for gid, m in enumerate(dscs[1:], 1):
        idx, adv, bw, bh, ox, oy = (int(x) for x in m.groups())
        new_dsc.append(m.group(0).replace("bitmap_index = %d," % idx, "bitmap_index = %d," % pos, 1))
        new_bitmap.append("\n    /* %s*/" % labels[gid - 1])
        if bw * bh == 0:
            continue
        raw = bitmap[idx:idx + (bw * bh * bpp + 7) // 8]
        pixels = [get_bits(raw, k * bpp, bpp) for k in range(bw * bh)]
        rows = [pixels[y * bw:(y + 1) * bw] for y in range(bh)]
        pre = rows[:1] + [[a ^ b for a, b in zip(rows[y], rows[y - 1])] for y in range(1, bh)]
        packed = compress([p for r in pre for p in r], bpp)
        if decompress(packed, bw, bh, bpp) != pixels:
            raise SystemExit("%s: %s doesn't come back" % (path, labels[gid - 1]))
        for k in range(0, len(packed), 8):
            new_bitmap.append("    " + " ".join("0x%x," % b for b in packed[k:k + 8]))
        pos += len(packed)
    out = src[:bs] + "\n".join(new_bitmap) + "\n" + src[be:]
    ds, de = array_block(out, "static const lv_font_fmt_txt_glyph_dsc_t glyph_dsc")
    it = iter(new_dsc)
    out = out[:ds] + dsc_re.sub(lambda m: next(it), out[ds:de]) + out[de:]
    out = re.sub(r"\.bitmap_format\s*=\s*0", ".bitmap_format = 1", out)
    out = ("/* iCap'n: the bitmaps compressed by tools/font_compress.py (the same pixels: bitmap_format 1). */\n"
           + out)
    open(path, "w").write(out)
    print("%s: bitmaps %d B -> %d B" % (path, len(bitmap), pos))


if __name__ == "__main__":
    for p in sys.argv[1:]:
        compress_file(p)
