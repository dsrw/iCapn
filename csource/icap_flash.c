// iCap'n config persistence — a reserved region at the very top of flash, well
// above the (tens-of-KB) program image, holds the serialized user config so it
// survives power cycles. Clean-room: SDK hardware_flash API only.
//
// The firmware is dual-core (core1 runs the display), so around erase/program we
// both disable core0's interrupts AND park core1 (icap_lockout_*): neither core
// may execute from XIP while flash is busy.

#include "pico/stdlib.h"     // XIP_BASE, PICO_FLASH_SIZE_BYTES
#include "hardware/flash.h"  // FLASH_SECTOR_SIZE, FLASH_PAGE_SIZE, flash_range_*
#include "hardware/sync.h"   // save_and_disable_interrupts / restore_interrupts
#include <string.h>
#include "icap_flash.h"
#include "icap_core.h"       // icap_lockout_* — park core1 during flash ops

#define ICAP_FLASH_REGION (16u * 1024u)                       // 4 x 4 KB sectors

// Pinned to an ABSOLUTE offset, NOT (PICO_FLASH_SIZE_BYTES - region): the STD10
// has an 8 MB chip but the build compiles as PICO_BOARD=pico (declared 2 MB), so
// a size-derived offset would move if that ever changed and orphan saved config.
// 0x1FC000 = 2 MB - 16 KB: valid on the 8 MB part, far above the program image.
// (If the program ever approaches 2 MB, move this toward the 8 MB top.)
#define ICAP_FLASH_OFFSET (0x1FC000u)

// Staging buffer in BSS (not on the small MCU stack).
static uint8_t s_buf[ICAP_FLASH_REGION];

uint32_t icap_flash_region_size(void) { return ICAP_FLASH_REGION; }

void icap_flash_read(uint8_t *dst, uint32_t len) {
    if (len > ICAP_FLASH_REGION) len = ICAP_FLASH_REGION;
    memcpy(dst, (const uint8_t *)(XIP_BASE + ICAP_FLASH_OFFSET), len);
}

void icap_flash_write(const uint8_t *src, uint32_t len) {
    if (len > ICAP_FLASH_REGION) len = ICAP_FLASH_REGION;
    memset(s_buf, 0xFF, sizeof(s_buf));
    memcpy(s_buf, src, len);

    // Erase only the sectors we need and program a whole number of pages, so a
    // small (~3 KB) config stalls USB for ~one sector-erase, not the full 16 KB.
    uint32_t erase = (len + (FLASH_SECTOR_SIZE - 1)) & ~(uint32_t)(FLASH_SECTOR_SIZE - 1);
    if (erase == 0) erase = FLASH_SECTOR_SIZE;
    if (erase > ICAP_FLASH_REGION) erase = ICAP_FLASH_REGION;
    uint32_t prog = (len + (FLASH_PAGE_SIZE - 1)) & ~(uint32_t)(FLASH_PAGE_SIZE - 1);
    if (prog > erase) prog = erase;

    // Dual-core: core1 must not execute from XIP while flash is busy, so park it
    // for the duration (no-op until core1 has armed its lockout victim handler).
    // save_and_disable_interrupts only stops core0's own interrupts.
    icap_lockout_start();
    uint32_t ints = save_and_disable_interrupts();
    flash_range_erase(ICAP_FLASH_OFFSET, erase);
    flash_range_program(ICAP_FLASH_OFFSET, s_buf, prog);
    restore_interrupts(ints);
    icap_lockout_end();
}
