## What crosses between the cores, and the primitives that carry it.
##
## Core0 owns the hardware and the engine; core1 owns the UI. Neither reads the
## other's memory. What crosses:
##
## - core0 -> core1: input events, log entries, and a status block (switch,
##   pedal and battery state).
## - core0 -> core1: also a whole new config when one is uploaded over SysEx.
## - core1 -> core0: the config (on change), the UI state (the screen and the
##   LED preview), and commands that need the engine, like firing the encoder's
##   push control.
##
## Every primitive has exactly one writer: rings and seqlocks for plain data,
## and a mailbox for the config, which holds seqs: it moves as a whole copy
## that changes hands once and is never touched by the sender again.
##
## On the single-core build (the sim) both loops run on core0, one pass each in
## turn; the same primitives carry the same data.

import std/[sysatomics, volatile]  # fence(): a full barrier (dmb on the M0+)
from ./rules/knob_edit import EDIT_KNOBS_MAX  # knobs a switch edits
export EDIT_KNOBS_MAX
import ./core
import ./models/[config, palette, midi, controls]
from ./pad import Beat
import ./ui/model

when defined(pico):
  import ./hal/pico/sdk

const
  MAX_SWITCHES* = 16
  MAX_PEDALS* = 4
  RULES_LABEL_LEN* = 16  ## switch label characters core1 gets from a rules program
                         ## (the board's `label_chars` cuts them on screen)
  STATUS_LEN* = 40       ## the home screen's status line, in characters
  EDIT_NAME_LEN* = 24    ## a knob's or gear's name while editing knobs
  GEAR_NAME_LEN* = 24    ## the USB device's name core1 gets (gear mode)
  CTL_NOTE_LEN* = 48     ## a controller's note core1 gets ("MiniLab 3 disconnected")
  SAVED_MAX* = 32        ## saved rigs core1 lists, at most (rig_store.nim): the first, by name
  SAVED_NAME_LEN* = 24   ## ...and each one's name, as far as it shows

# --- what crosses ---------------------------------------------------------------

type
  InputKind* = enum
    IN_SWITCH      ## a footswitch edge (index, down)
    IN_ENC_TURN    ## encoder detents since the last pass (delta)
    IN_ENC_DOWN    ## encoder button pressed
    IN_ENC_UP      ## encoder button released
    IN_ENC_HOLD    ## what holding the push does, at once (an editor's button: SysEx INPUT 5)

  InputEvent* = object
    ## core0 -> core1. Core0 forwards every input, whatever it does with it
    ## itself, so the UI can react to a footswitch even on the main screen.
    kind*: InputKind
    index*: uint8
    down*: bool
    delta*: int16
    ticks_ms*: uint32   ## when core0 saw it (core1 may be mid-draw)

  Command* = enum
    CMD_ENCODER_PUSH  ## fire the encoder's push control (a click on main)
    CMD_RESTART       ## save the config and restart (a new USB role takes effect)
    CMD_SAVE_RIG      ## keep the rig (the config core1 sent first) as a saved rig, by its name
    CMD_LOAD_RIG      ## play the saved rig `arg` (its serial) instead of this one
    CMD_NEW_RIG       ## play the factory rig, as a new rig, instead of this one (New rig)
    CMD_DELETE_RIG    ## delete the saved rig `arg` (its serial)
    CMD_END_EDIT      ## stop editing knobs (the push held while they were)
    CMD_GO_PAGE       ## go to page `arg` (the menus' Pages, once the config's gone)
    CMD_TUNER         ## the tuner (TUNER.md): `arg` 1 open it, 0 close it
    CMD_AFRESH        ## start the rig afresh (Factory reset; the config core1 sent first):
                      ## what was kept of its state goes, and the fresh state's sent
    CMD_TEMPO         ## the rig's tempo now `arg` BPM (Setup > Rig > Tempo; a MIDI clock
                      ## coming in keeps its own)

  CommandReq* = object
    ## core1 -> core0: a command, and what it's about.
    cmd*: Command
    arg*: int32       ## CMD_LOAD_RIG, CMD_DELETE_RIG: the rig's serial

  OutRequest* = object
    ## core1 -> core0: a message to send (MIDI learn), and where.
    msg*: MidiMsg
    output*: MidiOutput

  Status* = object
    ## core0 -> core1: the engine and hardware state the UI shows.
    sw_on*: array[MAX_SWITCHES, bool]   ## each switch's state (the program's)
    exp_raw*: array[MAX_PEDALS, int16]  ## raw ADC; only kept current on Controls
    exp_raw_valid*: bool                ## exp_raw is current (core0 saw Controls)
    battery_pct*: int16
    battery_present*, on_usb*: bool
    local_seq*: uint32   ## EventLog.local_seq (bumped by player activity)
    rules_on*: bool      ## a rules program runs the advanced controls
    bridge_mask*: uint32 ## ...and reaches these standard switches (bit per switch)
    links*: array[LINK_COUNT, uint32] ## who uses whom (`Ui.links`)
    rules_broken*: bool  ## advanced controls, but no program that fits them
    sw_rgb*: array[MAX_SWITCHES, int32]  ## 0xRRGGBB from the rules program, -1: the engine's LED;
                                         ## a pad's color (`pad.pad_code`, from -2 down), drawn in time
    beat*: Beat       ## where the beat is: what pads pulse and blink to (PADS.md)
    tempo_bpm*: int16 ## the rig's tempo now (BPM: UNIFIED-CONFIG.md, "Tempo")
    clock_in*: bool   ## ...a MIDI clock coming in has it
    sw_label*: array[MAX_SWITCHES, array[RULES_LABEL_LEN, char]] ## NUL-padded (rules)
    status_text*: array[STATUS_LEN, char] ## what the status says now (NUL-padded)
    status_transient*: bool  ## ...something changing (a knob, a page), not the rig at rest
    page*: int8              ## the page the pedal's on (`Engine.page`: 0 with no pages)
    edit_on*: bool           ## a switch's knobs are being edited (`knob_edit`)
    view_on*: bool           ## ...or a controller just turned a knob (CONTROLLERS.md): its name,
                             ## gear and value in the edit_ fields, shown only (no roles)
    edit_role*: array[MAX_SWITCHES, int8] ## `KnobEditView.roles`
    edit_sel*: int8
    edit_value*, edit_lo*, edit_hi*: int16
    edit_held_rgb*: int32  ## the held switch's color, 0xRRGGBB (`Player.held_rgb`)
    edit_gear*: array[EDIT_NAME_LEN, char]
    edit_names*: array[EDIT_KNOBS_MAX, array[EDIT_NAME_LEN, char]] ## each knob's short name, for its switch
    edit_name*: array[EDIT_NAME_LEN, char]                         ## the selected knob's whole name
    edit_rgbs*: array[EDIT_KNOBS_MAX, int32]                       ## each knob's color, 0xRRGGBB
    knob_hold_sw*: int8      ## a switch held toward knob editing, shown (-1: none)
    knob_hold_pct*: int8     ## ...how far, 0..100 over the ring's visible part
    knob_hold_look*: int32   ## ...its color lit (`pack_look`), -1: none
    usb_gear*: bool          ## USB is the host of a MIDI device (gear mode) since power-on
    pads*: int8              ## the rig's controllers (CONTROLLERS.md): 0 none; 1 + a bit a dialect answering (1 Akai, 2 Arturia)
    gear_on*, gear_midi*: bool  ## ...a device is attached; it has MIDI
    gear_name*: array[GEAR_NAME_LEN, char] ## ...its name (NUL-padded; empty till read)
    ctl_note*: array[CTL_NOTE_LEN, char]   ## a controller's note in the hint's place, now (NUL-padded; empty: none)
    keeps_rigs*: bool        ## the pedal keeps saved rigs (rig_store.nim; none on the ESP32-S3)
    saved_count*: int8       ## the saved rigs, by name (one of each; the first SAVED_MAX)...
    saved_serial*: array[SAVED_MAX, int32]        ## ...each one's serial
    saved_name*: array[SAVED_MAX, array[SAVED_NAME_LEN, char]] ## ...and name (NUL-padded)
    saved_more*: int16       ## ...and how many more it keeps, past those
    saved_as*: int32         ## the serial of the saved rig with this rig's name (-1: none)
    saved_room*: bool        ## there's room for another (a sector free, and fewer than the most)
    rig_note*: RigNote       ## how the last Save, Load or Delete went...
    rig_note_seq*: uint8     ## ...counted, so each shows once
    tuner_on*: bool          ## the tuner's up (TUNER.md): its screen shows
    tuner_pc*: int8          ## ...the nearest note, 0 = C .. 11 = B (-1: nothing heard)
    tuner_octave*: int8      ## ...its octave (-1: the source doesn't say)
    tuner_tenths*: int16     ## ...how far off, in tenths of a cent (+ sharp)

  RigNote* = enum
    ## How a saved rig's Save, Load or Delete went (core0 -> core1: what to say).
    RN_NONE, RN_SAVED, RN_LOADED, RN_DELETED,
    RN_FULL        ## no room to save it in
    RN_NOT_SAVED   ## the flash didn't take it (or it's too big)
    RN_NOT_LOADED  ## damaged, or from a firmware with another format

  LedBase* = enum
    LB_ENGINE   ## each switch shows the engine's color
    LB_OFF      ## all dark (setup screens)
    LB_ALL      ## all one color (palette preview)
    LB_EACH     ## each its own color, as the UI says (MIDI Teach's footswitches)

  Remote* = object
    ## core0 -> core1: what a connected editor asked of the UI (SYSEX.md: MODE,
    ## SHOW). `show` is a codec SHOW_* screen; SHOW_RELEASE: nothing locked.
    editing*: bool        ## inputs are reported, not acted on
    show*: uint8          ## the screen shown, locked (SHOW_RELEASE: none)
    show_kind*: uint8     ## SHOW_CONTROL: KIND_*
    show_index*: uint8    ## ...and which one, 0-based
    show_seq*: uint32     ## bumped by every SHOW: core1 goes there once per bump
    stay_on*: uint8       ## released to stay (show SHOW_RELEASE, show_kind RELEASE_STAY):
                          ## the screen it was on (its kind and index: stay_kind, stay_index)
    stay_kind*, stay_index*: uint8

  UiState* = object
    ## core1 -> core0: what core0 needs to know about the UI.
    screen*: Screen       ## routes switch presses (MIDI only on SC_MAIN)
    led_base*: LedBase
    led_all*: Color
    led_each*: array[MAX_SWITCHES, Color]  ## LB_EACH: each switch's color
    led_one*: int16       ## one switch shown in `led_one_color` (-1 = none)
    led_one_color*: Color
    busy*: bool           ## someone's using the menus: an editor's upload waits (`UiApp.busy`)

proc `==`*(a, b: Status): bool =
  ## Field by field, as Nim's own `==` on an object, but an array of plain
  ## values (names, serials, colors: most of the block's ~1.7 KB) compared as
  ## memory at once, not an element at a time: core0 compares the status it
  ## builds with the last one sent every pass (`publish_status`), and Nim's
  ## `==` was ~15% of its instructions (FIRMWARE-CHANGES 115). Equal
  ## elements are equal bytes for these types (no padding, bools 0 or 1);
  ## the padding between fields is never compared.
  template plain(T: typedesc): bool = T is SomeInteger | char | bool
  template flat(x: untyped): bool =
    when x is array:
      when typeof(x[0]) is array: plain(typeof(x[0][0])) else: plain(typeof(x[0]))
    else: false
  for x, y in fields(a, b):
    when flat(x):
      if not equal_mem(unsafe_addr x, unsafe_addr y, sizeof(x)): return false
    else:
      if x != y: return false
  true


# --- single-producer / single-consumer ring -------------------------------------

type Ring*[T; N: static int] = object
  buf: array[N, T]
  head: uint32   ## entries written (producer only)
  tail: uint32   ## entries read (consumer only)
  dropped*: uint32  ## producer: pushes refused because the ring was full

proc push*[T; N: static int](r: var Ring[T, N], v: T): bool {.discardable.} =
  ## Producer. False (and counted) if the consumer hasn't kept up.
  let head = volatile_load(addr r.head)
  if head - volatile_load(addr r.tail) >= uint32(N):
    inc r.dropped
    return false
  r.buf[head mod uint32(N)] = v
  fence()
  volatile_store(addr r.head, head + 1)
  true

proc pop*[T; N: static int](r: var Ring[T, N], v: var T): bool =
  ## Consumer. False if empty.
  let tail = volatile_load(addr r.tail)
  if volatile_load(addr r.head) == tail:
    return false
  fence()
  v = r.buf[tail mod uint32(N)]
  fence()
  volatile_store(addr r.tail, tail + 1)
  true

# --- seqlock: a small plain-data block, one writer ------------------------------

type Seqlocked*[T] = object
  seq_no: uint32
  data: T

proc write*[T](s: var Seqlocked[T], v: T) =
  ## Writer. An odd sequence number means a write is in progress.
  volatile_store(addr s.seq_no, volatile_load(addr s.seq_no) + 1)
  fence()
  s.data = v
  fence()
  volatile_store(addr s.seq_no, volatile_load(addr s.seq_no) + 1)

proc read*[T](s: var Seqlocked[T]): T =
  ## Reader. Retries until it gets a copy no write overlapped.
  while true:
    let before = volatile_load(addr s.seq_no)
    if (before and 1) == 0:
      fence()
      result = s.data
      fence()
      if volatile_load(addr s.seq_no) == before:
        return

proc version*[T](s: var Seqlocked[T]): uint32 =
  ## Changes with every write: a cheap "anything new?" check.
  volatile_load(addr s.seq_no)

var
  inputs: Ring[InputEvent, 64]      ## core0 -> core1
  log_entries: Ring[LogEntry, 64]   ## core0 -> core1
  commands: Ring[CommandReq, 16]    ## core1 -> core0
  out_requests: Ring[OutRequest, 16]  ## core1 -> core0
  status: Seqlocked[Status]         ## core0 -> core1
  ui_state: Seqlocked[UiState]      ## core1 -> core0
  remote: Seqlocked[Remote]         ## core0 -> core1
  status_seen, ui_state_seen, remote_seen: uint32

# --- the link's mode: core1 live, recorded, or replayed (MIRROR.md) -------------
#
# LIVE: core1 takes from core0, as above. RECORD: the same, and everything a pass
# takes is handed to `rec_sink` as it's taken (the mirror's recorder encodes it
# into `mirror_ring` for core0 to send). REPLAY: there is no core0; each pass
# takes what its driver put in `pass_take` (a recorded pass), and what core1
# sends goes nowhere. One firmware: the mode is set at run time.

type
  LinkMode* = enum
    LM_LIVE     ## core1 runs on what core0 sends (the default)
    LM_RECORD   ## ...and what each pass takes is recorded
    LM_REPLAY   ## a mirror: core1 runs on recorded passes, its sends discarded

  PassTake* = object
    ## What one core1 pass took, in the order core1 takes it (a mirror's pass).
    t*: uint32               ## the pass's clock (`UiApp.tick`'s `now`)
    has_config*: bool        ## an uploaded config replaced core1's
    config*: Config
    has_remote*: bool
    remote*: Remote
    logs*: seq[LogEntry]
    has_status*: bool
    status*: Status
    inputs*: seq[InputEvent]

  TakeKind* = enum
    ## What `rec_sink` is handed (RECORD), and what `data` points at.
    TK_BEGIN    ## a pass starts: its clock (uint32)
    TK_CONFIG   ## an uploaded config (Config)
    TK_REMOTE   ## Remote
    TK_LOG      ## LogEntry
    TK_STATUS   ## Status
    TK_INPUT    ## InputEvent
    TK_END      ## the pass ends: its clock (uint32)

var
  link_mode*: LinkMode
  pass_take*: PassTake       ## REPLAY: what this pass gets
  rec_sink*: proc (kind: TakeKind, data: pointer) {.nimcall.}  ## RECORD: each take, as it's taken
  replay_log_at, replay_input_at: int

template recorded(kind: TakeKind, x: untyped) =
  if rec_sink != nil: rec_sink(kind, unsafe_addr x)

# --- the mirror's ring: core1's record stream to core0 (MIRROR.md) -------------
#
# Bytes, one writer (core1) and one reader (core0). Core1 stages a pass's
# records past `head` and publishes them whole, or (no room) drops them, so the
# reader only ever sees whole passes. The stream's own bytes are all 7-bit; a
# byte with the top bit set is a marker for core0 (`RING_SEGMENT`, `RING_GAP`).

const
  MIRROR_RING_LEN* = 4096
  RING_SEGMENT* = 0x80'u8  ## a new stream starts here; the next byte is its epoch (1..127)
  RING_GAP* = 0x81'u8      ## the stream broke here (no room): nothing more until a new one

type ByteRing* = object
  buf*: array[MIRROR_RING_LEN, uint8]
  head: uint32   ## bytes published (core1)
  tail: uint32   ## bytes taken (core0)

var
  mirror_ring*: ByteRing
  mirror_want: uint32   ## core0 -> core1: 0 no mirror wanted; else the epoch of the stream wanted

proc ring_head*(r: var ByteRing): uint32 = volatile_load(addr r.head)
proc ring_room*(r: var ByteRing, staged_to: uint32): int =
  ## Writer: bytes free past `staged_to` (itself past `head`).
  MIRROR_RING_LEN - int(staged_to - volatile_load(addr r.tail))
proc ring_stage*(r: var ByteRing, at: uint32, b: uint8) {.inline.} =
  r.buf[at mod MIRROR_RING_LEN] = b
proc ring_publish*(r: var ByteRing, to: uint32) =
  ## Writer: everything staged up to `to` is the reader's.
  fence()
  volatile_store(addr r.head, to)

proc ring_avail*(r: var ByteRing): int =
  ## Reader: bytes waiting.
  int(volatile_load(addr r.head) - r.tail)
proc ring_peek*(r: var ByteRing, k: int): uint8 =
  ## Reader: the k-th byte waiting (k < ring_avail).
  fence()
  r.buf[(r.tail + uint32(k)) mod MIRROR_RING_LEN]
proc ring_take*(r: var ByteRing, n: int) =
  ## Reader: done with the next n bytes.
  fence()
  volatile_store(addr r.tail, r.tail + uint32(n))

proc set_mirror_want*(epoch: uint32) =
  ## core0: what core1 should record (0: nothing).
  volatile_store(addr mirror_want, epoch)
proc mirror_wanted*(): uint32 =
  ## core1: the stream core0 wants.
  volatile_load(addr mirror_want)

# --- the config mailbox (core1 -> core0) ----------------------------------------

when defined(pico):
  var mailbox_lock: ptr SpinLock

  template locked(body: untyped) =
    let saved = spin_lock_blocking(mailbox_lock)
    body
    spin_unlock(mailbox_lock, saved)
elif defined(esp32):
  # FreeRTOS's cross-core spinlock (icap_esp_main.c), so the UI can move to a
  # task of its own on the other core (with a display) and this still holds.
  proc icap_esp_lock() {.importc, cdecl, header: "icap_esp.h".}
  proc icap_esp_unlock() {.importc, cdecl, header: "icap_esp.h".}

  template locked(body: untyped) =
    icap_esp_lock()
    body
    icap_esp_unlock()
else:
  template locked(body: untyped) = body

var
  mailbox: ptr Config     ## the newest config core0 hasn't taken yet
  ui_mailbox: ptr Config  ## ...and an uploaded one core1 hasn't

proc xcore_init*(cfg: Config) =
  ## Call once on core0 before core1 starts. (`cfg` is the starting config,
  ## which both sides already have.)
  when defined(pico):
    mailbox_lock = spin_lock_init(cuint(spin_lock_claim_unused(true)))

proc free_config(p: ptr Config) =
  `=destroy`(p[])
  dealloc(p)

proc post(slot: var ptr Config, cfg: Config) =
  ## Put a copy of `cfg` in a mailbox. If the reader hasn't taken the previous
  ## one yet, it's replaced: only the newest matters.
  let p = create(Config)
  p[] = cfg
  p[].withhold()          # (the reader is on the other core)
  var stale: ptr Config
  locked:
    stale = slot
    slot = p
  if stale != nil:
    free_config(stale)

proc collect(slot: var ptr Config, cfg: var Config): bool =
  var p: ptr Config
  locked:
    p = slot
    slot = nil
  if p == nil:
    return false
  cfg = move p[]
  dealloc(p)
  true

proc send_config*(cfg: Config) =
  ## core1: hand core0 a copy of `cfg`.
  if link_mode != LM_REPLAY: post(mailbox, cfg)

proc take_config*(cfg: var Config): bool =
  ## core0: if core1 sent a newer config, move it into `cfg`.
  collect(mailbox, cfg)

proc send_uploaded_config*(cfg: Config) =
  ## core0: hand core1 a config that arrived over SysEx (it replaces core1's).
  post(ui_mailbox, cfg)

# --- the API ---------------------------------------------------------------------
#
# core0: send_input, send_log, send_status, send_remote, take_ui_state,
#        take_config, take_command, take_out_request, io_link_tick
# core1: take_input, take_log, take_status, take_remote, take_uploaded_config,
#        send_ui_state, send_config, send_command, send_out_request,
#        ui_link_begin, ui_link_tick
# Each `take_*` returns false when there's nothing new. The `*_link_tick`
# procs are where a transport that needs pumping would do it; this one doesn't.

# --- core0 ---------------------------------------------------------------------

proc send_input*(ev: InputEvent) = inputs.push ev
proc send_log*(e: LogEntry) = log_entries.push e
proc send_status*(s: Status) = status.write s
proc send_remote*(r: Remote) = remote.write r

proc take_ui_state*(u: var UiState): bool =
  if ui_state.version == ui_state_seen: return false
  ui_state_seen = ui_state.version
  u = ui_state.read
  true

proc take_command*(c: var CommandReq): bool = commands.pop(c)
proc take_out_request*(r: var OutRequest): bool = out_requests.pop(r)
proc io_link_tick*() = discard

# --- core1 ---------------------------------------------------------------------

proc take_input*(ev: var InputEvent): bool =
  case link_mode
  of LM_LIVE: result = inputs.pop(ev)
  of LM_RECORD:
    result = inputs.pop(ev)
    if result: recorded(TK_INPUT, ev)
  of LM_REPLAY:
    if replay_input_at >= pass_take.inputs.len: return false
    ev = pass_take.inputs[replay_input_at]
    inc replay_input_at
    result = true

proc take_log*(e: var LogEntry): bool =
  case link_mode
  of LM_LIVE: result = log_entries.pop(e)
  of LM_RECORD:
    result = log_entries.pop(e)
    if result: recorded(TK_LOG, e)
  of LM_REPLAY:
    if replay_log_at >= pass_take.logs.len: return false
    e = pass_take.logs[replay_log_at]
    inc replay_log_at
    result = true

proc take_status*(s: var Status): bool =
  if link_mode == LM_REPLAY:
    if not pass_take.has_status: return false
    pass_take.has_status = false
    s = pass_take.status
    return true
  if status.version == status_seen: return false
  status_seen = status.version
  s = status.read
  if link_mode == LM_RECORD: recorded(TK_STATUS, s)
  true

proc take_remote*(r: var Remote): bool =
  if link_mode == LM_REPLAY:
    if not pass_take.has_remote: return false
    pass_take.has_remote = false
    r = pass_take.remote
    return true
  if remote.version == remote_seen: return false
  remote_seen = remote.version
  r = remote.read
  if link_mode == LM_RECORD: recorded(TK_REMOTE, r)
  true

proc take_uploaded_config*(cfg: var Config): bool =
  ## core1: if an uploaded config arrived, move it into `cfg`.
  case link_mode
  of LM_LIVE: result = collect(ui_mailbox, cfg)
  of LM_RECORD:
    result = collect(ui_mailbox, cfg)
    if result: recorded(TK_CONFIG, cfg)
  of LM_REPLAY:
    if not pass_take.has_config: return false
    pass_take.has_config = false
    cfg = move pass_take.config
    result = true

proc send_ui_state*(u: UiState) =
  if link_mode != LM_REPLAY: ui_state.write u
proc send_command*(c: Command, arg = 0'i32) =
  if link_mode != LM_REPLAY: commands.push CommandReq(cmd: c, arg: arg)
proc send_out_request*(r: OutRequest) =
  if link_mode != LM_REPLAY: out_requests.push r

proc ui_link_begin*(now: uint32) =
  ## core1, as a pass starts (before it takes anything).
  case link_mode
  of LM_LIVE: discard
  of LM_RECORD: recorded(TK_BEGIN, now)
  of LM_REPLAY:
    replay_log_at = 0
    replay_input_at = 0

proc ui_link_tick*(now: uint32) =
  ## core1, as a pass ends: send what it changed. (RECORD: the pass is recorded.)
  if link_mode == LM_RECORD: recorded(TK_END, now)
