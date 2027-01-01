## The persisted configuration model (SPEC §3, §6) and its defaults.
##
## `Config` is the whole user configuration: system settings, every control,
## and the palette. It is the in-RAM form of `system.json` + `controls.json` +
## `palette.json` (serialization lives in `config_io.nim`). Runtime state
## (switch on/off, LED color, live encoder value, de-chunk latches) is NOT here
## — that belongs to the engine, so config stays a clean, serializable snapshot.

import ./controls, ./palette, ./midi
from ../tempo import DEFAULT_BPM, MIN_BPM, MAX_BPM
export DEFAULT_BPM, MIN_BPM, MAX_BPM

type
  SharedText* = ref object
    ## Text that's set once and then only read, shared by every copy of the
    ## object holding it (a `Config` is copied for the engine, the saved copy,
    ## the UI...; a string would be copied each time, and the heap is small).
    ## It's in RAM (`s`) or, once flash holds it, read there in place (`at`):
    ## the advanced source is most of a big rig's config, and core0 needs it
    ## only to save the rig or send it back.
    s: string        ## the text, while it's in RAM
    when not defined(js):
      at: ptr UncheckedArray[char]  ## ...or where it is in flash (XIP; `s` is "")
    n: int           ## its length, in flash
    withheld: bool   ## a stand-in: the text stays on the other core (`withhold`)

  EncoderUse* = enum
    ## What turning the encoder does on the main screen ("Encoder scroll").
    EU_BRIGHTNESS  ## screen/LED brightness
    EU_LOG         ## scroll back through the event log (default)
    EU_MIDI        ## send the encoder's MIDI CC
    EU_PAGE        ## step through the rig's pages

  StatusShow* = enum
    ## When the home screen shows the status (Rig: "Status").
    SS_ALWAYS      ## at rest too: the page and the shown group the rig is in
    SS_CHANGES     ## only while something changes (a knob, a page)
    SS_OFF         ## never

  LogMidi* = enum
    ## Which MIDI the main-screen event log records ("MIDI log", Rig).
    ## LM_NONE hides the log.
    LM_IN, LM_OUT, LM_BOTH, LM_NONE

  UsbRole* = enum
    ## What the pedal's USB port connects to ("USB host mode", MIDI; USB-HOST.md).
    ## Chosen at power-on: a change takes effect at the next restart.
    UR_COMPUTER    ## a USB device: a computer, the editor (default)
    UR_GEAR        ## the USB host: it drives a class-compliant MIDI device

  SystemConfig* = object
    ## `system.json` (SPEC §6). There's no pedal-wide channel: each control
    ## has its own.
    name*: string
    switches*: bool            ## the switches' labels in their colors on main (def on)
    off_level*: int          ## how bright a switch's color is off, 0..100 (def 10): the rig's
    status*: StatusShow        ## the home screen's status (def on change)
    show_battery*: bool        ## battery meter (Display) (def on)
    log_midi*: LogMidi         ## (def both)
    battery_charging*: bool    ## "Charge battery" (System) (def off, TBD-HW)
    encoder_use*: EncoderUse   ## main-screen encoder turn (Rig: "Encoder", def scroll log)
    brightness*: int           ## 0..100
    max_brightness*: int       ## (unused)
    min_brightness*: int
    thru_usb*: bool            ## echo USB->USB (def off) (SPEC §5)
    thru_din*: bool            ## DIN<->USB (def off)
    radio_on*: bool            ## the 2.4 GHz radio (def on)
    radio_id*: int             ## its Wireless ID, 0..255: units sharing one
                               ## hear each other (def 8, the Mate's default)
    usb_role*: UsbRole         ## what USB connects to, from the next power-on (def computer)
    tempo*: int                ## the rig's tempo, BPM (MIN_BPM..MAX_BPM, def 120): the Pedal's
                               ## `tempo` as the rig starts (steps, taps and a clock heard move it)
    clock_usb*: bool           ## the pedal sends MIDI clock at the tempo on USB (def off)...
    clock_din*: bool           ## ...on DIN (the STD10's one wire with the radio)
    clock_air*: bool           ## ...on the wireless port (BLE on the ESP32-S3)
    boot_message*: seq[MidiMsg] ## one-shot message(s) emitted once at boot
                                ## (def none; Clovis = the CC119 Loopy resync ping)
    group_names*: seq[string]  ## the exclusive groups' names, by number (Group 1's first): what the
                               ## pedal shows for each ("" or none: "Group n"; UNIFIED-CONFIG.md)
    # Which rig this is, for the editor's sync (PEDAL-CONNECT.md): neither the
    # rig's content nor a pedal setting, and kept by core0 (`io_core`).
    rig_id*: string            ## the document's `editor.id` ("" = none)
    rig_version*: uint32       ## the rig's fingerprint (`rig.nim`) when it was last synced
    rig_edited*: bool          ## the pedal's menus changed the rig since

  Page* = object
    ## One of the rig's pages (`Config.pages`; dsl/SCHEMA-V1.md §5a).
    id*: string              ## the document's id for it (kept for the editor)
    name*: string            ## what the pedal shows ("" = its id)
    switches*: seq[Switch]   ## page 1 on: each paged switch's record, by switch
                             ## (a shared switch's entry is unused); page 0's are
                             ## `Config.switches`

  Config* = object
    system*: SystemConfig
    switches*: seq[Switch]
      ## Each footswitch's record: on the first page, and the one a switch
      ## that's the same on every page has (`paged` false).
    pages*: seq[Page]
      ## The rig's pages, in order: none, or two or more (one is left when the
      ## pedal's menus delete the others: it's no pages, its id kept).
    encoder*: Encoder
    push*: Push
    expression*: seq[Expression]
    palette*: Palette
    learn*: string
      ## What MIDI learn offers: the rig's, from the editor, packed
      ## (`models/learn`: one string, as the heap is small).
    adv: SharedText
      ## The advanced editor's source for the advanced controls
      ## (UNIFIED-CONFIG.md): stored and handed back, never read here. Shared
      ## by the config's copies (`source_bytes` reads it, `advanced_src=` sets
      ## it), on core0 only: core1's copy has a stand-in (`withhold`). Read in
      ## place from flash once it's there (`source_in_flash`).

const MAX_PAGES* = 8
  ## The most pages a rig has: each paged switch has a record a page, and the
  ## config is copied a few times (the engine, the saved copy, the menus).

const GROUP_NAME_CHARS* = 12
  ## The longest group name the pedal's keyboard makes (a page's too: `PAGE_NAME_CHARS`).

proc default_system*(): SystemConfig =
  SystemConfig(
    name: "iCap'n",
    switches: true,
    off_level: DEFAULT_OFF_LEVEL,
    status: SS_CHANGES,
    show_battery: true,
    log_midi: LM_BOTH,
    battery_charging: false,
    encoder_use: EU_LOG,
    brightness: 100,
    max_brightness: 100,
    min_brightness: 10,
    thru_usb: false,
    thru_din: false,
    radio_on: false,
    radio_id: 8,
    tempo: DEFAULT_BPM)

proc default_switch*(cc: uint8): Switch =
  Switch(
    send_mode: SEND_MOMENTARY,
    channel: 1,
    cc: cc,
    cc_enabled: true,
    on_value: 127,
    off_value: 0,
    feedback_mode: FB_MIDI,
    color: 1,
    on_level: FULL_LEVEL,
    off_level: -1,
    pad: pad_addr(false, 1))

proc on_shade*(s: Switch): Shade = shade(s.color, s.on_level)

proc off_shade*(s: Switch, rig_off_level: int): Shade =
  ## The switch off: its off color (or its color) at its off
  ## brightness (or the rig's).
  shade(if s.off_color > 0: s.off_color else: s.color,
        if s.off_level < 0: rig_off_level else: s.off_level)

proc default_encoder*(): Encoder =
  Encoder(
    mode: ENC_ABSOLUTE, channel: 1,
    cc: 43, min: 0, max: 127, init: 64, feedback_mode: FB_DISABLED)

proc default_push*(): Push =
  Push(send_mode: PUSH_MOMENTARY,
    channel: 1, cc: 40, feedback_mode: FB_DISABLED)

proc default_expression*(cc: uint8, mode: ExpressionMode): Expression =
  Expression(
    mode: mode, channel: 1, cc: cc,
    cal_min: 0, cal_max: JACK_FULL, min: 0, max: 127, feedback_mode: FB_DISABLED)

const DEFAULT_PALETTE_HEX* = ["FF2B2B", "FF7A00", "FFD400", "1FE04A",
                            "00E0C0", "2F81FF", "9B3CFF", "F2F4FF"]
  ## red, orange, yellow, green, teal, blue, purple, white

proc default_palette*(): Palette =
  for hex in DEFAULT_PALETTE_HEX: result.colors.add parse_hex(hex)

proc default_config*(switch_count = 10): Config =
  ## A blank-slate config sized to the board: the "Palette (host-driven)"
  ## first-run profile (SPEC §3b default).
  result.system = default_system()
  result.palette = default_palette()
  result.encoder = default_encoder()
  result.push = default_push()
  result.expression = @[
    default_expression(25, EXP_CONTINUOUS),
    default_expression(26, EXP_MOMENTARY)]
  for i in 0 ..< switch_count:
    result.switches.add default_switch(uint8(i + 1))


# --- pages ---------------------------------------------------------------------------

proc paged_rig*(c: Config): bool = c.pages.len >= 2
  ## The rig has pages (two or more).

proc page_count*(c: Config): int = (if c.paged_rig: c.pages.len else: 1)

proc page_name*(c: Config, p: int): string =
  ## Page p's name as the pedal shows it ("" with no pages).
  if not c.paged_rig or p notin 0 ..< c.pages.len: ""
  elif c.pages[p].name.len > 0: c.pages[p].name
  else: c.pages[p].id

proc paged_at(c: Config, p, i: int): bool {.inline.} =
  p > 0 and p < c.pages.len and c.pages.len >= 2 and i < c.switches.len and
    c.switches[i].paged and not c.switches[i].advanced and i < c.pages[p].switches.len

proc on_page*(c: Config, p, i: int): lent Switch =
  ## Switch i's record on page p: its own there (a paged switch), else the one
  ## it has on every page.
  if c.paged_at(p, i): return c.pages[p].switches[i]
  c.switches[i]

proc on_page_var*(c: var Config, p, i: int): var Switch =
  ## The same, to change it.
  if c.paged_at(p, i): return c.pages[p].switches[i]
  c.switches[i]

iterator records*(c: var Config): var Switch =
  ## Every switch record: each switch's, then each page's own.
  for s in c.switches.mitems: yield s
  for pg in c.pages.mitems:
    for s in pg.switches.mitems: yield s

proc color_used*(c: Config, index: int): bool =
  ## A switch's record (any page's) is lit or off in palette color `index`.
  for s in c.switches:
    if s.color == index or s.off_color == index: return true
  for pg in c.pages:
    for s in pg.switches:
      if s.color == index or s.off_color == index: return true
  false

# --- exclusive groups' names -------------------------------------------------------

proc default_group_name*(n: int): string = "Group " & $n
  ## What group n is called when it has no name of its own.

proc group_name*(c: Config, n: int): string =
  ## Group n's name as the pedal shows it (1..MAX_SWITCH_GROUPS): its own, else "Group n".
  if n in 1 .. c.system.group_names.len and c.system.group_names[n - 1].len > 0:
    c.system.group_names[n - 1]
  else: default_group_name(n)

proc trim_group_names*(names: var seq[string]) =
  ## No more than MAX_SWITCH_GROUPS, none named as it is anyway ("Group n": ""), and no
  ## empty ones at the end: one list of names for one set of groups.
  if names.len > MAX_SWITCH_GROUPS: names.set_len(MAX_SWITCH_GROUPS)
  for k in 0 ..< names.len:
    if names[k] == default_group_name(k + 1): names[k] = ""
  while names.len > 0 and names[^1].len == 0: names.set_len(names.len - 1)

proc set_group_name*(c: var Config, n: int, name: string) =
  ## Group n's own name ("" or "Group n": none).
  if n notin 1 .. MAX_SWITCH_GROUPS: return
  while c.system.group_names.len < n: c.system.group_names.add ""
  c.system.group_names[n - 1] = name
  trim_group_names(c.system.group_names)

proc group_members*(c: Config, n: int): seq[int] =
  ## The switches (0-based) whose record on some page is in group n.
  for i, s in c.switches:
    var inside = not s.advanced and s.group == n
    if not inside and s.paged and not s.advanced:
      for p in 1 ..< c.pages.len:
        if i < c.pages[p].switches.len and c.pages[p].switches[i].group == n: inside = true
    if inside: result.add i

proc groups_in_use*(c: Config): seq[int] =
  ## The groups (1..MAX_SWITCH_GROUPS) a switch is in, in order: the ones the pedal's Groups lists.
  for n in 1 .. MAX_SWITCH_GROUPS:
    if c.group_members(n).len > 0: result.add n

proc fit_pages*(c: var Config) =
  ## Each page past the first has a record for every switch (a new switch's,
  ## the default), when any switch is paged; else none (a rig whose paged
  ## switches are all the program's keeps no records: RAM, a config's copies).
  var any = false
  for s in c.switches:
    if s.paged and not s.advanced: any = true
  for p in 1 ..< c.pages.len:
    if not any:
      c.pages[p].switches = @[]
      continue
    while c.pages[p].switches.len < c.switches.len:
      c.pages[p].switches.add default_switch(uint8(c.pages[p].switches.len + 1))
    if c.pages[p].switches.len > c.switches.len: c.pages[p].switches.set_len(c.switches.len)

proc disabled_switch*(i: int): Switch =
  ## A switch that does nothing (on a page that doesn't use it).
  result = default_switch(uint8(i + 1))
  result.send_mode = SEND_DISABLED
  result.paged = true

proc unique_page_id*(c: Config): string =
  ## An id no page has ("page2", "page3", ...).
  var n = c.pages.len + 1
  while true:
    result = "page" & $n
    var taken = false
    for pg in c.pages:
      if pg.id == result: taken = true
    if not taken: return
    inc n

proc add_page*(c: var Config, name: string): int =
  ## Another page at the end, its paged switches doing nothing; the first
  ## time, every switch becomes the first page's own. Its index, -1 if
  ## there are MAX_PAGES already.
  if c.pages.len >= MAX_PAGES: return -1
  if c.pages.len == 0: c.pages.add Page(id: "main", name: "Main")
  if c.pages.len == 1:
    for s in c.switches.mitems:
      if not s.advanced and s.send_mode notin QUIET_MODES: s.paged = true
  var pg = Page(id: c.unique_page_id, name: name)
  for i in 0 ..< c.switches.len: pg.switches.add disabled_switch(i)
  c.pages.add pg
  c.fit_pages()
  c.pages.len - 1

proc renumber_pages(c: var Config, f: proc (k: int): int) =
  ## Every Go to page switch's page, through `f` (-1: the page went: it does nothing).
  template fix(s: var Switch) =
    if s.send_mode == SEND_GO_PAGE:
      let k = f(s.to_page)
      if k < 0: s.send_mode = SEND_DISABLED
      else: s.to_page = k
  for s in c.switches.mitems: fix(s)
  for pg in c.pages.mitems:
    for s in pg.switches.mitems: fix(s)

proc move_page*(c: var Config, k, to: int) =
  ## Page k to place `to`; Go to page switches keep going to the same page. (Page 0's
  ## records are `switches`: a page moving there swaps with them.)
  if k notin 0 ..< c.pages.len or to notin 0 ..< c.pages.len or k == to: return
  # Every page's records in a list, page 0's from `switches`, moved, then back.
  var recs: seq[seq[Switch]]
  for p in 0 ..< c.pages.len:
    if p == 0:
      var r: seq[Switch]
      for i, s in c.switches:
        r.add(if s.paged and not s.advanced: s else: default_switch(uint8(i + 1)))
      recs.add r
    else: recs.add move(c.pages[p].switches)
  let pg = c.pages[k]
  c.pages.delete k
  c.pages.insert(pg, to)
  let r = recs[k]
  recs.delete k
  recs.insert(r, to)
  for i in 0 ..< c.switches.len:
    if c.switches[i].paged and not c.switches[i].advanced and i < recs[0].len: c.switches[i] = recs[0][i]
  c.pages[0].switches = @[]
  for p in 1 ..< c.pages.len:
    c.pages[p].switches = move(recs[p])
    for i in 0 ..< c.pages[p].switches.len:
      c.pages[p].switches[i].paged = true
  c.fit_pages()
  c.renumber_pages(proc (p: int): int =
    if p == k: to
    elif k < to and p > k and p <= to: p - 1
    elif k > to and p >= to and p < k: p + 1
    else: p)

proc delete_page*(c: var Config, k: int) =
  ## Page k and its switches' records go (its Go to page switches do nothing
  ## now). Down to one page, the rig has none: that one's id is kept.
  if c.pages.len < 2 or k notin 0 ..< c.pages.len: return
  if k == 0:
    for i in 0 ..< c.switches.len:
      if c.switches[i].paged and not c.switches[i].advanced and i < c.pages[1].switches.len:
        c.switches[i] = c.pages[1].switches[i]
        c.switches[i].paged = true
    c.pages[1].switches = @[]
  c.pages.delete k
  c.renumber_pages(proc (p: int): int =
    if p == k: -1 elif p > k: p - 1 else: p)
  if c.pages.len < 2:
    c.pages[0].switches = @[]
    for s in c.switches.mitems:
      s.paged = false
      if s.send_mode in PAGE_MODES: s.send_mode = SEND_DISABLED

proc set_paged*(c: var Config, i, page: int, on: bool) =
  ## Switch i gets a record of its own on each page (each a copy of the one it
  ## has), or the same on every page (the one it has on `page`).
  if not c.paged_rig or i notin 0 ..< c.switches.len or c.switches[i].advanced: return
  if c.switches[i].paged == on: return
  if on:
    c.switches[i].paged = true
    c.fit_pages()
    let s = c.switches[i]
    for p in 1 ..< c.pages.len: c.pages[p].switches[i] = s
  else:
    var s = c.on_page(page, i)
    s.paged = false
    c.switches[i] = s
    for p in 1 ..< c.pages.len:
      if i < c.pages[p].switches.len: c.pages[p].switches[i] = default_switch(uint8(i + 1))
    c.fit_pages()

# --- the advanced source, shared by a config's copies ------------------------------

proc is_withheld(t: SharedText): bool = t != nil and t.withheld

when defined(js):   # (no flash: always in RAM)
  proc source_len*(c: Config): int = (if c.adv == nil: 0 else: c.adv.s.len)
  template source_bytes*(c: Config): untyped =
    ## The source's bytes, where they are (no copy).
    (if c.adv == nil: "" else: c.adv.s)
  proc same_text(a, b: SharedText): bool =
    (if a == nil: "" else: a.s) == (if b == nil: "" else: b.s)
else:
  var no_text: array[1, char]   ## (what a config without a source reads: nothing)

  proc source_len*(c: Config): int =
    if c.adv == nil: 0 elif c.adv.at != nil: c.adv.n else: c.adv.s.len

  proc text_ptr(t: SharedText): ptr UncheckedArray[char] =
    if t == nil: cast[ptr UncheckedArray[char]](addr no_text)
    elif t.at != nil: t.at
    elif t.s.len > 0: cast[ptr UncheckedArray[char]](addr t.s[0])
    else: cast[ptr UncheckedArray[char]](addr no_text)

  template source_bytes*(c: Config): untyped =
    ## The source's bytes, where they are (RAM or flash: no copy).
    text_ptr(c.adv).to_open_array(0, c.source_len - 1)

  proc source_at*(c: Config): ptr UncheckedArray[char] =
    ## Where the source's bytes are (RAM or flash): they stay there while
    ## `c` (or a copy of it) does and isn't changed.
    text_ptr(c.adv)

  proc same_text(a, b: SharedText): bool =
    let n = (if a == nil: 0 elif a.at != nil: a.n else: a.s.len)
    let m = (if b == nil: 0 elif b.at != nil: b.n else: b.s.len)
    if n != m: return false
    if n == 0 or a == b: return true
    cmp_mem(text_ptr(a), text_ptr(b), n) == 0

proc `==`*(a, b: SharedText): bool =
  ## The same text (not necessarily the same copy); a stand-in is only the
  ## same as a stand-in.
  if system.`==`(a, b): return true
  a.is_withheld == b.is_withheld and same_text(a, b)

proc same_source*(a, b: Config): bool = a.adv == b.adv
  ## The same advanced source (a stand-in only as a stand-in).

proc advanced_src*(c: Config): string =
  ## The source, as a string of its own (a copy: the host's and the editor's;
  ## the firmware reads `source_bytes` where it is).
  if c.adv == nil: return ""
  when not defined(js):
    if c.adv.at != nil:
      result = new_string(c.adv.n)
      for i in 0 ..< c.adv.n: result[i] = c.adv.at[i]
      return
  c.adv.s

proc withhold*(c: var Config) =
  ## For a copy going to the other core: the advanced source is replaced by a
  ## stand-in of its own (core1 never reads it, and core0 keeps it). The cores
  ## must never both hold the same ref: its count isn't atomic here
  ## (`--threads:off`).
  if c.adv != nil: c.adv = SharedText(withheld: true)

proc source_withheld*(c: Config): bool = c.adv.is_withheld
  ## Its source is a stand-in (`withhold`): a copy core1 holds.

proc withhold_source*(c: var Config) =
  ## Give it a stand-in for a source, as `withhold` would have (a mirror
  ## rebuilding core1's copy, which has no source to withhold: MIRROR.md).
  c.adv = SharedText(withheld: true)

proc restore_withheld*(c: var Config, src: Config) =
  ## A config back from core1: where it kept the stand-in, the source is
  ## `src`'s again (core0's); where it has none, its rig was replaced (a gear
  ## preset) and so was the source.
  if c.adv.is_withheld: c.adv = src.adv

proc `advanced_src=`*(c: var Config, src: sink string) =
  ## A new source, in RAM (never changes the one other copies share).
  c.adv = if src.len == 0: nil else: SharedText(s: src)

when not defined(js):
  proc source_in_flash*(c: Config): bool = c.adv != nil and c.adv.at != nil
    ## Its source is read from flash in place.

  proc set_source_at*(c: var Config, at: ptr UncheckedArray[char], n: int) =
    ## A new source that's in flash at `at` (`n` bytes), read there in place.
    c.adv = if n == 0: nil else: SharedText(at: at, n: n)

  proc source_now_at*(c: Config, at: ptr UncheckedArray[char]) =
    ## Flash holds the source now, at `at` (the same text: a config just
    ## saved): every copy sharing it reads it there from now on, and the RAM
    ## it was in is given back.
    let t = c.adv
    if t == nil or t.withheld: return
    t.n = c.source_len
    t.at = at
    t.s = ""

  proc source_matches*(c: Config, text: open_array[char]): bool =
    ## Its source is `text`, byte for byte.
    if c.source_len != text.len: return false
    if text.len == 0: return true
    cmp_mem(text_ptr(c.adv), unsafe_addr text[0], text.len) == 0

  proc source_to_ram*(c: Config, text: open_array[char]) =
    ## The same source, but in RAM, from `text` (flash no longer holds it where
    ## it was read: every copy sharing it follows).
    let t = c.adv
    if t == nil or t.withheld or t.at == nil: return
    t.s = new_string(text.len)
    for i, ch in text: t.s[i] = ch
    t.at = nil
    t.n = 0
