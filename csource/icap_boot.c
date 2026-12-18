// The bootloader's jump into a slot's image (src/icap_boot.nim): quiet what
// the bootloader's runtime started, point the vector table at the image, load
// its stack pointer and enter its reset handler, as boot2 does for an image at
// the start of flash. The image's own runtime sets the clocks up again.
#include "icap_boot.h"
#include "hardware/structs/scb.h"
#include "hardware/structs/systick.h"
#include "hardware/structs/nvic.h"
#include "hardware/sync.h"

// The bootloader's tag: "ICAPBOOT" and its version (BOOT_VERSION,
// src/icaptain/dfu/layout.nim), found by the firmware in the boot region
// (meta.boot_version): 2 boots the slots where the slot record says. The one
// before had none (version 1: the slots fixed).
__attribute__((used, aligned(4)))
const unsigned char icap_boot_tag[12] = {
  'I', 'C', 'A', 'P', 'B', 'O', 'O', 'T', 2, 0, 0, 0,
};

void __attribute__((noreturn)) icap_boot_jump(uint32_t base) {
    const uint32_t *vt = (const uint32_t *)base;
    (void)*(volatile const unsigned char *)icap_boot_tag;   // (kept by the link: it's read)
    disable_interrupts();
    systick_hw->csr = 0;
    nvic_hw->icer = 0xffffffffu;
    nvic_hw->icpr = 0xffffffffu;
    scb_hw->vtor = base;
    __asm volatile (
        "msr msp, %0\n"
        "cpsie i\n"
        "bx %1\n"
        :: "r"(vt[0]), "r"(vt[1]) : "memory");
    __builtin_unreachable();
}
