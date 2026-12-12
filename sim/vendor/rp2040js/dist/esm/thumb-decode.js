// Thumb (ARMv6-M) instruction decoding, shared by the interpreter and the block compiler.
/** Classifies a first halfword. Order matters: the first match wins. */
export function decodeOpcode(opcode) {
    if (opcode >> 6 === 0b0100000101)
        return 1 /* Op.ADCS */;
    if (opcode >> 11 === 0b10101)
        return 2 /* Op.ADD_RD_SP_IMM */;
    if (opcode >> 7 === 0b101100000)
        return 3 /* Op.ADD_SP_IMM */;
    if (opcode >> 9 === 0b0001110)
        return 4 /* Op.ADDS_T1 */;
    if (opcode >> 11 === 0b00110)
        return 5 /* Op.ADDS_T2 */;
    if (opcode >> 9 === 0b0001100)
        return 6 /* Op.ADDS_REG */;
    if (opcode >> 8 === 0b01000100)
        return 7 /* Op.ADD_REG */;
    if (opcode >> 11 === 0b10100)
        return 8 /* Op.ADR */;
    if (opcode >> 6 === 0b0100000000)
        return 9 /* Op.ANDS */;
    if (opcode >> 11 === 0b00010)
        return 10 /* Op.ASRS_IMM */;
    if (opcode >> 6 === 0b0100000100)
        return 11 /* Op.ASRS_REG */;
    if (opcode >> 12 === 0b1101 && ((opcode >> 9) & 0x7) !== 0b111)
        return 12 /* Op.B_COND */;
    if (opcode >> 11 === 0b11100)
        return 13 /* Op.B */;
    if (opcode >> 6 === 0b0100001110)
        return 14 /* Op.BICS */;
    if (opcode >> 8 === 0b10111110)
        return 15 /* Op.BKPT */;
    // BL and every later 32-bit instruction (DMB, DSB, ISB, MRS, MSR, UDF T2) start with 0b11110
    if (opcode >> 11 === 0b11110)
        return 16 /* Op.WIDE */;
    if (opcode >> 7 === 0b010001111 && (opcode & 0x7) === 0)
        return 17 /* Op.BLX */;
    if (opcode >> 7 === 0b010001110 && (opcode & 0x7) === 0)
        return 18 /* Op.BX */;
    if (opcode >> 6 === 0b0100001011)
        return 19 /* Op.CMN */;
    if (opcode >> 11 === 0b00101)
        return 20 /* Op.CMP_IMM */;
    if (opcode >> 6 === 0b0100001010)
        return 21 /* Op.CMP_REG */;
    if (opcode >> 8 === 0b01000101)
        return 22 /* Op.CMP_REG_T2 */;
    if (opcode === 0xb672)
        return 23 /* Op.CPSID */;
    if (opcode === 0xb662)
        return 24 /* Op.CPSIE */;
    if (opcode >> 6 === 0b0100000001)
        return 25 /* Op.EORS */;
    if (opcode >> 11 === 0b11001)
        return 26 /* Op.LDMIA */;
    if (opcode >> 11 === 0b01101)
        return 27 /* Op.LDR_IMM */;
    if (opcode >> 11 === 0b10011)
        return 28 /* Op.LDR_SP_IMM */;
    if (opcode >> 11 === 0b01001)
        return 29 /* Op.LDR_LIT */;
    if (opcode >> 9 === 0b0101100)
        return 30 /* Op.LDR_REG */;
    if (opcode >> 11 === 0b01111)
        return 31 /* Op.LDRB_IMM */;
    if (opcode >> 9 === 0b0101110)
        return 32 /* Op.LDRB_REG */;
    if (opcode >> 11 === 0b10001)
        return 33 /* Op.LDRH_IMM */;
    if (opcode >> 9 === 0b0101101)
        return 34 /* Op.LDRH_REG */;
    if (opcode >> 9 === 0b0101011)
        return 35 /* Op.LDRSB */;
    if (opcode >> 9 === 0b0101111)
        return 36 /* Op.LDRSH */;
    if (opcode >> 11 === 0b00000)
        return 37 /* Op.LSLS_IMM */;
    if (opcode >> 6 === 0b0100000010)
        return 38 /* Op.LSLS_REG */;
    if (opcode >> 11 === 0b00001)
        return 39 /* Op.LSRS_IMM */;
    if (opcode >> 6 === 0b0100000011)
        return 40 /* Op.LSRS_REG */;
    if (opcode >> 8 === 0b01000110)
        return 41 /* Op.MOV */;
    if (opcode >> 11 === 0b00100)
        return 42 /* Op.MOVS */;
    if (opcode >> 6 === 0b0100001101)
        return 43 /* Op.MULS */;
    if (opcode >> 6 === 0b0100001111)
        return 44 /* Op.MVNS */;
    if (opcode >> 6 === 0b0100001100)
        return 45 /* Op.ORRS */;
    if (opcode >> 9 === 0b1011110)
        return 46 /* Op.POP */;
    if (opcode >> 9 === 0b1011010)
        return 47 /* Op.PUSH */;
    if (opcode >> 6 === 0b1011101000)
        return 48 /* Op.REV */;
    if (opcode >> 6 === 0b1011101001)
        return 49 /* Op.REV16 */;
    if (opcode >> 6 === 0b1011101011)
        return 50 /* Op.REVSH */;
    if (opcode >> 6 === 0b0100000111)
        return 51 /* Op.ROR */;
    if (opcode >> 6 === 0b0100001001)
        return 52 /* Op.NEGS */;
    if (opcode === 0b1011111100000000)
        return 53 /* Op.NOP */;
    if (opcode >> 6 === 0b0100000110)
        return 54 /* Op.SBCS */;
    if (opcode === 0b1011111101000000)
        return 55 /* Op.SEV */;
    if (opcode >> 11 === 0b11000)
        return 56 /* Op.STMIA */;
    if (opcode >> 11 === 0b01100)
        return 57 /* Op.STR_IMM */;
    if (opcode >> 11 === 0b10010)
        return 58 /* Op.STR_SP_IMM */;
    if (opcode >> 9 === 0b0101000)
        return 59 /* Op.STR_REG */;
    if (opcode >> 11 === 0b01110)
        return 60 /* Op.STRB_IMM */;
    if (opcode >> 9 === 0b0101010)
        return 61 /* Op.STRB_REG */;
    if (opcode >> 11 === 0b10000)
        return 62 /* Op.STRH_IMM */;
    if (opcode >> 9 === 0b0101001)
        return 63 /* Op.STRH_REG */;
    if (opcode >> 7 === 0b101100001)
        return 64 /* Op.SUB_SP_IMM */;
    if (opcode >> 9 === 0b0001111)
        return 65 /* Op.SUBS_T1 */;
    if (opcode >> 11 === 0b00111)
        return 66 /* Op.SUBS_T2 */;
    if (opcode >> 9 === 0b0001101)
        return 67 /* Op.SUBS_REG */;
    if (opcode >> 8 === 0b11011111)
        return 68 /* Op.SVC */;
    if (opcode >> 6 === 0b1011001001)
        return 69 /* Op.SXTB */;
    if (opcode >> 6 === 0b1011001000)
        return 70 /* Op.SXTH */;
    if (opcode >> 6 == 0b0100001000)
        return 71 /* Op.TST */;
    if (opcode >> 8 == 0b11011110)
        return 72 /* Op.UDF */;
    if (opcode >> 6 == 0b1011001011)
        return 73 /* Op.UXTB */;
    if (opcode >> 6 == 0b1011001010)
        return 74 /* Op.UXTH */;
    if (opcode === 0b1011111100100000)
        return 75 /* Op.WFE */;
    if (opcode === 0b1011111100110000)
        return 76 /* Op.WFI */;
    if (opcode === 0b1011111100010000)
        return 77 /* Op.YIELD */;
    return 0 /* Op.UNDEFINED */;
}
export const decodeTable = new Uint8Array(0x10000);
for (let opcode = 0; opcode < 0x10000; opcode++) {
    decodeTable[opcode] = decodeOpcode(opcode);
}
/** Number of set bits in a 9-bit register list (PUSH counts LR as bit 8). */
export const bitCount9 = new Uint8Array(0x200);
for (let i = 1; i < 0x200; i++) {
    bitCount9[i] = (i & 1) + bitCount9[i >> 1];
}
export const SRAM_SIZE = 264 * 1024;
export const FLASH_SIZE = 16 * 1024 * 1024;
