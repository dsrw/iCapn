#!/usr/bin/env python3
"""The pedal's flash image (SYSEX-DFU.md), as build_pico.sh makes it.

    mkimage.py --slot-kb N BOOT.bin A.bin B.bin UPDATER.bin OUT.uf2

BOOT.bin (boot2 + the bootloader) goes at the start of flash, A.bin (the app
linked for slot A) in slot A, and a slot record (format 2: dfu/meta.nim) says
A runs, A holds this firmware in a slot of N KB, and B is empty and not
placed yet. That's what a pedal is flashed with by hand (BOOTSEL), and what
the simulator boots. B.bin (the app linked for slot B, at 0x010000 + N KB)
and UPDATER.bin (the updater, for slot A) aren't in it: the editor carries
them besides (sim/web/pack.mjs) and sends one when it updates a pedal. Their
sizes are checked here: each image fits its slot, and the updater stays far
below any slot (160 KB). The layout is src/icaptain/dfu/layout.nim's.

Slot B isn't written by hand because where it goes depends on the slot size,
and a pedal's saved rigs may be there (moved up for bigger slots, or not):
only the editor's update places it, after making room (SYSEX-DFU.md,
"Growing the slots"). Slot A always starts at 0x010000 and stays below the
lowest the saved rigs ever start (0x130000). The record's floor is that lowest
(or A's end, if higher), whatever the slots: so the firmware sees every saved
rig a pedal has, wherever an earlier firmware's slots left them, and the
editor's update moves any in the way before it places B.

Nothing else is in it: the rig (config, program), the saved rigs and the kept
state (each rig's live state, live_store.nim) are the pedal's own, never
shipped. A flash by hand leaves them as they were; the kept state is sealed
with the firmware's build id, so a pedal on another build starts every rig
from its initial values.
"""
import argparse
import struct
import sys
import zlib

FLASH = 0x10000000
BOOT_LEN = 0x010000
SLOT_A = 0x010000
RIGS_LOWEST = 0x130000      # RIGS_OFFSET: the saved rigs never start below it
UPDATER_MAX = 160 * 1024
META = 0x1F6000
META_LEN = 0x1000
PEDAL_OWN = ((RIGS_LOWEST, 0x1F2000), (0x1F2000, 0x1F6000), (0x1F8000, 0x200000))   # saved rigs, kept state, program + config
FAMILY_RP2040 = 0xE48BFF56
SRAM = (0x20000000, 0x20042000)


def meta_record(a: bytes, slot: int) -> bytes:
    """The first slot record (dfu/meta.nim, format 2): seq 1, A active and valid
    in a slot of `slot` bytes, B neither valid nor placed, the saved rigs' floor
    the lowest they ever start."""
    rec = struct.pack('<IIBBBBIIII', 0x49434644, 1, 0, 0, 1, 0, len(a), zlib.crc32(a), 0, 0)
    rec += bytes([0, 2]) + b'\xff' * 6                    # trial_boots, format 2, reserved
    rec += struct.pack('<I', zlib.crc32(rec))
    ext = bytes([24]) + b'\xff' * 3 + struct.pack('<IIIII', SLOT_A, slot, 0, 0, max(RIGS_LOWEST, SLOT_A + slot))
    rec += ext + struct.pack('<I', zlib.crc32(ext))
    return rec + b'\xff' * (256 - len(rec))


def uf2(regions) -> bytes:
    blocks = []
    for addr, data in regions:
        data += b'\xff' * (-len(data) % 256)
        for o in range(0, len(data), 256):
            blocks.append((FLASH + addr + o, data[o:o + 256]))
    out = bytearray()
    for n, (addr, payload) in enumerate(blocks):
        head = struct.pack('<IIIIIIII', 0x0A324655, 0x9E5D5157, 0x2000, addr, 256, n, len(blocks), FAMILY_RP2040)
        out += head + payload + b'\x00' * (476 - 256) + struct.pack('<I', 0x0AB16F30)
    return bytes(out)


def linked_for(img: bytes, at: int, size: int) -> bool:
    """Its vector table: a stack in SRAM, a Thumb reset handler inside [at, at + size)."""
    sp, reset = struct.unpack_from('<II', img, 0)
    return SRAM[0] < sp <= SRAM[1] and reset & 1 and FLASH + at < reset < FLASH + at + size


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--slot-kb', type=int, required=True)
    ap.add_argument('boot'); ap.add_argument('a'); ap.add_argument('b'); ap.add_argument('updater'); ap.add_argument('out')
    args = ap.parse_args()
    slot = args.slot_kb * 1024
    boot, a, b, upd = (open(p, 'rb').read() for p in (args.boot, args.a, args.b, args.updater))
    if slot % 4096 or SLOT_A + slot > RIGS_LOWEST:
        sys.exit(f'mkimage: a slot of {args.slot_kb} KB: not 4 KB-aligned, or slot A would reach the saved rigs')
    if len(boot) > BOOT_LEN:
        sys.exit(f'mkimage: the bootloader is {len(boot)} bytes; it has {BOOT_LEN}')
    for name, img, at in (('A', a, SLOT_A), ('B', b, SLOT_A + slot)):
        if len(img) > slot:
            sys.exit(f'mkimage: slot {name} image is {len(img)} bytes; a slot has {slot}')
        if not linked_for(img, at, slot):
            sys.exit(f'mkimage: slot {name} image isn\'t linked to run from {at:#x}')
    if len(upd) > UPDATER_MAX or not linked_for(upd, SLOT_A, UPDATER_MAX):
        sys.exit(f'mkimage: the updater is {len(upd)} bytes (its most is {UPDATER_MAX}), or isn\'t linked for slot A')
    # The whole record sector, so no older record survives a flash by hand.
    meta = meta_record(a, slot) + b'\xff' * (META_LEN - 256)
    regions = [(0, boot), (SLOT_A, a), (META, meta)]
    for addr, data in regions:                            # nothing of the pedal's own
        for lo, hi in PEDAL_OWN:
            if addr < hi and lo < addr + len(data):
                sys.exit(f'mkimage: {addr:#x}..{addr + len(data):#x} would write the pedal\'s own {lo:#x}..{hi:#x}')
    open(args.out, 'wb').write(uf2(regions))
    print(f'>> image: bootloader {len(boot)} B, slot A {len(a)} B (crc {zlib.crc32(a):08x}); '
          f'besides: slot B {len(b)} B (crc {zlib.crc32(b):08x}, at {SLOT_A + slot:#x}), the updater {len(upd)} B')
    print(f'>> the app is {len(a)} B of a slot\'s {slot} ({len(a) * 100 // slot}%): '
          f'{slot - max(len(a), len(b))} B ({(slot - max(len(a), len(b))) // 1024} KB) to spare')
    print(f'>> the updater is {len(upd)} B ({len(upd) // 1024} KB) of its {UPDATER_MAX // 1024} KB; '
          f'the bootloader {len(boot)} B ({len(boot) // 1024} KB) of {BOOT_LEN // 1024} KB')


if __name__ == '__main__':
    main()
