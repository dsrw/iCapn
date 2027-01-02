## The updater (SYSEX-DFU.md, "Growing the slots"): a small firmware, linked
## for slot A only, that the editor puts in A when a pedal running from B
## needs bigger slots (B's new place overlaps the old B, which can't be
## written while it runs). It does one thing: takes a firmware over SysEx
## (target 6, as the app: BEGIN, DATA, COMMIT, ABORT; INFO says it's the
## updater) into B where the firmware's slot size puts it, deflated or not,
## and restarts into it on trial. Nothing else: no screen, no LEDs, no rig.
##
## It starts on trial (the app that wrote it is B's, still its fallback):
## with no editor to talk to, it lets the watchdog restart it after
## UPDATER_WAIT_MS, and after the trial's boots the bootloader goes back to
## B. BEGIN confirms it (the record it writes clears the trial: B's old
## firmware is being overwritten), and from then on it waits for the editor
## however long, through power cuts too, until a firmware's in B. A keeps it
## until the next ordinary update replaces it.
##
## Built by build_pico.sh (-d:pico -d:icap_updater) into csource/build/
## icap_updater.bin, which the build fails if it outgrows UPDATER_MAX (far
## below any slot).

import std/[volatile, options]
import icaptain/dfu/[layout, meta, receive, flash_region]
import icaptain/sysex/receiver
import icaptain/hal/pico/[sdk, usb]

const
  UPDATER_WAIT_MS = 30_000'u32   ## on trial, no BEGIN this long: restart (the bootloader counts it)
  NAME = "iCap'n updater"

proc watchdog_reboot(pc, sp, delay_ms: uint32) {.importc, header: "hardware/watchdog.h".}
proc watchdog_disable() {.importc, header: "hardware/watchdog.h".}
var icap_build_tag {.importc, header: "icap_build.h".}: array[16, uint8]

proc ms(): uint32 = uint32(time_us_64() div 1000)

proc in_simulator(): bool =
  ## The simulator's mark in flash (sim/pedal-core.mjs): MIDI through its rings.
  var b: array[8, uint8]
  region_read(SIM_MARK_OFFSET, b)
  for i, c in "ICAPSIM1":
    if b[i] != uint8(ord(c)): return false
  true

proc feed_watchdog() =
  ## (hal_pico's watchdog_feed: the load the bootloader's watchdog_enable set.)
  const WATCHDOG_LOAD = 0x40058004'u32
  volatile_store(cast[ptr uint32](WATCHDOG_LOAD), TRIAL_WATCHDOG_MS * 1000 * 2)

proc reboot() =
  for _ in 0 ..< 20:
    usb_task()
    sleep_ms(5)
  watchdog_reboot(0, 0, 10)
  while true: tight_loop_contents()

proc unique_id(sim: bool): array[8, uint8] =
  ## The pedal's own (as the app says it, so the editor knows it's the same pedal).
  if sim:
    for i, c in "ICAPSIM1": result[i] = uint8(ord(c))
  else:
    var id: PicoUniqueBoardId
    pico_get_unique_board_id(addr id)
    result = id.id

proc info_extra(boot: uint8, trial: bool, sim: bool): InfoExtra =
  let m = meta_scan()
  let r = if m.is_some: m.get else: meta_next(m)
  result = InfoExtra(unique_id: unique_id(sim), can_update: true, layout: FLASH_LAYOUT,
                     trial: trial, slot: 0, updater: true, window: UPLOAD_WINDOW,
                     boot_version: boot, b_at: r.place(1).at, b_size: r.place(1).size,
                     a_size: r.place(0).size, floor: r.store_floor)
  for k in 0 .. 3: result.build_id = result.build_id or (uint32(icap_build_tag[8 + k]) shl (8 * k))
  for k in 0 .. 2: result.version[k] = icap_build_tag[12 + k]

proc error_of(e: RxError): SysexError =
  case e
  of RE_NONE: SE_NONE
  of RE_TOO_BIG, RE_OVERRUN: SE_SIZE
  of RE_WRONG_SLOT, RE_STREAM: SE_INVALID
  of RE_CRC: SE_CRC
  of RE_TRIAL, RE_VERIFY: SE_STORE
  of RE_STATE: SE_NO_SESSION
  of RE_ROOM: SE_ROOM
  of RE_BOOT: SE_BOOT
  of RE_LAYOUT: SE_LAYOUT

var
  frame: array[MAX_FRAME, uint8]   ## the SysEx coming in
  frame_n = -1                     ## its bytes (-1: none started)

proc main() =
  let sim = in_simulator()
  if sim: sim_tap_on() else: usb_init(false, -1)
  let boot = boot_version()
  var trial = on_trial(0)
  let started = ms()
  var rx: Receiver
  rx.max_len[TARGET_FIRMWARE] = int(SLOTS_END)
  rx.firmware = NAME
  var fw: RxSession
  var buf, ctl: array[64, uint8]   # (the Controllers port's: let be)
  while true:
    usb_task()
    let now = ms()
    if trial:
      if now - started < UPDATER_WAIT_MS: feed_watchdog()   # (then no more: restarted, counted)
    let n = midi_read(buf, ctl).main
    for i in 0 ..< n:
      let b = buf[i]
      if b == 0xF0'u8:
        frame_n = 0
      elif frame_n < 0 or (b >= 0x80'u8 and b != 0xF7'u8 and b < 0xF8'u8):
        frame_n = -1                                          # (not a SysEx of ours: ignored)
        continue
      elif b >= 0xF8'u8:
        continue                                              # (real-time, inside or not)
      if frame_n >= MAX_FRAME:
        frame_n = -1
        continue
      frame[frame_n] = b
      inc frame_n
      if b != 0xF7'u8: continue
      let o = rx.handle(frame.to_open_array(0, frame_n - 1), int64(now))
      frame_n = -1
      var reply = o.reply
      var restart = false
      case o.action
      of RA_INFO:
        reply = rx.info(o.seq, info_extra(boot, trial, sim))
      of RA_FW_BEGIN:
        if o.target != TARGET_FIRMWARE:
          reply = rx.fw_reply(o, SE_TARGET)
        else:
          let ok = fw.rx_begin(FwBegin(length: uint32(o.length), crc: o.crc, slot_size: o.fw_slot_size,
                                       deflated: o.fw_deflated, raw_len: o.fw_raw_len,
                                       raw_crc: o.fw_raw_crc, segment: o.fw_segment),
                               0, boot, updater = true)
          reply = rx.fw_reply(o, if ok: SE_NONE else: error_of(fw.err))
          if ok and trial:
            trial = false                                     # (confirmed by the record it wrote)
            watchdog_disable()
      of RA_FW_DATA:
        let ok = fw.rx_chunk(o.body)
        reply = rx.fw_reply(o, if ok: SE_NONE else: error_of(fw.err))
      of RA_FW_COMMIT:
        let ok = fw.rx_finish() == RX_DONE
        reply = rx.fw_reply(o, if ok: SE_NONE else: error_of(fw.err))
        restart = ok                                          # into the new firmware, on trial
      of RA_REBOOT:
        restart = true
      of RA_CONNECT, RA_READ, RA_COMMIT, RA_CLEAR:
        reply = nak(o.seq, SE_TARGET)                         # (the app's: not here)
      else: discard
      rx.remember(o, reply, int64(now))
      if reply.len > 0: midi_write(reply)
      if restart: reboot()

main()
