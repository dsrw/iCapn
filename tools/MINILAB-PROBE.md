# MiniLab 3 probe

`tools/minilab_probe.swift` checks, on a real Arturia MiniLab 3, what we've assumed about its MIDI
from community reverse engineering (firmware ~1.2: Janiczek's gist and helgobox issue 785). It
covers the Device Inquiry, what each control sends in each mode, the screen text and popup SysEx,
and the pad and button colors. It writes a report we can turn into settings.

## Testing on a real MiniLab

Build it and plug in the MiniLab, then run it from the repo root:

    swiftc -O tools/minilab_probe.swift -o build/minilab_probe
    build/minilab_probe --list      # optional: the ports it sees (sends nothing)
    build/minilab_probe

It takes about 10 minutes and about 130 prompts. Most are "do this, then Enter" or y/n. At every
prompt, `s` skips and `q` saves and quits (Ctrl-C does the same). Anything typed after an answer is
kept as a note: `n the second line is cut off`. Type `p` for "partly", and say what you saw after
it. `build/minilab_probe --resume` carries on from today's report: it skips what's done and offers
the skipped steps again. `--only=daw,screen` runs part of it. The parts are `identity`, `daw`,
`arturia` and `user` (the modes) and `controls`, `screen` and `colors` (the sections).

What the owner is asked:

1. **Ports.** It lists every MIDI port and offers the MiniLab's ports ("Minilab3 ...", or
   "MiniLab 3 ..."). If it can't tell which ports are the MiniLab's, it asks for the device by
   number. It only listens to and sends to that device. It never sends to the MiniLab's DIN THRU
   port, because that port passes messages on to whatever is plugged into the MiniLab's MIDI out.
2. **Device Inquiry.** It asks each port three times. Nothing to do.
3. **Each mode, in turn: DAW, then Arturia, then a user program.** Switch modes with Shift + pad 3,
   then type what the screen shows. Then, one at a time, followed by Enter:
   - knob 1 slowly right 5 clicks (type the click count if it wasn't 5, or 0 if the knob has no
     clicks), then left 5, then fast
   - knob 8
   - fader 1, from bottom to top
   - pad 1 and pad 8
   - switching to the second pad bank (type how you did it, or "none"), pad 9, then switching back
   - the main encoder: right, left, and a press (if a menu opens, leave it without changing
     anything)
   - Shift, Hold, Oct−, Oct+
   - the two touch strips (optional)

   What arrives is printed as it comes in.
4. **The screen, in DAW and Arturia modes.** Each test sends something to the screen and asks
   y/p/n:
   - text with no init, then after each init variant until one works (`02 02 40 6A` with 21, 20,
     then 10)
   - a knob popup (did it hide by itself?)
   - a fader popup and a pad popup
   - a popup with no auto-hide, and the Reason script's popup form
   - our "Muff Level" popup, then turn knob 1: did the MiniLab draw its own popup over ours, flash
     between the two, or keep ours?
   - a live echo: the probe answers every turn of knob 1 with its own popup of the value. Did it
     follow the knob, and did it flicker?

   If no text showed, it tries the MiniLab's other ports and asks which one's number appeared.
5. **Colors, in DAW mode (mode bytes 02, 01, 00) and Arturia mode (01, 02).** Each test lights
   pads and buttons and asks what lit:
   - temporary ids: pads 1–8 red, green, blue, white, repeated; Shift, Oct−, Hold and Oct+ red,
     green, blue, white
   - for the first form that works: does a pad press keep the color, does a bank switch and back
     keep it, and do pads 9–16 show?
   - persistent ids: pads 1–8 blue, pads 9–16 green
   - a temporary red over the persistent blue, and which color pad 1 shows after a press

   Everything is set back to gray (19 19 19) at the end of each colors section, and on quitting.

Settings reads (P42, `7F 42 20`) are left out: the same command selects a program, so they aren't
clearly safe.

### What it never sends

Every message goes through one guard (`refusal` in the tool). The guard allows only the chosen
MiniLab's ports, except DIN THRU, and only these messages: the Device Inquiry, the screen init
(`02 0m 40 6A` with 21, 20 or 10), screen text (`04 02 60 ...`) and pad colors (`02 0m 16 <id> r g
b`, for the known ids). It refuses everything else, including:

- a settings write (`7F 42 21`), which saves into a user program
- a factory reset (`7F 42 07`)
- a settings read or program select (`7F 42 20`)
- a template save (`04 00 ...`)
- any channel message

`build/minilab_probe --check-guard` checks the guard against those messages and exits.

### The report

Each run writes two files in `build/`:

- `build/minilab-probe-<date>.log` is everything raw, one line per event, with a timestamp. Lines
  start with `IN` or `OUT`, followed by the port, the hex and a decoding (e.g. `CC 74 ch1 = 65`).
  `REFUSED` lines are anything the guard stopped. `STEP`, `SECTION` and `ANSWER` lines mark where
  each recording starts and what was answered.
- `build/minilab-probe-<date>.json` is the summary, saved after every step. A second run on the
  same day gets `-2`, then `-3`, and so on. It has:
  - `ports`: each port and its role (listened, sent to, not sent to)
  - `identity` and `identitySummary`: each Identity Reply's port, raw bytes, manufacturer, family,
    model and version, and how many of the 3 tries each port answered
  - `modes.<daw|arturia|user>`:
    - `screenShows`: what the owner typed
    - `recordings`: per step, every message key with its count and values, and any SysEx
    - `controls`: the control map. For each control, the message (`CC 74 ch1`), kind, channel and
      number, with the encoding for encoders: absolute, or relative with offset 64, two's
      complement, sign-magnitude or offset 16. It also gives the steps per message and per click,
      and whether a fast turn accelerates.
  - `display.<mode>` and `colors.<mode>`: which init, popup and color forms worked, as the owner
    answered, with their notes
  - `answers`: every question, answer, note and time
  - `done` and `skipped`: the steps finished and the steps skipped, for `--resume`

A summary is also printed at the end.

### Without a MiniLab

    build/minilab_probe --fake --answers=yes

This runs the whole session against a simulated MiniLab and answers every prompt itself.
`--answers=n,n,n,y,...` gives the answers in order, then yes for the rest. The simulated MiniLab
is a pair of virtual ports, "Minilab3 MIDI (fake)" and "Minilab3 DIN THRU (fake)". Its Identity
Reply is Arturia-headed, with a family and model that spell "Fake". It plays made-up controls,
with one of each encoding across the modes, and some controls send nothing. It counts and logs
what it's sent.

The run fails if the simulated MiniLab is sent anything the guard forbids, or anything on its DIN
THRU. Its report and log are `build/minilab-probe-fake-<date>.*`.

Neither mode can reach the other's ports:

- A real session never takes a virtual port, a port marked as the probe's fake, or a port with
  "fake" in its name.
- A fake session only sends to the ports it created. The simulated MiniLab itself has no output
  port: it can only send on its own virtual ports.
