## Gear whose MIDI is already known: "Known gear" in "What is it?" picks one
## from `KNOWN_GEAR` and fills in its parts (dsl/SCHEMA-V1.md: toggles, lists,
## knobs, actions) from the maker's documented MIDI, and names the gear after
## it. To add a device, write a proc that fills `g` and add a row to the table;
## its `id` is what `apply_template` takes, so keep ids stable once shipped.
## Pure JSON, no browser (tests/test_editor_model.nim runs it natively).

import std/[json, strutils]
from ../../../src/icaptain/rules/parts import akai_pads

proc pc_list*(id, name: string, opts: open_array[(string, string)]): JsonNode =
  ## A list whose options are program changes 0, 1, 2, … in order.
  result = %*{"id": id, "name": name, "send": "pc", "options": []}
  for k, (oid, oname) in opts: result["options"].add %*{"id": oid, "name": oname, "value": k}

proc cc_list(id, name: string, cc: int, opts: open_array[(string, string, int)]): JsonNode =
  ## A list whose options send their value on one CC.
  result = %*{"id": id, "name": name, "send": {"cc": cc}, "options": []}
  for (oid, oname, v) in opts: result["options"].add %*{"id": oid, "name": oname, "value": v}

proc add_actions(g: JsonNode, acts: open_array[(string, string, int, int)]) =
  ## Actions that each send one CC with a value: (id, name, cc, value).
  if g{"actions"} == nil: g["actions"] = new_j_array()
  for (id, name, cc, v) in acts:
    g["actions"].add %*{"id": id, "name": name, "send": [{"cc": cc, "value": v}]}

proc drop_follows(g: JsonNode) =
  if g.has_key("follows"): g.delete("follows")

# --- Overloud TH-U --------------------------------------------------------------------------

proc thu_gear(g: JsonNode) =
  ## Overloud TH-U with its default MIDI mappings (nothing to set up in it):
  ## presets by program change (the first is 1, sent as 0; bank select isn't
  ## sent, so these are the first bank's), scenes A–D by their own CCs, its
  ## effects on and off by CC (127 on, 0 off), the volume pedal and output
  ## level, and preset, bank and looper actions. It sends nothing back.
  var presets: seq[(string, string)]
  for n in 1 .. 8: presets.add ("p" & $n, "Preset " & $n)
  g["lists"] = %*[pc_list("preset", "Preset", presets),
                  {"id": "scene", "name": "Scene", "options": []}]
  for k, s in ["A", "B", "C", "D"]:
    g["lists"][1]["options"].add %*{"id": s.to_lower_ascii, "name": s, "send": [{"cc": 20 + k, "value": 127}]}
  g["toggles"] = new_j_array()
  for k, name in ["Amp", "Distortion", "Overdrive", "Chorus", "Delay", "Wah", "Reverb", "Flanger"]:
    g["toggles"].add %*{"id": name.to_lower_ascii, "name": name, "cc": 33 + k}
  g["knobs"] = %*[{"id": "volume", "name": "Volume pedal", "cc": 11},
                  {"id": "output", "name": "Output level", "cc": 7}]
  g["actions"] = new_j_array()
  for (id, name, cc) in [("prev_preset", "Previous preset", 16), ("next_preset", "Next preset", 17),
                         ("prev_bank", "Previous bank", 18), ("next_bank", "Next bank", 19),
                         ("looper", "Open looper", 48), ("t1_start", "Track 1 start", 49),
                         ("t2_start", "Track 2 start", 50), ("t1_stop", "Track 1 stop", 51),
                         ("t2_stop", "Track 2 stop", 52), ("start_stop", "Start/Stop", 53),
                         ("t1_undo", "Track 1 undo", 54), ("t2_undo", "Track 2 undo", 55),
                         ("t1_clear", "Track 1 clear", 56), ("t2_clear", "Track 2 clear", 57),
                         ("clear_all", "Clear all", 58)]:
    g["actions"].add %*{"id": id, "name": name, "send": [{"cc": cc, "value": 127}]}
  g.drop_follows

# --- Sonicake Pocket Master -----------------------------------------------------------------

proc pocket_master_gear(g: JsonNode) =
  ## Sonicake Pocket Master, from its manual's MIDI list (firmware V1.3.0).
  ## A preset is chosen by CC 1 (not program change): 1–50 are the user
  ## presets P01–P50, 51–100 the factory ones F01–F50. P01–P10 are listed (all
  ## 100 would take most of the pedal's 16 KB of settings); "+ Option" goes
  ## on from 11, and F01 is 51.
  ## Its nine modules, the tuner, looper and drums switch on with 64–127 and
  ## off with 0–63 (sent as 127 and 0). Volumes go 0–100. The manual gives no
  ## MIDI channel (channel 1 here) and says nothing of sending MIDI back.
  var presets: seq[(string, string, int)]
  for n in 1 .. 10: presets.add ("p" & align($n, 2, '0'), "P" & align($n, 2, '0'), n)
  var rhythms: seq[(string, string, int)]
  for n in 0 .. 9: rhythms.add ("r" & $(n + 1), "Rhythm " & $(n + 1), n)
  g["lists"] = %*[cc_list("preset", "Preset", 1, presets),
                  cc_list("placement", "Looper placement", 67, [("post", "Post", 0), ("pre", "Pre", 127)]),
                  cc_list("rhythm", "Drum rhythm", 94, rhythms)]
  g["toggles"] = new_j_array()
  for (id, name, cc) in [("nr", "NR", 43), ("fx1", "FX1", 44), ("drv", "Drive", 45), ("amp", "Amp", 46),
                         ("ir", "IR", 47), ("eq", "EQ", 48), ("fx2", "FX2", 49), ("dly", "Delay", 50),
                         ("rvb", "Reverb", 51), ("tuner", "Tuner", 58), ("looper", "Looper", 59),
                         ("loop_play", "Looper play", 62), ("drums", "Drum menu", 92),
                         ("drum_play", "Drum play", 93)]:
    g["toggles"].add %*{"id": id, "name": name, "cc": cc, "on": 127, "off": 0}
  g["knobs"] = new_j_array()
  for (id, name, cc) in [("master", "Master volume", 6), ("volume", "Preset volume", 7),
                         ("rec_volume", "Looper record volume", 65),
                         ("play_volume", "Looper playback volume", 66), ("drum_volume", "Drum volume", 95)]:
    g["knobs"].add %*{"id": id, "name": name, "cc": cc, "min": 0, "max": 100}
  g.add_actions [("prev_bank", "Previous bank", 22, 127), ("next_bank", "Next bank", 23, 127),
                 ("prev_preset", "Previous preset", 24, 127), ("next_preset", "Next preset", 25, 127),
                 ("record", "Looper record", 60, 127), ("delete_loop", "Delete loop", 64, 127)]
  g.drop_follows

# --- Line 6 Helix ---------------------------------------------------------------------------

proc helix_gear(g: JsonNode) =
  ## Line 6 Helix (Floor, firmware 3.80 owner's manual, "MIDI"): presets by
  ## program change within the current setlist (01A–32D are 0–127; 01A–02D
  ## are listed, as all 128 would take most of the pedal's settings), the
  ## setlist by bank select CC 32 (0–7, the factory setlists' names; Helix
  ## takes it with the next preset's program change), snapshots 1–8 by CC 69
  ## (0–7), the three expression pedals (CC 1–3), the looper, and actions for
  ## its reserved CCs: footswitch emulation (CC 49–59: FS1–5, FS7–11, the
  ## toe switch), looper buttons, tap tempo, tuner, next and previous
  ## snapshot and preset, and the MODE switch. Channel 1, its Base Channel.
  var presets: seq[(string, string)]
  for bank in 1 .. 2:
    for s in ["A", "B", "C", "D"]:
      let n = align($bank, 2, '0') & s
      presets.add (n.to_lower_ascii, n)
  var snapshots: seq[(string, string, int)]
  for n in 1 .. 8: snapshots.add ("s" & $n, "Snapshot " & $n, n - 1)
  var setlists: seq[(string, string, int)]
  for k, name in ["Factory 1", "Factory 2", "User 1", "User 2", "User 3", "User 4", "User 5", "Templates"]:
    setlists.add (name.to_lower_ascii.replace(" ", "_"), name, k)
  g["lists"] = %*[pc_list("preset", "Preset", presets),
                  cc_list("snapshot", "Snapshot", 69, snapshots),
                  cc_list("setlist", "Setlist", 32, setlists)]
  g["toggles"] = new_j_array()
  for (id, name, cc) in [("looper", "Looper", 67), ("loop_play", "Looper play", 61),
                         ("reverse", "Looper reverse", 65), ("half_speed", "Looper half speed", 66)]:
    g["toggles"].add %*{"id": id, "name": name, "cc": cc, "on": 127, "off": 0}
  g["knobs"] = %*[{"id": "exp1", "name": "EXP 1", "cc": 1}, {"id": "exp2", "name": "EXP 2", "cc": 2},
                  {"id": "exp3", "name": "EXP 3", "cc": 3}]
  var acts: seq[(string, string, int, int)]
  for k, fs in [1, 2, 3, 4, 5, 7, 8, 9, 10, 11]: acts.add ("fs" & $fs, "FS" & $fs, 49 + k, 127)
  acts.add [("toe", "EXP toe switch", 59, 127), ("record", "Looper record", 60, 127),
            ("overdub", "Looper overdub", 60, 0), ("play_once", "Looper play once", 62, 127),
            ("undo", "Looper undo", 63, 127), ("tap", "Tap tempo", 64, 127), ("tuner", "Tuner", 68, 127),
            ("next_snapshot", "Next snapshot", 69, 8), ("prev_snapshot", "Previous snapshot", 69, 9),
            ("mode", "Mode", 71, 127), ("prev_preset", "Previous preset", 72, 0),
            ("next_preset", "Next preset", 72, 127)]
  g["actions"] = new_j_array()
  g.add_actions acts
  g.drop_follows

# --- the table ------------------------------------------------------------------------------

type KnownDevice* = tuple
  id: string            ## stable: tests and apply_template name a device by it
  name: string          ## what the gear is called
  title: string         ## what the menu shows
  channel: int          ## the MIDI channel it listens on by default (0: leave the gear's)
  fill: proc (g: JsonNode) {.nimcall.}

proc pads_gear(g: JsonNode) =
  ## Akai-style pads (PADS.md): 16, A1–A8 and B1–B8 on notes 36–51, coloured
  ## by the computer (Loopy Pro set to an Akai APC device type, a DAW).
  g.akai_pads
  g.drop_follows

const KNOWN_GEAR*: array[4, KnownDevice] = [
  (id: "helix", name: "Helix", title: "Line 6 Helix", channel: 1, fill: helix_gear),
  (id: "thu", name: "TH-U", title: "Overloud TH-U", channel: 0, fill: thu_gear),
  (id: "pocket_master", name: "Pocket Master", title: "Sonicake Pocket Master", channel: 1, fill: pocket_master_gear),
  (id: "akai_pads", name: "Akai pads", title: "Akai pads (MPK / APC colours)", channel: 10, fill: pads_gear)]

proc known_device*(id: string): int =
  ## Its index in KNOWN_GEAR, or -1.
  for k, dv in KNOWN_GEAR:
    if dv.id == id: return k
  -1
