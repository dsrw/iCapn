// iCap'n config persistence — raw read/write of a reserved flash region. See
// icap_flash.c. Clean-room: SDK hardware_flash API only.
#ifndef ICAP_FLASH_H
#define ICAP_FLASH_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Size (bytes) of the reserved config region at the top of flash.
uint32_t icap_flash_region_size(void);

// Copy up to `len` bytes of the region into `dst` (memory-mapped XIP read).
void icap_flash_read(uint8_t *dst, uint32_t len);

// Erase the whole region and program the first `len` bytes from `src` (the
// remainder is left erased = 0xFF). Interrupts are disabled across the op.
void icap_flash_write(const uint8_t *src, uint32_t len);

#ifdef __cplusplus
}
#endif

#endif
