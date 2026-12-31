## Editing a switch's knobs from the footswitches (FIRMWARE-CHANGES 32): while
## a held switch edits its knobs, two switches step the selected knob down and
## up, and with two or more knobs (up to `EDIT_KNOBS_MAX`), one switch each
## picks a knob. Pure, so the pedal, the host tests and the editor (which shows
## the layout) agree.
##
## Where they go (`knob_layout`): the arrows are the two switches at the right
## end of the row nearest the player (down, then up), or at its left end when
## the held switch is one of those. The knob switches sit beside the arrows on
## that row, going away from them and skipping the held switch; if they don't
## all fit there, they go together on the next row out that has room for all
## of them, from the arrows' end; only when no one row has room are they split
## across rows. Knob 1 is the first in reading order (the furthest row first,
## left to right).
## Without two free switches for the arrows there are none (the encoder edits);
## without room for every knob there are no knob switches (the encoder's click
## picks the knob).

const
  EDIT_KNOBS_MAX* = 7       ## knobs a switch edits: a ten-switch pedal's every switch but the
                            ## held one and the arrows
  EDIT_TIMEOUT_MS* = 60_000 ## editing ends this long after the last input
  REPEAT_DELAY_MS* = 400    ## a held arrow starts repeating after this...
  REPEAT_SLOW_MS* = 100     ## ...a step this often...
  REPEAT_FAST_AFTER_MS* = 1200 ## ...and from this long after the press...
  REPEAT_FAST_MS* = 31      ## ...this often (0 to 127 held: about 5 s)
  EDIT_BLINK_MS* = 250      ## the held switch blinks at this half-period (the arrows stay steady)
  KNOB_RGBS* = [            ## each knob's color, in order from the first (cycled past the last):
    0xFF7A00,               ## orange   fixed, so a rig always gives a knob the same one; none
    0x00C8B4,               ## teal     is the arrows' blue or a Done red, and the first three
    0xFF2EB4,               ## magenta  (most switches' every knob) are far apart
    0xFFD000,               ## yellow
    0x8B5CF6,               ## violet
    0x1FCB4F,               ## green
    0xFFFFFF,               ## white
    0xA8E000]               ## lime
  KNOB_LEVEL* = 100         ## a knob's switch, its LED: the selected knob's...
  KNOB_DIM_LEVEL* = 5       ## ...and the others' (both under the pedal's brightness):
                            ## far down, since the eye sees an LED's 20% as about half
  KNOB_SCREEN_DIM_LEVEL* = 20 ## the others' cells on the screen (5% would read as black)

type
  KnobLayout* = object
    down*, up*: int         ## the arrows' switches (0-based), -1: none
    knobs*: seq[int]        ## the switch that picks each knob, in knob order (empty: none)

  KnobRole* = enum
    KR_NONE, KR_HELD, KR_DOWN, KR_UP, KR_KNOB

proc free_pairs(row: seq[int], held: int, from_right: bool): seq[int] =
  ## The two switches at one end of a row, if neither is the held one.
  if row.len < 2: return
  let pair = if from_right: @[row[^2], row[^1]] else: @[row[0], row[1]]
  if held notin pair: pair else: @[]

proc knob_rgb*(knob: int): int =
  ## Knob `knob`'s color (0-based, in the switch's order), as 0xRRGGBB.
  KNOB_RGBS[max(knob, 0) mod KNOB_RGBS.len]

proc knob_level*(knob, selected: int): int =
  ## Its LED's brightness: full while it's the one the arrows turn, dim otherwise.
  if knob == selected: KNOB_LEVEL else: KNOB_DIM_LEVEL

proc knob_screen_level*(knob, selected: int): int =
  ## Its cell's on the screen.
  if knob == selected: KNOB_LEVEL else: KNOB_SCREEN_DIM_LEVEL

proc knob_layout*(rows: seq[seq[int]], held, knobs: int): KnobLayout =
  ## Where the arrows and the knob switches are, for the switch `held`
  ## (0-based) editing `knobs` knobs. `rows` as `Board.switch_rows`.
  result = KnobLayout(down: -1, up: -1)
  if rows.len == 0 or knobs <= 0: return
  # The arrows: the nearest row's right end, else its left end, else the
  # same on the rows further out.
  var arrow_row = -1
  var from_right = true
  block find:
    for r in countdown(rows.high, 0):
      for right in [true, false]:
        let p = free_pairs(rows[r], held, right)
        if p.len == 2:
          result.down = p[0]; result.up = p[1]
          arrow_row = r; from_right = right
          break find
  if arrow_row < 0: return
  if knobs < 2: return
  # The knob switches: beside the arrows, going away from them, skipping the
  # held switch; else together on the nearest row further out with room for
  # them all, from the arrows' end; else split over the rows from the arrows'.
  var picked: seq[tuple[row, col: int]]
  let (down, up) = (result.down, result.up)
  template take(r: int) =
    let row = rows[r]
    for k in 0 ..< row.len:
      let col = if from_right: row.high - k else: k
      let sw = row[col]
      if sw == held or sw == down or sw == up: continue
      if picked.len < knobs: picked.add (r, col)
  for r in countdown(arrow_row, 0):
    picked.set_len 0
    take(r)
    if picked.len == knobs: break
  if picked.len < knobs:
    picked.set_len 0
    for r in countdown(arrow_row, 0): take(r)
  if picked.len < knobs: return
  # Knob 1 first in reading order.
  for a in 0 ..< picked.len:
    for b in a + 1 ..< picked.len:
      if picked[b].row < picked[a].row or
         (picked[b].row == picked[a].row and picked[b].col < picked[a].col):
        swap(picked[a], picked[b])
  for p in picked: result.knobs.add rows[p.row][p.col]

proc role*(l: KnobLayout, held, sw: int): tuple[role: KnobRole, knob: int] =
  ## What switch `sw` does while `held` edits (KR_KNOB: which knob).
  if sw == held: return (KR_HELD, -1)
  if sw == l.down: return (KR_DOWN, -1)
  if sw == l.up: return (KR_UP, -1)
  for k, s in l.knobs:
    if s == sw: return (KR_KNOB, k)
  (KR_NONE, -1)

proc repeat_gap*(held_for: int64): int64 =
  ## How long until a held arrow's next step, `held_for` after its press.
  if held_for < REPEAT_FAST_AFTER_MS: REPEAT_SLOW_MS else: REPEAT_FAST_MS

proc strip_spaces(s: string): string =
  var a = 0
  var b = s.high
  while a <= b and s[a] == ' ': inc a
  while b >= a and s[b] == ' ': dec b
  s[a .. b]

proc fit_name*(name: string, width: int, measure: proc (s: string): int): string =
  ## A knob's name for a switch's label: upper case, as much as fits `width`.
  var s = ""
  for ch in name:
    if ch in {'a'..'z'}: s.add chr(ord(ch) - 32) else: s.add ch
  s = s.strip_spaces
  let whole = s
  while s.len > 1 and measure(s) > width: s.set_len(s.len - 1)
  # Cut inside a word after another one: keep the whole words ("LOW", not "LOW C").
  if s.len < whole.len and whole[s.len] != ' ':
    var sp = s.high
    while sp > 0 and s[sp] != ' ': dec sp
    if sp > 0: s.set_len(sp)
  s.strip_spaces

proc name_words(name: string): seq[string] =
  ## A knob's name in words: letters and digits, split at anything else
  ## ("Muff - Tone": Muff, Tone).
  var w = ""
  for ch in name:
    if ch in {'a'..'z', 'A'..'Z', '0'..'9'} or ord(ch) >= 0x80: w.add ch
    elif w.len > 0: (result.add w; w = "")
  if w.len > 0: result.add w

proc same_word(a, b: string): bool =
  if a.len != b.len: return false
  for i in 0 ..< a.len:
    var x = a[i]
    var y = b[i]
    if x in {'A'..'Z'}: x = chr(ord(x) + 32)
    if y in {'A'..'Z'}: y = chr(ord(y) + 32)
    if x != y: return false
  true

proc knob_shorts*(names: seq[string]): seq[string] =
  ## What each of a switch's knobs is called on its switch, unless the rig
  ## names it: its name without the words every one of them starts or ends
  ## with ("Muff - Tone", "Muff - Level": Tone, Level; "Level - TS",
  ## "Level - Muff": TS, Muff), each keeping a word at least; two that would
  ## start with the same word, the word only it has ("TS Gain", "TS Tone",
  ## "Muff Level": Gain, Tone, Muff Level). One knob: its name.
  var words: seq[seq[string]]
  for n in names: words.add name_words(n)
  if names.len >= 2:
    var fewest = high(int)
    for w in words: fewest = min(fewest, w.len)
    proc all_same(at: proc (w: seq[string]): string): bool =
      for w in words:
        if not same_word(at(w), at(words[0])): return false
      true
    var head = 0
    while head < fewest - 1 and all_same(proc (w: seq[string]): string = w[head]): inc head
    var tail = 0
    while head + tail < fewest - 1 and all_same(proc (w: seq[string]): string = w[w.high - tail]): inc tail
    for w in words.mitems: w = w[head ..< w.len - tail]
  # Two that would start with the same word (what a switch's label shows first, cut to fit) each
  # keep the word only it has instead, the last one ("TS Gain", "TS Tone", "Muff Level": Gain,
  # Tone; Muff Level as it is). One with no word of its own keeps them all.
  var all_words: seq[seq[string]]
  for n in names: all_words.add name_words(n)
  proc has(k: int, w: string): bool =
    for x in all_words[k]:
      if same_word(x, w): return true
  let firsts = words
  for k in 0 ..< words.len:
    if words[k].len < 2: continue
    var clash = false
    for j in 0 ..< words.len:
      if j != k and firsts[j].len > 0 and same_word(firsts[j][0], words[k][0]): clash = true
    if not clash: continue
    for i in countdown(words[k].high, 1):
      var own = true
      for j in 0 ..< names.len:
        if j != k and has(j, words[k][i]): own = false
      if own:
        words[k] = @[words[k][i]]
        break
  for k, n in names:
    var s = ""
    for w in words[k]: s.add (if s.len > 0: " " else: "") & w
    result.add (if s.len > 0: s else: n)

proc arranged*(rows: seq[seq[int]], held, knobs: int, arrows: (int, int),
               places: seq[int]): KnobLayout =
  ## `knob_layout`, with the places the rig gives (0-based; -1: its own): the
  ## arrows (`arrows`: down, up) and each knob's switch (`places`, in knob
  ## order). A place that isn't one of the board's switches, is the held one or
  ## is taken already is the automatic one's instead, else the first free
  ## switch in reading order; knobs that don't all get one get none (the
  ## encoder's click picks).
  let auto = knob_layout(rows, held, knobs)
  var given = arrows[0] >= 0 or arrows[1] >= 0
  for p in places: given = given or p >= 0
  if not given: return auto
  var all: seq[int]
  for r in rows: all.add r
  var used = @[held]
  proc take(want: int, fallback: seq[int]): int =
    if want in all and want notin used:
      used.add want
      return want
    for f in fallback:
      if f in all and f notin used:
        used.add f
        return f
    -1
  # The places given first, so an automatic one never takes a given one's switch.
  result = KnobLayout(down: -1, up: -1)
  result.down = take(arrows[0], @[])
  result.up = take(arrows[1], @[])
  var chosen = new_seq[int](knobs)
  for k in 0 ..< knobs:
    chosen[k] = take(if k < places.len: places[k] else: -1, @[])
  if result.down < 0: result.down = take(auto.down, all)
  if result.up < 0: result.up = take(auto.up, all)
  if result.down < 0 or result.up < 0: return KnobLayout(down: -1, up: -1)
  if knobs < 2: return
  for k in 0 ..< knobs:
    if chosen[k] < 0: chosen[k] = take(if k < auto.knobs.len: auto.knobs[k] else: -1, auto.knobs & all)
    if chosen[k] < 0: return                # no room for every knob: none
  result.knobs = chosen
