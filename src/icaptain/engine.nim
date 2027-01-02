## The engine: the live `Config`, MIDI out (`pending`, which the HAL flushes),
## the log and thru, the tuner, the pads' clock, the battery and the brightness.
## Every control (the config's records and the editor's) runs in the program
## (`rules/standard.nim`, `rules/player.nim`), not here (FIRMWARE-CHANGES 100).
## On core1 it's the screens' view: `sw` and `page` as core0's status says.


import ./[core, pad, tuner]
import ./models/[config, controls, palette, midi, board]

export pad, tuner

type
  SwitchRuntime* = object
    ## Core1's view of a switch, from core0's status: the program's.
    is_on*: bool
    rgb*: int        ## its color, a look (`pack_look`; -1: none)
    label*: string   ## its label, when the program names it

  OutMsg* = object
    msg*: MidiMsg
    ports*: set[MidiPort]

  Engine* = object
    config*: Config
    board*: Board
    sw*: seq[SwitchRuntime]
    pending*: seq[OutMsg]   ## drained by the HAL each loop
    log*: EventLog
    ticks_ms*: uint32       ## set by the caller from the HAL clock
    battery_pct*: int       ## last battery reading, set by the app from the HAL
    battery_present*: bool   ## a pack is installed (vs USB-only), set by the app
    on_usb*: bool            ## connected to USB power (charging possible), from HAL
    brightness_override*: int  ## a rig's step set the brightness to this, for now
                               ## (-1: none): never saved, gone when the pedal's own
                               ## brightness changes or the rig is replaced
    tempo*: TempoClock     ## the beat pads pulse and blink to (core1's copy: only its `beat`)
    page*: int               ## the page the pedal is on (core1's: core0's status says)
    tuner*: Tuner            ## the tuner (TUNER.md): up or not, and what it shows

const ALL_OUT = {PORT_USB, PORT_AIR} ## SPEC §5: USB + air merged both ways

proc init*(_: typedesc[Engine], config: Config, board: Board,
           log_capacity = EVENT_LOG_CAP): Engine =
  result.config = config
  result.board = board
  result.log.init(log_capacity)
  result.battery_pct = 100
  result.brightness_override = -1
  result.tempo = TempoClock.init
  result.tuner = Tuner.init
  # Start "absent" (gray) until the first presence probe decides — a cold boot
  # with no pack should not flash the charging bolt for the first ~8 s.
  result.battery_present = false
  result.sw = new_seq[SwitchRuntime](config.switches.len)
  for x in result.sw.mitems: x.rgb = -1

proc rec*(self: Engine, i: int): lent Switch =
  ## Switch i's record on the page the pedal's on.
  self.config.on_page(self.page, i)

# --- helpers ---------------------------------------------------------------

proc log_out(self: var Engine, m: MidiMsg) =
  ## Log outgoing MIDI if "Log MIDI" includes it; either way it counts as
  ## something the player did (snaps a scrolled-back log to the bottom).
  if self.config.system.log_midi in {LM_OUT, LM_BOTH}:
    self.log.push(EV_MIDI_OUT, m, self.ticks_ms)
  else:
    self.log.mark_local()

proc emit(self: var Engine, m: MidiMsg, ports = ALL_OUT) =
  self.pending.add OutMsg(msg: m, ports: ports)
  self.log_out(m)

proc ports_of*(o: MidiOutput): set[MidiPort] =
  case o
  of OUT_BOTH: ALL_OUT
  of OUT_USB: {PORT_USB}
  of OUT_DIN: {PORT_AIR, PORT_DIN}
  of OUT_CONTROLLERS: ALL_OUT - {PORT_USB} + {PORT_CTL}

proc send*(self: var Engine, m: MidiMsg, output = OUT_BOTH) =
  ## Send (and log) a message: the program's, MIDI learn's or an editor's
  ## (`output`: where it goes; a rig's everywhere, gear having no `output` since
  ## FIRMWARE-CHANGES 42).
  self.emit(m, ports_of(output))

# --- incoming MIDI ------------------------------------------------------------

proc runs_rules*(self: Engine, i: int): bool =
  ## Core1's view: switch i's color and label are as core0's status says, the
  ## program's. Every switch's are, since every control runs in the program
  ## (FIRMWARE-CHANGES 100): its color is -1 only till the first status, when its
  ## record's label is drawn (a pad's color, below -1, on an advanced switch: PADS.md).
  i in 0 ..< self.sw.len and (self.sw[i].rgb >= 0 or
    (self.sw[i].rgb < -1 and i < self.config.switches.len and self.config.switches[i].advanced))

proc clock_ports*(self: Engine): set[MidiPort] =
  ## Where the pedal sends MIDI clock at the rig's tempo (the rig's Clock out: none by
  ## default). DIN on a board where it's the radio's wire (the STD10) is both.
  let s = self.config.system
  if s.clock_usb: result.incl PORT_USB
  if s.clock_din:
    result.incl PORT_DIN
    if self.board.din_shares_radio: result.incl PORT_AIR
  if s.clock_air:
    result.incl PORT_AIR
    if self.board.din_shares_radio: result.incl PORT_DIN

proc on_realtime*(self: var Engine, b: uint8, now: uint32, port = PORT_USB, usb_gear = false) =
  ## A MIDI real-time byte heard: the beat follows the clock (the rig's tempo: one
  ## master), and it's passed thru as the thru settings say, but for the clock
  ## itself on a port the pedal sends its own on (it sends it at the tempo
  ## followed: never both). Start, Stop and Continue pass, so what's downstream
  ## starts and stops with the master.
  self.tempo.realtime(b, now)
  if port == PORT_CTL: return         # (a controller's: never passed thru)
  var ports: set[MidiPort]
  if self.config.system.thru_usb and port == PORT_USB and not usb_gear: ports.incl PORT_USB
  if self.config.system.thru_din:
    if port == PORT_USB: ports = ports + ports_of(OUT_DIN)
    else: ports.incl PORT_USB
  if b == CLOCK_TICK: ports = ports - self.clock_ports
  if ports != {}: self.pending.add OutMsg(msg: realtime_msg(b), ports: ports)   # (not logged: a thru)

proc on_midi_in*(self: var Engine, m: MidiMsg, port = PORT_USB, usb_gear = false) =
  ## Incoming MIDI: logged (if "Log MIDI" says), and passed thru. What it means
  ## to the controls is the program's (`Player.midi_in`). `usb_gear`: USB is a
  ## device's host (USB-HOST.md), so USB thru would send the device its own
  ## MIDI back (a loop, with one that echoes): no thru.
  if self.config.system.log_midi in {LM_IN, LM_BOTH}:
    self.log.push(EV_MIDI_IN, m, self.ticks_ms)
  if port == PORT_CTL: return         # (a controller's, on USB's Controllers port: never passed thru)
  if self.config.system.thru_usb and port == PORT_USB and not usb_gear:
    # Echo only: not logged and not a player action (it mustn't snap the log).
    self.pending.add OutMsg(msg: m, ports: {PORT_USB})
  if self.config.system.thru_din:
    # DIN <-> USB (SPEC §5): DIN is the jack and the Mate over the radio, so
    # what's heard on either goes to USB, and USB's goes to both. In gear mode
    # too: a DIN rig and a USB device, bridged.
    if port == PORT_USB: self.pending.add OutMsg(msg: m, ports: ports_of(OUT_DIN))
    else: self.pending.add OutMsg(msg: m, ports: {PORT_USB})

# --- misc ------------------------------------------------------------------

proc brightness*(self: Engine): int =
  ## The brightness the pedal shows: a rig step's for now, else its own setting.
  if self.brightness_override >= 0: self.brightness_override else: self.config.system.brightness

proc on_power*(self: Engine): bool =
  ## On USB power, or with no battery to be on.
  self.on_usb or not self.battery_present

proc send_ready_ping*(self: var Engine) =
  ## Emit the configured boot message(s) once at startup (SPEC §10). The base
  ## config sends none; Clovis defaults to the CC119 ch16 Loopy resync ping.
  self.log.push(EV_READY, ticks_ms = self.ticks_ms)  # always first
  for m in self.config.system.boot_message:
    self.emit(m)

# --- what a standard switch sends --------------------------------------------

proc hash_ints(xs: open_array[int]): uint32 =
  result = 2166136261'u32
  for x in xs:
    for k in 0 .. 3:
      result = (result xor ((uint32(cast[uint32](int32(x))) shr (8 * k)) and 0xFF)) * 16777619'u32

proc switch_sig*(s: Switch): uint32 =
  ## What a standard switch sends, hashed: its kept state (its memory's id,
  ## `rules/standard.nim`) goes back only onto a switch sending the same.
  hash_ints([ord(s.advanced), ord(s.send_mode), s.channel, int(s.cc), ord(s.cc_enabled),
             int(s.on_value), int(s.off_value), s.pad.linear, ord(s.paged)])

proc send_to*(self: var Engine, m: MidiMsg, ports: set[MidiPort]) =
  ## Send (and log) a message to these ports (the resync's, paced by core0).
  self.emit(m, ports)
