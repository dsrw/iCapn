# Writing cases

A case is one thing a player might ask iCap'n to build, plus the rig facts it assumes and a
behaviour spec saying what the finished controller must do. Cases are the held-out evals and the
requests for training-data generation. One JSON object per line in `cases/*.jsonl`; check a file
with `./py cases.py cases/<file>.jsonl` (it also flags expected MIDI numbers the pipeline cannot see in the request or bindings). `cases/reference.jsonl` holds the six original evals in
this format: read them before writing new ones.

```json
{"id": "T0001",
 "request": "what the player types",
 "bindings": {"reverb": {"bypass": {"type": "cc", "channel": 2, "cc": 40}}},
 "groups": {"amp": ["amp_clean", "amp_lead"]},
 "steps": [ ... ],
 "meta": {"behaviours": ["toggle", "radio"], "device": "Line 6 HX Stomp", "style": "terse"}}
```

## The request

- Write it the way a guitarist would actually type it into an app: their own words, jargon,
  shorthand, sometimes rambling, sometimes terse, now and then a typo. Not a spec sheet.
- **Switch numbering must be unambiguous**: the spec addresses switches by number from 1.
  Say "switch 3", "the third button", "buttons 1-4", "left to right: ...", or name them in an
  obvious order. Expression pedals are "exp 1" / "exp 2".
- **Every MIDI number the spec expects must come from the request or the bindings.** Two ways,
  use both across cases:
  1. numbers in the request ("ch2 CC20", "program 5 on channel 1", "CC 64 value 127");
  2. effects named in the request, with their MIDI in `bindings` (what the app's device database
     would supply, e.g. the user says "toggle my Strymon reverb" and the database knows it is
     ch3 CC9). The request then needs no numbers for those effects.
- Only ask for things the controller can do (below). Don't ask for MIDI clock, sysex, delays
  between messages, or anything that depends on time other than a 2-second hold.

## What the controller can do (the pattern menu)

Per footswitch, one of:
- **toggle an effect**: latching on/off; sends the effect's bypass CC 127 for on, 0 for off; LED lit when on.
- **momentary CC**: one value when pressed and another on release (127 and 0 unless the request says otherwise).
- **send on press**: a fixed CC value every press (tap tempo); optionally a release value if the user asks for one.
- **exactly-one choice** (radio buttons): pressing a switch chooses its option; optionally sends a
  program change and/or turns an effect on while chosen (and the other options' effects off);
  the chosen switch is lit, the others dark.
- **cycle**: each press steps through a list of values and wraps around; each value can have its own colour, label, CC value, and even its own CC number. Starts on the first value, so the first press moves to the second.
- **looper**: one switch runs a looper: from empty it records, then plays (or overdubs, if the request says so), then overdub -> play -> overdub ...; from stopped it plays. Record, play and overdub each send their own CC and value (the same one for all three is fine). Stop and clear are set-value switches on its selector (`stopped`, `empty`). The LED is dark when empty, and dark when stopped unless the request gives a stopped colour.
- **state machine**: like cycle, but the sequence doesn't simply wrap (e.g. off -> arm -> run -> pause -> run -> pause ...), with MIDI per transition.
- **set value**: each press sets a selector to one value (e.g. a looper's stop/clear), optionally sending a CC.
- **scene**: toggles a scene (set of effects + amp) chosen by a selector.
- **all off / panic**: one press turns a list of effects off, optionally choosing a default in an exactly-one group (e.g. back to the clean amp).
- **toggle with override**: a latching effect that becomes a momentary CC (own colour/label) while another switch is held.
- **modifier**: a switch that does nothing itself; others behave differently while it is held.

Expression pedals: the toe switch toggles an effect, the position is sent as a CC, or both on one
pedal (a wah: toe switch on/off plus the sweep).
Colours: red, orange, yellow, green, cyan, blue, purple, white, and "dark"/"off".

## The steps (behaviour spec)

Each step is an input followed by what must happen. Only check what the request determines.

```json
{"comment": "press 2", "switch": 2, "action": "press", "expect_midi": ["cc ch2 cc20 127"], "led": {"2": "lit"}}
{"comment": "release 2", "switch": 2, "action": "release", "expect_midi": []}
```

- `switch` + `action`: `press`, `release`, `hold` (held 2 s after a press), `doubletap`.
  **Follow every press with its release**, expecting `[]` unless the request says something
  happens on release (momentary, release values). For holds: press, then `hold`, then release.
- `expression` + `action`: `change` with `position` 0-127, or `press` (toe switch).
- `expect_midi`: the exact set of messages that input must send, nothing more:
  `"cc chN ccX V"` or `"pc chN progP"`. Use `*` for a value the request doesn't fix
  (`"cc ch1 cc31 *"`).
- `led`: `{"<switch>": family}`; family is `dark`, `lit` (any colour), or a hue:
  `red orange yellow green cyan blue purple neutral` (white/grey are `neutral`). Only check a
  colour the request names; otherwise `lit`/`dark`.
- `label_has`: `{"<switch>": ["alt1", "alt2"]}`, any alternative, case-insensitive substring.
- A step with no input (`{"comment": "initial", "led": {...}}`) checks the starting state.

Conventions the engine follows (specs must match):
- Effects start off; toggling sends 127 then 0 alternately.
- An exactly-one group: don't assert which option starts chosen unless the request says so.
  Don't press the option that is already chosen (its behaviour there isn't pinned down).
- A cycle starts on its first value; the first press moves to the second.
- All-off sends the off message for every listed effect on every press, even ones already off,
  plus the chosen default's on message and the other group members' off messages.
- Toggle with override: while the modifier is held, the switch sends its momentary CC 127 on
  press and 0 on release, and the effect's latch is untouched.
- All-off with a default in an exactly-one group sends the right MIDI but does not move the
  group's chosen option, so after a reset check only MIDI, not which group switch is lit.
- Set value and scene switches need a selector that a cycle, state machine or looper declares; a
  request whose selector is set only by set-value buttons can't be built yet.
- A scene turns off only effects that appear in some scene, not every bound effect. Turning a
  scene on sends the on or off message for every effect any scene uses, and the amp's; turning
  it off sends the off message for every effect in that scene, even ones already off.
- Groups: list an exactly-one group in `groups` only when two or more of its options are
  bound effects.
- A held modifier can only change toggle-with-override switches; nothing else reads it.
- `doubletap` has no pattern yet: don't use it. Expression toe-switch presses take no release step.
- Program numbers are literal: "PC 5" is `pc chN prog5`. If the request says "preset 3"
  without a PC number, put the PC number in the request or a binding rather than guess.
- The pipeline only knows effects listed in `bindings`, so effects toggled with inline numbers
  are also listed there (as in the reference cases).

Spec checking: a spec can be verified by building a correct configuration by hand with
`fm_patterns.assemble` and running `fm_eval` on it. Such hand-written configurations are for
checking specs only and must never be used as training data.

## Spread (training sets)

Vary across cases: rig size (mostly 1-6 switches, some up to 10; some with expression pedals);
which patterns, and combinations of them; numbers inline vs from bindings; device (Helix, HX
Stomp, Quad Cortex, Kemper, Fractal, Boss, Strymon, Eventide, Chase Bliss, Meris, Source Audio,
Line 6 DL4, Boss RC loopers, generic MIDI amps, anything plausible), with MIDI numbers that
plausibly fit that device (exact real-world maps aren't required); MIDI channels 1-16 (spread them: channel 1 tends to be overused); CC and
program numbers across 0-127; writing style (terse, chatty, jargon, numbered list, run-on
sentence, typos); how much of the behaviour is spelled out vs implied by common practice
("radio buttons", "like a stompbox", "tap tempo").
