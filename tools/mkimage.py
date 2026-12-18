#!/usr/bin/env python3
"""The pedal's full flash image (SYSEX-DFU.md), as build_pico.sh makes it.

    mkimage.py BOOT.bin A.bin B.bin OUT.uf2

BOOT.bin (boot2 + the bootloader) goes at the start of flash, A.bin and B.bin
(the app linked for each slot) in slots A and B, and the slot record says A
runs and both hold this firmware. That's what a pedal is flashed with by hand
(BOOTSEL), what the simulator boots, and where the editor finds the slot image
it sends a pedal to update it. The layout is src/icaptain/dfu/layout.nim's.

Nothing else is in it: the rig (config, program), the saved rigs and the kept state (each
rig's live state, live_store.nim) are the pedal's own, never shipped. A flash
by hand leaves them as they were; the kept state is sealed with the firmware's
build id, so a pedal on another build starts every rig from its initial values.
"""
import struct
import sys
import zlib

FLASH = 0x10000000
BOOT_LEN = 0x010000
SLOTS = (0x010000, 0x0B0000)
SLOT_LEN = 0x0A0000
META = 0x1F6000
META_LEN = 0x1000
PEDAL_OWN = ((0x150000, 0x1F2000), (0x1F2000, 0x1F6000), (0x1F8000, 0x200000))   # saved rigs, kept state, program + config
FAMILY_RP2040 = 0xE48BFF56


def meta_record(a: bytes, b: bytes) -> bytes:
    """The first slot record (dfu/meta.nim's layout): seq 1, A active, both valid."""
    rec = struct.pack('<IIBBBBIIII', 0x49434644, 1, 0, 0, 1, 1,
                      len(a), zlib.crc32(a), len(b), zlib.crc32(b))
    rec += bytes([0]) + b'\xff' * 7                       # trial_boots, reserved
    rec += struct.pack('<I', zlib.crc32(rec))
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


def main():
    boot, a, b = (open(p, 'rb').read() for p in sys.argv[1:4])
    if len(boot) > BOOT_LEN:
        sys.exit(f'mkimage: the bootloader is {len(boot)} bytes; it has {BOOT_LEN}')
    for name, img in (('A', a), ('B', b)):
        if len(img) > SLOT_LEN:
            sys.exit(f'mkimage: slot {name} image is {len(img)} bytes; a slot has {SLOT_LEN}')
    # The whole record sector, so no older record survives a flash by hand.
    meta = meta_record(a, b) + b'\xff' * (META_LEN - 256)
    regions = [(0, boot), (SLOTS[0], a), (SLOTS[1], b), (META, meta)]
    for addr, data in regions:                            # nothing of the pedal's own
        for lo, hi in PEDAL_OWN:
            if addr < hi and lo < addr + len(data):
                sys.exit(f'mkimage: {addr:#x}..{addr + len(data):#x} would write the pedal\'s own {lo:#x}..{hi:#x}')
    open(sys.argv[4], 'wb').write(uf2(regions))
    print(f'>> image: bootloader {len(boot)} B, slot A {len(a)} B (crc {zlib.crc32(a):08x}), '
          f'slot B {len(b)} B (crc {zlib.crc32(b):08x})')
    print(f'>> the app is {len(a)} B of a slot\'s {SLOT_LEN} ({len(a) * 100 // SLOT_LEN}%): '
          f'{SLOT_LEN - max(len(a), len(b))} B ({(SLOT_LEN - max(len(a), len(b))) // 1024} KB) to spare')


if __name__ == '__main__':
    main()
