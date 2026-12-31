#!/bin/sh
# The pedal's fonts (csource/icap_font_*.c), made from Jost (OFL, https://github.com/google/fonts,
# ofl/jost: its static Medium and Bold, e.g. from fonts.googleapis.com) with lv_font_conv
# (npm i -g lv_font_conv):
#   regular 14/18/28: Jost Medium: ASCII, the degree sign and the bullet, with the FontAwesome
#     symbols the UI shows (LVGL's woff, the list tools/font_subset.py --keep keeps)
#   bold 14/18/28/40: Jost Bold, ASCII only (symbols come from the regular fonts)
# The regular 28 is kept compressed (tools/font_compress.py: the same pixels, a few KB less), every
# bold one by lv_font_conv (they draw titles, values and the large status, not the lists' and the log's
# text). The regular 14 and 18 draw most of the text and stay plain: compressed, they'd save 2.2 KB and
# cost core1 a quarter more instructions drawing (FIRMWARE-CHANGES 114).
#   tools/make_fonts.sh [dir with Jost-Medium.ttf and Jost-Bold.ttf]   (default ~/Library/Fonts)
set -e
cd "$(dirname "$0")/.."
dir=${1:-$HOME/Library/Fonts}
fa=vendor/lvgl/scripts/built_in_font/FontAwesome5-Solid+Brands+Regular.woff
syms=$(python3 tools/font_subset.py --keep | tr ',' '\n' | grep -i '^0xf' | paste -sd, -)
for s in 14 18 28; do
  lv_font_conv --no-compress --no-prefilter --bpp 4 --size $s --font "$dir/Jost-Medium.ttf" -r 0x20-0x7E,0xB0,0x2022 \
    --font $fa -r "$syms" --format lvgl --lv-font-name jost_$s --force-fast-kern-format -o csource/icap_font_$s.c
done
for s in 14 18 28 40; do
  lv_font_conv --bpp 4 --size $s --font "$dir/Jost-Bold.ttf" -r 0x20-0x7E \
    --format lvgl --lv-font-name jost_bold_$s -o csource/icap_font_bold_$s.c
done
python3 tools/font_compress.py csource/icap_font_28.c
echo ">> fonts made"
