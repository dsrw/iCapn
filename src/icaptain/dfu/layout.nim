## DFU flash-map constants (M1, see SYSEX-DFU-M1-SPEC.md).
##
## Offsets are absolute, measured from `XIP_BASE` (0x10000000). The slots and the
## metadata sector live above the declared 2 MB `PICO_BOARD=pico` image region but
## are valid on the real 8 MB part — the same assumption the existing config
## region at 0x1FC000 already documents.
##
## These are gathered in one tiny module (rather than any one seam file) because
## both seam backends, the metadata log, the receive FSM and the boot decision all
## reference them; keeping them below the seam avoids an import cycle
## (`flash_region` -> these -> nothing).

const
  XipBase*        = 0x10000000'u32
  BootRegionLen*  = 0x010000'u32   ## 64 KB: boot2 + bootloader (never updated remotely)
  SlotAOffset*    = 0x200000'u32   ## 2 MB
  SlotBOffset*    = 0x300000'u32   ## 3 MB
  SlotLen*        = 0x100000'u32   ## 1 MB per slot (image ~0.5 MB today; headroom)
  MetaOffset*     = 0x400000'u32   ## 4 MB
  MetaLen*        = 0x001000'u32   ## one 4 KB sector
  RecordLen*      = 0x100'u32      ## 256 B = one flash page (program granularity)
  RecordsPerMeta* = MetaLen div RecordLen   ## 16
  TrialLimit*     = 3'u32          ## trial boots allowed before auto-revert

  SectorLen*      = 0x1000'u32     ## 4 KB erase granularity
  PageLen*        = 0x100'u32      ## 256 B program granularity (== RecordLen)
