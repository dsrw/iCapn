// The bootloader's jump into a slot's image (src/icap_boot.nim): quiet what
// the bootloader's runtime started, point the vector table at the image, load
// its stack pointer and enter its reset handler, as boot2 does for an image at
// the start of flash. The image's own runtime sets the clocks up again.
#include "icap_boot.h"
#include "hardware/structs/scb.h"
#include "hardware/structs/systick.h"
#include "hardware/structs/nvic.h"
#include "hardware/sync.h"

void __attribute__((noreturn)) icap_boot_jump(uint32_t base) {
    const uint32_t *vt = (const uint32_t *)base;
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
