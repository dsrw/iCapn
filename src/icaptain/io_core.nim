## Core0: the hardware and the engine. Reads the switches, encoder and pedals,
## turns them into MIDI, polls incoming MIDI, drives the LEDs, senses the
## battery and saves the config. It knows nothing about the UI beyond the
## `UiState` core1 publishes (which screen, which LED preview); every input is
## forwarded to core1 as an event, whatever core0 also does with it.

import ./[core, engine, jack_input, config_io, board_io, boards, xcore, rig, rig_store, live_store,
          inflate, deflate, factory]
import std/[strutils, algorithm]
import ./models/[config, palette, midi, controls]
import ./hal/hal
import ./ui/model
import ./rules/[player, standard]
from ./rules/program import FORMAT_VERSION, fnv_add, FNV_BASIS, H_STATES, hdr, count, str, state_id,
                            controller_count, controller_dialect, controller_name
from ./rules/runtime import EditKnob
from ./rules/knob_edit import knob_rgb
import ./sysex/[receiver, stream, mirror_test, mirror_tx]
import ./dfu/crc32
from ./dfu/layout import FLASH_LAYOUT, SECTOR_LEN, PROGRAM_MAX, CONFIG_MAX

const HAS_DFU = not defined(sim_host)
  ## Firmware updates over SysEx (SYSEX-DFU.md): the device and the emulated one,
  ## and the ESP32-S3 (its OTA slots: ESP32-S3.md); the host engine has no
  ## flash or bootloader to update.
when HAS_DFU and defined(esp32):
  import ./dfu/receive_esp32
elif HAS_DFU:
  import std/options
  import ./dfu/[receive, layout, meta]
else:
  type
    FwSession = object
    FwError = enum RE_NONE

const TRIAL_CONFIRM_MS = 30_000'u32
  ## A new firmware that's run this long (or answered a HELLO) works: it confirms
  ## itself. One that hangs or crashes first is restarted by the watchdog, and
  ## after a few tries the bootloader goes back to the one before.

const
  CONFIG_SAVE_MS = 2500'u32
  RADIO_APPLY_MS = 1000'u32
    ## Radio settings apply this long after the last change, so scrolling
    ## through IDs doesn't rewrite the module (and stall core0) every detent.
  RADIO_POWER = 6
    ## LC12S transmit-power index: 6 = 0 dBm, the Mate's default.
    ## Debounce: save this long after the last config change, so a burst of
    ## edits (or a brightness sweep) becomes one flash write.
  SENSE_MS = 250'u32
    ## Battery % / USB-power refresh: each is ~73 blocking ADC conversions, and
    ## the values only move on human timescales.

const
  LIVE_CHECK_MS = 250'u32
    ## How often core0 looks whether the rig's state changed (a hash of it).
  LIVE_SAVE_MS = 1000'u32
    ## The rig's state is saved this long after it last changed (`live_store`):
    ## a knob turned through its range is one write, not one a step. (Short, so
    ## a pedal switched off soon after a change keeps it; a save is a page or two
    ## programmed, and the log's halves wear slowly: see FIRMWARE-CHANGES 73)...
  LIVE_SAVE_MAX_MS = 30_000'u32
    ## ...and a state that never settles (a timer's steps) is saved this often at most.
  RESYNC_GAP_MS = 3'u32
    ## The rig's state, sent after a boot or a rig loaded (`queue_resync`): one
    ## message this often, so gear that drops dense MIDI keeps up (about 1 ms a
    ## message on DIN).
  UPLOAD_RESYNC_MS = 300'u32
    ## An editor's upload: its state's sent this long after its last half came.

const
  # Pads the pedal plays (a controller's, CONTROLLERS.md "Pads you play"): finding out
  # when the controller comes, so its lights go to it again.
  PAD_PING_MS = 3000'u32
    ## While the rig has pads, a Device Inquiry goes out over USB this often...
  PAD_GONE_MS = 7000'u32
  CTL_NOTE_MS = 3000'u32   ## a controller's note shown ("MiniLab 3 connected"), in the hint's place
  CTL_NAG_MS = 15000'u32   ## ...and "... disconnected" again this often while one isn't answering
    ## ...and an Akai Identity Reply after none for this long is the
    ## controller newly there: every pad's light goes again.
  DEVICE_INQUIRY = [0xF0'u8, 0x7E, 0x7F, 0x06, 0x01, 0xF7]
    ## A Universal Device Inquiry, to every device.
  LAB_REST_MS = 200'u32
    ## A MiniLab's resting text (the rig's name and page) is looked at this often.

const
  PAGE_STATUS_MS = 2000'u32
    ## A page change shows this long.

const
  USB_COMPUTER_SWITCH* = 0 ## footswitch 1: held at power-on, USB connects to a computer
  USB_GEAR_SWITCH* = 5     ## footswitch 6: held at power-on, USB connects to gear
  RESTART_DELAY_MS = 200'u32 ## "Restart now" waits this long (a config on its way lands first)

const LOG_FORWARD_CAP = 64
  ## Core0's log: one pass's entries at most (the ring to core1 is as big).

type IoApp* = object
  hal*: Hal
  engine*: Engine
  prev_switches: seq[bool]
  enc_prev_pushed: bool
  ui: UiState              ## core1's last published UiState
  last_status*: Status
  sent_writes: uint32      ## log entries forwarded to core1 so far
  bl_last: int             ## last backlight % applied (-1 = none yet)
  charge_last: int         ## last charge-enable applied (-1 none, 0 off, 1 on)
  batt_probe_at: uint32    ## next battery-presence probe (ticks_ms)
  batt_phase: int          ## probe: 0 idle, 1 awaiting early read, 2 awaiting late
  batt_early_at: uint32
  batt_late_at: uint32
  batt_v_early: int
  sense_at: uint32         ## next battery % + USB-power refresh
  saved_fp: uint32         ## what's in flash (`fingerprint`: no second copy)
  cfg_save_at: uint32      ## save deadline (0 = nothing pending)
  probe_sent: bool         ## hardware-probe report written this visit
  radio_on: bool           ## the radio settings last applied
  radio_id: int
  radio_at: uint32         ## when to apply changed radio settings (0 = none)
  inputs: seq[InputEvent]  ## this pass's inputs, for core1
  rules*: Player           ## the rules program: the editor's section (if one's loaded) and the
                           ## pedal's own (its standard controls, `rules/standard`): every control
  editor: Program          ## the editor's section, as flash has it (none: no words)
  std_bytes: seq[uint8]    ## the pedal's own section, made from its config (`build_std`)
  rules_loaded: bool       ## a verified program from the editor is in `rules`
  rules_on*: bool          ## ...and it matches the config: it runs the advanced controls
  adv_sig: uint32          ## the advanced flags + source last checked against (hashed)
  rest_until*: uint32      ## an upload's config or program came, its other half on its way:
                           ## the advanced controls wait for it till then (0: not waiting)
  links: array[LINK_COUNT, uint32]  ## who uses whom, for the pedal's prompts
  sysex*: Receiver         ## uploads over SysEx (SYSEX.md)
  last_page: int           ## the page last seen (-2: none yet; a change shows)
  rt_page_seen: int        ## the editor's program's page last seen (-2: none yet: `sync_pages`)
  std_page_seen: int       ## the pedal's page (its config's) last seen
  page_until: uint32       ## a page change shows until then
  page_text: string
  moved_until: uint32      ## a knob the encoder or a jack moved shows until then, as one a
                           ## controller turns (`knobs_moved`, FIRMWARE-CHANGES 91)...
  moved_param: int         ## ...the rig's param for it (its name, gear, range, color), or -1:
  moved_name: string       ## ...its name ("CC 11" when the rig names none)
  moved_value, moved_lo, moved_hi: int
  turned_due: int64        ## a controller's knob's, as last seen (`Player.view_due`): changed, it's
  turned_newer: bool       ## ...newer than the one moved, till one's moved again
  clock_out*: ClockOut     ## the MIDI clock the pedal sends at the rig's tempo (its Clock out)
  tempo_cfg: int           ## the config's tempo the program was last given (`sync_tempo`)
  read_cache: string       ## the config blob being read back over SysEx (until it's read)...
  read_flash: bool         ## ...or it's read where it is, in flash (it's the live config)
  fw_trial: bool           ## a new firmware not yet confirmed: feeding the watchdog
  fw_boot_ms: uint32       ## when this firmware started
  fw_rx: FwSession         ## a firmware coming in
  boot_version: uint8      ## the bootloader's (`meta.boot_version`: 1 the one before, fixed slots)
  # The editor's connection (SYSEX.md: the stream, driving, the mode, SHOW).
  stream*: EventStream     ## what a subscribed editor is sent
  sub_port: MidiPort       ## ...where it's sent
  mirror_test: MirrorTest  ## MIRROR_TEST: a throughput test running (MIRROR.md)
  mirror*: MirrorTx        ## the mirror's stream, to an editor that asked (MIRROR.md)
  sub_lease_ms: uint32     ## the subscription lapses this long after the editor's last frame (0: never)
  sub_heard: uint32        ## the editor's last frame
  remote*: Remote          ## its mode and locked screen (core1 has a copy)
  drive_queue: seq[array[3, int]]  ## inputs it sent (kind, index, value): one a pass
  drive_sw: seq[bool]      ## switches it holds down
  drive_turn: int          ## detents it turned, not yet read
  drive_push: bool
  drive_jack: seq[int]     ## a jack position it set, as the rig reads it (-1: the hardware's)
  drive_jack_hw: seq[int]  ## ...and where the hardware was then (the ADC's counts)
  cal_jack: int            ## CALIBRATE: the jack an editor is calibrating (-1: none)...
  cal_lo, cal_hi: int      ## ...its lowest and highest reading since (the ADC's counts)
  jack_editing: seq[bool]  ## per jack: knob editing has the pedal (its own job waits)
  prev_hw: seq[bool]       ## the hardware's own switch levels last pass
  prev_hw_push: bool
  acted_sw: seq[bool]      ## the engine took this switch's press, so it gets the release
  rig_fp*: uint32          ## the rig's fingerprint (`rig.nim`) as it is now
  usb_gear*: bool          ## USB is the host of a MIDI device (gear mode) since power-on
  gear_seen: uint32        ## the device's changes last looked at (`hal.gear_changes`)
  gear: tuple[attached, midi: bool, name: string]   ## ...and what it was then
  restart_at: uint32       ## "Restart now": save and restart then (0: not asked)
  store*: RigStore         ## the saved rigs (rig_store.nim), as flash has them
  saved_list: seq[SavedRig] ## ...as a list shows them (one of each name, by name)
  saved_menu: seq[tuple[serial: int32, name: array[SAVED_NAME_LEN, char]]]
    ## ...as Load rig lists them (the first SAVED_MAX), made as they change
  saved_as: int32          ## the serial of the one with the rig's name (-1: none)...
  saved_as_for: string     ## ...that name...
  saved_as_known: bool     ## ...worked out since they changed
  rig_note: RigNote        ## how the menu's last Save, Load or Delete went, for core1...
  rig_note_seq: uint8      ## ...counted
  rig_rx: RigWriter        ## a saved rig coming over SysEx (target 5), written as it comes
  rig_rx_crc: uint32       ## ...its CRC (BEGIN's)
  rig_rx_replace: uint32   ## ...the rig it may replace (0: none)
  bright_own: int          ## the pedal's own brightness when last seen (its change ends a rig's)
  tuner_said: bool         ## the tuner's open as the outputs were last told (TUNER)
  # The state the pedal keeps of each rig (`live_store`).
  live*: LiveStore         ## the kept-state log, as flash has it
  live_key: uint32         ## the rig the state in RAM is (its fingerprint), as last looked at
  live_seen: uint32        ## the state's hash, as last looked at...
  live_saved: uint32       ## ...and as saved under `live_key` (if `live_known`)
  live_known: bool
  live_check_at: uint32    ## when to look next
  live_save_at: uint32     ## when to save it (0: nothing to save)
  live_since: uint32       ## when it first changed since it was saved
  resync_q: seq[tuple[msg: MidiMsg, ports: set[MidiPort]]]  ## the state being sent, paced
  resync_next: uint32      ## when the next of it goes
  resync_skip: int         ## `engine.pending` that was there before it was queued
  resync_at*: uint32       ## an upload's: queue it then (0: none)
  afresh: bool             ## core1 asked for the rig afresh (CMD_AFRESH): done the next pass,
                           ## once the config it sent first is surely in
  usb_was: bool            ## USB was up (`usb_ready`) last pass: coming up sends the rig's state
  pad_ping_at: uint32      ## when the next Device Inquiry goes (pads, PAD_PING_MS)
  ctl_on: bool             ## the rig plays controllers, as last seen (`controller_notes` armed)
  ctl_seen: set[Dialect]   ## ...their makers answering, as last seen
  ctl_note: string         ## ...a note about one for the screen ("" none), till `ctl_note_until`
  ctl_note_until: uint32
  ctl_nag_at: uint32       ## when "... disconnected" shows again
  ctl_nag_k: int           ## ...which of those not answering it names next
  answered_at: array[Dialect, uint32]
                           ## when each controller's maker last sent an Identity Reply (Akai's,
                           ## Arturia's: CONTROLLERS.md; 0: none since power-on)
  lab_init_due: bool       ## a MiniLab may be newly there (power-on, USB come up, Arturia's reply
                           ## after none): its init goes once the rig plays one (`Player.minilab_init`)
  lab_rest_at: uint32      ## when its resting text (the rig's name, the page's) is looked at again
  lab_init_at: uint32      ## when its init last went (0: not since power-on)
  # A controller's controls the same as the pedal's (CONTROLLERS.md, "The same as"): put in
  # as the pedal's own, as the editor's driving is.
  ctl_queue: seq[Follow]   ## footswitch and push edges, one a pass (a press and its release
                           ## never meet in one pass)
  ctl_sw: seq[bool]        ## the footswitches they hold down
  ctl_push: bool           ## ...the push
  ctl_was: seq[bool]       ## ...as they were the pass before (an edge of theirs isn't the editor's)
  ctl_push_was: bool
  ctl_turn: int            ## ...detents turned, not yet read

proc display_backlight(brightness: int): int =
  ## LCD backlight PWM: the 2.8-gamma curve over the whole range, never off: at the
  ## lowest brightness (0 included, the LEDs' "off") the screen's as faint as it goes
  ## (1%), so a menu or the brightness popup can always be read.
  max(1, (gamma8(brightness) * 100 + 127) div 255)

proc apply_radio(self: var IoApp) =
  ## Configure and wake the radio, or put it to sleep, and log the outcome.
  let sys = self.engine.config.system
  self.radio_on = sys.radio_on
  self.radio_id = sys.radio_id
  if not self.hal.board.radio.present: return
  let ok = self.hal.radio_set(sys.radio_on, sys.radio_id, RADIO_POWER)
  let state = (if not sys.radio_on: 0'u8 elif ok: 1'u8 else: 2'u8)
  self.engine.log.push(EV_RADIO, MidiMsg(data1: uint8(sys.radio_id), data2: state),
                       self.hal.ticks_ms)

proc log_rules(self: var IoApp, what: int) =
  self.engine.log.push(EV_RULES, MidiMsg(data2: uint8(what)), self.hal.ticks_ms)

proc log_usb(self: var IoApp, what: UsbEvent) =
  self.engine.log.push(EV_USB, MidiMsg(data2: uint8(ord(what))), self.hal.ticks_ms)

proc boot_usb_role*(held: open_array[bool]): int =
  ## A switch held at power-on chooses what USB connects to, and the choice
  ## is kept (USB-HOST.md): footswitch 1 a computer, footswitch 6 gear; both,
  ## a computer (the way back wins). -1: neither held.
  if held.len > USB_COMPUTER_SWITCH and held[USB_COMPUTER_SWITCH]: ord(UR_COMPUTER)
  elif held.len > USB_GEAR_SWITCH and held[USB_GEAR_SWITCH]: ord(UR_GEAR)
  else: -1

proc track_gear(self: var IoApp) =
  ## The device on the port (gear mode): attached and taken away into the
  ## log; core1 has its name through the status.
  let n = self.hal.gear_changes()
  if n == self.gear_seen: return
  self.gear_seen = n
  let g = self.hal.gear_state()
  if g.attached and not self.gear.attached: self.log_usb(UE_ATTACHED)
  if not g.attached and self.gear.attached: self.log_usb(UE_DETACHED)
  if g.attached and g.name.len > 0 and self.gear.name.len == 0 and not g.midi:
    self.log_usb(UE_NOT_MIDI)
  self.gear = g

proc adv_signature(c: Config): uint32 =
  ## What decides whether the program fits the config: the advanced flags and
  ## the advanced source (hashed: no copy of the source is made or kept).
  result = FNV_BASIS
  for s in c.switches: result.fnv_add([char(ord(s.advanced))])
  result.fnv_add([char(ord(c.encoder.advanced))])
  for e in c.expression: result.fnv_add([char(ord(e.advanced))])
  result.fnv_add(c.source_bytes)

proc any_advanced(c: Config): bool =
  for s in c.switches:
    if s.advanced: return true
  if c.encoder.advanced: return true
  for e in c.expression:
    if e.advanced: return true

proc check_rules(self: var IoApp, quiet = false) =
  ## Run the program for the advanced controls if it belongs to the stored
  ## source and covers every one of them; otherwise they're inert
  ## (UNIFIED-CONFIG.md).
  template cfg: untyped = self.engine.config
  self.adv_sig = adv_signature(cfg)
  self.rules_on = false
  self.links = default(array[LINK_COUNT, uint32])
  var ok = self.rules_loaded and self.rules.rt.prog.source_hash == fnv1a(cfg.source_bytes)
  for i, s in cfg.switches:             # (the board's: a rig for more switches runs what it has)
    if i < self.hal.board.switch_count and s.advanced and not self.rules.runs(CK_SWITCH, i + 1): ok = false
  if cfg.encoder.advanced and not self.rules.runs(CK_ENCODER, 1): ok = false
  for j, e in cfg.expression:
    if e.advanced and not self.rules.runs(CK_EXPRESSION, j + 1): ok = false
  self.rules.rt.editor_on = ok
  var sw = new_seq[bool](cfg.switches.len)
  var ex = new_seq[bool](cfg.expression.len)
  if not ok:
    # Out of date: its controls are inert, the pedal's own run the rest.
    self.rules.restrict(sw, false, ex)
    if self.rules_loaded and any_advanced(cfg) and not quiet: self.log_rules(4)
    return
  for i, s in cfg.switches:
    sw[i] = s.advanced
  for j, e in cfg.expression: ex[j] = e.advanced
  self.rules.restrict(sw, cfg.encoder.advanced, ex)
  # Who uses whom, by control slot (`Ui.links`): the program's dependents for
  # an advanced control, and for a standard switch the controls reaching it.
  let p = self.rules.rt.prog
  proc slot(p: Program, c: int): int =
    let k = p.ctl_index(c)
    case p.ctl_kind(c)
    of CK_SWITCH: (if k in 1 .. LINK_ENCODER: k - 1 else: -1)
    of CK_ENCODER: LINK_ENCODER
    of CK_EXPRESSION: (if k in 1 .. LINK_COUNT - LINK_PEDAL: LINK_PEDAL + k - 1 else: -1)
    of CK_PAD: -1                       # (a controller's: not on the pedal)
  for c in 0 ..< p.hdr(H_CONTROLS):          # (the editor's section's)
    let me = slot(p, c)
    if me < 0 or ((self.rules.rt.enabled shr c) and 1) == 0: continue
    let deps = p.ctl_dependents(c)
    for o in 0 ..< p.hdr(H_CONTROLS):
      let os = slot(p, o)
      if ((deps shr o) and 1) != 0 and os >= 0 and ((self.rules.rt.enabled shr o) and 1) != 0:
        self.links[me] = self.links[me] or (1'u32 shl os)
    let reach = p.ctl_reaches(c)
    for i in 0 ..< MAX_BRIDGED:
      if ((reach shr i) and 1) != 0 and i < LINK_ENCODER:
        self.links[i] = self.links[i] or (1'u32 shl me)
  self.rules.sync_bridge()
  self.rules.set_power(self.engine.on_power)   # as it is: not a change
  self.rules_on = true
  self.rest_until = 0

proc await_rest(self: var IoApp) =
  ## An upload's half came (the config, or the program) and the advanced
  ## controls don't fit it yet: the other half is on its way (SYSEX.md, the
  ## editor sends them one after the other). They wait for it rather than
  ## say they're broken, till the session would have timed out.
  if not self.rules_on and any_advanced(self.engine.config):
    self.rest_until = max(1'u32, self.hal.ticks_ms + uint32(SESSION_TIMEOUT_MS))

proc rules_broken(self: IoApp): bool =
  ## Advanced controls with no program that fits them, and none on its way:
  ## the pedal says so ("connect the editor").
  not self.rules_on and any_advanced(self.engine.config) and
    (self.rest_until == 0 or int32(self.rest_until - self.hal.ticks_ms) <= 0)

proc std_memory(self: IoApp, prefix: string): int =
  ## The pedal's own section's memory whose id starts so (`rules/standard`), or -1.
  let p = self.rules.rt.prog
  for s in p.hdr(H_STATES) ..< p.count(H_STATES):
    if p.str(p.state_id(s)).starts_with("~" & prefix): return int(self.rules.rt.state_values[s])
  -1

proc sw_on*(self: IoApp, i: int): bool =
  ## Switch i (0-based) on, as its light says it (the program's; for the
  ## tests: it runs a copy).
  var rt = self.rules.rt
  rt.std_is_on(i)

proc look*(self: var IoApp, i: int): int =
  ## Switch i's (0-based) light now, as a look (`pack_look`: before the
  ## pedal's brightness).
  self.rules.switch_look(i, int64(self.engine.ticks_ms), self.engine.tempo.beat)

proc enc_value*(self: IoApp): int =
  ## The standard encoder's value now (-1: it keeps none).
  self.std_memory("enc:")

proc push_on*(self: IoApp): bool =
  ## The standard encoder push's toggle on.
  self.std_memory("push:") == 1

proc page*(self: IoApp): int =
  ## The page the pedal's on (its config's; 0 with none).
  max(0, self.rules.rt.std_page)

proc sw_advanced(self: IoApp, i: int): bool =
  i < self.engine.config.switches.len and self.engine.config.switches[i].advanced

proc rules_owns_encoder(self: IoApp): bool =
  ## The encoder is advanced, or a switch is borrowing it for param edit.
  self.rules_on and (self.engine.config.encoder.advanced or self.rules.rt.editing >= 0)

proc sync_pages(self: var IoApp) =
  ## One page system (UNIFIED-CONFIG.md, "Pages"): the config's pages are the
  ## pedal's (its own section's page memory). The editor's program, with pages
  ## of its own, keeps its page memory on the same page (by its id), and moves
  ## the pedal when its steps go to another.
  template rt: untyped = self.rules.rt
  let sp = rt.std_page
  if not self.rules_on or rt.page_count == 0 or sp < 0:
    self.std_page_seen = sp
    self.rt_page_seen = -2
    return
  let rp = rt.page
  if self.rt_page_seen == -2:
    # A program just loaded: it starts where the pedal is.
    discard rt.set_page(rt.page_of(rt.std_page_id(sp)), quiet = true)
  elif rp != self.rt_page_seen:
    # The program went to a page (a step, a group): the pedal goes there.
    let id = rt.page_id(rp)
    for k in 0 ..< rt.std_page_count:
      if rt.std_page_id(k) == id: discard rt.std_go_page(k)
  elif sp != self.std_page_seen:
    # The pedal went to a page (a switch, the encoder, the editor): so does
    # the program, and what going there does runs.
    let k = rt.page_of(rt.std_page_id(sp))
    if k >= 0: discard rt.set_page(k)
  self.rt_page_seen = rt.page
  self.std_page_seen = rt.std_page

proc page_now(self: IoApp): int =
  ## The page the pedal's on (-1: the rig has none): the config's, else a
  ## program's own.
  if self.engine.config.paged_rig: self.rules.rt.std_page
  elif self.rules_on: self.rules.rt.page
  else: -1

proc page_label(self: IoApp, pg: int): string =
  if self.engine.config.paged_rig: self.engine.config.page_name(pg)
  elif self.rules_on: self.rules.rt.page_name(pg)
  else: ""

proc go_page*(self: var IoApp, k: int): bool =
  ## The pedal goes to page k (the editor's page tabs, the menus): the
  ## config's, else a program's own. False: no such page.
  if self.engine.config.paged_rig:
    if k notin 0 ..< self.engine.config.pages.len: return false
    discard self.rules.rt.std_go_page(k)
    self.sync_pages()
    true
  else: self.rules_on and self.rules.rt.set_page(k)

# --- the rig's state: kept across a restart, sent after one (`live_store`) -----

proc live_hash(self: IoApp): uint32 =
  ## The rig's state, hashed: the standard controls', and the program's when it runs.
  result = FNV_BASIS
  self.rules.rt.live_hash(result)

proc live_state(self: IoApp): LiveState =
  result.kept = self.rules.keep(changed = true)

proc wanted_keys(self: IoApp): seq[uint32] =
  ## The rigs whose state the log keeps when it moves to its other half, most
  ## wanted first: the live rig, the saved rigs, then the rest (a rig edited
  ## since), newest first.
  result.add self.rig_fp
  for r in self.store.rigs:
    if r.fingerprint notin result: result.add r.fingerprint
  var rest = self.live.entries
  rest.sort(proc (a, b: LiveEntry): int = cmp(b.seq, a.seq))
  for e in rest:
    if e.key notin result: result.add e.key

proc save_live(self: var IoApp) =
  ## The state in RAM, saved now as `live_key`'s (if it's changed since it was).
  self.live_save_at = 0
  self.live_since = 0
  if self.hal.live_len == 0: return
  let h = self.live_hash
  self.live_seen = h
  if self.live_known and h == self.live_saved: return
  let body = encode(self.live_state)
  discard self.live.put(self.hal, self.live_key, KIND_STATE, body, self.wanted_keys)
  self.live_saved = h
  self.live_known = true

proc flush_live(self: var IoApp) =
  ## Before the rig changes: its state, saved under its own key.
  if self.live_key != self.rig_fp: return      # (a change not looked at yet: it's already the new one's)
  self.save_live()

proc kept_live(self: IoApp, key: uint32, st: var LiveState): bool =
  ## Rig `key`'s kept state, if the pedal has one.
  let k = self.live.entry(key)
  k >= 0 and decode(self.live.body(self.hal, k), st)

proc forget_rigs(self: var IoApp, fps: seq[uint32]) =
  ## Saved rigs deleted or written over: their state goes, unless the rig's
  ## still here (playing, or saved again).
  for fp in fps:
    if fp == self.rig_fp: continue
    var still = false
    for r in self.store.rigs:
      if r.fingerprint == fp: still = true
    if not still: discard self.live.put(self.hal, fp, KIND_DROP, [], self.wanted_keys)

proc queue_resync(self: var IoApp) =
  ## The rig's state as it stands, to be sent, a message every RESYNC_GAP_MS
  ## (`tick`): the standard controls', then the program's (`Runtime.resync`).
  ## What the pedal sends meanwhile of the same (a CC, a note, a program change
  ## on its channel) takes the queued one's place.
  for (m, o) in self.rules.take_routed(): self.engine.send(m, MidiOutput(o))   # (what was due: as it was)
  let before = self.engine.pending.len
  self.rules.resync(editor = self.rules_on)
  for (m, o) in self.rules.take_routed(): self.engine.send(m, MidiOutput(o))
  self.resync_q.set_len(0)
  for k in before ..< self.engine.pending.len:
    self.resync_q.add (self.engine.pending[k].msg, self.engine.pending[k].ports)
  self.engine.pending.set_len(before)
  self.resync_skip = before
  self.resync_next = self.hal.ticks_ms
  self.resync_at = 0

proc resync_left*(self: IoApp): int = self.resync_q.len
  ## Messages of the rig's state still to send.

proc drop_resync*(self: var IoApp) = self.resync_q.set_len(0)
  ## Send no more of it (tests of other things start from a quiet pedal).

proc same_target(a, b: MidiMsg): bool =
  a.kind == b.kind and a.channel == b.channel and
    (a.kind == MIDI_PROGRAM_CHANGE or a.data1 == b.data1)

proc pace_resync(self: var IoApp, now: uint32) =
  ## The queued state: what the pedal sent itself this pass replaces its own
  ## (it's newer), then the next message, if it's time.
  if self.resync_q.len == 0:
    self.resync_skip = 0
    return
  for k in self.resync_skip ..< self.engine.pending.len:
    let m = self.engine.pending[k].msg
    var j = 0
    while j < self.resync_q.len:
      if same_target(self.resync_q[j].msg, m): self.resync_q.delete(j) else: inc j
  self.resync_skip = 0
  if self.resync_q.len > 0 and cast[int32](now - self.resync_next) >= 0:
    let x = self.resync_q[0]
    self.resync_q.delete(0)
    if self.resync_q.len == 0: self.resync_q = @[]    # (all sent: its room back)
    self.engine.send_to(x.msg, x.ports)
    self.resync_next = now + RESYNC_GAP_MS

proc build_player(self: var IoApp) =
  ## The program the pedal runs, afresh: the editor's section (if one's
  ## loaded) and the pedal's own, made from its config now.
  let lab_hold = self.rules.lab_hold   # (a MiniLab's init just sent: its popup's still up)
  self.rules = default(Player)   # (the old one's working memory back before the new's is taken)
  self.std_bytes = @[]           # (...and its section: nothing reads it now)
  self.std_bytes = compile_standard(self.engine.config, self.editor)
  var prog = self.editor.with_standard(self.std_bytes)
  if prog.verify != "":            # (never: a record it can't make is refused as it comes)
    self.std_bytes = @[]
    prog = self.editor.with_standard(self.std_bytes)
  self.rules = Player.init(prog, self.hal.board.switch_count,
                           self.engine.config.expression.len,
                           self.hal.board.switch_rows)
  self.rules.lab_hold = lab_hold
  self.tempo_cfg = self.engine.config.system.tempo   # (the rig's tempo, as it starts; a clock
  self.rules.set_tempo_start(self.tempo_cfg)         # coming in keeps its own)
  if self.engine.tempo.running: self.rules.follow_tempo(true, self.engine.tempo.bpm)
  self.rules.set_power(self.engine.on_power)
  self.rules.set_tuner(self.engine.tuner.open)   # (as it is: not a change)
  self.stream.resend_states()      # (its memories are numbered its own way)
  self.std_page_seen = self.rules.rt.std_page

proc restandard*(self: var IoApp) =
  ## The config changed (the menus, an upload's config, the pedal's settings):
  ## the pedal's own section made again. The editor's carries on as it is
  ## (its memories, timers, a switch held); the standard controls keep their
  ## state where they still send the same (their memories' ids say).
  let kept = self.rules.rt.std_kept()  # (the old section's memories noted, and it let go
  self.std_bytes = @[]                 # before the new one's made: never both at once)
  self.std_bytes = compile_standard(self.engine.config, self.editor)
  var prog = self.editor.with_standard(self.std_bytes)
  if prog.verify != "":                # (never: a record it can't make is refused as it comes)
    self.std_bytes = @[]
    prog = self.editor.with_standard(self.std_bytes)
  self.rules.set_standard(prog, kept)   # (the stream's memories are the editor's section's,
                                       # numbered as they were: nothing to send again)

proc load_rules*(self: var IoApp, quiet = false) =
  ## Load the program stored in flash, if there's a valid one, and run it if
  ## it fits the config; the pedal's own section with it.
  let (data, n) = self.hal.rules_load()
  self.rules_on = false
  self.rules_loaded = false
  self.editor = Program()
  self.sysex.stored_len = 0
  self.sysex.stored_crc = 0
  if n > 0:
    let prog = Program.init(data, n)
    if prog.verify == "":
      self.sysex.stored_len = n
      self.sysex.stored_crc = crc32(data.to_open_array(0, n - 1))
      self.editor = prog
      self.rules_loaded = true
      self.engine.brightness_override = -1   # a step's brightness was the old rig's
  self.build_player()
  self.last_page = -2          # a new program's page isn't a change to show
  self.rt_page_seen = -2       # ...and it starts on the pedal's
  self.moved_until = 0         # (a knob moved was the old program's: its param too)
  self.check_rules(quiet)

proc start_rig(self: var IoApp) =
  ## A rig loaded (Load rig, New rig, Factory reset): its state as
  ## this pedal kept it, else as the rig starts; its start steps; then all of
  ## it sent, so the gear ends up where the pedal shows. (Its config and its
  ## program are in already.)
  self.build_player()          # (every control as it starts...)
  self.check_rules(quiet = true)
  var st: LiveState
  if self.kept_live(self.rig_fp, st): self.rules.restore(st.kept)   # (...or as it was kept)
  self.last_page = -2          # (where it starts isn't a change to show)
  self.rt_page_seen = -2
  if self.rules_on:
    self.rules.power_on()
    for (m, o) in self.rules.take_routed(): self.engine.send(m, MidiOutput(o))
  self.queue_resync()
  self.live_key = self.rig_fp
  self.live_seen = self.live_hash
  self.live_saved = self.live_seen
  self.live_known = true
  self.live_save_at = 0
  self.live_since = 0

type Staging = object
  ## A config blob being written into the HAL's staging buffer (`config_staging`).
  at: ptr UncheckedArray[char]
  n, room: int

proc staged_piece(ctx: pointer, s: open_array[char]) {.nimcall.} =
  let w = cast[ptr Staging](ctx)
  let k = min(s.len, w.room - w.n)
  if k > 0: copy_mem(addr w.at[w.n], unsafe_addr s[0], k)
  w.n += s.len

proc save_config(self: var IoApp) =
  ## The config into flash, made straight into the buffer flash is programmed
  ## from where the HAL has one (no copy of it on the heap: a big rig's is
  ## 16 KB, and an upload's source is still in RAM then). Its advanced source
  ## (most of a big rig's config) is read in flash from now on: the RAM it was
  ## in (an upload's) is given back. If flash didn't take it (the emulator
  ## without its flash written, a HAL with no flash to read in place), a
  ## source read from flash comes into RAM: it may have been where flash was
  ## written (a saved rig's).
  template cfg: untyped = self.engine.config
  if self.read_flash:                     # (a SysEx READ of what's there: it keeps it)
    self.read_cache = self.hal.flash_load()
    self.read_flash = false
  let (len, _) = blob_len_fnv(cfg)
  var blob: string
  var w = Staging(at: self.hal.config_staging(len), room: len)
  if w.at != nil:
    config_blob_to(cfg, addr w, staged_piece)
    self.hal.flash_save_staged(len)
  else:
    blob = config_blob(cfg)
    self.hal.flash_save(blob)
    if blob.len > 0: w.at = cast[ptr UncheckedArray[char]](addr blob[0])
  self.saved_fp = cfg.fingerprint
  if cfg.source_len == 0 or cfg.source_withheld or w.at == nil: return
  let (at, n) = source_span(w.at.to_open_array(0, len - 1))
  if n != cfg.source_len: return
  let (p, held) = self.hal.config_in_place()
  if held == len and cmp_mem(p, w.at, len) == 0:
    cfg.source_now_at(cast[ptr UncheckedArray[char]](addr p[at]))
  elif cfg.source_in_flash:
    cfg.source_to_ram(w.at.to_open_array(at, at + n - 1))

template bytes(s: string): untyped = s.to_open_array_byte(0, s.high)
  ## A string's bytes (an upload's, a config blob's), in place.

proc keep_open_rig(self: var IoApp, loading = 0'u32)

proc store_upload(self: var IoApp, target: uint8): SysexError =
  ## A complete, CRC-checked upload: validate it, store it, apply it.
  # The upload, taken from the receiver (moved, not copied: the heap is small).
  var data = self.sysex.take_data()
  case target
  of TARGET_RULES:
    if self.ui.busy: return SE_BUSY     # someone started on the menus meanwhile: it waits
    var copy = move data     # verify reads it in place; flash is rewritten next
    let prog = Program.init(cast[ptr UncheckedArray[uint8]](copy[0].addr), copy.len)
    if prog.verify != "":
      self.log_rules(2)
      return SE_INVALID
    # It replaces the running one live: what it still has (memories, knob
    # values) is copied out first, since the old program's flash is
    # about to be rewritten.
    self.flush_live()
    let kept = self.rules.keep()                # (the standard controls' too)
    let positions = self.rules.exp_positions
    self.rules_on = false
    self.rules_loaded = false
    if not self.hal.rules_save(copy.bytes): return SE_STORE
    self.load_rules(quiet = true)               # its config is usually on the way
    if not self.rules_loaded: return SE_STORE
    self.rules.restore(kept)
    self.rules.set_exp_positions(positions)
    self.log_rules(1)
    self.await_rest()                           # (its config's still to come)
    self.resync_at = max(1'u32, self.hal.ticks_ms + UPLOAD_RESYNC_MS)   # (its state's sent once it's all in)
  of TARGET_CONFIG:
    var text = move data
    if not config_blob_valid(text): return SE_INVALID
    if self.ui.busy: return SE_BUSY     # someone started on the menus meanwhile: it waits
    # It applies at once: here, on core1, and to the rules program. It's a
    # rig: the pedal keeps its own settings and calibration, and it's the
    # version the rig was synced to.
    var cfg = self.engine.config
    take_config_blob(move text, cfg)   # (its source is kept, not copied)
    cfg.keep_pedal_own(self.engine.config)
    for i in cfg.switches.len ..< self.hal.board.switch_count:   # never fewer than the board has
      cfg.switches.add default_switch(uint8(i + 1))
    cfg.fit_pages()
    if same_rig(cfg, self.engine.config):
      # The rig it has (the editor syncing, or sending back what it took):
      # nothing changes but which version it's synced to. The menus, the
      # switches and the program carry on as they are.
      template sys: untyped = self.engine.config.system
      if sys.rig_id != cfg.system.rig_id or sys.rig_version != self.rig_fp or sys.rig_edited:
        sys.rig_id = cfg.system.rig_id
        sys.rig_version = self.rig_fp
        sys.rig_edited = false
        self.cfg_save_at = self.hal.ticks_ms + CONFIG_SAVE_MS
      return SE_NONE
    if cfg.system.rig_id != self.engine.config.system.rig_id:
      self.keep_open_rig()   # another rig: the one it played keeps its saved copy up to date
    self.cfg_save_at = 0     # don't let a pending save overwrite it
    self.flush_live()        # (the rig it was: its state kept as its own)
    self.rig_fp = rig_fingerprint(cfg)
    cfg.system.rig_version = self.rig_fp
    cfg.system.rig_edited = false
    # Replace the old config before saving the new one: that frees the old one
    # (its advanced source can be 16 KB) before the save's copy is made. Once
    # saved, its source is read from flash (the upload's RAM given back).
    self.engine.config = move cfg
    self.save_config()
    send_uploaded_config(self.engine.config)
    self.restandard()
    self.radio_at = max(1'u32, self.hal.ticks_ms)   # (re)apply the radio settings (0: none)
    self.log_rules(3)
    self.check_rules(quiet = true)
    self.await_rest()                        # (its program's still to come)
    self.resync_at = max(1'u32, self.hal.ticks_ms + UPLOAD_RESYNC_MS)
  else: return SE_TARGET
  SE_NONE

# --- saved rigs (rig_store.nim) ---------------------------------------------------

const RIG_LIST_BYTES = 900
  ## RIG_LIST's body, at most (a frame's well under the 1200 a pedal takes).

proc stored_name(s: string): string = s[0 ..< min(s.len, RIG_NAME_MAX)]
  ## A name as a saved rig's commit holds it.

proc saved*(self: IoApp): seq[SavedRig] = self.store.rigs
  ## The saved rigs, as flash has them (by serial).

proc rescan(self: var IoApp) =
  ## What flash's saved rigs are now.
  let next = self.store.next_serial
  when HAS_DFU and not defined(esp32):      # (above the slots: the slot record says where)
    self.store = scan(self.hal, if self.hal.can_update: store_floor() else: RIGS_OFFSET)
  else:
    self.store = scan(self.hal)
  self.store.next_serial = max(self.store.next_serial, next)   # (one being written has its own)
  self.saved_list = listed(self.hal, self.store)
  self.saved_menu.set_len(0)
  for r in self.saved_list:
    if self.saved_menu.len >= SAVED_MAX: break
    var e: tuple[serial: int32, name: array[SAVED_NAME_LEN, char]]
    e.serial = int32(r.serial)
    let name = name_of(self.hal, r)
    if name.len <= SAVED_NAME_LEN - 1:
      for k in 0 ..< name.len: e.name[k] = name[k]
    else:                                   # too long to send whole: cut, and "..." says so
      var n = SAVED_NAME_LEN - 4
      while n > 0 and name[n].uint8 in 0x80'u8 .. 0xBF'u8: dec n   # (not inside a character)
      while n > 0 and name[n - 1] == ' ': dec n
      for k in 0 ..< n: e.name[k] = name[k]
      for k in n ..< n + 3: e.name[k] = '.'
    self.saved_menu.add e
  self.saved_as_known = false

proc next_serial(self: var IoApp): uint32 =
  ## A new rig's serial: past every one flash holds, and any being written.
  result = max(1'u32, self.store.next_serial)
  self.store.next_serial = result + 1

proc saved_at(self: IoApp, serial: int, r: var SavedRig): bool =
  if serial <= 0: return false
  let k = self.store.find(uint32(serial))
  if k < 0: return false
  r = self.store.rigs[k]
  true

proc rig_program(self: IoApp): tuple[data: ptr UncheckedArray[uint8], len: int] =
  ## The program that goes with the rig: the stored one, if it's this rig's
  ## (made from its advanced source); none otherwise.
  if not self.rules_loaded or self.rules.rt.prog.source_hash != fnv1a(self.engine.config.source_bytes):
    return (nil, 0)
  self.hal.rules_load()

proc rig_rx_sectors(self: IoApp): seq[uint32] =
  ## The sectors a rig coming over SysEx has taken (none: none coming).
  if self.rig_rx.active:
    for k in 0 ..< self.rig_rx.count: result.add self.rig_rx.sectors[k]

type RigOut = object
  w: ptr RigWriter
  hal: ptr Hal

proc rig_emit(ctx: pointer, data: open_array[uint8]): bool {.nimcall.} =
  let o = cast[ptr RigOut](ctx)
  o.w[].put(o.hal[], data)

proc same_id(hal: Hal, r: SavedRig, id: string): bool =
  id != "" and info(hal, r).id == id

proc copies(self: IoApp, name, id: string, but = 0'u32): seq[SavedRig] =
  ## The saved rigs a save of this rig replaces: those of its name, and those of
  ## its id (it renamed since). One copy of a rig, whatever it's called now.
  for r in self.store.rigs:
    if r.serial != but and (name_is(self.hal, r, name) or same_id(self.hal, r, id)): result.add r

proc save_rig*(self: var IoApp, switching = false): RigNote =
  ## Setup > Rig > Save rig: the rig as it is (the rig's part of the config,
  ## with which rig it is, and its program) kept deflated under its name; a
  ## saved rig of that name, or of its id, is replaced (after the new one's
  ## whole, unless there's no room for both). The pedal's own settings aren't
  ## part of it. `switching` (`keep_open_rig`): no room for both, the old one
  ## goes first only if that makes room (else it stays, and it's RN_FULL).
  if self.store.size == 0: return RN_NOT_SAVED
  self.flush_live()          # its state, kept on this pedal by its fingerprint (never in the rig)
  template cfg: untyped = self.engine.config
  var c = rig_part(cfg)
  c.system.keep_sync_fields(cfg.system)
  # The bundle: its config's length, the config, the program. Deflated from
  # where each is: the config's records made here (after the length), its
  # advanced source (most of a big rig's config) and the program read in flash.
  var (bundle, at) = config_blob_around_source(c, room = 4)
  let blob_len = bundle.len - 4 + (if at >= 0: c.source_len else: 0)
  let (pd, pn) = self.rig_program()
  let total = 4 + blob_len + pn
  if total > BUNDLE_MAX: return RN_NOT_SAVED
  let name = stored_name(cfg.system.name)
  let id = cfg.system.rig_id
  for k in 0 .. 3: bundle[k] = char((uint32(blob_len) shr (8 * k)) and 0xFF)
  var d: Deflater
  if at < 0: d.add(bundle[0].addr, bundle.len)
  else:
    d.add(bundle[0].addr, at)
    d.add(c.source_at, c.source_len)
    d.add(bundle[at].addr, bundle.len - at)
  if pn > 0: d.add(pd, pn)
  let len = d.deflate()                    # (counted first: the sectors it takes)
  let avoid = self.rig_rx_sectors
  var w: RigWriter
  var gone: seq[uint32]
  if not w.start(self.hal, self.store, self.next_serial, len, avoid):
    # No room for both: the old one goes first, if there is one.
    let old = self.copies(name, id)
    if old.len == 0: return RN_FULL
    if switching:                          # (only if that makes room: never lost for nothing)
      var freed = 0
      for r in old: freed += r.parts
      if len notin 1 .. STORED_MAX or needs(len) > self.store.free + freed: return RN_FULL
    for r in old:
      gone.add r.fingerprint
      remove(self.hal, r)
    self.rescan()
    if not w.start(self.hal, self.store, self.next_serial, len, avoid):
      self.forget_rigs(gone)
      return RN_FULL
  var o = RigOut(w: addr w, hal: addr self.hal)
  d.emit = rig_emit
  d.ctx = addr o
  var ok = d.deflate() == len and w.finish(self.hal, w.stream_crc)
  var made: SavedRig
  if ok:
    made = w.commit(self.hal, RigInfo(raw_len: total, config_len: blob_len, name: name,
                                      id: id, fingerprint: self.rig_fp,
                                      version: cfg.system.rig_version, edited: cfg.system.rig_edited))
    ok = made.serial != 0
  w.give_up()
  if ok:
    for r in self.copies(name, id, but = made.serial):
      gone.add r.fingerprint
      remove(self.hal, r)
  self.rescan()
  self.forget_rigs(gone)
  if ok: RN_SAVED else: RN_NOT_SAVED

proc keep_open_rig(self: var IoApp, loading = 0'u32) =
  ## Before another rig takes this one's place (Load rig, New rig, or an editor's
  ## rig of another id): its saved copy, if it has one, brought up to date, so an
  ## edit made on the pedal never leaves it stale. Its copy is the newest saved
  ## rig of its id (one with no id: of its name). Nothing's written when the copy
  ## is as it is, when the rig loaded is that copy (Load rig on itself: back to
  ## how it was saved), or when another saved rig has its name (that one's never
  ## written over by itself: the copy stays as it was). (The rig being played
  ## needs nothing: the config's region keeps it through a power cut.)
  if self.store.size == 0: return
  template sys: untyped = self.engine.config.system
  let name = stored_name(sys.name)
  var k = -1
  for j, r in self.store.rigs:
    if (if sys.rig_id != "": same_id(self.hal, r, sys.rig_id) else: name_is(self.hal, r, name)): k = j
  if k < 0: return
  let copy = self.store.rigs[k]
  if copy.serial == loading: return
  let i = info(self.hal, copy)
  if copy.fingerprint == self.rig_fp and i.version == sys.rig_version and i.edited == sys.rig_edited: return
  if sys.rig_id != "":
    for r in self.store.rigs:
      if r.serial != copy.serial and name_is(self.hal, r, name) and not same_id(self.hal, r, sys.rig_id): return
  discard self.save_rig(switching = true)

proc fresh_rig_id(self: IoApp): string =
  ## A new rig's id (New rig on the pedal): 16 hex digits, as the editor makes
  ## them, from this pedal's unique ID, the time and the rig it played.
  var seed: seq[char]
  for x in self.hal.unique_id: seed.add char(x)
  for v in [self.hal.ticks_ms, self.rig_fp, self.store.next_serial, self.engine.config.system.rig_version]:
    for k in 0 .. 3: seed.add char((v shr (8 * k)) and 0xFF)
  for c in self.engine.config.system.rig_id: seed.add c
  var a = FNV_BASIS
  a.fnv_add(seed)
  seed.add 'b'
  var b = FNV_BASIS
  b.fnv_add(seed)
  (to_hex(a, 8) & to_hex(b, 8)).to_lower_ascii

proc rig_taken(self: var IoApp, cfg: var Config) =
  ## A whole new rig (a saved one loaded): applied and saved at once, as an
  ## upload's config is, and the program checked against it.
  self.cfg_save_at = 0     # don't let a pending save overwrite it
  for i in cfg.switches.len ..< self.hal.board.switch_count:   # never fewer than the board has
    cfg.switches.add default_switch(uint8(i + 1))
  cfg.fit_pages()
  self.rig_fp = rig_fingerprint(cfg)
  self.engine.config = move cfg            # (its program next: `load_rules` makes the rest)
  self.save_config()
  send_uploaded_config(self.engine.config)
  self.radio_at = max(1'u32, self.hal.ticks_ms)   # (re)apply the radio settings (0: none)
  self.stream.add_config(true, false, self.rig_fp)

proc take_bundle(self: var IoApp, z: var Inflater, version: uint32, edited: bool): RigNote =
  ## A rig's bundle (deflated, `z`'s input) takes this one's place: its config
  ## and its program (or none), keeping the pedal's own settings and each
  ## jack's calibration. Its program's inflated where it's kept from
  ## (`rules_stage`), its config into a string of its own.
  var blob: string
  let stage = self.hal.rules_stage()
  let pn = z.inflate_bundle(blob, stage, PROGRAM_MAX)
  if pn < 0 or not config_blob_valid(blob.to_open_array(0, blob.high)) or      # (another format)
     pn > 0 and Program.init(stage, pn).verify != "":
    self.hal.rules_unstage()
    return RN_NOT_LOADED
  self.flush_live()          # (the rig it was: its state kept as its own)
  # The program first: the old one's flash is rewritten (nothing of it kept:
  # another rig's memories aren't this one's). What ran it goes now, before the
  # new config's read (`load_rules` makes them again): never both rigs' at once.
  self.rules_on = false
  self.rules_loaded = false
  let lab_hold = self.rules.lab_hold
  self.rules = default(Player)
  self.rules.lab_hold = lab_hold
  self.std_bytes = @[]
  let stored = self.hal.rules_save_staged(pn)
  var cfg = self.engine.config
  take_config_blob(move blob, cfg)         # (its source kept, not copied: in flash once it's saved)
  cfg.keep_pedal_own(self.engine.config)
  cfg.system.rig_version = version
  cfg.system.rig_edited = edited
  self.rig_taken(cfg)
  self.load_rules(quiet = true)
  self.log_rules(3)
  self.start_rig()
  if stored: RN_LOADED else: RN_NOT_LOADED

proc load_rig*(self: var IoApp, serial: int): RigNote =
  ## Setup > Rig > Load rig: the saved rig `serial` takes this one's place, its
  ## program too (or none), keeping the pedal's own settings and each jack's
  ## calibration. A saved rig is that rig again: its id, the version it was synced
  ## to, and whether it was edited on the pedal come with it. The rig it played
  ## keeps its saved copy up to date first (`keep_open_rig`).
  var r: SavedRig
  if not self.saved_at(serial, r) or not stream_whole(self.hal, self.store, r): return RN_NOT_LOADED
  self.keep_open_rig(loading = uint32(serial))
  if not self.saved_at(serial, r): return RN_NOT_LOADED   # (never one it replaced, but in case)
  let i = info(self.hal, r)
  var z = new Inflater
  stream_in(self.hal, self.store, r, z[])
  self.take_bundle(z[], i.version, i.edited)

proc new_rig_here*(self: var IoApp) =
  ## Setup > Rig > New rig (CMD_NEW_RIG): the factory rig takes this one's place
  ## (`factory.new_rig`: the pedal's own settings stay), as a rig of its own: a
  ## new id, never synced, so an editor opens it as another rig and the one it
  ## played keeps its saved copy (brought up to date first: `keep_open_rig`).
  self.keep_open_rig()
  self.flush_live()          # (the rig it was: its state kept as its own)
  var cfg = self.engine.config
  new_rig(cfg)
  cfg.system.rig_id = self.fresh_rig_id()
  cfg.system.rig_version = 0
  cfg.system.rig_edited = false
  self.rig_taken(cfg)
  discard self.live.put(self.hal, self.rig_fp, KIND_DROP, [], self.wanted_keys)   # afresh: nothing kept of it
  self.start_rig()

proc delete_rig*(self: var IoApp, serial: int): bool =
  ## The saved rig `serial` (and any older copy of its name) is deleted.
  var r: SavedRig
  if not self.saved_at(serial, r): return false
  let name = name_of(self.hal, r)
  var gone: seq[uint32]
  for x in self.store.rigs:
    if name_is(self.hal, x, name): gone.add x.fingerprint
  remove_named(self.hal, self.store, name)
  self.rescan()
  self.forget_rigs(gone)
  true

proc note_rig(self: var IoApp, n: RigNote) =
  self.rig_note = n
  self.rig_note_seq = self.rig_note_seq + 1

proc rig_list(self: IoApp, sq: uint8, b: seq[uint8]): seq[uint8] =
  ## RIGS: the saved rigs from a serial on (one of each name), by serial, as
  ## many as a frame holds; the next serial to ask from says whether there are more.
  if b.len < 5: return nak(sq, SE_FRAME)
  let start = get_num(b, 0, 5)
  var order: seq[SavedRig]
  for r in self.saved_list:
    if r.serial >= start: order.add r
  order.sort(proc (a, b: SavedRig): int = cmp(a.serial, b.serial))
  var body: seq[uint8]
  body.put_num(uint32(self.saved_list.len), 2)
  body.put_num(uint32(self.store.free) * SECTOR_LEN, 5)
  body.put_num(uint32(self.store.sectors) * SECTOR_LEN, 5)
  let next_at = body.len
  body.put_num(0, 5)
  for r in order:
    let i = info(self.hal, r)
    var e: seq[uint8]
    e.put_num(r.serial, 5)
    e.put_num(i.fingerprint, 5)
    e.put_num(i.version, 5)
    e.add uint8(ord(i.edited))
    e.put_num(uint32(i.stored_len), 3)
    for t in [i.name, i.id]:
      e.add uint8(t.len)
      e.add pack7(t.to_open_array_byte(0, t.high))
    if body.len + e.len > RIG_LIST_BYTES:
      var more: seq[uint8]
      more.put_num(r.serial, 5)            # more: ask again from here
      for k in 0 ..< 5: body[next_at + k] = more[k]
      break
    body.add e
  reply(CMD_RIG_LIST, sq, body)

proc controller_list(self: IoApp, sq: uint8): seq[uint8] =
  ## CONTROLLERS: the controllers the rig plays (CONTROLLERS.md), each its
  ## dialect and its gear's name (ASCII; "?" for anything else); none while it
  ## doesn't run its program.
  let n = if self.rules_on: min(self.rules.rt.prog.controller_count, 127) else: 0
  var body = @[uint8(n)]
  for k in 0 ..< n:
    let name = self.rules.rt.prog.controller_name(k)
    body.add uint8(self.rules.rt.prog.controller_dialect(k).clamp(0, 127))
    body.add uint8(min(name.len, receiver.RIG_ID_MAX))
    for c in name.to_open_array(0, min(name.len, receiver.RIG_ID_MAX) - 1):
      body.add (if ord(c) in 0x20 .. 0x7E: uint8(ord(c)) else: uint8(ord('?')))
  reply(CMD_CONTROLLER_LIST, sq, body)

proc rig_step(self: var IoApp, o: RxOut): seq[uint8] =
  ## A saved rig coming over SysEx (target 5, deflated): into free sectors (or,
  ## with too few, the rig it may replace deleted first), written as it comes,
  ## checked (inflated, its config read, its program verified), then committed.
  case o.action
  of RA_FW_BEGIN:
    self.rig_rx.give_up()
    var r: SavedRig
    self.rig_rx_replace = (if o.rig != 0 and self.saved_at(int(o.rig), r): o.rig else: 0)
    if not self.store.room_for(o.length) and self.rig_rx_replace != 0:
      let k = self.store.find(self.rig_rx_replace)
      let fp = self.store.rigs[k].fingerprint
      remove(self.hal, self.store.rigs[k])
      self.rescan()
      self.forget_rigs(@[fp])
    if not self.store.room_for(o.length): return self.sysex.fw_reply(o, SE_FULL)
    self.rig_rx_crc = o.crc
    let ok = self.rig_rx.start(self.hal, self.store, self.next_serial, o.length)
    self.sysex.fw_reply(o, if ok: SE_NONE else: SE_FULL)
  of RA_FW_DATA:
    self.sysex.fw_reply(o, if self.rig_rx.put(self.hal, o.body): SE_NONE else: SE_STORE)
  of RA_FW_COMMIT:
    template w: untyped = self.rig_rx
    if not w.finish(self.hal, self.rig_rx_crc):
      w.give_up()
      return self.sysex.fw_reply(o, SE_CRC)
    # Inflated, to check it and know it (its config's name, id and fingerprint).
    var z = new Inflater
    for k in 0 ..< w.parts:
      let len = if k == w.parts - 1: w.len - (w.parts - 1) * PART_DATA else: PART_DATA
      z[].add_in(self.hal.rigs_ptr(w.sectors[k] + uint32(PART_HEAD)), len)
    var blob: string
    let stage = self.hal.rules_stage()
    let pn = z[].inflate_bundle(blob, stage, PROGRAM_MAX)
    var sys: SystemConfig
    let valid = pn >= 0 and blob_system(blob.to_open_array(0, blob.high), sys) and
                (pn == 0 or Program.init(stage, pn).verify == "")
    self.hal.rules_unstage()
    if not valid:
      w.give_up()
      return self.sysex.fw_reply(o, SE_INVALID)
    let n = blob.len
    var c = default_config(self.hal.board.switch_count)
    discard take_config_blob(move blob, c)
    let name = stored_name(sys.name)
    let fp = rig_fingerprint(c)
    # As an upload's: the version the editor sent, not edited since.
    let made = w.commit(self.hal, RigInfo(raw_len: 4 + n + pn, config_len: n, name: name,
                                          id: sys.rig_id, fingerprint: fp, version: fp, edited: false))
    w.give_up()
    var gone: seq[uint32]
    if made.serial != 0:
      for x in self.copies(name, sys.rig_id, but = made.serial):   # (its name's, and its id's)
        gone.add x.fingerprint
        remove(self.hal, x)
      var r: SavedRig
      if self.rig_rx_replace != 0 and self.rig_rx_replace != made.serial and self.saved_at(int(self.rig_rx_replace), r):
        gone.add r.fingerprint
        remove(self.hal, r)
    self.rescan()
    self.forget_rigs(gone)
    var o2 = o
    o2.value = int(made.serial)
    self.sysex.fw_reply(o2, if made.serial != 0: SE_NONE else: SE_STORE)
  else: @[]

proc read_rig(self: IoApp, o: RxOut): seq[uint8] =
  ## READ of target 5: a saved rig's stream, as it was sent (deflated).
  var r: SavedRig
  if not self.saved_at(int(o.rig), r): return nak(o.seq, SE_TARGET)
  if o.offset == 0 and not stream_whole(self.hal, self.store, r): return nak(o.seq, SE_INVALID)
  let total = info(self.hal, r).stored_len
  if o.offset > total: return nak(o.seq, SE_SIZE, total)
  read_reply_part(o.seq, total, o.offset, stream_read(self.hal, self.store, r, o.offset, READ_BYTES))

proc clear_upload(self: var IoApp, o: RxOut): SysexError =
  case o.target
  of TARGET_SAVED_RIG:                            # a saved rig: deleted
    return (if self.delete_rig(int(o.rig)): SE_NONE else: SE_TARGET)
  of TARGET_RULES:
    self.rules_on = false
    self.rules_loaded = false
    discard self.hal.rules_save([])
    self.load_rules()
    self.log_rules(0)
  else: return SE_TARGET     # the config can be replaced, not removed
  SE_NONE


proc route_of(port: MidiPort): uint8 =
  case port
  of PORT_USB: ROUTE_USB
  of PORT_AIR: ROUTE_RADIO
  of PORT_DIN: ROUTE_DIN
  of PORT_CTL: ROUTE_CTL

proc set_remote(self: var IoApp) = send_remote(self.remote)

proc unsubscribe(self: var IoApp) =
  ## The editor's gone (it said so, or its lease ran out): stop the stream,
  ## let go of whatever it held, back to playing with nothing locked.
  self.stream.stop()
  self.drive_queue.set_len(0)
  for d in self.drive_sw.mitems: d = false
  self.drive_push = false
  for j in self.drive_jack.mitems: j = -1
  self.cal_jack = -1
  if self.remote.editing or self.remote.show != SHOW_RELEASE:
    self.remote.editing = false
    if self.remote.show != SHOW_RELEASE:
      self.remote.show = SHOW_RELEASE
      inc self.remote.show_seq
    self.set_remote()

proc settings_body(c: Config): seq[uint8] =
  for k in PEDAL_SETTINGS:
    result.add uint8(ord(k))
    result.put_num(uint32(c.system.setting(k)), 2)
  for j in 0 ..< min(c.expression.len, MAX_PEDALS):     # each jack's calibration (protocol 18)
    result.add uint8(CAL_SETTINGS + 2 * j)
    result.put_num(uint32(c.expression[j].cal_min), 2)
    result.add uint8(CAL_SETTINGS + 2 * j + 1)
    result.put_num(uint32(c.expression[j].cal_max), 2)

proc write_settings(self: var IoApp, sq: uint8, b: seq[uint8], now: uint32): seq[uint8] =
  ## SETTINGS_WRITE: all of them or none.
  if b.len mod 3 != 0: return nak(sq, SE_FRAME)
  var sys = self.engine.config.system
  template exp: untyped = self.engine.config.expression
  let jacks = min(exp.len, MAX_PEDALS)
  var cal: array[2 * MAX_PEDALS, int]        # each jack's heel and toe, as they'd be
  for j in 0 ..< jacks: (cal[2 * j], cal[2 * j + 1]) = (exp[j].cal_min, exp[j].cal_max)
  var i = 0
  while i < b.len:
    let k = int(b[i])
    let v = int(get_num(b, i + 1, 2))
    if k in CAL_SETTINGS ..< CAL_SETTINGS + 2 * jacks:   # a jack's heel or toe (checked below)
      cal[k - CAL_SETTINGS] = v
    elif k notin ord(PS_BRIGHTNESS) .. ord(PS_USB_ROLE) or
       not sys.set_setting(PedalSetting(k), v):
      return nak(sq, SE_INVALID, k)
    i += 3
  var cal_changed = false
  for j in 0 ..< jacks:
    if (cal[2 * j], cal[2 * j + 1]) != (exp[j].cal_min, exp[j].cal_max):
      if not valid_calibration(cal[2 * j], cal[2 * j + 1]): return nak(sq, SE_INVALID, CAL_SETTINGS + 2 * j)
      cal_changed = true
  for j in 0 ..< jacks: (exp[j].cal_min, exp[j].cal_max) = (cal[2 * j], cal[2 * j + 1])
  let sys_changed = sys != self.engine.config.system
  if sys_changed:
    if sys.radio_on != self.radio_on or sys.radio_id != self.radio_id:
      self.radio_at = now + RADIO_APPLY_MS      # after the reply has gone
    self.engine.config.system = sys
    self.restandard()                      # (its colors, the encoder's use)
  if sys_changed or cal_changed:
    self.cfg_save_at = now + CONFIG_SAVE_MS
    send_uploaded_config(self.engine.config)    # core1 shows them (no rig change)
  ack(sq, b.len div 3)

proc show_valid(self: IoApp, b: seq[uint8]): bool =
  if b[0] > SHOW_LEARN: return false
  if b[0] == SHOW_LEARN:
    return b[1] <= 1 and int(b[2]) < learn_list(self.engine.config).len
  if b[0] != SHOW_CONTROL: return true
  let i = int(b[2])
  case b[1]
  of KIND_SWITCH: i < self.engine.config.switches.len
  of KIND_EXPRESSION: i < self.engine.config.expression.len
  of KIND_ENCODER, KIND_PUSH: i == 0 and self.hal.board.encoder.present
  else: false

proc connect_command(self: var IoApp, cmd, sq: uint8, b: seq[uint8], port: MidiPort,
                     now: uint32): seq[uint8] =
  ## The editor's connection: SUBSCRIBE, INPUT, MODE, SHOW, SETTINGS, PAGE, ...
  case cmd
  of CMD_SUBSCRIBE:
    if b.len < 3: return nak(sq, SE_FRAME)
    if b[0] == 0:
      self.unsubscribe()
    else:
      # (again while on: everything again, as the first frame; the editor asks
      # that when stream frames went missing)
      self.stream.start(self.engine.config.switches.len, self.engine.config.expression.len)
      self.sub_port = port
      self.sub_lease_ms = get_num(b, 1, 2) * 1000
      self.sub_heard = now
    ack(sq, 0)
  of CMD_INPUT:
    if b.len < 4 or b[0] notin INPUT_SWITCH .. INPUT_HOLD: return nak(sq, SE_FRAME)
    let index = int(b[1])
    case b[0]
    of INPUT_SWITCH:
      if index >= self.drive_sw.len: return nak(sq, SE_TARGET)
    of INPUT_JACK:
      if index >= min(self.drive_jack.len, self.engine.config.expression.len):
        return nak(sq, SE_TARGET)
    else: discard
    self.drive_queue.add [int(b[0]), index, int(get_num(b, 2, 2))]
    ack(sq, 0)
  of CMD_MODE:
    if b.len < 1 or b[0] > MODE_EDITING: return nak(sq, SE_FRAME)
    if self.remote.editing != (b[0] == MODE_EDITING):
      self.remote.editing = b[0] == MODE_EDITING
      self.set_remote()
    ack(sq, 0)
  of CMD_SHOW:
    if b.len < 3: return nak(sq, SE_FRAME)
    if not self.show_valid(b): return nak(sq, SE_TARGET)
    if b[0] == SHOW_RELEASE and b[1] == RELEASE_STAY:
      # Kept, in case core1 hasn't gone there yet (it only sees the latest).
      self.remote.stay_on = self.remote.show
      self.remote.stay_kind = self.remote.show_kind
      self.remote.stay_index = self.remote.show_index
    self.remote.show = b[0]
    self.remote.show_kind = b[1]
    self.remote.show_index = b[2]
    inc self.remote.show_seq
    self.set_remote()
    ack(sq, 0)
  of CMD_SETTINGS_READ:
    reply(CMD_SETTINGS, sq, settings_body(self.engine.config))
  of CMD_SETTINGS_WRITE:
    self.write_settings(sq, b, now)
  of CMD_SEND_MIDI:
    # MIDI learn from the editor: send these, as the rig's gear would.
    if b.len < 5 or (b.len - 1) mod 4 != 0 or (b.len - 1) div 4 > SEND_MIDI_MAX or b[0] > SEND_DIN:
      return nak(sq, SE_FRAME)
    let output = case b[0]
      of SEND_USB: OUT_USB
      of SEND_DIN: OUT_DIN
      else: OUT_BOTH
    var msgs: seq[MidiMsg]
    var i = 1
    while i < b.len:
      let ch = int(b[i + 1])
      if ch notin 1 .. 16 or b[i] notin MSG_CC .. MSG_NOTE_OFF: return nak(sq, SE_FRAME)
      msgs.add(case b[i]
        of MSG_PC: program_change(ch, b[i + 2])
        of MSG_NOTE_ON: note_on(ch, b[i + 2], b[i + 3])
        of MSG_NOTE_OFF: note_off(ch, b[i + 2], b[i + 3])
        else: cc(ch, b[i + 2], b[i + 3]))
      i += 4
    for m in msgs: self.engine.send(m, output)
    ack(sq, msgs.len)
  of CMD_MIRROR_SUB:
    # The mirror's stream (MIRROR.md): off (0), on (1: a lease renewed keeps
    # the stream going) or on from a new start (2), with a lease.
    if b.len < 3 or b[0] > 2: return nak(sq, SE_FRAME)
    if b[0] == 0: self.mirror.stop()
    else: self.mirror.start(port, int(get_num(b, 1, 2)), now, over = b[0] == 2)
    ack(sq, 0)
  of CMD_PAGE:
    # The editor's page tab: the pedal goes to that page (NAK 8: no such page,
    # or the rig has one page). Not a touch: the rig's "touched" steps don't run.
    if b.len < 2: return nak(sq, SE_FRAME)
    let k = int(get_num(b, 0, 2))
    if not self.go_page(k): return nak(sq, SE_TARGET)
    ack(sq, k)
  of CMD_DO:
    # The editor's Play: a click on a group applies it, on gear flips it, as
    # a step would (NAK 8: the program has no such group or on/off memory).
    # Not a touch either.
    if b.len < 2 or b.len > 1 + DO_ID_MAX or b[0] > DO_TOGGLE: return nak(sq, SE_FRAME)
    var id = new_string(b.len - 1)
    for k in 1 ..< b.len: id[k - 1] = char(b[k])
    let done = self.rules_on and (if b[0] == DO_APPLY: self.rules.rt.apply_group(id)
                                  else: self.rules.rt.toggle_memory(id))
    if not done: return nak(sq, SE_TARGET)
    ack(sq, 0)
  of CMD_RIGS:
    self.rig_list(sq, b)
  of CMD_CONTROLLERS:
    self.controller_list(sq)
  of CMD_CALIBRATE:
    # An editor calibrating a jack (protocol 18): while on, the stream says its
    # reading and its lowest and highest since (EVENT 15); SETTINGS 11.. keep them.
    if b.len < 2 or b[1] > 1: return nak(sq, SE_FRAME)
    let j = int(b[0])
    if j >= min(self.engine.config.expression.len, MAX_PEDALS): return nak(sq, SE_TARGET)
    if b[1] == 1:
      let raw = self.hal.read_adc(j)
      (self.cal_jack, self.cal_lo, self.cal_hi) = (j, raw, raw)
    elif self.cal_jack == j: self.cal_jack = -1
    ack(sq, 0)
  of CMD_ROOM:
    # The saved rigs moved up from below `below`, a few at a time; then the
    # floor's raised there (SYSEX-DFU.md, "Growing the slots").
    when HAS_DFU and not defined(esp32):
      if b.len < 5 or self.store.size == 0 or not self.hal.can_update: return nak(sq, SE_TARGET)
      let below = get_num(b, 0, 5)
      let (st, left) = make_room(self.hal, self.store, below)
      if st == RS_DONE: discard raise_floor(below)
      self.rescan()
      case st
      of RS_DONE, RS_MORE: ack(sq, left)
      of RS_NO_ROOM: nak(sq, SE_ROOM, max(left, 0))
      of RS_FAILED: nak(sq, SE_STORE, left)
    else:
      nak(sq, SE_TARGET)
  of CMD_MIRROR_TEST:
    # Stream N bytes back, at the lowest priority (sysex/mirror_test). N = 0 stops one.
    if b.len < 8: return nak(sq, SE_FRAME)
    self.mirror_test.start(int(get_num(b, 0, 5)), int(get_num(b, 5, 2)), int(b[7]), port, now)
    ack(sq, 0)
  else: @[]

proc confirm_firmware(self: var IoApp) =
  ## This firmware works: no longer on trial.
  when HAS_DFU:
    if not self.fw_trial: return
    self.fw_trial = false
    discard confirm(self.hal.running_slot)
    self.hal.watchdog_stop()
    when not defined(esp32): self.rescan()       # (the floor may be lower now: `receive.confirm`)

proc firmware_error(e: FwError): SysexError =
  when HAS_DFU:
    case e
    of RE_NONE: SE_NONE
    of RE_TOO_BIG, RE_OVERRUN: SE_SIZE
    of RE_WRONG_SLOT: SE_INVALID
    of RE_CRC: SE_CRC
    of RE_TRIAL, RE_VERIFY: SE_STORE
    of RE_STATE: SE_NO_SESSION
    of RE_ROOM: SE_ROOM
    of RE_BOOT: SE_BOOT
    of RE_LAYOUT: SE_LAYOUT
    of RE_STREAM: SE_INVALID
  else: SE_TARGET

proc firmware_step(self: var IoApp, o: RxOut): tuple[reply: seq[uint8], reboot: bool] =
  ## A firmware's BEGIN, DATA or COMMIT (target 6), or a saved rig's (5):
  ## written as it comes.
  if o.target == TARGET_SAVED_RIG:
    result.reply = self.rig_step(o)
    return
  when HAS_DFU:
    case o.action
    of RA_FW_BEGIN:
      let b = FwBegin(length: uint32(o.length), crc: o.crc, slot_size: o.fw_slot_size,
                      deflated: o.fw_deflated, raw_len: o.fw_raw_len, raw_crc: o.fw_raw_crc,
                      segment: o.fw_segment)
      let ok = self.fw_rx.rx_begin(b, self.hal.running_slot, self.boot_version)
      result.reply = self.sysex.fw_reply(o, if ok: SE_NONE else: firmware_error(self.fw_rx.err))
      if ok: self.rescan()                       # (the slots may reach higher now: the floor's above them)
    of RA_FW_DATA:
      let ok = self.fw_rx.rx_chunk(o.body)
      result.reply = self.sysex.fw_reply(o, if ok: SE_NONE else: firmware_error(self.fw_rx.err))
    of RA_FW_COMMIT:
      let ok = self.fw_rx.rx_finish() == RX_DONE
      result.reply = self.sysex.fw_reply(o, if ok: SE_NONE else: firmware_error(self.fw_rx.err))
      result.reboot = ok                         # into the new one, on trial
    else: discard
  else:
    result.reply = self.sysex.fw_reply(o, SE_TARGET)

proc slot_place(self: IoApp, slot: uint8): tuple[at, size: uint32] =
  ## Where the slot record has a slot (INFO; nothing: no slots here).
  when HAS_DFU and not defined(esp32):
    if self.hal.can_update:
      let m = meta_scan()
      let p = if m.is_some: m.get.place(slot) else: v1_places()[slot]
      return (p.at, p.size)

proc info_extra(self: var IoApp, port: MidiPort): InfoExtra =
  template sys: untyped = self.engine.config.system
  let (blob_len, blob_crc) = blob_size_crc(self.engine.config)   # (not made: INFO comes often)
  InfoExtra(config_len: blob_len, config_crc: blob_crc,
            unique_id: self.hal.unique_id, version: FIRMWARE_VERSION,
            program_format: FORMAT_VERSION,
            mode: (if self.remote.editing: MODE_EDITING else: MODE_PLAYING),
            subscribed: self.stream.on, locked: self.remote.show != SHOW_RELEASE,
            rig_edited: sys.rig_edited, busy: self.ui.busy, rules_broken: self.rules_broken,
            rig_fingerprint: self.rig_fp,
            rig_version: sys.rig_version, rig_id: sys.rig_id,
            build_id: self.hal.build_id, can_update: HAS_DFU and self.hal.can_update,
            layout: (if HAS_DFU and not defined(esp32): FLASH_LAYOUT else: 0'u8),
            saved_rigs: self.store.size > 0,
            trial: self.fw_trial, slot: self.hal.running_slot,
            # Another chip's firmware, or another board's (`-d:icap_board`): the editor carries only
            # the STD10's, so it connects with its build aside and never offers it its own.
            foreign: defined(esp32) or DEFAULT_BOARD.name != STD10.name,
            # Over USB a host blocked by a busy pedal waits at the USB level (TinyUSB
            # only re-arms its endpoint with room), so several frames may be on their
            # way; the radio has no such flow control: one at a time.
            window: (if port == PORT_USB: UPLOAD_WINDOW else: 1),
            boot_version: self.boot_version, floor: self.store.floor,
            rigs_lowest: (if self.store.size > 0: lowest_used(self.hal, self.store) else: 0'u32),
            b_at: self.slot_place(1).at, b_size: self.slot_place(1).size, a_size: self.slot_place(0).size)

proc resend_pads(self: var IoApp, only: set[Dialect]) =
  ## These controllers' pads' lights again (the controller's come back), unlogged:
  ## the pedal's MIDI log isn't filled with it. (A MiniLab's go as SysEx, `send_controllers`.)
  for m in self.rules.pad_lights(only): self.engine.pending.add engine.OutMsg(msg: m, ports: ports_of(MidiOutput.OUT_CONTROLLERS))

proc identity_reply(self: var IoApp, bytes: open_array[uint8], now: uint32): bool =
  ## An Identity Reply (F0 7E id 06 02 mfr ...): a controller's maker's (Akai,
  ## Arturia: CONTROLLERS.md) after none for a while is that controller newly
  ## there, so its lights (and a MiniLab's init) go again; anyone else's is let
  ## be. True: it was one (nothing else reads it).
  let d = reply_manufacturer(bytes)
  if d == -1: return false
  if d >= 0:
    let dl = dialect_of(d)
    let back = self.answered_at[dl] == 0 or now - self.answered_at[dl] > PAD_GONE_MS
    self.answered_at[dl] = max(now, 1'u32)
    # A MiniLab answering after none: its init again (`pads_tick`), unless one went since the
    # inquiry before this one (it answers the inquiry that went with it: it had it).
    if back and dl == DL_MINILAB3 and (self.lab_init_at == 0 or now - self.lab_init_at >= PAD_PING_MS):
      self.lab_init_due = true
    if back and self.rules_on and self.rules.has_controllers and dl in self.rules.dialects:
      self.resend_pads({dl})
  true

proc answering(self: IoApp, now: uint32): set[Dialect] =
  ## The dialects whose controller answered the Device Inquiry lately (an
  ## Identity Reply from its maker in the last PAD_GONE_MS).
  for d in Dialect:
    if self.answered_at[d] != 0 and now - self.answered_at[d] <= PAD_GONE_MS: result.incl d

proc controller_name(self: IoApp, d: Dialect): string =
  ## The rig's first controller of that maker, by the name the rig gives it.
  let prog = self.rules.rt.prog
  for k in 0 ..< prog.controller_count:
    if prog.controller_dialect(k) == ord(d): return prog.controller_name(k)
  "Controller"

proc controller_notes(self: var IoApp, now: uint32) =
  ## The hint's place says when a controller comes ("MiniLab 3 connected") or goes, and again
  ## every CTL_NAG_MS while one isn't answering (CONTROLLERS.md, "Finding the controller"). By
  ## maker, as the replies say (`answering`).
  let rig = self.rules.dialects
  let ans = self.answering(now) * rig
  let gained = ans - self.ctl_seen
  let lost = (self.ctl_seen - ans) * rig
  self.ctl_seen = ans
  template say(d: Dialect, words: string) =
    self.ctl_note = self.controller_name(d) & words
    self.ctl_note_until = now + CTL_NOTE_MS
  if gained != {}:
    for d in gained: (say(d, " connected"); break)
    if cast[int32](self.ctl_nag_at - (now + CTL_NOTE_MS)) < 0: self.ctl_nag_at = now + CTL_NAG_MS
  elif lost != {}:
    for d in lost: (say(d, " disconnected"); break)
    self.ctl_nag_at = now + CTL_NAG_MS
  elif rig - ans != {} and cast[int32](now - self.ctl_nag_at) >= 0:
    var missing: seq[Dialect]
    for d in rig - ans: missing.add d
    say(missing[self.ctl_nag_k mod missing.len], " disconnected")
    inc self.ctl_nag_k
    self.ctl_nag_at = now + CTL_NAG_MS
  if self.ctl_note.len > 0 and cast[int32](now - self.ctl_note_until) >= 0: self.ctl_note = ""

proc pads_state*(self: IoApp): int =
  ## The rig's controllers, as the screen shows them: 0 none, 1 not all
  ## answering (unknown: a host may pass no SysEx), 2 all answering.
  if not (self.rules_on and self.rules.has_controllers): 0
  elif self.rules.dialects <= self.answering(self.hal.ticks_ms): 2
  else: 1

proc controllers_state*(self: IoApp): int =
  ## ...and as the stream says it (EVENT 14, SYSEX.md): 0 none; else 1 plus a
  ## bit for each of the rig's dialects answering, 1 Akai's, 2 Arturia's (so
  ## an MPK answering is 2, as before there were others).
  if not (self.rules_on and self.rules.has_controllers): return 0
  result = 1
  for d in self.answering(self.hal.ticks_ms) * self.rules.dialects: result += 1 shl ord(d)

proc pads_tick(self: var IoApp, now: uint32) =
  ## While the rig plays a controller's pads or dials: a Device Inquiry every
  ## PAD_PING_MS (on USB's Controllers port: the controller is plugged into the
  ## computer, or into the pedal in gear mode); while one hasn't answered lately (a host
  ## that passes no SysEx, or the controller gone), its pads' lights again as
  ## each gear's `refresh` says, unlogged.
  if not (self.rules_on and self.rules.has_controllers):
    self.ctl_on = false
    self.ctl_note = ""
    return
  if not self.ctl_on:                    # (a rig with them: a first look before it says they're gone)
    self.ctl_on = true
    self.ctl_seen = {}
    self.ctl_nag_at = now + CTL_NAG_MS
  if cast[int32](now - self.pad_ping_at) >= 0:
    self.hal.midi_send(@DEVICE_INQUIRY, PORT_CTL)
    self.pad_ping_at = now + PAD_PING_MS
  self.rules.set_answering(self.answering(now))   # (while one answers, the replies say when)
  self.controller_notes(now)
  for m in self.rules.pads_due(int64(now)):
    self.engine.pending.add engine.OutMsg(msg: m, ports: ports_of(MidiOutput.OUT_CONTROLLERS))
  # A MiniLab's screen (CONTROLLERS.md): its init when it may be newly there, never on a
  # rig loaded (each brings its "Bank A" popup); its resting text the rig's name and page.
  if self.lab_init_due and self.rules.minilab_init(int64(now)):
    self.lab_init_due = false
    self.lab_init_at = max(now, 1'u32)
  if self.rules.lab_screen_on and (not self.rules.lab_rest_known or cast[int32](now - self.lab_rest_at) >= 0):
    let pg = self.page_now
    self.rules.set_lab_rest(self.engine.config.system.name, (if pg >= 0: self.page_label(pg) else: ""))
    self.lab_rest_at = now + LAB_REST_MS

proc send_controllers(self: var IoApp) =
  ## What goes to the controllers as SysEx (a MiniLab's pad colors, popups and
  ## init: CONTROLLERS.md), on USB's Controllers port (where they're plugged in:
  ## the computer, or the pedal in gear mode), unlogged.
  if not self.rules_on: return
  for m in self.rules.take_sysex(): self.hal.midi_send(m, PORT_CTL)

proc handle_sysex(self: var IoApp, now: uint32) =
  self.sysex.tick(int64(now))
  self.sysex.busy = self.ui.busy               # someone's in the menus: rig uploads wait
  if self.ui.busy and self.stream.on and self.rest_until != 0:
    self.await_rest()                          # (the rest of an upload is held off: still waiting)
  for sx in self.hal.sysex_poll():
    if self.identity_reply(sx.bytes, now): continue          # a controller there (pads)
    if is_minilab_message(sx.bytes): continue                # (the pedal's own to a MiniLab, heard back)
    if self.engine.tuner.sysex_in(sx.bytes, now): continue   # a tuner reading (TUNER.md)
    if self.usb_gear and sx.port == PORT_USB: continue   # the gear's own: no editor in gear mode
    var f: Frame
    if sx.port == PORT_CTL and not (decode(sx.bytes, f) and f.cmd == CMD_CONTROLLERS):
      continue                                 # (the Controllers port: nothing else of ours is answered there)
    if self.stream.on and sx.port == self.sub_port and decode(sx.bytes, f):
      self.sub_heard = now                     # the editor's still there
    if self.mirror.on and sx.port == self.mirror.port and decode(sx.bytes, f):
      self.mirror.heard = now
    let o = self.sysex.handle(sx.bytes, int64(now))
    var reply = o.reply
    var fw_reboot = false
    case o.action
    of RA_COMMIT: reply = self.sysex.finish(self.store_upload(o.target))
    of RA_CLEAR: reply = self.sysex.finish(self.clear_upload(o))
    of RA_INFO:
      reply = self.sysex.info(o.seq, self.info_extra(sx.port))
      self.confirm_firmware()                  # something talks to it: it works
    of RA_FW_BEGIN, RA_FW_DATA, RA_FW_COMMIT:
      (reply, fw_reboot) = self.firmware_step(o)
    of RA_READ:
      case o.target
      of TARGET_CONFIG:
        if o.offset == 0 or (self.read_cache.len == 0 and not self.read_flash):
          # The live config: read where it is when flash holds it (its source
          # can be most of 16 KB), else made (its changes not saved yet).
          self.read_cache = ""
          let (p, n) = self.hal.config_in_place()
          let (len, fnv) = blob_len_fnv(self.engine.config)
          self.read_flash = n == len and n > 0 and fnv1a(p.to_open_array(0, n - 1)) == fnv
          if not self.read_flash: self.read_cache = config_blob(self.engine.config)
        if self.read_flash:
          let (p, n) = self.hal.config_in_place()
          reply = read_reply(o.seq, cast[ptr UncheckedArray[uint8]](p).to_open_array(0, n - 1), o.offset)
          if o.offset >= n: self.read_flash = false
        else:
          reply = read_reply(o.seq, self.read_cache.bytes, o.offset)
          if o.offset >= self.read_cache.len: self.read_cache = ""   # read: give it back
      of TARGET_SAVED_RIG:
        reply = self.read_rig(o)
      of TARGET_BOARD:
        let text = board_to_json(self.hal.board)
        var bytes = new_seq[uint8](text.len)
        for i, c in text: bytes[i] = uint8(ord(c))
        reply = read_reply(o.seq, bytes, o.offset)
      else:
        let (data, n) = self.hal.rules_load()
        if n == 0: reply = read_reply(o.seq, [], o.offset)
        else: reply = read_reply(o.seq, data.to_open_array(0, n - 1), o.offset)
    of RA_CONNECT:
      reply = self.connect_command(o.cmd, o.seq, o.body, sx.port, now)
    else: discard
    self.sysex.remember(o, reply, int64(now))    # sent again (its answer lost): answered, not redone
    if reply.len > 0: self.hal.midi_send(reply, sx.port)
    if o.action == RA_REBOOT or fw_reboot: self.hal.reboot()
  if self.stream.on and self.sub_lease_ms > 0 and now - self.sub_heard > self.sub_lease_ms:
    self.unsubscribe()
  if self.mirror.on and self.mirror.lease_ms > 0 and now - self.mirror.heard > self.mirror.lease_ms:
    self.mirror.stop()

proc init*(self: var IoApp, board: Board, defaults: Config) =
  ## Bring up the hardware and the engine. The config is what's persisted in
  ## flash, over `defaults`; core1 starts from `engine.config`.
  self.hal = Hal.init(board)
  var cfg = defaults
  let (at, n) = self.hal.config_in_place()
  var blob = (if n > 0: "" else: self.hal.flash_load())
  if n > 0:
    discard load_config_in_place(at, n, cfg)   # (its source read in flash, where it is: no copy)
  elif blob.len > 0:
    take_config_blob(move blob, cfg)   # (its source is kept, not copied)
  # What USB connects to, for this power-on (USB-HOST.md): the setting, or a
  # switch held now, which sets it (saved below, so later power-ons keep it).
  # The switch's release is the hardware's, not a press: it was down already.
  let from_flash = cfg
  let held = self.hal.read_switches()
  let chosen = boot_usb_role(held)
  if chosen >= 0: cfg.system.usb_role = UsbRole(chosen)
  self.usb_gear = cfg.system.usb_role == UR_GEAR
  self.hal.usb_start(self.usb_gear)
  # Core0's log only holds entries until they're forwarded to core1 (every
  # pass), which keeps the full history.
  self.engine = Engine.init(cfg, board, log_capacity = LOG_FORWARD_CAP)
  # The rig's state as this pedal kept it (`live_store`), once its program's
  # made. Nothing's sent for it yet.
  self.rig_fp = rig_fingerprint(cfg)
  self.live = scan_live(self.hal)
  var kept: LiveState
  let have_kept = self.kept_live(self.rig_fp, kept)
  self.prev_switches = new_seq[bool](board.switch_count)
  self.ui = UiState(screen: SC_MAIN, led_one: -1)
  self.bl_last = -1          # force the first frame to apply the backlight
  self.saved_fp = from_flash.fingerprint   # mirrors flash: no save until something changes it
  if cfg != from_flash: self.cfg_save_at = self.hal.ticks_ms + 1   # (a switch held: kept)
  # The backlight stays off (the HAL inits it off) until core1 has drawn its
  # first frame, so boot never shows panel RAM garbage.
  self.hal.charge_enable(cfg.system.battery_charging)
  self.charge_last = (if cfg.system.battery_charging: 1 else: 0)
  self.engine.send_ready_ping()
  self.apply_radio()
  self.sysex.max_len[TARGET_RULES] = PROGRAM_MAX
  self.sysex.max_len[TARGET_CONFIG] = CONFIG_MAX
  self.sysex.firmware = FIRMWARE_NAME
  self.rescan()
  if self.store.size > 0: self.sysex.max_len[TARGET_SAVED_RIG] = STORED_MAX
  when HAS_DFU:
    if self.hal.can_update:
      self.sysex.max_len[TARGET_FIRMWARE] = (when defined(esp32): int(SLOT_LEN) else: int(SLOTS_END))
      self.fw_trial = on_trial(self.hal.running_slot)
      when not defined(esp32): self.boot_version = boot_version()
      self.fw_boot_ms = self.hal.ticks_ms
  self.prev_hw = new_seq[bool](board.switch_count)
  for i in 0 ..< min(held.len, board.switch_count):   # down already: its release plays nothing
    self.prev_switches[i] = held[i]
    self.prev_hw[i] = held[i]
  self.acted_sw = new_seq[bool](board.switch_count)
  self.drive_sw = new_seq[bool](board.switch_count)
  self.ctl_sw = new_seq[bool](board.switch_count)
  self.ctl_was = new_seq[bool](board.switch_count)
  self.drive_jack = new_seq[int](MAX_PEDALS)
  self.cal_jack = -1
  self.drive_jack_hw = new_seq[int](MAX_PEDALS)
  self.jack_editing = new_seq[bool](MAX_PEDALS)
  for j in self.drive_jack.mitems: j = -1
  send_remote(self.remote)   # nothing asked yet
  if chosen == ord(UR_COMPUTER): self.log_usb(UE_SET_COMPUTER)
  elif chosen == ord(UR_GEAR): self.log_usb(UE_SET_GEAR)
  if self.usb_gear: self.log_usb(UE_GEAR_MODE)
  self.load_rules()
  if have_kept: self.rules.restore(kept.kept)
  if self.rules_on:
    self.rules.power_on()   # the rig's start steps (the boot message's sent above)
    for (m, o) in self.rules.take_routed(): self.engine.send(m, MidiOutput(o))
  # Then the rig's state as it stands, sent (paced, `tick`): the gear ends up
  # where the pedal shows, whatever the start steps did.
  self.queue_resync()
  self.live_key = self.rig_fp
  self.live_seen = self.live_hash
  self.live_saved = self.live_seen
  self.live_known = true
  self.live_check_at = self.hal.ticks_ms + LIVE_CHECK_MS
  self.usb_was = self.hal.usb_ready      # (up already: the state above goes to it)
  self.lab_init_due = true               # (a MiniLab there: its init, once the rig plays one)

proc init*(_: type IoApp, board: Board, defaults: Config): IoApp =
  ## (The global's is built in place, `init(var IoApp)`: a IoApp is several
  ## KB, too big for a temporary on core0's 8 KB stack.)
  result.init(board, defaults)

proc forward(self: var IoApp, now: uint32, kind: InputKind, index = 0,
             down = false, delta = 0) =
  ## Queue an input for core1. Sent after the pass's MIDI is out, so the UI
  ## never sits on the switch -> MIDI path.
  self.inputs.add InputEvent(kind: kind, index: uint8(index), down: down,
                             delta: int16(delta), ticks_ms: now)

proc push_pixels(self: var IoApp) =
  ## Each switch's LED color onto its NeoPixels, with core1's preview on top.
  let off = Color(r: 0, g: 0, b: 0)
  let per = max(1, self.hal.board.leds.per_switch)
  let follow = self.rules_on and self.rules.follows_switches
  for i in 0 ..< self.engine.config.switches.len:
    # The switch's color at its own level (`own`), then the pedal's overall
    # brightness on top for the LEDs. An editor is streamed `own`, so its
    # drawing reads the same in any room, at brightness 0 too (SYSEX.md).
    # (Its look, RGB and brightness, then the LED's color from it.)
    let look =
      if self.ui.led_base != LB_ENGINE: -1
      elif self.rules.knob_editing: self.rules.edit_look(i, int64(self.engine.ticks_ms))
      else: self.rules.switch_look(i, int64(self.engine.ticks_ms), self.engine.tempo.beat)
        # (every switch's: an advanced one's with its program out of date is dark)
    var own =
      case self.ui.led_base
      of LB_ENGINE: led_of_look(look)
      of LB_OFF: off
      of LB_ALL: self.ui.led_all
      of LB_EACH: (if i < MAX_SWITCHES: self.ui.led_each[i] else: off)
    var col = if self.ui.led_base == LB_ENGINE: own.scale_brightness(self.engine.brightness) else: own
    if i == self.ui.led_one:
      col = self.ui.led_one_color
      own = col
    if follow:                    # pads the same as it show it (the menus' colors as they look)
      self.rules.follow_light(i, if look >= 0 and i != self.ui.led_one: look
                                 else: color_rgb(led_seen(own)))
    self.stream.set_led(i, (int32(own.r) shl 16) or (int32(own.g) shl 8) or int32(own.b))
    for p in 0 ..< per:
      self.hal.set_pixel(i * per + p, col)
  self.hal.show_pixels()

proc tell_tuner(self: var IoApp, now: uint32) =
  ## The tuner opened or closed (a switch, a step, the menus): every output is
  ## told (SYSEX.md, TUNER), so the app's tuner listens only while it's up.
  ## While it's up, pitch bends are read, and nothing heard a while is idle.
  template tu: untyped = self.engine.tuner
  if tu.open: tu.tick(now)
  if tu.open == self.tuner_said: return
  self.tuner_said = tu.open
  self.hal.bends = tu.open
  let frame = tuner_frame(tu.open)
  self.hal.midi_send(frame, PORT_USB)
  self.hal.midi_send(frame, PORT_AIR)     # (the radio and, on one wire with it, DIN)
  if not self.hal.board.din_shares_radio: self.hal.midi_send(frame, PORT_DIN)

proc flush_midi(self: var IoApp) =
  let shared = self.hal.board.din_shares_radio
  for outm in self.engine.pending:
    let bytes = outm.msg.to_bytes
    var route = 0'u8
    var ports = outm.ports
    if shared and PORT_DIN in ports: ports.incl PORT_AIR    # one wire: the radio's write carries DIN
    for port in ports:
      self.hal.midi_send(bytes, port)
      route = route or route_of(port)
    self.stream.add_midi(true, route, bytes)
  self.engine.pending.set_len(0)

proc forward_log(self: var IoApp) =
  ## Send core1 the log entries pushed since the last pass (all of them, unless
  ## more arrived than the ring holds: then the newest).
  template log: untyped = self.engine.log   # an alias: a `let` copies 12 KB
  let fresh = int(log.writes - self.sent_writes)
  if fresh <= 0: return
  for e in log.window_items(log.writes, min(fresh, log.len)):
    send_log e
  self.sent_writes = log.writes

proc knob_name(self: IoApp, channel, cc: int): string =
  if self.rules_loaded: self.rules.rt.knob_text(channel, cc) else: ""

proc standard_knob(self: IoApp, channel, cc: int): tuple[knob: bool, lo, hi: int] =
  ## A CC the standard encoder or a standard jack sends as a knob (not a jack
  ## used as a switch, nor a relative encoder's step), and its range.
  template cfg: untyped = self.engine.config
  for e in cfg.expression:
    if not e.advanced and e.channel == channel and int(e.cc) == cc:
      if e.mode != EXP_CONTINUOUS: return (false, 0, 127)
      result = (true, min(e.min, e.max), max(e.min, e.max))
  let en = cfg.encoder
  if not en.advanced and en.channel == channel and int(en.cc) == cc:
    if en.mode == ENC_RELATIVE: return (false, 0, 127)
    result = (true, min(en.min, en.max), max(en.min, en.max))

proc knobs_moved(self: var IoApp, eng_from, rules_from: int, now: uint32) =
  ## The CCs the encoder and expression pedals just sent: the last one's knob shows on
  ## the screen for VIEW_MS, as one a controller turns (FIRMWARE-CHANGES 91: they had
  ## a status line of their own, "Delay Mix 64"): a standard one's always ("CC 11"
  ## if the rig names it nothing), the editor's only if the rig names it.
  for k in rules_from ..< self.rules.rt.sent.len:
    let o = self.rules.rt.sent[k]
    if o.kind != MK_CC: continue
    let (std, lo, hi) = self.standard_knob(o.channel, o.number)
    var name = self.knob_name(o.channel, o.number)
    if name == "":
      if not std: continue
      name = "CC " & $o.number
    self.moved_param = if self.rules_loaded: self.rules.param_of(o.channel, o.number) else: -1
    (self.moved_name, self.moved_value) = (name, o.value)
    (self.moved_lo, self.moved_hi) = if std: (lo, hi) else: (0, 127)
    self.moved_until = now + uint32(VIEW_MS)
    self.turned_newer = false

proc jack_answer(self: var IoApp, eng_from, rules_from: int) =
  ## A jack a controller's dial is the same as just moved: the first knob it
  ## turned (its name and value), for the dial's popup (CONTROLLERS.md).
  var (name, value, channel, cc) = ("", 0, -1, -1)
  for k in rules_from ..< self.rules.rt.sent.len:
    let o = self.rules.rt.sent[k]
    if o.kind == MK_CC:
      name = self.knob_name(o.channel, o.number)
      if name == "": name = "CC " & $o.number
      (value, channel, cc) = (o.value, o.channel, o.number)
      break
  self.rules.jack_answer(name, value, channel, cc)

proc track_page(self: var IoApp, now: uint32) =
  ## A page change shows its name for a moment.
  let pg = self.page_now
  if pg != self.last_page:
    if self.last_page != -2 and pg >= 0:
      self.page_text = self.page_label(pg)
      self.page_until = now + PAGE_STATUS_MS
    self.last_page = pg

proc status_line*(self: var IoApp, now: uint32): tuple[text: string, transient: bool] =
  ## What the status says, most important first (FIRMWARE-CHANGES 18): a knob
  ## moving, a page change (only with Status "when it
  ## changes": with "always" the resting line has the new page at once), then
  ## at rest the page and the shown groups the rig is in. The page and the
  ## groups are apart by a newline, the groups by " / "; the screen puts them
  ## on one line or two (`render.status_lines`).
  if self.engine.config.system.status == SS_CHANGES and self.page_until != 0 and
     now < self.page_until: return (self.page_text, true)
  let pg = self.page_now
  let groups = if self.rules_on: self.rules.rt.shown_groups.join(" / ") else: ""
  if pg < 0: return (groups, false)
  result = (self.page_label(pg), false)
  if groups.len > 0: result.text.add "\n" & groups

proc publish_status(self: var IoApp): bool =
  ## Publish the status block if anything in it changed. True if it did.
  var s: Status
  template eng: untyped = self.engine   # an alias: a `let` copies the engine
  let nsw = min(eng.config.switches.len, MAX_SWITCHES)
  for i in 0 ..< nsw:
    # Every switch's light and label: the program's (the pedal's own section's
    # for a standard switch: `rules/standard`; a pad's color drawn in time, PADS.md).
    s.sw_on[i] = self.rules.rt.std_is_on(i)
    s.sw_rgb[i] = int32(self.rules.switch_rgb(i))
    self.rules.copy_label(i, s.sw_label[i])
  s.page = int8(max(0, self.rules.rt.std_page))
  if self.ui.screen in {SC_CONTROLS, SC_CALIBRATE}:
    # Raw pedal readings only matter to Controls' sweep detection and to Calibrate;
    # elsewhere their noise would republish the status every pass.
    for j in 0 ..< min(eng.config.expression.len, MAX_PEDALS):
      s.exp_raw[j] = int16(self.hal.read_adc(j))
    s.exp_raw_valid = true
  s.battery_pct = int16(eng.battery_pct)
  s.battery_present = eng.battery_present
  s.on_usb = eng.on_usb
  s.local_seq = eng.log.local_seq
  s.rules_on = self.rules_on
  s.rules_broken = self.rules_broken
  if self.rules_on:
    s.bridge_mask = self.rules.rt.prog.bridge_mask
    s.links = self.links
  s.beat = eng.tempo.beat
  s.tempo_bpm = int16(self.rules.tempo_bpm)
  s.clock_in = eng.tempo.running
  if self.rules_on and self.rules.knob_editing:
    template pl: untyped = self.rules
    s.edit_on = true
    for i in 0 ..< nsw:
      let (r, k) = pl.edit_role(i)
      s.edit_role[i] = int8(if r == KR_KNOB: 4 + k else: ord(r))
    let sel = pl.rt.edit_knob
    s.edit_sel = int8(sel)
    s.edit_held_rgb = int32(pl.held_rgb)
    for k in 0 ..< min(pl.rt.edit_count, EDIT_KNOBS_MAX):
      let info = pl.rt.edit_info(k)
      for c in 0 ..< min(info.short.len, EDIT_NAME_LEN - 1): s.edit_names[k][c] = info.short[c]
      s.edit_rgbs[k] = int32(pl.knob_color(k))
      if k == sel:
        for c in 0 ..< min(info.name.len, EDIT_NAME_LEN - 1): s.edit_name[c] = info.name[c]
        s.edit_value = int16(info.value); s.edit_lo = int16(info.lo); s.edit_hi = int16(info.hi)
        for c in 0 ..< min(info.gear.len, EDIT_NAME_LEN - 1): s.edit_gear[c] = info.gear[c]
  elif self.engine.config.system.status != SS_OFF:
    # A knob a controller just turned (CONTROLLERS.md), or the encoder or a jack moved
    # (`knobs_moved`): shown as editing shows it, without the switches' roles, for a
    # moment; nothing changes mode. Both at once: the newer.
    let now = eng.ticks_ms
    let turned = if self.rules_on: self.rules.viewing(int64(now)) else: -1
    let moved = self.moved_until != 0 and now < self.moved_until
    if self.rules_on and self.rules.view_due != self.turned_due:   # (turned after: `knobs_moved` comes first)
      (self.turned_due, self.turned_newer) = (self.rules.view_due, true)
    var info: EditKnob
    var rgb = -1
    if turned >= 0 and (self.turned_newer or not moved):
      (info, rgb) = (self.rules.view_info(turned), self.rules.view_rgb(turned))
    elif moved and self.moved_param >= 0 and self.rules_loaded:
      (info, rgb) = (self.rules.view_info(self.moved_param), self.rules.view_rgb(self.moved_param))
      info.value = self.moved_value
    elif moved:
      info = EditKnob(name: self.moved_name, value: self.moved_value, lo: self.moved_lo, hi: self.moved_hi)
      rgb = knob_rgb(0)
    if rgb >= 0:
      s.view_on = true
      s.edit_sel = 0
      s.edit_rgbs[0] = int32(rgb)
      for c in 0 ..< min(info.name.len, EDIT_NAME_LEN - 1): s.edit_name[c] = info.name[c]
      s.edit_value = int16(info.value); s.edit_lo = int16(info.lo); s.edit_hi = int16(info.hi)
      for c in 0 ..< min(info.gear.len, EDIT_NAME_LEN - 1): s.edit_gear[c] = info.gear[c]
  # A switch held toward knob editing: its ring, as the encoder's for setup
  # (hidden for HOLD_SHOW_DELAY so a tap never flashes it, then filling as the
  # hold comes).
  s.knob_hold_sw = -1
  s.knob_hold_look = -1
  if self.rules_on:
    let h = self.rules.edit_hold()
    let held_for = int64(self.engine.ticks_ms) - h.since
    if h.sw >= 0 and held_for >= HOLD_SHOW_DELAY:
      let span = max(1, self.rules.hold_ms - HOLD_SHOW_DELAY)
      s.knob_hold_sw = int8(h.sw)
      s.knob_hold_pct = int8(clamp((held_for - HOLD_SHOW_DELAY) * 100 div span, 0, 100))
      s.knob_hold_look = int32(h.look)
  s.usb_gear = self.usb_gear
  s.pads = int8(self.pads_state)
  s.gear_on = self.gear.attached
  s.gear_midi = self.gear.midi
  for k in 0 ..< min(self.gear.name.len, GEAR_NAME_LEN - 1): s.gear_name[k] = self.gear.name[k]
  for k in 0 ..< min(self.ctl_note.len, CTL_NOTE_LEN - 1): s.ctl_note[k] = self.ctl_note[k]
  s.keeps_rigs = self.store.size > 0
  s.saved_room = self.store.room_for(1)
  if not self.saved_as_known or self.saved_as_for != self.engine.config.system.name:
    self.saved_as_for = self.engine.config.system.name
    self.saved_as_known = true
    self.saved_as = -1
    for r in self.saved_list:
      if name_is(self.hal, r, self.saved_as_for): self.saved_as = int32(r.serial)
  s.saved_as = self.saved_as
  for k, r in self.saved_menu:
    s.saved_serial[k] = r.serial
    s.saved_name[k] = r.name
  s.saved_count = int8(self.saved_menu.len)
  s.saved_more = int16(min(self.saved_list.len - self.saved_menu.len, int(high(int16))))
  s.rig_note = self.rig_note
  s.rig_note_seq = self.rig_note_seq
  template tu: untyped = eng.tuner
  s.tuner_on = tu.open
  if tu.open:
    s.tuner_pc = int8(tu.pc)
    s.tuner_octave = int8(tu.octave)
    s.tuner_tenths = int16(tu.tenths)
  let (text, transient) = self.status_line(self.engine.ticks_ms)
  for k in 0 ..< min(text.len, STATUS_LEN - 1): s.status_text[k] = text[k]
  s.status_transient = transient
  if s != self.last_status:
    send_status s
    self.last_status = s
    return true

proc plays_home(self: IoApp): bool =
  ## Inputs act as on the home screen: it's up, or an editor has locked a
  ## screen while playing (SHOW in play mode: the encoder does what it's set
  ## to, the switches play). Editing, they're only reported.
  not self.remote.editing and self.remote.show != SHOW_LEARN and
    (self.ui.screen in {SC_MAIN, SC_TUNER} or self.remote.show != SHOW_RELEASE)

proc take_follows(self: var IoApp) =
  ## What the controllers' controls the same as the pedal's did (`Player.take_follows`):
  ## turns and jack positions at once, edges queued (`take_ctl`).
  for f in self.rules.take_follows():
    case f.kind
    of FK_SWITCH, FK_PUSH: self.ctl_queue.add f
    of FK_TURN: self.ctl_turn += f.value
    of FK_JACK:
      if f.index >= self.drive_jack.len: continue
      self.drive_jack[f.index] = f.value          # (-1: the jack's own again)
      self.drive_jack_hw[f.index] = self.hal.read_adc(f.index)

proc take_ctl(self: var IoApp) =
  ## The next footswitch or push edge a controller's control made (one a pass).
  if self.ctl_queue.len == 0: return
  let f = self.ctl_queue[0]
  self.ctl_queue.delete(0)
  if f.kind == FK_PUSH: self.ctl_push = f.value != 0
  elif f.index < self.ctl_sw.len: self.ctl_sw[f.index] = f.value != 0

proc take_drive(self: var IoApp, now: uint32): bool =
  ## The next input the editor sent (one a pass, so a press and its release
  ## never meet in one pass). True if it went straight to core1.
  if self.drive_queue.len == 0: return
  let d = self.drive_queue[0]
  self.drive_queue.delete(0)
  case uint8(d[0])
  of INPUT_SWITCH: self.drive_sw[d[1]] = d[2] != 0
  of INPUT_TURN: self.drive_turn += d[2] - TURN_BIAS
  of INPUT_PUSH: self.drive_push = d[2] != 0
  of INPUT_HOLD:                                  # core1's: what a hold does, at once
    self.forward(now, IN_ENC_HOLD)
    result = true
  else:
    self.drive_jack[d[1]] = clamp(d[2], 0, 127)
    self.drive_jack_hw[d[1]] = self.hal.read_adc(d[1])

const DRIVE_MOVED = 3 * JACK_FULL div 127
  ## The real pedal moved this far (the ADC's counts) since an editor or a controller
  ## set the jack: it's the pedal's again.

proc jack_position(self: var IoApp, j, raw: int): int =
  ## Jack j as its control reads it (through its calibration: `jack_input.nim`), or as the
  ## editor or a controller set it until the real pedal moves.
  if j < self.drive_jack.len and self.drive_jack[j] >= 0:
    if abs(raw - self.drive_jack_hw[j]) < DRIVE_MOVED: return self.drive_jack[j]
    self.drive_jack[j] = -1
  position_of(self.engine.config.expression[j], raw)

proc pump_clock*(self: var IoApp) =
  ## The MIDI clock out (the rig's Clock out): a tick sent the moment it's due, straight
  ## to its ports (not the log, the stream or the queue: nothing holds it up), on
  ## the beat the pads and lights go by. Called first in a pass, and last.
  let ports = self.engine.clock_ports
  self.clock_out.set_on(ports != {})
  if ports == {}: return
  let us = self.hal.ticks_us
  if self.clock_out.pump(self.engine.tempo, uint32(us div 1000), us):
    for p in ports: self.hal.midi_send(@[CLOCK_TICK], p)

proc clock_due_us*(self: var IoApp): int64 =
  ## When the next clock tick is due (µs on `ticks_us`; -1: none): the main loop wakes for it.
  if self.engine.clock_ports == {}: return -1
  let us = self.hal.ticks_us
  self.clock_out.due_us(self.engine.tempo, uint32(us div 1000), us)

proc sync_tempo(self: var IoApp, now: uint32) =
  ## The rig's tempo and the beat, each pass: a MIDI clock coming in has the tempo
  ## while it runs (the program's follows it; the last stays when it stops); else
  ## the beat goes at the program's (its steps', its taps', the menus'), starting
  ## on a tap. A tap, or Tempo set in the menus, pops the tempo up as a knob would.
  template c: untyped = self.engine.tempo
  self.rules.off_level = self.engine.config.system.off_level   # (a light with the tempo: dim between flashes)
  if self.engine.config.system.tempo != self.tempo_cfg:   # (the rig's tempo changed: the menus)
    self.tempo_cfg = self.engine.config.system.tempo
    self.rules.set_tempo_start(self.tempo_cfg)
  if c.running: self.rules.follow_tempo(true, c.followed_bpm(self.rules.tempo_bpm))
  elif self.rules.rt.following: self.rules.follow_tempo(false)
  c.set_bpm(self.rules.tempo_bpm, now)
  let tapped = self.rules.take_tapped()
  if tapped >= 0:
    c.tap_beat(uint32(tapped and 0xFFFF_FFFF))
    self.moved_param = -1                  # (the tempo: as a knob moved shows)
    (self.moved_name, self.moved_value) = ("Tempo", self.rules.tempo_bpm)
    (self.moved_lo, self.moved_hi) = (MIN_BPM, MAX_BPM)
    self.moved_until = now + uint32(VIEW_MS)
    self.turned_newer = false

proc tick*(self: var IoApp): bool {.noinline.} =
  ## One core0 pass. True if it sent core1 anything (so it should wake). Never
  ## inlined into the main loop: `sim/bench.mjs` counts the passes by its entry.
  self.pump_clock()                  # (first: a tick due as the pass starts goes now)
  self.hal.usb_task()
  let now = self.hal.ticks_ms
  if self.usb_gear: self.track_gear()
  if self.fw_trial:
    self.hal.watchdog_feed()
    if now - self.fw_boot_ms >= TRIAL_CONFIRM_MS: self.confirm_firmware()
  self.engine.ticks_ms = now
  self.engine.tempo.idle(now)
  var sent = false

  # Core1's side: the UI state, and a new config if one was sent.
  io_link_tick()
  discard take_ui_state(self.ui)
  var from_ui: Config
  if take_config(from_ui):
    # The menus changed it. The sync bookkeeping is core0's; a change to the
    # rig marks it edited (the pedal's own settings don't).
    from_ui.system.keep_sync_fields(self.engine.config.system)
    from_ui.restore_withheld(self.engine.config)
    let rig_changed = not same_rig(from_ui, self.engine.config)
    let settings_changed = not same_pedal_settings(from_ui.system, self.engine.config.system) or
                           not same_calibration(from_ui, self.engine.config)
    if rig_changed:
      from_ui.system.rig_edited = true
      self.flush_live()                         # (the rig it was: its state kept as its own)
      self.rig_fp = rig_fingerprint(from_ui)
    self.engine.config = move from_ui
    self.restandard()                          # (each control keeps its state where it sends the same)
    if rig_changed or settings_changed:
      self.stream.add_config(rig_changed, settings_changed, self.rig_fp)
    let sys = self.engine.config.system
    if sys.radio_on != self.radio_on or sys.radio_id != self.radio_id:
      self.radio_at = now + RADIO_APPLY_MS
    if self.engine.config.fingerprint != self.saved_fp:
      self.cfg_save_at = now + CONFIG_SAVE_MS   # (re)start the save debounce
    else:
      self.cfg_save_at = 0                      # back to what's in flash
    if adv_signature(self.engine.config) != self.adv_sig:
      self.check_rules()                        # a control was made standard
  if self.afresh:                               # Factory reset, New rig (CMD_AFRESH, the pass before):
    self.afresh = false                         # what was kept of the rig goes, even if it's the
    discard self.live.put(self.hal, self.rig_fp, KIND_DROP, [], self.wanted_keys)   # rig it was
    self.start_rig()
  var req: OutRequest
  while take_out_request(req):              # MIDI learn on the pedal: send it
    self.engine.send(req.msg, req.output)
  var cmd: CommandReq
  while take_command(cmd):
    case cmd.cmd
    of CMD_SAVE_RIG: self.note_rig(self.save_rig())
    of CMD_LOAD_RIG: self.note_rig(self.load_rig(int(cmd.arg)))
    of CMD_NEW_RIG: self.new_rig_here()
    of CMD_DELETE_RIG:
      if self.delete_rig(int(cmd.arg)): self.note_rig(RN_DELETED)
    of CMD_RESTART:
      if self.restart_at == 0: self.restart_at = max(1'u32, now + RESTART_DELAY_MS)
    of CMD_END_EDIT:
      if self.rules.knob_editing: self.rules.end_edit()
    of CMD_GO_PAGE: discard self.go_page(int(cmd.arg))
    of CMD_TUNER: self.engine.tuner.set_open(cmd.arg != 0)
    of CMD_AFRESH: self.afresh = true           # (next pass: core1's config may land after this)
    of CMD_TEMPO: self.rules.set_tempo(int(cmd.arg))   # (the rig's too: its config on the way)
    of CMD_ENCODER_PUSH:
      if self.remote.editing: discard            # (core1 sent it before it knew)
      elif self.plays_home or not self.rules_owns_encoder: self.rules.encoder_click()
  # The pedal itself, for the rig's steps: its power, battery and brightness.
  # A change to its own brightness (the encoder, setup, an editor) ends a
  # brightness a step set; without a program running, nothing holds one.
  if self.engine.config.system.brightness != self.bright_own or not self.rules_on:
    self.bright_own = self.engine.config.system.brightness
    self.engine.brightness_override = -1
  self.rules.set_pedal((if self.engine.battery_present: self.engine.battery_pct else: 100),
                       self.engine.battery_present, self.engine.brightness, self.engine.tuner.open)
  self.rules.power_changed(self.engine.on_power)   # its steps, if it changed
  self.rules.tick(int64(now))                      # held-back presses, holds, timers

  # Hardware-probe screen: dump the board report once on entry; inputs are
  # echoed below until the user leaves.
  let probing = self.ui.screen == SC_PROBE
  if probing and not self.probe_sent:
    self.hal.serial_write(probe_report(self.hal.board))
  self.probe_sent = probing

  # Switches, the hardware's and the editor's: MIDI on the main screen when
  # playing (a release goes wherever its press went); every edge also goes to
  # core1 and the stream.
  if self.take_drive(now): sent = true
  self.take_ctl()
  # Editing knobs belongs to the home screen: setup (or the editor's editing
  # mode) ends it, so it doesn't run on unseen.
  if self.rules.knob_editing and not self.plays_home:
    self.rules.end_edit()
  let hw = self.hal.read_switches()
  for i in 0 ..< min(hw.len, self.prev_switches.len):
    let down = hw[i] or self.drive_sw[i] or self.ctl_sw[i]
    if down != self.prev_switches[i]:
      let act = if down: self.plays_home else: self.acted_sw[i]
      self.acted_sw[i] = down and act
      if act:
        # (editing knobs, any switch is the editing's; else the program's: the
        # editor's control, or the pedal's own)
        self.rules.switch_edge(i, down, int64(now))
      elif probing:
        self.hal.serial_write("probe SW" & $(i + 1) &
          (if down: " DOWN\n" else: " up\n"))
      self.forward(now, IN_SWITCH, index = i, down = down)
      self.stream.add_switch(i, down, driven = hw[i] == self.prev_hw[i] and self.ctl_sw[i] == self.ctl_was[i])
      sent = true
      self.prev_switches[i] = down
    self.prev_hw[i] = hw[i]
    self.ctl_was[i] = self.ctl_sw[i]

  # Encoder: on the main screen with "Encoder: MIDI" a turn is a control; core1
  # gets every turn and button edge regardless (its push control fires on a
  # click, which only core1 can tell from a hold).
  let eng_sent = self.engine.pending.len       # what the knobs send from here is a knob moving
  let rules_sent = self.rules.rt.sent.len
  let enc = self.hal.read_encoder()
  let turned = enc.delta + self.drive_turn + self.ctl_turn
  self.drive_turn = 0
  self.ctl_turn = 0
  if turned != 0:
    let editing = self.rules.rt.editing >= 0
    let use = self.engine.config.system.encoder_use
    let home = self.plays_home
    if home and (editing or use == EU_MIDI):
      self.rules.encoder_rotate(turned)
    elif home and use == EU_PAGE and self.engine.config.encoder.advanced:
      # The program's encoder steps its pages (its `rotate`, a page each): a detent
      # a page, stopping at the ends, as a standard one (FIRMWARE-CHANGES 108).
      for _ in 1 .. abs(turned): self.rules.encoder_rotate(if turned > 0: 1 else: -1)
    elif home and use == EU_PAGE and not self.engine.config.encoder.advanced and
         self.engine.config.paged_rig:
      self.rules.touched()
      for _ in 1 .. abs(turned): discard self.rules.rt.std_step_page(turned, wrap = false)
      self.sync_pages()
    elif home and use == EU_PAGE and self.rules_on and
         not self.engine.config.encoder.advanced:
      self.rules.touched()
      for _ in 1 .. abs(turned): discard self.rules.rt.step_page(turned)
    elif probing:
      self.hal.serial_write("probe ENC " &
        (if turned > 0: "+" else: "") & $turned & "\n")
    self.forward(now, IN_ENC_TURN, delta = turned)
    self.stream.add_turn(turned, driven = enc.delta == 0)
    sent = true
  let pushed = enc.pushed or self.drive_push or self.ctl_push
  if pushed != self.enc_prev_pushed:
    self.forward(now, if pushed: IN_ENC_DOWN else: IN_ENC_UP)
    self.stream.add_push(pushed, driven = enc.pushed == self.prev_hw_push and self.ctl_push == self.ctl_push_was)
    sent = true
    self.enc_prev_pushed = pushed
  self.prev_hw_push = enc.pushed
  self.ctl_push_was = self.ctl_push

  # Expression pedals -> engine (editing, or Setup up: only reported).
  let (jack_eng, jack_rules) = (self.engine.pending.len, self.rules.rt.sent.len)
  for j in 0 ..< self.engine.config.expression.len:
    let raw = self.hal.read_adc(j)
    if j == self.cal_jack:                       # an editor calibrating it: its lowest and highest
      self.cal_lo = min(self.cal_lo, raw)
      self.cal_hi = max(self.cal_hi, raw)
      self.stream.set_cal(j, raw, self.cal_lo, self.cal_hi)
    let own = self.jack_position(j, raw)
    let driven = j < self.drive_jack.len and self.drive_jack[j] >= 0
    self.stream.set_jack(j, if driven: own else: reading_position(raw))   # (as read: before calibration)
    self.rules.jack_is(j, own)
    if self.remote.editing: continue
    let advanced = self.engine.config.expression[j].advanced
    # Editing a switch's knobs: a continuous pedal moves the selected knob, and
    # its own job waits; after, the job picks up from where the pedal is then.
    let continuous = if advanced: self.rules_on and self.rules.pedal_continuous(j)
                     else: self.engine.config.expression[j].mode == EXP_CONTINUOUS
    if continuous and self.rules.knob_editing:
      self.jack_editing[j] = true
      self.rules.edit_pedal(j, own, int64(now))
      continue
    if not self.plays_home or j == self.cal_jack:
      # Setup up (quiet, as the switches are), or an editor calibrating it: after, it
      # picks up from where it is
      self.jack_editing[j] = true
      continue
    if self.jack_editing[j]:
      self.jack_editing[j] = false
      self.rules.pedal_rest(j, own)
    self.rules.expression_input(j, own)
  self.knobs_moved(eng_sent, rules_sent, now)
  if self.rules.jack_waiting: self.jack_answer(jack_eng, jack_rules)

  # Incoming MIDI -> feedback. (The tuner, while it's up, reads notes and pitch
  # bends: TUNER.md. The HAL queues bends only then.)
  for m in self.hal.midi_poll():
    if m.realtime != 0:                 # the clock: the beat, the rig's tempo; thru
      self.engine.on_realtime(m.realtime, now, m.port, self.usb_gear)
      continue
    if m.bend:
      if self.engine.tuner.open:
        self.engine.tuner.pitch_bend(m.msg.channel, int(m.msg.data1) or (int(m.msg.data2) shl 7), now)
      continue
    if self.engine.tuner.open:
      if m.msg.kind == MIDI_NOTE_ON and m.msg.data2 > 0:
        self.engine.tuner.note_on(m.msg.channel, int(m.msg.data1), now)
      elif m.msg.kind in {MIDI_NOTE_ON, MIDI_NOTE_OFF}:          # (a note on at velocity 0 is an off)
        self.engine.tuner.note_off(m.msg.channel, int(m.msg.data1), now)
    var heard = route_of(m.port)
    if m.port == PORT_AIR and self.hal.board.din_shares_radio: heard = heard or ROUTE_DIN   # (one wire: either)
    self.stream.add_midi(false, heard, m.msg.to_bytes)
    self.engine.on_midi_in(m.msg, m.port, self.usb_gear)   # (log, thru)
    self.rules.midi_in(m.msg, int64(now))
  self.take_follows()
  self.handle_sysex(now)

  self.sync_pages()
  # The standard switches' state to the editor's steps that follow one (they
  # run on a change), then what the program sent (both sections', in order).
  discard self.rules.take_switch_sets()      # (to a switch the pedal's section hasn't: none)
  self.rules.sync_bridge()
  for (m, o) in self.rules.take_routed(): self.engine.send(m, MidiOutput(o))
  let b = self.rules.take_brightness()
  if b >= 0: self.engine.brightness_override = b
  let t = self.rules.take_tuner()
  if t >= 0: self.engine.tuner.set_open(t != 0)
  self.sync_tempo(now)
  self.tell_tuner(now)
  if self.resync_at != 0 and cast[int32](now - self.resync_at) >= 0:
    # An upload's state, once it's all in (or its other half's not coming).
    if self.rest_until != 0 and not self.rules_on and not self.rules_broken: self.resync_at = now + 50
    else: self.queue_resync()
  # USB come up after power-on (on its battery, the cable plugged in later; a
  # gear-mode device plugged in): the rig's state, as at power-on.
  let usb = self.hal.usb_ready
  if usb and not self.usb_was:
    self.queue_resync()
    self.lab_init_due = true
  self.usb_was = usb
  self.pads_tick(now)
  self.send_controllers()
  self.pace_resync(now)
  self.pump_clock()                  # (before what's queued: a tick's due on time)
  self.flush_midi()
  for ev in self.inputs: send_input ev
  self.inputs.set_len(0)
  self.push_pixels()

  # Battery charge-enable follows the setting (except mid presence-probe, which
  # holds it low for the measurement and restores it itself).
  if self.batt_phase == 0:
    let ch = (if self.engine.config.system.battery_charging: 1 else: 0)
    if ch != self.charge_last:
      self.hal.charge_enable(ch == 1)
      self.charge_last = ch
  if self.sense_at == 0 or now >= self.sense_at:
    self.engine.battery_pct = self.hal.read_battery_pct()
    self.engine.on_usb = self.hal.usb_powered()
    self.sense_at = now + SENSE_MS
  when defined(pico) or defined(sim_host):
    # Battery-presence probe by decay slope, non-blocking: drop charge-enable,
    # read the sense node early and late; an empty socket's cap bleeds, a real
    # pack holds flat (see hal_pico). Spread across passes, never a busy wait.
    case self.batt_phase
    of 0:
      if self.batt_probe_at == 0:
        # Defer the first probe until the charger has topped the input cap: a
        # cold cap can't show the bleed and would read a false "present".
        self.batt_probe_at = now + BATT_FIRST_PROBE_MS
      elif now >= self.batt_probe_at:
        self.hal.charge_enable(false)
        self.batt_phase = 1
        self.batt_early_at = now + BATT_EARLY_MS
        self.batt_late_at = now + BATT_LATE_MS
    of 1:
      if now >= self.batt_early_at:
        self.batt_v_early = self.hal.read_battery_mv()
        self.batt_phase = 2
    else:
      if now >= self.batt_late_at:
        let v_late = self.hal.read_battery_mv()
        self.engine.battery_present = battery_present_slope(self.batt_v_early, v_late)
        self.batt_phase = 0
        let want = self.engine.config.system.battery_charging
        self.hal.charge_enable(want)
        self.charge_last = (if want: 1 else: 0)
        self.batt_probe_at = now + BATT_PROBE_MS
  self.hal.usb_task()

  self.track_page(now)
  if self.stream.on:
    self.stream.set_page(self.page_now)
    # (the editor's program's memories: the pedal's own are its records', which the
    # editor has as the switches' lights and the config)
    let na = min(self.rules.rt.prog.hdr(H_STATES), self.rules.rt.state_values.len)
    self.stream.set_states(self.rules.rt.state_values.to_open_array(0, na - 1))
    if self.rules.knob_editing:
      self.stream.set_knob_edit(self.rules.edit_sw, self.rules.rt.edit_knob)
    else: self.stream.set_knob_edit(-1, -1)
    self.stream.set_backlight(display_backlight(self.engine.brightness))
    # (Editing knobs, a hold backs out of that: the editor's button shows back.)
    self.stream.set_home(self.ui.screen == SC_MAIN and not self.rules.knob_editing)
    self.stream.set_pads(self.controllers_state)
    let ev = self.stream.take(now)
    if ev.len > 0: self.hal.midi_send(ev, self.sub_port)
  if self.mirror_test.on: self.mirror_test.pump(self.hal, now)   # (last: only what fits)
  self.mirror.pump(self.hal, now)                                # (the same)
  let before = self.sent_writes
  self.forward_log()
  if self.sent_writes != before: sent = true
  if self.publish_status(): sent = true
  io_link_tick()

  # Debounced config save. The write stalls USB ~40 ms, so it waits until the
  # edits settle. (A config from core1 starts the debounce; core0 changes the
  # config itself only for a switch held at power-on, USB's role.) "Restart
  # now" saves at once, then restarts.
  if self.radio_at != 0 and now >= self.radio_at:
    self.radio_at = 0
    self.apply_radio()
  if self.cfg_save_at != 0 and now >= self.cfg_save_at or
     self.restart_at != 0 and now >= self.restart_at and self.engine.config.fingerprint != self.saved_fp:
    self.save_config()
    self.cfg_save_at = 0
  # The rig's state: saved a while after it last changed (`live_store`).
  if cast[int32](now - self.live_check_at) >= 0:
    self.live_check_at = now + LIVE_CHECK_MS
    if self.rig_fp != self.live_key:
      # Another rig (edited, uploaded): the state in RAM is its now.
      self.live_key = self.rig_fp
      self.live_known = false
      if self.live_save_at == 0:
        self.live_since = now
        self.live_save_at = max(1'u32, now + LIVE_SAVE_MS)
    let h = self.live_hash
    if h != self.live_seen:
      self.live_seen = h
      if self.live_save_at == 0: self.live_since = now
      self.live_save_at = max(1'u32, now + LIVE_SAVE_MS)
    if self.live_save_at != 0 and (cast[int32](now - self.live_save_at) >= 0 or
                                   now - self.live_since >= LIVE_SAVE_MAX_MS):
      self.save_live()
  if self.restart_at != 0 and now >= self.restart_at:
    self.restart_at = 0
    if self.live_save_at != 0: self.save_live()   # (what's not saved yet, before it goes)
    self.hal.reboot()                            # (a new USB role takes effect)
  sent

proc apply_backlight*(self: var IoApp) =
  ## Call once core1 has drawn a frame: the backlight follows brightness (the
  ## screen dimming, and going dark below the cut, is the feedback).
  let bl = display_backlight(self.engine.brightness)
  if bl != self.bl_last:
    self.hal.backlight_set(bl)
    self.bl_last = bl
