# Firmware changes the new editor needs

A running list, kept while the editor's layout rethink is built (its prototype was
`web/editor/proto/`, since removed). Not all of these block the editor; each says whether it
does. "Verify" means check what the firmware already does before building.

## The sim follows the editor

1. **Show a screen, view-only.** A host-to-sim command: go to a given screen
   (a control's settings screen by kind and index, the Controls list, home,
   Setup) and lock input to it.
   - Edit mode: turning the encoder only moves the highlight/scrolls; push does
     nothing; no way into other screens; nothing can be changed on the device.
   - Play mode: the encoder does what it's set up to do (send MIDI, scroll the
     log, brightness), but the way into the setup menus is blocked.
   - Blocks: the "sim always on" part of the layout. Without it, the sim can
     still run, it just won't follow the selection.

   Done: SHOW (`SYSEX.md`), so it works on a pedal and both simulators.
   Released, the pedal goes home. A held screen's hint says "Shown by the
   editor".
2. **Reload config and program, then redraw the current screen**, without a
   reboot and without resetting state. Done. Both already applied without a
   reboot, but reset everything; now an upload keeps what still fits:
   - a program keeps each memory whose id (now in the program, format 5) and
     type are unchanged: an amount clamped to its new range, an option by its
     name; a knob's value by its channel and CC (and, until 79, a snapshot's
     slots when it held the same memories). New memories start at their start values.
     Nothing is sent: the gear is where it was.
   - a config keeps a control's state when it still sends the same thing
     (advanced, or the same mode, channel and CC); its colors may change, and
     the LED shows the state in the new ones. The rest start off.
   - whatever screen is up redraws with it; a half-made edit (a value, the
     keyboard, a color, a confirm) is left.
   - the simulator takes uploads too (`core.upload({program, config})`, over
     its MIDI-in ring), keeping the program in RAM since it can't program
     flash.

## Gear

3. **Explicit channels only; no default channel.** Done. The editor writes a
   channel on every message, and the pedal has no pedal-wide default channel:
   the MIDI menu's "Default channel", a record's `"default"` (an old one reads
   as 1) and the rules runtime's channel 0 are gone; a program's channels are
   settled when compiling (its header's channel slot is written as 1 and never
   read). A control made standard on the pedal starts on the channel last set
   in a menu (kept in RAM), else 1; a switch whose CC is turned back on keeps
   the channel it had.
4. **On/off values.** Done. A switch's record has `on_value` and `off_value`
   (127 and 0 unless set), the pedal's switch menu has "On value" and "Off
   value" under the CC, and they are its gear's `on_off` `on` and `off`.
   Incoming MIDI feedback compares against them too. An expression pedal's
   switch and the push still send 127 / 0 (other values make them advanced).
5. **Per-gear output: USB, DIN or both.** Reverted by 42 (gear and controls
   send everywhere). Was done: the engine already sent each
   message to a set of ports, but records and the program always used both.
   Now gear has `"output": "usb" | "din"` (left out, or `"both"`: both). "DIN"
   is 5-pin MIDI: the board's DIN jack and the Mate over the radio. Every
   control record has `output` too, set by a "Sends to" row (USB + DIN, USB,
   DIN) at the end of each control's menu; split and merge map it to and from
   its gear's. In a program the output rides in a message's channel word, above
   the channel, so the format is unchanged (an older program sends to both).
   Start steps on gear with an output stay the program's: the boot message
   goes everywhere. Still to do on hardware: the HAL's DIN output is a stub,
   and no board has a DIN jack yet.
6. **Actions while held.** Done. Switches and an expression jack's switch had
   release events; the encoder's push had none, so it gets one (13).
7. **Gear state follows incoming MIDI.** Done, as a gear property:
   `"follows": true`. Its on/off CC with the on or off value, an option's PC
   or CC value and a knob's CC, on its channel, set the pedal's memory of it
   (lowered to `on_midi` handlers that only `set`). A standard control's
   "MIDI" feedback is its gear's `follows` (26).

   Also done: gear sends the same however it's turned. All gear with an
   `on_off` is a binding in the program, its `send_on` / `send_off` the
   binding's own code (program format 7), so a snapshot recalled, a group
   applied and an option's `turns_on` send them too, with or without a CC.
   An option may now turn on gear that has messages of its own, or no CC.

## Controls

8. **Encoder and expression pedals drive a gear's knob.** Done. The encoder
   (sending MIDI) moves a knob over its `range`, standard (the record's min,
   max and start) or in the program (from the knob's value, else the range's
   middle, rounding up: 64 on 0..127). An expression pedal moves knobs over
   its `range` (11). The encoder's use round-trips as `turn`.
9. **Encoder push runs steps.** Done (verified). An advanced encoder's push
   is a full control: its `press` steps run when it's let go (a click), then
   its `release` steps and any action's release. Holding it opens setup
   whatever the encoder is (the UI core never passes a hold on).
10. **"When the pedal starts" steps.** Done. The document's `start` steps are
   the program's start hook (header slot 25), run once at power-on after the
   config and program load, never on an upload. Start steps that only send
   messages (`trigger`s of actions without a `release`) go to the pedal as
   its boot message instead (31).
11. **An expression pedal's output range.** Done. `range` is what heel and toe
   send, either way round. Standard: the expression record's `min` and `max`
   (the pedal's menu has Heel and Toe). In the program: a `scale` expression
   (`[x, lo, hi]`), which the lowering puts round the position.
12. **Encoder use "page".** Done. The System setting's encoder use has "page":
   each detent steps to the next or previous page, stopping at the ends. An
   encoder with `turn: "page"` is standard now (`split` sets the use, `merge`
   reads it back); the pedal steps the page memory the program names (16).
13. **An encoder push release.** Done. The encoder has a `release` handler
   (its fourth slot); since a push is known only when let go (holding is
   setup), the player runs it right after `click`.
14. **Controls have no names; switches have labels.** Done. A switch is
   "Footswitch N" in every menu, an expression jack "Expression N", the
   encoder "Encoder"; the setup menus no longer rename them. Records have no
   `name` (an old one's is ignored), and a switch record's `short` is now
   `label` (an old `short` still reads as the label). The keyboard says
   "Label"; with no label the home screen shows the switch's number, for
   standard and program-run switches alike. "Used by" notes name a switch by
   its label, else "Footswitch N". Gear keeps its names, so the log and status
   still say "Reverb on"; `merge` names gear it has to make after the switch's
   label, else "CC n". The gear presets' switch names are their labels.
15. **The label length is the board's.** Done. The board descriptor's
   `display.label_chars` (4 on the STD10, set in its `boards.nim` entry or a
   `board.json`) is the label keyboard's limit and what the home screen's
   cells show of a label; a program's labels reach the screen with up to 16
   characters before that cut. The editor reads it from the board.

## Pages and the status display

Pages run in the program (an enum memory `pedal.page`; each paged control
matches on it). The program also tells the pedal which memory that is and
what the pages are called, so it can show and step them.

16. **The program says which memory is the page, and the page names.** Done.
   Format 6 adds a status block (header slot 24): the page memory, a name per
   page (its `name`, else its id), the shown groups (18) and the knob names.
   Memory ids are kept as in format 5. One page: no page memory, no page.
17. **The home screen's parts.** "Show state" goes; the Display menu has the
   three parts the document's `display` has (SCHEMA-V1.md):
   - **Switches** (on/off): each switch's label in its color.
   - **Status**: "Always" or "When it changes".
   - **MIDI log**: sent and received, sent, received, off.

   The layout follows: status and log, a band one switch row tall above the
   log; status without the log, a large status in its place, readable
   standing up; the log with the status only while something changes, the
   status over the log until it finishes; neither, the rig's name at rest.
   The encoder and expression values leave the header (a moving knob shows in
   the status, by name); the header keeps the battery. system.json's
   `show_state` becomes `switches`, plus `status`; `merge` and `split` carry
   both. Done. The menu's values: Status "always" or "when it changes"; MIDI
   log "sent and received", "sent", "received", "off". With "when it changes"
   and the log, the status covers the log's top two lines while it shows.
18. **What the status shows**, most important first: a knob being edited
   (name and value, until editing ends, whatever Status is set to); a knob
   moving on an expression pedal or the encoder (about 1.5 s; needs the knob's
   name in the program); a page change (the page name, about 2 s, whatever
   Status is set to); at rest (Status "Always"), the page (with several pages)
   and the group the rig is in, for groups marked `show` ("Effects · Chorus";
   two shown groups that both match are both named, in the document's order;
   none when the rig matches none). The program carries the shown groups'
   names and whether each matches, as it will the page's (16). Done. The
   screen's fonts are ASCII, so parts sharing a line are joined with " / ";
   when the large status needs two lines, the page has the first and the
   groups the second, with no separator between them. With Status "always" a
   page change has no spell of its own: the resting line shows the new page
   at once. With nothing
   to say at rest, the band is empty and the large status shows the rig's
   name. A knob's name is its gear's and its own ("Delay Mix 64"), from the
   program's knob table (every gear knob with a CC, found by channel and CC),
   for standard and program-run controls alike; a standard pedal or encoder
   sending a CC no gear names shows "CC n value". A jack used as a switch
   doesn't show.
19. **Per-page settings for standard controls.** Not built: it costs more than
   it gains. Pages and their memory are the program's (16), so a paged rig
   always has a program, and the program already runs paged controls well.
   Records per page would need a per-page config format, per-page switch
   state in the engine, a bridge indexed by page, page-aware menus (the
   Controls list, home) kept in step with the program's page, and split and
   merge per page. All of that buys only editing paged plain toggles on the
   pedal itself. A paged control stays advanced. (Built after all, 68: pages
   are the config's now, a paged rig of standard switches has no program, and
   the pedal's menus make and edit pages.)

## Connecting to the editor

The plan is `PEDAL-CONNECT.md`; these are the pedal's side of it.

20. **Who's there.** INFO adds the pedal's unique ID (the RP2040's flash
   unique ID) and firmware version; the board descriptor becomes readable
   (another READ target), so the editor draws the pedal it finds (switches,
   jacks, encoder, screen, label length). Done: INFO has the unique ID (the
   simulators give "ICAPSIM1" and "ICAPHOST"), the version, the program
   format and the rig; READ target 3 is the board.
21. **Which rig.** The config carries the rig's id and the version it was
   synced to, and the pedal marks the rig as edited when its own menus change
   it, so the editor can tell which side is newer on connect. Done:
   `system.json`'s `rig_id`, `rig_version`, `rig_edited`. The fingerprint is
   `rig.nim`'s, shared with the editor (its upload has it). An uploaded config
   keeps the pedal's own settings and calibration.
22. **A stream for the editor.** Once subscribed: input events (switch,
   encoder, push, jack), LED colors when they change, every MIDI message the
   pedal sends and hears with its source (USB, DIN, radio), page changes, and
   a note when its config changes. Done: SUBSCRIBE and EVENT frames, at most
   one every 20 ms, with a lease so a vanished editor lets go.
23. **Driven by the editor.** Commands to press, release, turn, move and
   push, and a mode: playing (as now) or editing (inputs are reported, not
   acted on: no MIDI, no state change). Done: INPUT and MODE.
24. **The pedal's own settings on their own.** Read and write brightness,
   wireless, radio, MIDI thru and charging without a whole config upload.
   Done: SETTINGS_READ and SETTINGS_WRITE, which never mark the rig edited.

## Editing on the pedal

The pedal keeps its own editing, but in the editor's terms: anything that can
be done on the pedal comes back to the editor as the same thing, and goes back
again unchanged, unless there's a very good reason. Today `merge` puts
whatever the document can't say into a control's `pedal` field, which the
editor carries along but can't show or change. Each of these should become
something the editor models (or leave the pedal), until `pedal` is gone:

25. **Default channel:** dropped (3, done).
26. **A switch's feedback** (auto, MIDI, off). Done. Auto is the light
   following its gear; MIDI is that and the gear `follows` (7); off is no
   light. The push's, an expression switch's and the encoder's feedback are
   their gear's `follows`. (A switch with MIDI feedback used to show another
   value, 1..126, as that palette color; that's gone (34): color from MIDI
   will be a rig pattern, not built in.)
27. **A CC turned off, and custom on/off messages.** Done. Gear's `on_off`
   has `send_on` and `send_off` lists, sent after the CC, and its `cc` is
   optional. The switch's CC channel "disabled" is an `on_off` with no `cc`;
   its extra message is the gear's `send_on` (and the derived `send_off`).
   The pedal edits the first message; a longer list from the editor keeps
   the rest.
28. **The encoder: relative mode and its starting value.** Done. `"turn":
   "midi", "relative": true` sends each turn as a relative CC (1 up, 127
   down), remembering nothing. The starting value is the knob's in its gear's
   `start.knobs` (none: the range's middle), which the program starts from
   too.
29. **The push: momentary, and notes.** Done for momentary: `press` turns
   gear on and `release` turns it off, as a momentary switch. The push's
   feedback is its gear's `follows` (26). The pedal has no note push (its
   menu offers a CC only), so there's nothing to map; in the editor a push
   sending a note is gear with `send_on` / `send_off` and no `cc`, which runs
   in the program.
30. **Pad mode (MPK).** The one with a reason to wait: the pad map isn't
   captured yet (M5). Until it is, the editor shows a switch in pad mode as
   set up on the pedal ("MPK pad A3") rather than hiding it; then it becomes
   gear.
31. **The boot message.** Done: it is the rig's start steps (10). `merge`
   makes each message a `trigger` of an action on the channel's gear
   (`midi<n>`, made if needed: "CC 119 = 127"), first in `start`; `split`
   writes start steps that only send messages back as the boot message, and
   the program has no start hook then. The System menu's "Boot message" stays
   and edits them. The Clovis preset keeps its Loopy resync this way.

32. **Editing knobs from the footswitches.** Done. Holding a switch with
   knobs to edit (`edit_knobs`, up to 7 since 62; 3 before) still starts it; then two switches
   step the selected knob down and up (one step a press; held, it repeats
   after 400 ms, then faster: 0 to 127 in about 5 s), and with two or more
   knobs one switch each picks a knob. Tapping the blinking held switch
   finishes, and so does a minute without a press (10 s before 62), turn or click. Every other
   switch does nothing meanwhile (a release whose press came first still
   goes out). The encoder still works: a turn steps, a click picks the next
   knob.
   - Where (`rules/knob_edit.nim`, from the board's `rows`): the arrows are
     the right end of the row nearest the player (STD10: 9 down, 10 up), or
     its left end when the held switch is there (6, 7); the knob switches
     sit beside them, skipping the held one; if they don't all fit there they
     go together on the next row out, from the arrows' end (holding 10 with
     three knobs: arrows 6, 7, knobs 1, 2, 3), and are split over rows only
     when no one row has room. Holding 3 on the STD10: 6, 7, 8 are Mix,
     Time, Feedback. Without two free switches at a row's end the encoder
     edits alone; without room for every knob there are no knob switches
     (the encoder's click picks).
   - The screen: the switch strips stay, the arrows show ↺ ↻ (turning the
     value down, up) and blink with the held switch, each knob switch shows
     as much of the knob's name as fits (the selected one lit), the rest are
     blank; between them the
     gear, the knob, its value and a bar. With the strips turned off they
     show while editing anyway. Headless, the LEDs carry it: the arrows
     white, the knob switches in the held switch's color (the selected one
     full, the others half), the held switch blinking, the rest dark.
   - The stream has a KNOB_EDIT event (which switch, which knob), for the
     editor to follow.
33. **A pedal moves the knob being edited.** Done (in the sim; still to
   try with a real expression pedal). While editing knobs, moving an
   expression pedal on a jack set to continuous (a standard jack in
   continuous mode, or a program's jack with steps for its position) sets
   the selected knob, scaled over its range (on its step), and the jack's
   own job waits until editing ends. Decided: no soft takeover. The knob
   takes the pedal's position, but only once the pedal actually moves during
   this editing (past the jack's usual deadband); starting to edit, or
   picking another knob, never applies where the pedal rests, so an
   untouched pedal doesn't matter. Moving it counts as input for the
   timeout. When editing ends the jack's job picks up from where the pedal
   is then: it sends again on the next move, not at once, so a pedal left
   somewhere else after setting a knob doesn't jump its own CC there.
   (`Player.edit_pedal`, `Runtime.edit_set`; `io_core` routes the jacks.)
34. **Colors: the palette is hues; brightness is where a color is used.**
   Done. A palette entry is a color at full brightness (no level), numbered
   1..126 as before; there's no black entry (0 is "none", dark is brightness
   0). A switch has one color: lit at 100% (or its own lit %), unlit the
   same color at the rig's unlit brightness (Display → "Unlit switches",
   default 10%, part of the rig and its fingerprint), unless the switch says
   off, its own %, or another color (at a %). Very low levels keep the
   floor that stops a faint color going dark. The switch record is `color`,
   `lit_level`, `unlit_color`, `unlit_level` (-1 = the rig's); its menu is
   Color, Lit, Unlit (rig / off / a %), Unlit color. Program colors carry a
   brightness (format 8: `0xRRGGBB | (100 - level) << 24`, `"RRGGBB/NN"` in a
   tree); lights take `color` / `level` / `unlit` (SCHEMA-V1.md). Incoming
   CC values other than a switch's on and off values no longer set its
   color: color from MIDI will be a rig pattern, not a built-in.
35. **Events and lights for rig patterns.** Done (program format 9). What
   a hold pedal, a screensaver and a MIDI lightshow need, as primitives the
   editor writes plain steps with, not features:
   - **Any number.** An inbound handler without a number (`on_midi` case or
     a control's `cc` / `pc` / `note` with no `match`) runs for every one;
     it reads the number, the value (velocity) and the channel
     (`{"input": "number" | "value" | "channel"}`). A note off is a note
     with velocity 0.
   - **Touched.** The document's `touched` steps run when anything on the
     pedal is touched: a switch pressed (standard or not), the encoder
     turned or pushed, a pedal moved past its deadband. They run before
     what the touch does. Letting go isn't a touch.
   - **Lights a step sets.** `light` puts a color (a palette number, or
     one from a value, wrapping round the palette) at a brightness (a
     number or from a value) on a switch (a number or from a value), above
     whatever the switch shows, standard switches too; `clear_lights`
     clears one switch or all. In RAM only: a restart or an upload clears
     them. A lit switch doesn't blink.
   - **Timers with their own steps.** The document's `timers` (id, ms,
     steps); `start` (re)starts one, `stop` stops it. A timer whose steps
     start it again repeats.
   - **Held for a time.** A switch's `held` lists (each with its own time,
     the rig's `hold_ms`, 0.5 s, when it doesn't say) and the condition
     `{"held": ms}` ("held at least") are timers the press starts and
     letting go stops: no firmware of their own, and separate from editing
     knobs (2 s, `edit_knobs.hold_ms`).
   - The program has `OP_MOD`, `OP_MAP_WIDE` (a color table),
     `OP_SET_LIGHT`, `OP_CLEAR_LIGHT`, inputs `number` and `channel`, and a
     `touched` entry in its header (`H_TOUCHED`). Setting one memory's list
     from another's value carries it by name.
36. **The pedal's power, battery and brightness, for a rig's steps.** Done
   (program format 10). A screensaver that sleeps on the battery: dark, not
   a light show, back when touched:
   - **Reading the pedal.** `{"pedal": "power"}` (on USB power, or a pedal
     with no battery), `"battery"` (its charge, 0..100; 100 without one),
     `"has_battery"`, `"brightness"` (what it shows now). In conditions and
     anywhere a value comes from (`OP_PEDAL`).
   - **When the power changes.** The document's `power_changed` steps run
     when it goes onto or off power (`H_POWER`), not at power-on or when a
     rig arrives. The battery is found by its probe a few seconds after
     boot, so a pedal started unplugged sees the change then.
   - **Setting the brightness.** `{"op": "set", "pedal": "brightness",
     "value": v}` (`OP_SET_BRIGHTNESS`): the whole pedal's, LEDs and screen,
     instead of every switch's light. It's for now, on core0 only
     (`Engine.brightness_override`): never saved, not a rig edit, not a
     settings change an editor hears of. The pedal's own brightness
     changing (the encoder, setup, an editor's SETTINGS), another such
     step, the rig replaced, or a restart ends it. At 0 the LEDs are off and
     the screen's as faint as it goes (95: it went dark below 40 till then).
   - The example (`dsl/v1/evals/screensaver`) remembers the brightness in a
     memory before it goes dark, and a touch (or plugging in or out) puts it
     back, only if it's still dark (the pedal's own changed meanwhile: that
     stays).
   - Not yet: Play in the editor has no power control (both simulators have
     `setPower`; the sim's MCP has `sim_power`).

Round-trips: labels (14, 15), switches (mode, CC channel and CC, on and off
values, the extra message, feedback, color, lit and unlit), the encoder (range, use,
feedback), the push, expression pedals, the palette (inserting or deleting a
color renumbers the lights, which `merge` reads as they are), Make standard,
the screen settings (unlit brightness among them). test_all's "set on the pedal, read into the editor,
sent back unchanged" holds each menu action to it. What `merge` still puts
in `pedal`: a switch in pad mode (30), nothing else. Round-trips also cover
the encoder's start and relative mode (28), an expression pedal's heel and
toe (11) and the boot message (31).

37. **The streamed lights are the rig's, not the room's.** Done. An EVENT
   frame's LED color (`EV_LED`, SYSEX.md) is the switch's color at its own
   lit or unlit level, before the pedal's overall brightness: what the LEDs
   would show at full brightness. An editor draws the rig's colors, the
   same in a dark room as a bright one, at brightness 0 too. The LEDs
   themselves are as before (`io_core.push_pixels`).

38. **Every frame checked, every request answered, a resend not done twice
   (SysEx protocol 4).** Done. The link to an editor is USB for now, but
   cables and hubs aren't perfect, and before this only an upload's whole
   item had a CRC: a garbled INPUT, SHOW, MODE or SETTINGS_WRITE was done
   garbled or lost unseen.
   - Every frame, both ways, ends in a check: the CRC-32 of cmd, seq and
     body, `num5` (`sysex/codec`: `encode`, `decode_frame`). A garbled frame
     gets NAK 10 (`SE_CHECK`) and nothing is done with it.
   - A command that does something (COMMIT, CLEAR, REBOOT, SUBSCRIBE, INPUT,
     MODE, SHOW, SETTINGS_WRITE) sent again with the same seq and check
     within 3 s gets its first answer again and isn't done again
     (`Receiver.remember`, the last 8): its ACK lost, a press isn't pressed
     twice. BEGIN forgets COMMIT's answers.
   - SUBSCRIBE while subscribed starts the stream over (everything in its
     first frame): an editor that sees a gap (a lost or garbled EVENT frame)
     asks for it, so its lights, jacks and page catch up.
   - The hosts: `sim/pedal-link.mjs` sends a request again (the same frame)
     when its answer is lost or garbled, or on NAK 10, up to 4 times, then
     fails with "The pedal didn't get that. Check the cable.", which the
     editor shows; `pedal.js` sends inputs one at a time and subscribes
     again on a gap; `icapn-upload` and the internal text editor check and
     resend the same way. `sim/connect_selftest.mjs` runs an upload,
     settings, presses (each once) and a read over a cable that drops,
     flips and cuts frames both ways.

39. **The firmware says which build it is; the editor works only with its
   own (SysEx protocol 5).** Done. The editor carries the firmware it was
   built with (the simulator's uf2), and a pedal on any other gets nothing
   but an update or the steps to flash it by hand.
   - `build_pico.sh` hashes what the image is built from (the generated C,
     `csource/`, `lv_conf.h`, the SDK's version) into a build id and writes
     `csource/build/icap_build.h`; `csource/icap_build.c` puts it in the
     image as a tag ("ICAPBLD1", the id, the version) that
     `sim/firmware.mjs` finds in a uf2, and `hal.build_id` reads.
   - INFO (`SYSEX.md`) says the build id at 51 and firmware flags at 56 (it
     can update over SysEx, a trial, the slot); the rig's id moved to 57.
     `decode_info` and `PedalLink.decodeInfo` read both; the JS one reads an
     older pedal's protocol and version too.
   - `pedal.js` adopts a pedal on another build in state `'firmware'` (no
     sync, no stream, every call refused); the editor's dialog shows both
     builds, Update (when the pedal can take one) and the download with the
     BOOTSEL steps (`PEDAL-CONNECT.md`). `connect_selftest` and
     `editor_connect_selftest` cover it.
40. **MIDI learn (MIDI Teach since 44): the pedal sends the rig's messages for gear to learn.** Done.
   Gear that learns MIDI takes the messages the rig sends as its own, with
   nothing set up on the gear.
   - On the pedal: Setup > MIDI learn, then all gear or one, then each message
     in turn: its gear and part, "Start MIDI learn on your gear, then send:",
     the message itself, large ("CC 25 = 127"), and its channel and output, so
     it can be checked first. Push sends it; "Sent" shows a moment, then the
     next comes up. Turning goes on or back (back to send one again), and a
     hold leaves. The footswitches do the same, laid out as knob editing's:
     its arrows go back and on, the switch beside them sends, the next one is
     Done. They play nothing meanwhile.
   - The list (`ui/learn.nim`): the rig's, then the pedal's own standard
     controls' messages that it doesn't already send. The rig's is in
     controls.json (`learn`, so it's in the fingerprint), packed into one
     string (a line per entry: the pedal keeps a config several times over,
     and its heap is small), made by the split
     (`rules/learn_table.nim`) from the document's gear: a toggle's on, each
     option a list sends by CC (or by messages of its own; options sent by
     program change are left out, as gear recalls those by number), a knob's
     CC at the middle of its range, an action's messages. A Memory sends
     nothing, so it has none. A part of a toggle is named with it ("Reverb
     Mix"). A rig its records say all of carries none: the pedal offers its
     records' own.
   - From the editor: a gear's panel has "MIDI learn…", which lists its
     messages, each with Send, and "Step through on the pedal", which puts each
     on the pedal's screen (SHOW 8) as it goes: Back, Send, Skip, Done. The
     pedal (or the simulated one, with none connected) sends them
     (SEND_MIDI), on the gear's channel and output.
   - The editor refuses a rig whose config is over the pedal's 16 KB, saying
     so, rather than leave it to the pedal's NAK.
   - A config upload's peak on the heap is lower: saving it to flash no
     longer copies it on the heap first (`flash_write_framed`), and the copy
     it arrived as is freed once read. A second upload of a large rig ran the
     heap out (a panic: the pedal stopped answering), and the list's few
     hundred bytes were enough to tip the demo rig over. A config near 15 KB
     still does, as before this change: the upload holds several copies of it
     at once.
   - `test_all` (the walkthrough, the list, the pedal's two cores),
     `test_editor_model` (the table, the split) and `sim/learn_selftest.mjs`
     (both engines) cover it.

41. **The editor updates the pedal's firmware over SysEx (design B).** Done,
   verified on the emulator and in host tests; not yet on a real pedal. The
   first flash is by hand, with a new image: boot2 and a bootloader in the
   first 64 KB, the app linked for slot A (0x010000) and for slot B
   (0x100000), and a slot record at 0x1F0000 (`SYSEX-DFU.md`, "As built").
   - `build_pico.sh` builds the bootloader (`src/icap_boot.nim`), links the
     app once per slot, and `tools/mkimage.py` makes `icaptain.uf2` of all of
     it. Rules and config stay where they were.
   - The bootloader (`dfu/boot_flow.nim`) starts the active slot; a new
     firmware on trial under the watchdog, counted in the record, and after
     three boots without confirming, the one before.
   - SysEx target 4 (`SYSEX.md`): written to the slot not running as it
     comes (`dfu/receive.nim`: that slot marked invalid first, erased a sector
     at a time, its vectors checked, its CRC checked as it came and again from
     flash), then a TRIAL record and a restart. The firmware confirms itself at
     the first HELLO or after 30 s; a crash on trial restarts through the
     watchdog instead of BOOTSEL.
   - `pedal.update()` and the editor's firmware dialog: Update the pedal, a
     progress bar, found again on the new build; a pulled cable, a refusal or
     a firmware that didn't start each say so, with the old one still running.
   - nemu: `flashWrites` (the ROM's flash erase/program, the watchdog's
     restart), off by default. `sim/dfu_selftest.mjs`; `tests/test_dfu.nim`
     reworked (the scoping's watchdog-scratch trial counter and >2 MB map are
     gone).

42. **Gear and controls send everywhere: no "Sends to" (5 reverted).** Done.
   A per-gear `output` asked something nothing in a rig can know (how the
   pedal is wired: a radio or not, a DIN jack that's driven or not), and a
   wrong answer silenced gear without a word. Now:
   - the document's gear has no `output` (an `output` key is ignored, so a
     document written for the old format still lowers);
   - the pedal's control records have none, and no control's menu has a
     "Sends to" row; a record's old `output` is ignored, and `merge` drops it;
   - every control and every gear message goes everywhere the pedal sends:
     USB, and the radio to a Mate when it's on (the pedal-wide "Radio on");
   - MIDI learn's list (`controls.json` `learn`) loses its output column:
     `gear TAB part TAB messages`; its screen says "Channel 1".
   The program still carries a message's ports (the compiler always writes
   everywhere) and SEND_MIDI keeps its output byte, so neither format
   changed. Also in the document: a Memory is gear with no `channel` (no
   `"memory": true`), and a knob with no CC is a plain number on any gear
   (`dsl/SCHEMA-V1.md` §2, §4).

43. **The pedal's config is binary; an upload never runs it out of heap.** Done.
   - The editor's second upload in a session made the pedal stop answering:
     both cores panicked out of heap in the config COMMIT (core0 in
     `store_upload`, core1 copying the uploaded config). Steady use was ~79 KB
     of the 157 KB heap and a commit needed as much again, nearly all copies
     of the advanced source (one per Config copy, INFO's read cache, the
     receiver's buffer and its text copy, the sections, the parser's copy, the
     flash blob). Now a core's Config copies share one source (core1 holds a
     stand-in: refcounts aren't atomic), uploads are moved, not copied, INFO
     and the fingerprint are hashed as they're made, and the old config goes
     before the new one is saved.
   - core0's 8 KB stack overflowed into the heap's top (10.5 KB deep on an
     upload, 9.3 KB at boot: IoApp/UiApp temporaries in main's frame). They're
     built in place: 3 KB and 2.3 KB.
   - The config the pedal stores and exchanges (SysEx target 2, its flash
     region) is binary (`config_io.nim`; SYSEX.md "The config's binary
     form"): versioned by a hash of its types, CRC-checked, read a record at
     a time. The pedal has no JSON parser any more; the editor and `rulesc`
     convert (`config_json.nim`, `build_blob`/`blob_parts`), and `rulesc merge
     pedal.cfg` prints a pedal's config as a document. The fingerprint is
     FNV-1a over the rig's part in binary. SysEx protocol 6.
   - A config as big as the pedal takes (16 KB), uploaded again and again:
     at most 85 KB in use at once and a heap break of 118 KB of 158 KB
     (`node sim/upload_heap_selftest.mjs`).

44. **MIDI Teach; its switches lit as labeled; the simulated pedal navigates.** Done.
   - MIDI learn is called MIDI Teach wherever it's seen: Setup's row and its
     screens, the editor's gear panel and its dialog. The screen still asks
     to "Start MIDI learn on your gear" (the gear's own mode).
   - Its footswitches' LEDs match their cells on screen: the arrows blue,
     SEND green, DONE red (DONE's cell was gray), the rest dark. One color
     per role (`learn.role_rgb`) for both; core1 hands core0 each switch's
     color (`LedBase` LB_EACH). Knob editing's arrow LEDs are blue too, as
     their cells (they were white).
   - Display's values fit while they're edited (bold 18 between `< >`):
     MIDI log "both" (was "sent and received", 200 px against ~147),
     Status "on change" (was "when it changes", 189 against ~161).
   - SHOW release kind 1 (`RELEASE_STAY`): unlock and stay on the screen
     up, so the menus carry on from it (a SHOW it arrives with in one go is
     still gone to first). Editing in the editor, touching its simulated
     pedal lets it go where it is instead of holding it home, out of setup:
     setup and every menu are reachable in Edit and Play. Selecting a
     control still shows its screen until the sim is touched.
   - The editor's simulated pedal: a Home button (⌂, a plain release: home,
     unlocked); its screen is the encoder (scroll turns it, one detent per
     12 px, up turning it clockwise, at most 6 from one event; click pushes; holding
     holds, timed by the pedal). The editor lets the pedal go before its
     own first input, so that detent or push isn't lost to the lock.
   - Nothing on the pedal is blocked in the sim: it has no firmware-update
     or pairing item in its menus (the update runs from the editor), and
     Load preset or Factory reset only change the sim until the editor next
     sends it the document.

45. **The editor and the pedal's menus, both changing the rig, don't fight.** Done.
   On a real pedal (the owner's test of 25bd95c), changing settings in the
   pedal's menus while connected kept showing "connect the editor", undid
   changes and ended the value being edited. The causes, reproduced by
   `node sim/editor_sync_selftest.mjs` on the build before this:
   - **An echo.** The editor took the pedal's change, then sent it straight
     back: a rig read back and split again isn't the same bytes (merge spells
     the standard switches out as gear, into the advanced source), so its
     fingerprint differed, and that upload carried a new program too.
   - **The program before its config.** Each upload sent the program, then
     the config; between them the program didn't fit the config, so the
     pedal said "Advanced: connect the editor" for as long as the config took
     (~300 ms of every echo, and of every change sent from the editor).
   - **An older rig over a newer one.** The echo, read at one detent, could
     land after the next: the editor's upload undid it, and replacing the
     config ended the value being edited.
   What changed:
   - **Someone using the menus** (a value being changed, a name, a color, a
     question, MIDI Teach, or a menu touched in the last 2.5 s: core1's
     `UiApp.busy`, in `UiState`): a rig upload is refused, NAK 11 (`SE_BUSY`)
     at BEGIN, or at COMMIT if they started meanwhile, and INFO's flag 3 says
     so. The editor sends it again every second till they're done.
   - **The config first, then the program**, and after either half the
     advanced controls wait for the other (`rest_until`: a session's 10 s,
     and longer while the menus hold it off) instead of saying they're
     broken. INFO's flag 4 is that "connect the editor" (`rules_broken`).
   - **The rig it has, sent again**, changes nothing but which version it's
     synced to: no config replaced, no log line, the menus untouched.
   - The editor (`main/live.nim`'s `Live`, the same for the pedal and for its own
     simulator, whose menus now come back too) never splits a rig it took to
     send it back: it sends what the pedal holds for it, once the menus are
     free and only the config, which the pedal takes as "in step" (synced to
     that version, not edited) and nothing more. It takes a change the pedal made before sending its own. Its
     change waiting for the pedal's menus, and one made there meanwhile, are
     merged setting by setting (`rig.merge_rig`; a setting both changed is
     the pedal's: PEDAL-CONNECT.md, "Kept in step"). A run of the pedal's
     changes (a value turned several detents) is one undo step. pedal.js
     doesn't send a program the pedal holds already.

46. **The home screen's status reads from a stage; Status "off".** Done.
   - Two new fonts: Montserrat Bold 28 and 40 (`csource/icap_font_bold_28.c`,
     `_40.c`, made with lv_font_conv like the 14 and 18; ASCII only). The
     firmware grows about 50 KB (624 to 675 KB of the 960 KB slot).
   - MIDI log on, Status "always": the band above the log is 34 px tall and
     its text 28 bold (18 bold when the line doesn't fit, rather than "...");
     the log keeps 6 lines with the switches shown, 9 without (was 10).
   - Otherwise the status is large between the switch rows: 40 bold, or 28
     bold when 40 takes more than three lines or more room than there is
     (`render.fit_status`; a line too wide wraps and counts as more). In the
     log's place with the log off; with it on and Status "on change", over
     the whole log while something changes (it was a two-line band at the
     log's top), then the log again.
   - Status "off" (`SS_OFF`, document `display.status: "off"`): never shown,
     not even while a knob moves or the page changes; with the log off the
     rig's name stands there instead. The Display menu cycles always, on
     change, off. The config's layout hash changes with the enum, so a config
     saved by an older build is refused (set up again from the editor).
   - Knob editing: the knob's name in 28 bold (18 when it doesn't fit, then
     "..."), its value in 40 bold (28 if ever too wide).
   - MIDI Teach keeps its 28 px message: at 40 bold "CC 127 = 127" (245 px)
     and the Note messages (up to 282) don't fit its 232 px, and the screen
     has no height to spare for a taller line.

47. **Mirror mode's groundwork; a USB throughput test.** Done (the spike: MIRROR.md).
   - `xcore` has link modes: live (as before), record (everything a core1
     pass takes is kept and handed to the mirror's recorder as the pass
     ends) and replay (core1 alone, on recorded passes; its sends go
     nowhere). The pedal runs live; nothing records on it yet.
   - The record stream's codec (`mirror.nim`), and the host engine's mirror
     (`icap_mirror_record`, `icap_mirror_boot`, `icap_mirror_feed`):
     `sim/host/mirror_selftest.mjs` runs a whole pedal and a core1-only copy
     on its stream in lockstep, comparing state and framebuffer every pass.
   - The hold ring's progress is integer (`Ui.hold_percent`).
   - MIRROR_TEST (SYSEX.md, 0x27): the pedal streams a test pattern back as
     MIRROR frames (0x46) at the lowest priority, a whole frame only when
     USB takes it at once (`usb.midi_try_write`: never waits; the rest of a
     started frame goes before anything else). Measured from Chrome by
     `web/tools/mirror-throughput.html`; `sim/mirror_bench.mjs` on the
     simulators.

48. **Knob editing: each knob in its own color.** Done.
   - A fixed list of eight (`knob_edit.KnobRgbs`: orange, teal, magenta,
     yellow, violet, green, white, lime; cycled past eight), given in order
     from the switch's first knob, so a rig always shows a knob in the same
     color. Not assignable. None is the arrows' blue or a Done red, and the
     first three are far apart.
   - A knob's switch LED: its color at 100 when it's the selected knob, 5
     otherwise (`knob_level`; 20 was too close to full on a real pedal, since
     the eye sees an LED's 20% as about half), through `led_of` and then the pedal's
     brightness like every light (the knobs were the held switch's hue,
     the others at half).
   - On screen its cell is that color the same way, the others at 20
     (`knob_screen_level`, `screen_of`, as a
     switch's cell at that brightness; it was white when selected, gray
     otherwise), and the value bar is the selected knob's color (it was
     always the accent blue). The editor's knob layout shows each knob's
     switch in its color too.
   - The arrows are steady now, their LEDs and their cells' ↺ ↻ (the icons
     blinked); only the held switch blinks.
   - Holding a switch toward knob editing shows a ring as holding the
     encoder for setup does (the same ring, hidden for the first 400 ms so a
     tap never flashes it, full as the hold comes), with a knob in it
     (`glyphs.KnobIcon`), filling in the switch's color lit: the brightest
     color its light shows (`runtime.lit_look`, read from its light's
     constants, so the color it has lit even while it's dark), the accent
     when it has none. Only for a hold that opens knob editing (a switch with
     knobs to edit, `edits_on_hold`): other holds show nothing. Let go early
     and it's gone. core0 works it out (`Player.edit_hold`) and sends it in
     the status block (`knob_hold_sw`, `_pct`, `_look`); core1 draws it.

49. **Faster uploads and firmware updates: 1 KB DATA, four in flight (SysEx protocol 7).** Done,
   verified on the emulator and in host tests; not yet timed on a real pedal.
   - DATA carries up to 1 KB (INFO's chunk, offset 1: 1024, four flash
     pages; any less is taken too), and a host may send INFO's window of them
     ahead of their ACKs (offset 57: 4 to a HELLO over USB, 1 over the
     radio; the rig's id moved to 58). Each ACK says how much the pedal has;
     a lost or garbled one goes back to the first unanswered (go-back-N). The
     pedal still takes only the DATA at its offset and ACKs again one it has,
     so nothing's written twice or out of order. Frames are up to 1200 bytes.
   - No buffer for the window on the pedal: it takes everything TinyUSB holds
     each pass (its RX FIFO 512 bytes now, `MIDI_IN_BYTES`), and handles each
     whole frame that pass; TinyUSB re-arms its OUT endpoint only with room,
     so while the pedal erases or programs flash the host is NAKed at the USB
     level. The SysEx assemblers are static (MAX_FRAME each), not seqs on the
     heap. Heap and stack as before (`upload_heap_selftest`, which now sends
     a firmware's DATA too).
   - The editor (`PedalLink.sendData`, `pedal.js` `upload` and `update`) sends
     at the pace INFO says: a pedal on protocol 6 (the firmware before) gets
     256 bytes one at a time, so the editor still updates it
     (`sim/dfu_selftest.mjs`, from `build/old-firmware.uf2`:
     `sim/old_firmware.sh`). The update logs its time and KB/s to the console.
     READ stays 256 bytes a frame. `icapn-upload` and the internal text
     editor still send 256 bytes one at a time, which every protocol takes.
   - On the emulator, an update's sending went from 53.4 s to 6.2 s (2,669
     frames to 668); a real pedal should go from ~34-53 s to ~26 s, the rest
     being USB's rate and the flash's erases (`SYSEX-DFU.md`, "How long it
     takes").

50. **Mirror mode: the editor shows a connected pedal's screen, live.** Done,
   verified on the emulator (the real uf2 against the editor's host engine)
   and in host tests; not yet on a real pedal.
   - When an editor asks (MIRROR_SUB, SYSEX.md), core1 records every pass it
     runs (what it took from core0, and its clock) into a 4 KB ring; core0
     sends it on as MIRROR frames at the lowest priority (one a pass, only
     when USB takes it at once). With no editor nothing's recorded.
   - A stream starts with core1's configs and log sent ahead a piece a pass,
     then a snapshot of its whole model (SYNC), so the editor can join at any
     time; at that pass both ends start drawing over (the pedal redraws its
     whole screen once: a list's scroll may move to show its selection). A
     full ring breaks the stream (GAP) and the pedal starts a new one; the
     editor asks for a new one when a frame goes missing or comes garbled.
     A CHECK each second (the frame signature and a hash of the model) shows
     a copy that's drifted; it asks for a new start.
   - The editor runs the mirror on its host engine (the same build as the
     firmware it carries, so only when the pedal runs that firmware), where
     the simulator's screen was; its buttons and the screen (scroll, click)
     drive the pedal. It dims with the pedal's backlight: the EVENT stream
     has the backlight (event 12).
   - Costs: ~24 KB of flash (707 KB the app), ~6 KB of RAM (the 4 KB ring);
     core1 +0.2% of a core while mirrored (a CHECK's hash once a second),
     ~70 ms of core1 spread over the second a stream starts. The stream is
     ~0.2-0.6 KB/s, ~1 KB/s in a MIDI flood, ~2-3 KB to start
     (`sim/mirror_perf.mjs`, MIRROR.md).

51. **PAGE: the editor's page tabs move a pedal (SysEx protocol 8).** Done,
   verified in host tests and on both simulator engines (a real pedal over the
   fake cable); not yet on a real pedal.
   - The editor has one mode now: the pedal is always live and playing, and
     its page is the editor's (`ADVANCED-EDITOR.md`, "The pedal"). The
     simulator's page tabs used to go through a CC the editor added to the
     rig it ran (CC 102 + k on channel 16), which a real pedal's rig never
     had. PAGE (0x29, `page num2`) goes to a page of the rig for both, and
     the editor's simulator runs exactly the rig a pedal gets.
   - `Runtime.set_page`: straight to a page, as a "Go to page" step leaves it
     (the page memory), not a touch. NAK 8 with no program, one page, or a
     page the rig doesn't have; ACK with the page otherwise (there already:
     nothing changes). Answered again, not done again, when sent again.
   - Protocol 8 (INFO offset 0); nothing else in INFO or the stream moved.
     The editor works only with the firmware it carries (its build id), so a
     pedal on protocol 7 gets the update dialog as before
     (`sim/dfu_selftest.mjs` updates one on protocol 6).
   - The firmware's MODE editing and SHOW stay as they were; the editor no
     longer puts a pedal in editing mode or shows it the selected control.

52. **DO: the editor's Play applies a group, or flips gear (SysEx protocol 9).**
   Done, verified in host tests and on both simulator engines (a real pedal
   over the fake cable); not yet on a real pedal.
   - In the editor's Play setting a click on a group applies it, and on gear
     with one on/off part flips it, on the pedal (`ADVANCED-EDITOR.md`, "The
     pedal"). DO (0x2A: what, id) does it as a step would: what 0 applies a
     group by its id, what 1 flips an on/off memory (`<gear>.<part>`). The
     memory, the MIDI (the toggle's CC, its `send_on` / `send_off`; all a
     group lists), the lights and the status follow. Not a touch.
   - Program format 11: an `applies` block (`H_APPLIES`, header slot 34) holds
     each group's steps by its id, lowered as an `apply` step is
     (`rules/v1.nim`: the tree's `applies`). A group that can't be lowered is
     left out (nothing else stops for it). `Runtime.apply_group`,
     `Runtime.toggle_memory`.
   - NAK 8 with no program or an id it doesn't have. Gear a standard switch
     toggles isn't the program's: the editor presses that switch instead.
   - Protocol 9 (INFO offset 0). An older pedal gets the update dialog, as
     for 8.
   - The heap, on the way: the band rig's program grew 282 bytes (its groups'
     steps), and `sim/upload_heap_selftest.mjs` then broke its 16 KB of room
     (the break 135 KB of 147 KB): heap fragmentation around a config upload,
     not the program. `config_blob` grew its 16 KB string a byte at a time
     (copied as it went, half as much again at the end); it's now made at its
     size (measured first). The emulator's program kept in RAM (no flash
     writes there) is freed before the new one is copied. The break is now
     111 KB.
53. **USB to gear: the pedal as a USB host (USB-HOST.md).** Done in the
   firmware, the editor and the simulators; the USB host side not yet on
   hardware (it needs a VBUS switch and CC wiring a stock STD10 lacks).
   - A pedal setting, `usb_role` (SETTINGS number 10, `"computer"` /
     `"gear"` in system.json): what the port is from the next power-on. A
     computer: a USB device as before. Gear: the USB host of one USB MIDI
     class-compliant device (a modeler), its MIDI out to the device and the
     device's MIDI in as USB MIDI in (log, rules, thru); no editor, mirror,
     firmware update or CDC serial then (SysEx over USB unanswered).
   - On the pedal: MIDI, "USB connects to" (computer / gear); a change says
     "Takes effect on restart" and offers "Restart now" (core1 sends
     CMD_RESTART; core0 saves the config, then restarts). In gear mode the
     menu shows the device ("Gear: <name>", "none", "(not MIDI)") and the way
     back. In the editor: Pedal settings, "USB connects to: Computer / Gear",
     with when it takes effect and how to come back.
   - A switch held while powering on sets it, and it's kept (saved): 1 a
     computer, 6 gear, both a computer. Nothing used switches held at
     power-on before (the bootloader reads none; BOOTSEL is the pads, the
     1200-baud touch or a hard fault); a switch held then no longer plays
     its release (or its press) either.
   - Gear mode at power-on: a notice over the home screen for 8 s ("USB:
     gear mode / Computer: hold 1 at power-on") and log lines (EV_USB:
     gear mode, which switch chose it, attached, detached, no MIDI); a
     device's name (its product string) over the home screen when it's
     attached, and in the status (core1's `Ui.gear_name`).
   - TinyUSB 0.18 (Pico SDK 2.1.1) builds both stacks; port 0 starts as one
     at power-on, after the config's read (`Hal.usb_start`, no longer the end
     of `Hal.init`). It has no MIDI host class, so `csource/icap_midi_host.c`
     is one (an application class driver). Board descriptor: `usb_vbus_en`
     (TBD on the STD10, none on the DIY demo), the port's 5 V switch.
   - The config's layout hash changes (a field in SystemConfig), so a config
     saved by an older build is refused (set up again from the editor).
   - Costs: +23 KB flash (733 KB the app), +2.5 KB static RAM (and 0.9 KB of
     heap in gear mode only), so 2.5 KB less heap. upload_heap_selftest
     passes (its break at most 109 of 145 KB), but its break swings by
     tens of KB from build to build (the heap's fragments): on the build
     before DO it was 131 KB, and the one before this change met the
     test's 16 KB to spare exactly, to the byte.
   - Tests: test_all (`tests/test_usb_role.nim`: the setting, the switches
     held at power-on, gear mode's SysEx and log, a device's name, Restart
     now, the menus, core1's notice), test_connect (SETTINGS has 10),
     test_connect_editor (the row), `sim/usb_role_selftest.mjs` (power-on
     to power-on on the emulator, flash writes on).
   - Later the same day: the menu row is a toggle, "USB host mode" (on is
     gear; the editor's a checkbox, SETTINGS 10 still 0/1), the power-on
     notice says "USB host mode / Off: hold 1 at power-on" for 3 s, and a
     USB mark stays in the title bar left of the battery while it's on.
     In gear mode USB-to-USB thru is off (it sent the device its own MIDI
     back). First run on hardware: a stock STD10 drove a Pocket Master.
   - The USB mark is dim until a MIDI device is attached, then bright, so
     the title bar says whether the gear connected.
54. **What the rig doesn't use sends nothing.** Done. The editor shows a
   switch or an expression pedal with nothing bound as doing nothing, but an
   upload left the pedal's own record for it, so a fresh pedal's jacks still
   sent CC 25 and 26 (and a switch its default CC). Now `rules/document.split`
   makes every switch and jack the document doesn't mention, or gives
   nothing to do, disabled; what it would send (and a jack's calibration)
   stays on the pedal, and `merge` reads a disabled one back as unbound.
   Jacks gain a mode for it, `EXP_DISABLED` ("disabled" in JSON; Mode on the
   pedal cycles through it, and hides Channel and CC while it's chosen).

55. **The editor's hold button: what holding the push does, at once (SysEx
    protocol 10).** Done, verified in host tests and on both simulator engines
    (a real pedal over the fake cable); not yet on a real pedal.
   - Under the pedal's screen in the editor, ⌂ (a SHOW release: home) goes;
     in its place a button does what holding the encoder's push does, at
     once: no hold ring, no second's wait. Home, it shows a gear (Settings)
     and opens setup; anywhere else an arrow (Back) and goes back, or
     cancels the keyboard or a confirm, or ends a value being changed.
   - INPUT kind 5 (`INPUT_HOLD`): core0 hands core1 a new input,
     `IN_ENC_HOLD`, which runs `Ui.fire_hold`, the action `poll_hold` fires
     when a hold runs its time (factored out of it). It does nothing where a
     hold leads nowhere: MODE editing, a screen held by SHOW, the editor's
     MIDI Teach. A press under way then lets go without a click.
   - EVENT 13: the screen, 0 home, 1 elsewhere, at first and when it
     changes. Core0 has core1's screen already (`UiState.screen`); nothing
     new crosses between the cores.
   - Mirror mode: INPUT records carry the kind in 3 bits (down moves to bit
     3); the stream's format is 3 (in its layout hash), so a mirror of an
     older pedal's stream is refused, as for any layout change.
   - Protocol 10 (INFO offset 0). An older pedal gets the update dialog, as
     for 9; the editor shows the gear until a stream says otherwise.

56. **The pedal's menus: the rig, and the pedal's own.** Done. Setup
    follows `rig.nim`'s split: **Rig**, then the pedal's own **MIDI**,
    **Display** and **System**.
   - **Rig** (its title is the rig's name; "Rig" if it has none): Controls,
     MIDI Teach, Palette, Switches, Status, MIDI log, Unlit switches,
     Encoder, Boot message, New rig. Switches, Status, MIDI log and Unlit
     switches were Display's; Encoder and Boot message System's; Controls,
     Palette and MIDI Teach were Setup's own rows.
   - **MIDI** as it was (USB host mode, thru, Wireless, Wireless ID);
     **Display**: Brightness, Battery meter; **System**: About, Charge
     battery, Factory reset, Hardware probe.
   - **New rig** takes System's Load preset: the three profiles
     ("Palette (host-driven)", "Simple / local", "Pad (MPK)") and Gear
     preset. Each now asks first (a profile: "Change every switch?"; a gear
     preset: "Replace this rig?"), then goes home as before. Its screen was
     "Pick a starting point" (`SC_FIRSTRUN`, now `SC_NEW_RIG`); nothing
     showed it at first boot (a fresh pedal starts on the Clovis rig), only
     Load preset. Save rig and Load rig (several rigs on the pedal) wait on
     the flash-size decision.
   - **A gear preset is a whole new rig**: it no longer carries the old
     rig's encoder use, home screen (switches, status, MIDI log) or unlit
     brightness over (they're the rig's: the Clovis preset's faint 1%
     tell-tales now come with it), and it keeps what it used to drop: each
     jack's calibration (`rig.keep_pedal_own`). The pedal's own settings and
     the sync bookkeeping stay, as before. The profiles still change only
     the switches.
   - **Factory reset** still resets everything, the rig and the pedal's
     own; its confirm says so.
   - The fingerprint needed no change: it counts every Rig row's setting
     (log MIDI included) and none of the others'. `tests/test_all.nim`
     ("setup: the rig, and the pedal's own") changes each row and checks
     which side moved, and that every rig field of `system.json` has a row
     (the name: Rig's title).
   - SHOW (SYSEX.md) is unchanged on the wire and goes the menus' way:
     palette, the controls list, a control and MIDI Teach through Rig;
     display and system from Setup. The editor's "Pedal settings" panel is
     "Settings" (the rig's, and the pedal's own under "On this pedal").

57. **Pads: Akai's pad color messages (PADS.md).** Done, verified in host
    tests and on both simulator engines; not yet with Loopy Pro or a real MPK.
   - A pad switch is momentary: Note On (velocity 127) on its pad's note when
     pressed, Note Off when let go, on its own channel (it was a toggle,
     sending velocity 0 on the second press). The pedal's menu for a pad
     switch has Channel under Pad (10 when a switch becomes a pad; the "Pad
     (MPK)" profile sets 10 too). The record is unchanged (`channel`, `pad`).
   - A Note On on a pad switch's note, on any channel, colors it: Akai's
     palette (`pad.PAD_PALETTE`) by velocity, the channel solid at a
     brightness, pulsing or blinking; velocity 0 or a Note Off: dark. The
     LED, the screen's cell and EVENT's LEDs show it at the pedal's
     brightness (the rig's palette and unlit brightness don't apply); dark
     until the computer sends one, the label shown as ever.
   - MIDI real-time messages come in now (`HalMidiIn.realtime`: Clock,
     Start, Continue, Stop, on every HAL): core0 keeps the beat
     (`PadClock`, else 120 BPM) and hands it to core1 in the status
     (`Status.pad_beat`), so both animate a pad alike. A pad's color crosses
     in `sw_rgb` as a code below -1 (`pad_code`) that each side resolves at
     the moment it draws (`look_now`). The status layout changed, so a mirror
     of an older pedal's stream is refused (its layout hash), as for any
     layout change.
   - Config and program formats are unchanged.

58. **Pads in a rig's program (program format 13).** Done, verified in host
    tests and on both simulator engines.
   - A pad that's read (a light, a condition) or has steps of its own is a
     memory (`<gear>.<pad>`, an int: the channel's behavior times 128 plus
     the velocity, 0 dark), set by a note handler on any channel; its steps,
     When its color changes, run when that changes it. `press` sends Note On
     and, when the control is let go, Note Off (as an action's release).
     Lowering makes all of it from v0.2 nodes (`scale` stands in for the
     multiply).
   - A color expression's value below -1 is a pad's color (`pad.pad_code`):
     core0 draws the LED on the beat (`Player.switch_led`'s `beat`), core1
     and a mirror the screen's cell (`look_now`), as for a standard pad
     switch; the label is the program's (`Engine.runs_rules`).
   - FORMAT_VERSION 13 for that meaning: older firmware refuses the program
     ("unsupported version"), and the editor, carrying a newer build, offers
     the update on Connect as for any build.

59. **Saved rigs on the pedal; the second flash layout (640 KB slots); New
    rig is the factory rig (SysEx protocol 11).** Done, verified in host tests
    and on both simulator engines (nemu with `flashWrites` for the flash);
    not yet on a real pedal.
   - **The flash's second layout** (`dfu/layout.nim`, `SYSEX-DFU.md`): the app
     slots are 640 KB (A at 0x010000, B at 0x0B0000; the app is ~510 KB), the
     slot record moves to 0x1F6000, and 18 saved-rig slots of 36 KB sit at
     0x150000, all in 2 MB. Rules and config don't move. The link fails if the
     app outgrows a slot; the build says how much is to spare.
   - **Never across layouts.** A firmware is now target 6 (it was 4), and
     INFO's firmware flags say the layout (bit 4) and that it keeps rigs
     (bit 5). Neither firmware takes the other's target (NAK 8), and the
     editor never offers an update to a pedal on the first layout: it says
     to flash it by hand, once (rig and settings kept). After that, updates
     over USB as before.
   - **Setup > Rig: New rig, Save rig, Load rig.** Save rig keeps the rig
     (the rig's part of the config, which rig it is, and its program if it's
     the rig's) under its name: a new name at once, one already saved after
     "Replace the saved rig?", and with every slot taken "No room: delete
     one?" (Yes opens Load rig's list). Load rig lists them by name; one
     opens with Load ("Load this rig?": it takes this one's place, the
     pedal's own settings and calibration stay) and Delete ("Delete this
     rig?"). Home says how it went ("Rig saved", "Rig loaded", "No room to
     save it", "couldn't be saved/loaded"). A loaded rig is that rig again:
     its id, and the version it was synced to.
   - **Power loss**: a saved rig's header (with its own CRC) is written last,
     after the bundle is written and read back against its CRC; a slot
     without a whole header is free. A rig saved over one of its name goes
     into a free slot first, the old one deleted after (both there, the
     newer listed, if cut between). Deleting programs a mark (no erase).
   - **SysEx** (`SYSEX.md`, "Saved rigs"): RIGS lists them (RIG_LIST),
     READ and CLEAR of 32 + slot read and delete one, target 5 saves one
     (BEGIN's extra byte: a slot it may replace), NAK 12 when there's no
     room. The editor's rigs menu has "On the pedal" while one's connected:
     open one, Save this rig on the pedal, delete one (with Undo).
   - **New rig is one plain starting rig**: the factory rig (what Factory
     reset gives, Clovis), keeping the pedal's own settings, calibration and
     which rig it is, after "Start a new rig?". The profiles (Palette
     (host-driven), Simple / local, Pad (MPK)) and the gear presets (Loopy
     generic, Clovis Comet, and the listed-but-empty ones) are gone, with
     their menus (`presets.nim` is `factory.nim`: the factory rig only).
     First boot, Factory reset, the mirror's first-run rig and the editor
     didn't use them.
   - Not on the ESP32-S3 (its HAL keeps none: INFO's bit 5 is off, and Rig
     has no Save rig or Load rig); it still updates as before (its target is
     6 now too: an editor from before can't update it).
   - Config and program formats are unchanged.

60. **The STD10's DIN jacks.** Done, checked on a pedal with a cable from
    its DIN OUT to its DIN IN.
   - They're the radio's UART: GP16 drives DIN OUT (as well as the radio),
     and DIN IN reaches GP17 (as the radio does). `probe/src/dinloop.nim`
     found it: GP17 followed GP16 through the cable, and every byte 0..255
     sent at 31250 came back, the radio asleep or awake. (The earlier
     `dinout` probe had concluded GP16 didn't reach the jack; it was wrong.)
   - The STD10's board descriptor says so (`din`: GP16/GP17,
     `din_shares_radio`), so its descriptor (READ target 3) has `din` on and
     the editor offers "Thru: DIN and USB". What goes to DIN is written once
     (the radio's write carries it); what's heard on that wire is reported as
     radio and DIN (EVENT 6's route: it may be either).
   - DIN thru (`thru_din`, a setting already in the menus) is done: what's
     heard on DIN or the radio goes to USB, and USB's to DIN and the radio, in
     gear mode too. Off by default.
   - Formats and the protocol are unchanged.


61. **New defaults.** Done.
   - A new pedal (and Factory reset): brightness 100 % (was 70), the radio off
     (was on: DIN still works, it's the radio's UART but not the radio),
     Status "on change" (was "always"); the switches' labels and the MIDI log
     stay on.
   - The factory rig (New rig, first boot) is called "iCap'n" (was "Clovis");
     its switches and palette are as they were.
   - A rig's fingerprint no longer counts the defaults: it hashed the rig
     with the pedal's own settings set to their defaults, so changing a
     default changed every rig's fingerprint; now they're zeroed. Every
     fingerprint changes once (an editor sees a pedal on older firmware as
     holding another rig until it's updated).
   - Formats and the protocol are unchanged; a pedal's stored settings are
     kept (only what isn't stored takes these).

62. **Editing more knobs, for longer.** Done.
   - A switch edits up to 7 knobs from the footswitches (was 3): on the STD10
     that's every switch but the held one and the two arrows, so 7 always get
     a switch each (split over both rows when one hasn't room). On a board
     with fewer free switches than knobs, the encoder's click picks the knob,
     as before. The compiler refuses an 8th; the editor stops offering more
     at 7. A new switch still edits its gear's first three by default.
   - Each knob keeps its own color (`KNOB_RGBS`, eight of them).
   - Editing ends a minute after the last press, turn or click (was 10 s).
   - The status core0 gives core1 holds 7 knob names (was 3): both cores are
     the same build, so no format changes; the mirror's event carries the
     knob's number in 7 bits, as before.

63. **Knob names on their switches.** Done.
   - While a switch edits its knobs, each knob's switch says the name the
     rig gives it there (`edit_knobs` entry's `label`), else the knob's name
     less the words all of that switch's knobs start or end with ("Muff -
     Tone", "Muff - Level", "Muff - Gain": TONE, LEVE, GAIN; "Level - TS",
     "Level - Muff": TS, MUFF). The panel above the bar says the whole name.
   - The program: a param has a short name (`PARAM_WORDS` 8, FORMAT_VERSION
     14); the lowered tree's param `short`. The status core0 gives core1
     carries the short names and the selected knob's whole name.
   - The editor: a box per knob under Hold to edit knobs, the automatic name
     its placeholder.

64. **Knob editing: the rig places the switches; the held one's color.** Done.
   - A rig can say which footswitches are the arrows (a switch's
     `edit_arrows`) and which picks each knob (an `edit_knobs` entry's
     `switch`). What it doesn't say, or names a switch the board hasn't or
     the held one, the board's places fill (`knob_edit.arranged`); knobs that
     don't all get a switch get none, as before. The program: a param's
     switch and a control's arrows (`PARAM_WORDS` 9, `CONTROL_WORDS` 15;
     still FORMAT_VERSION 14, unreleased).
   - A knob's color of its own (an `edit_knobs` entry's `color`, a palette
     number; the program has it as RGB, `PARAM_WORDS` 11), else its place's
     (`knob_rgb`); the status carries each knob's to core1 (`edit_rgbs`).
   - The editor: one list, `[x] (color) Gear - Knob [name]`; in the pedal
     under it, drag one switch onto another (a copy follows the pointer, the
     one it lands on lit, as gear and groups do) or click one, then the
     other, to swap them; the held one stays.
   - The held switch blinks in its color lit (`lit_look`), else the one it
     shows, at full brightness, white with neither: its LED as before (which
     took the color it showed, so a switch that was off blinked its unlit
     color's hue) and now its cell on the screen too (white before).

65. **Holding the push backs out of knob editing.** Done.
   - While a switch's knobs are being edited, holding the push (1 s, its ring
     as ever) ends the editing and stays home, as a back would, instead of
     opening setup; held again, setup. Core1 sees the hold and asks core0
     (`CMD_END_EDIT`); the editor's button for a hold (SysEx INPUT 5) does the
     same.
   - EVENT 13 (the screen) says "elsewhere" while knobs are edited (what a
     hold does there: back), so the editor's button under the screen shows
     back then, and setup again after.
   - The ring for that hold is back's (the arrow, filling counter-clockwise),
     not setup's gear: home builds both rings and shows the one a hold does.

66. **A plain factory rig; demo rigs in Load rig.** Done.
   - The factory rig (first power-on, New rig, Factory reset; `factory.factory_rig`) is
     plain and all the pedal's own: switch n toggles CC 19 + n (20..29) on channel 1,
     lit in the palette's colors in turn, its number for a label; no program. (It was
     the owner's Clovis rig, built in; `clovis_comet` stays as the tests' rig.)
   - Setup > Rig > Load rig lists the firmware's demo rigs after the saved ones ("Demo:
     Clovis Comet", "Demo: Band rig" with three pages, "Demo: Helix demo"): documents in
     dsl/examples made by `tools/demo_rigs.nim` into `demo_rigs_data.nim` (what the editor
     would send; `test_editor_model` says when one's stale). A demo loads as a saved rig
     does (CMD_LOAD_RIG, slot DEMO_SLOT + k), offers Load only, and takes no slot: Load
     rig is there on every pedal (on one with no saved rigs, only the demos). About 34 KB
     of the app.
   - Load rig opens on its first rig (past the "No saved rigs yet" notes).

67. **What the rig says, and nothing else (fixes from the 2026-12-18 review).** Done.
   - A rig that doesn't mention the encoder: its push sends nothing (it sent CC 40) and
     its turns scroll the log. An advanced encoder's turns reach the program (the
     encoder's use follows its `turn`: a knob's are MIDI's, `page` steps the pages;
     they were dropped as "scroll log").
   - The home screen's settings (`display`) a rig leaves out are the defaults (status on
     change, switches on, log both), never what the pedal had before.
   - Unused switches are dark and ignore incoming CCs (they lit dim red, and CC n lit
     switch n).
   - A standard switch on gear that follows lights as it's pressed; what the gear sends
     back corrects it (it waited for the echo, so it never lit with gear that doesn't).
   - An advanced expression pedal's first reading is where it is, not a move: nothing is
     sent at power-on or when a rig loads (it sent heel: volume to 0).
   - A rig with no gear keeps its rig steps (start, on_midi, timers…): they were left
     out with no program at all.
   - Read back from the pedal, a switch with pages keeps each page's label (every page
     took the first page's); relabeled on the pedal, only the first page's changes.
   - A page's own steps run however the page changes (the encoder's Page use, the
     editor's tabs): they were left out when no step chose the page.
   - A standard switch given another CC (or values, messages) on the pedal reads back on
     its own gear (the rig's one toggle on that channel nothing uses now), not new gear.
   - The compiler says what's wrong instead of crashing on a missing key, and refuses:
     MIDI numbers out of range (channel 1..16; CC, program, note, value 0..127), a switch
     past 16 or a jack past 2, two controls for one slot on one page.

68. **Pages on the pedal.** Done.
   - The config has the pages (UNIFIED-CONFIG.md, "Pages"): their ids and names
     (none, or two to eight: `MAX_PAGES`), and a record per page for each switch
     that is its own on each (`paged`); page 1's are the switch records. The
     binary form adds two records (SYSEX.md: 9 a page, 10 a paged switch's record
     on it); its layout changes, so a pedal with an older config starts on the
     factory rig (no compatibility before a release).
   - Core0 has the page (`Engine.page`, `Status.page`); each page's switches keep
     their own on/off (`parked`), the LEDs, labels and screen follow a change, and
     the status shows the page's name. A press let go on another page lets go of
     what it pressed (a momentary's off, a pad's note off). Feedback from gear
     reaches the record it's for on any page.
   - Three switch modes: Next page, Previous page (both round), Go to page N (lit
     on its page, unlit elsewhere); the encoder's "page" use steps the config's
     pages and stops at the ends.
   - One page system: with a program that has pages too, its page memory follows
     the pedal's by id (the pedal moving runs the page's `do`), and a step going to
     a page moves the pedal (`io_core.sync_pages`). The editor's page tab (PAGE)
     and the menus' "Go to it" (`CMD_GO_PAGE`) move the config's pages. The
     compiler keeps every page's When chosen steps (the pedal can go to any).
   - Setup > Rig > Pages: the pages (the one the pedal is on marked), Add page
     (the first makes each standard switch its own on each page, the new page's
     disabled), and for a page: Name (the keyboard), Go to it, Move up, Move down,
     Delete page (asked). Controls edits the switches of the page the pedal is on
     ("Controls . Effects"); a switch has "Same on every page" and the page modes
     ("Page" for Go to page).
   - `split` writes the pages and each page's records; a switch whose control on
     every page is standard is standard (a page without one: disabled there), and
     a document of those with plain pages needs no program. `merge` reads them
     back (a control per page; a page's `do` from the source by id; controls on
     pages deleted on the pedal dropped and listed). MIDI learn offers every
     page's switches.
   - With 69, about 25 KB of app (slot A 558740 bytes before, 583908 after), most of it
     pages'.

69. **Exclusive switch groups.** Done.
   - A switch has an exclusive group (`Switch.group`, 1..8; 0 none), a toggle's or a
     momentary's. Turned on (pressed, or a program setting it through the bridge), it
     turns the others in its group off, on every page: their off messages go, their
     LEDs follow (a member on a page that isn't showing turns off there). A momentary
     its group turned off sends nothing more when let go. Gear reporting a member on
     doesn't turn the others off.
   - Controls > a switch > Group (none, 1..8). The document's `exclusive` on a switch
     (SCHEMA-V1.md §5); `split` and `merge` carry it as the record's `group`. A switch
     the program runs can't be in one: `split` says which (UNIFIED-CONFIG.md,
     "Exclusive groups"; lowering a group into steps is left for later).
   - The editor: "Exclusive group" in a switch's panel.
   - The config's layout changes again (a pedal with an older config starts on the
     factory rig).

70. **Faint colors keep their hue (LED rounding).** Done.
   - A color at an unlit level, and any color at the pedal's brightness, is rounded
     to the nearest step instead of down, by one rule (`palette.scale_kept`): its main
     channels (a quarter of the strongest or more) stay at least 1, the rest round. A
     faint color's lesser channels, half a step or more, stay in it (the Clovis
     Comet's mint unlit 0,5,1, not pure green), and a lesser channel is no longer held
     at 1 by the brightness (which tinted faint colors toward it).
   - Matching the owner's MAX setup at 100% brightness: its unlit tell-tales (raw
     ~4/255) are `unlit: 2` here. Where MAX's differ in hue (its mint's 0,4,4) it's MAX
     sending colors uncorrected (its lit mint looked cyan): ours follow the corrected lit
     color. The level curve itself is to revisit with the pedal in hand.

71. **One copy of the config fewer on each core.** Done.
   - core0 kept a copy of the config as it is in flash, and core1 one as core0 last got
     it, only to ask "has it changed?". Each keeps its hash now (`Config.fingerprint`:
     what `==` compares; the advanced source by its text). A rig with pages of standard
     switches (8 pages of 10, 4 messages each way) held 86 KB of heap powered on, 54 KB
     now; uploads peaked at 130.5 KB of the 126.5 the heap test allows, 110.8 KB now.

72. **The tuner.** Done (`TUNER.md`).
   - Its own screen (`SC_TUNER`): the nearest note in sharps (D#2; no octave from
     Fractal's message), the cents, a needle (amber, green within ±2 cents) and a
     strobe band whose stripes drift at 4 px a second percent (still when in tune),
     "Play a note" while nothing's heard. Its widgets are on the heap only while it's up.
   - Fed by note + 14-bit pitch bend (±2 semitones, any channel; each channel keeps its
     own note and bend, ready for a channel per string) or Fractal's tuner message
     (`F0 00 01 74 <model> 11 nn ss cc F7`, received only). A note off, or 1.5 s with
     nothing, is idle. All of it read only while the tuner's up: closed, a bool says no
     per message, and the HALs don't even queue pitch bends (`Hal.bends`).
   - Core0 owns it (`Engine.tuner`, `Status.tuner_*`): a switch mode Tuner (`SEND_TUNER`,
     lit while it's up, its record `"tuner"`), the Pedal's toggle `tuner` in programs
     (`PV_TUNER`, `OP_SET_TUNER` at the end of the ops: the program format stays 14),
     Setup > Tuner (`CMD_TUNER` from core1). Leaving its screen (a click, the hold, the
     switch again) closes it; the switches play while it's up.
   - TUNER (`0x48`, SysEx protocol 12) on every output each time it opens or closes, so
     the app's AUv3 detects pitch only then.
   - The config's layout changes (a new switch mode): a pedal with an older config, and
     older saved rigs, start on the factory rig. The demo rigs are regenerated.
   - About 5.9 KB of app (slot A 589148 bytes before, 595044 after) and 196 bytes of
     static RAM (`.bss` 112280 before, 112476 after), plus about 1.7 KB of heap while the
     tuner's screen is up.

73. **The pedal remembers each rig as it was left, and sends it.** Done
   (`live_store.nim`).
   - What's kept, per rig: every memory (toggles, lists, numbers, the Pedal's own) by
     its id, each knob's value by its channel and CC, the snapshots' slots, the page
     it's on, and the standard switches' and encoder's and expression pedals' values
     (by what they send, so a changed control starts afresh). Not timers, not a
     momentary press, not the config or program: the state is never part of a rig
     (not in the document, the config, the program, a saved rig's bundle, or anything
     read over SysEx; `test_live_store` reads a saved rig back to check).
   - When: core0 looks every 250 ms; a change is written 1 s after the last one (5 s until 2026-12-19; 30 s
     at most while it keeps changing), only if it differs from what's kept. Before the
     rig changes (Save rig, Load rig, an upload, Factory reset, a restart for an
     update) what's pending is written first, under the rig it belongs to.
   - Where: 0x1F2000, 16 KB (`dfu/layout.nim`, SYSEX-DFU.md's flash map): two 8 KB
     halves of an append-only log of checksummed records keyed by the rig's
     fingerprint. A half fills, the other is erased, the rigs still kept copied over
     (the rig playing, the saved rigs', then the rest by how recent) and a seal
     written last with the firmware's build id. A power cut at any write leaves the
     old state or the new, and the pedal boots (`test_live_store` cuts at every
     flash operation of a save and of a half's move). A record holds at most 3 KB of
     state: past that (a very big rig with every memory changed) the rest isn't kept,
     in the body's order (the page and standard controls first, then knobs,
     memories, snapshots). A typical rig's record is 100-400 bytes.
   - Wear: one record per settled change, at most one each 30 s; a half takes 20-80
     of them before a move erases the other half (8 KB). Played hard (a save every
     30 s, all hour), that's a move every 10-40 minutes, each sector erased every
     20-80 minutes: 30,000 hours or more of that to its 100,000 cycles. Normal playing
     (a few changes a song, quiet between) is a fraction of it.
   - Each rig its own: Save rig keeps the state with it (by fingerprint), Load rig
     (a saved one, a demo) puts its state back, or its start values when none's kept,
     and deleting or overwriting a saved rig drops its state. An upload keeps what
     still fits by id, as it did, and it's kept as the new rig's. Nothing ships with any: the uf2
     (`tools/mkimage.py` refuses to write the pedal's own regions), the demo rigs and
     the examples carry no state. A fresh pedal, or one on another build (its seal's
     build id differs), starts every rig from its start values.
   - Sent: at power-on and on a rig loaded on the pedal (Load rig, a demo, Factory
     reset), the state is put back, the start steps run, then the whole state goes
     out once as it stands: each toggle's on or off message, each list's chosen
     option's messages, each knob's value once known (with their Send MIDI steps, no
     other steps; actions send nothing), the standard toggles' CCs, the encoder's
     value (when it sends MIDI), the push's and the expression pedals' toggles. After an upload the same, 300 ms after its
     last part, without the start steps. One message every 3 ms (about 50 a rig: 150
     ms), a message the rig sends meanwhile to the same CC or program replacing the
     queued one.
   - The program format is 15: no `persist` bits (every state's kept; a document's
     `persist` is ignored), a state record of 7 words and a snapshot's of 3, and
     header slot 35 the resync steps (`H_RESYNC`: the v1 lowering writes them for
     each toggle, list and knob a control uses). Older firmware refuses it, and the
     editor offers the update. The demo rigs are regenerated.
   - Factory reset and New rig drop what was kept of the factory rig, so it starts
     afresh (on a pedal already on the unedited factory rig with factory settings,
     Factory reset changes nothing, the switches included).
   - Engines: the Pico in flash; nemu with `flashWrites` (kept through a restart);
     the host engine in RAM (lost with the page); the ESP32-S3 keeps none (as with
     saved rigs: every rig starts from its start values) but still sends the state at
     boot.
   - About 26.5 KB of app (slot A 595044 bytes before, 622164 after) and 88 bytes of
     static RAM (`.bss` 112476 before, 112564 after); the heap test's rigs still boot
     and run (`upload_heap_selftest`: 114.5 KB at most of 142.5).
   - Checked by `test_live_store` (in `test_all`) and `node sim/live_state_selftest.mjs`
     (both engines; the restart on nemu).

74. **The tuner reads our own SysEx; stray notes can't throw it off.** Done (`TUNER.md`).
   - The problem: with the tuner up, a note-on from anything else on the cable (Loopy
     Pro's pad colors use every channel; a keyboard) changed the tuner's note, and every
     later bend from the app's tuner was added to the wrong note until its note changed.
     Ports and channels can't separate them: Loopy and the AUv3 share the iPhone's USB.
   - PITCH (`0x2C`, SysEx protocol 13): `F0 7D 49 43 2C <seq> <note> <cents lo> <cents hi>
     <check> F7`, the note a MIDI number (so the octave's in it), the cents in hundredths,
     14-bit offset binary (8192 = 0); with no note and cents, no pitch. Read only while
     the tuner's up (`Tuner.sysex_in`, before the SysEx receiver: never answered, not
     even NAK'd when garbled; closed, dropped after five byte compares).
   - Once a SysEx reading (PITCH, or Fractal's message) has come in a tuner session,
     notes and bends are ignored until it closes. Note + bend stays for third-party
     trackers, a little harder to fool: once any channel has bent, a note on a channel
     that never has is held, not shown.
   - The app's AUv3 sends PITCH instead of note + bend, every reading (about 25 a
     second), no pitch after 0.3 s of nothing and each reading while nothing sounds, and
     once more when the pedal's tuner closes.
   - About 0.6 KB of app (slot A 622164 bytes before, 622780 after) and 16 bytes of static
     RAM (`.bss` 112564 before, 112580 after).
   - Checked by `test_tuner` (in `test_all`), `node sim/tuner_selftest.mjs` (both engines:
     PITCH for E♭2 a few cents flat with stray note-ons on every channel between the
     readings) and `swift test` in `apple/TunerKit`.

75. **Saved rigs deflated in 4 KB sectors, past 2 MB on a bigger chip; demo rigs
   deflated (SysEx protocol 14).** Done, verified in host tests and on both
   simulator engines (nemu with `flashWrites`, and as an 8 MB chip); not yet on a
   real pedal.
   - **No saved rigs carry over**: a pedal updated to this firmware starts with none
     (what the 18 slots held isn't in the new format, and nothing converts it).
   - **Deflate** (RFC 1951, raw): `inflate.nim` (written for the project, MIT; about
     2.6 KB of code, its state 1.3 KB that the caller gives it, nothing allocated; it
     reads its input from several pieces and writes to RAM or, a 256-byte page at a
     time, to flash, reading its window back from what it wrote) and `deflate.nim`
     (LZ77 with a short hash chain, one fixed-Huffman block or stored ones: about 2 KB
     of code, 12 KB of tables on the heap while it runs). The editor deflates with
     the browser's `CompressionStream('deflate-raw')`, the tools with zlib
     (`tools/zlib_raw.nim`); `test_rig_store` inflates zlib's and its own.
   - **The store** (`rig_store.nim`, which has the format): 4 KB sectors, any free
     one, taken from the top down. Each holds a part of one rig: a 16-byte header
     ("ICR2", the rig's serial, part n of m, its length, a CRC-32 of the header) and up
     to 4080 bytes of the deflated bundle. After the last part (in its sector if it
     fits, else one of its own) comes the commit, written last: "ICC2", the serial, the
     stream's length and CRC, the bundle's length and its config's, the fingerprint,
     version, edited, name and id, and its own CRC; then a word that's programmed to
     0 to delete it. The pedal lists the rigs by scanning the headers (at boot, and
     after each change); it keeps nothing per rig but its serial, where its commit
     is, its parts and its fingerprint, and Load rig's list (the first 32 by name).
   - **A serial** names each rig: one more than any in flash (or being written). A rig
     saved again is a new one with a new serial; the old one of its name is deleted
     only once the new one's committed. With no room for both (the pedal's own Save
     rig of a name it has; an upload naming the rig it replaces), the old one goes
     first. A power cut at any point leaves the old rig or the new one, whole
     (`test_rig_store` cuts at every flash operation of a save, an overwrite, a save
     over one when full, and a delete).
   - **Where**: on 2 MB, the 648 KB below the kept state (0x150000, 162 sectors);
     on a bigger chip also from 2 MB to its end. How big: the chip's JEDEC ID (9F,
     read at boot before core1 starts), the board's `flash_size` (the STD10 8 MB),
     the smaller; 2 MB if the chip's answer isn't 2-16 MB or the board doesn't say
     (`flash_chip.nim`). The build tells the SDK the part is 16 MB
     (`PICO_FLASH_SIZE_BYTES`: its erase and program refuse anything past what it's
     told). At most 255 rigs.
   - **How many**: a rig sent from the editor (the browser's deflate) of the Band
     rig demo's size (14.2 KB: 3.9 KB deflated) takes one sector: 162 on 2 MB, 255 (the
     most) on 8 MB, which would hold 1,698. The pedal's own Save rig deflates less
     well (4.6 KB: two sectors): 81 on 2 MB.
   - **Load rig** lists the first 32 by name, then "And N more:" / "the editor lists
     them" when there are more (the editor's Pedal lists them all), then the demos.
     With no room: "The pedal has no room for another saved rig. Load rig lists
     them: pick one to delete it."
   - **Demo rigs** are kept deflated in the firmware (zlib's best: 34.9 KB to 9.8 KB)
     and inflated only when one's loaded: its config into RAM, its program into the
     rules region's staging buffer, then kept. `tools/demo_rigs.nim` makes them;
     `test_editor_model` inflates each with the pedal's decoder to check it's current.
   - **SysEx (protocol 13)**: target 5 is a deflated bundle; BEGIN of 5 ends with
     the serial of a rig it may replace (`num5`, 0: none) and COMMIT's ACK is the new
     serial; READ and CLEAR of 5 name a rig by its serial (READ gives the deflated
     bundle); RIGS asks from a serial and RIG_LIST says how many, free and total
     bytes, and the serial to ask from next. The targets 32 + slot are gone. The
     editor (`pedal-link.mjs`) deflates and inflates; it uses a pedal's saved rigs
     only from protocol 13.
   - The emulator's flash chip answers its JEDEC ID with `flashWrites` (a 2 MB
     Winbond part; `flashLog2` says another size); without it, it doesn't, as stock
     rp2040js, and the firmware takes 2 MB.

76. **The heap cut and bounded.** Done.
   - A standard switch is what the pedal's menus edit: one extra message when it's
     turned on and one when it's turned off (`MAX_EXTRA_MESSAGES`). A toggle sending
     more either way splits as advanced (its messages in the program) and merges back
     as it went; the pedal refuses a config whose record holds more
     (`config_blob_valid`). The biggest standard config (8 pages of 10 switches) is
     smaller for it (the heap's numbers below).
   - The advanced source is read in flash (XIP), in place in the config's blob, not
     kept in RAM: after an upload it's in RAM until the config's saved, then every
     copy reads it in flash (`SharedText`: `source_now_at`). A save that moves it
     (the blob's records before it changed) reads it from where it's written. Core1's
     copies still get the stand-in (`withhold`), and READ, Save rig, the mirror and
     the program's check read it as before. A READ of the config sends flash's bytes
     when they're the live config's, so no copy is made for it either. The config and
     program are written into the 16 KB buffer flash is programmed from (the blob
     streamed into it, no copy on the heap).
   - A program's working memory (its memories, knobs' values, snapshot slots and
     timers: `working_memory`, from its header) is at most 8 KB
     (`WORKING_MEMORY_MAX`, chosen by the heap test, `rules/program.nim` says how).
     The editor refuses a rig needing more ("The rig needs too much memory on the
     pedal: … N over the 8192 the pedal gives them"), and the pedal such a program
     (`verify`: "needs too much memory"; a negative count is "bad counts"). The demo
     rigs need 68-220 bytes. A program replaced live gives its working memory back
     before the new one takes its own, and what's kept of it is allocated at its size.
   - The config's fingerprint is FNV-1a over `config_io`'s encoding, streamed into a
     hashing sink (no blob made), not `std/hashes` over the object: about 5 KB of
     hashing code gone, 2 KB of encoding into the sink added.
   - Factory reset and New rig always start afresh: even on the unedited factory rig,
     the rig's kept state is dropped and the fresh state sent (`CMD_AFRESH` from core1,
     acted on the next pass, after core1's config). It replaces 73's "changes nothing".
   - Core1 still keeps the whole config. A light view while no edit menu is open was
     measured and left out: core1's copy of the biggest standard config is about 13 KB
     and a light one would be 3-4 KB, so it would save about 9 KB on that rig alone
     (the heap's most, Save rig on it, 104 KB of the 124.2 allowed, would be about 95)
     and nothing on the advanced rigs, for a change to render, nav, the model and the
     mirror.
   - What a program replaced live keeps of the old one (`Runtime.keep`) holds a
     snapshot's values 4 bytes each, each memory's type once (12 bytes a value
     before), and `restore` checks them before taking them, with no copy: a program
     with the most working memory replaced by another took the heap past 120 KB, 84
     now. The kept state's record in flash is as it was.
   - Save rig deflates the bundle from where each part is: the config's records
     made in RAM, its advanced source and the program read in flash
     (`config_blob_around_source`), not a copy of the whole config.
   - Heap (`upload_heap_selftest`, `v2/rules-runtime` with 74 and 75 before → after;
     the heap is 140.2 KB, the test allows 124.2): uploads at most 116.2 → 88.2 KB
     (with the new working-memory rig, 80.2 alone); in use after each upload of the
     gear, steps and pages rigs about 52.5-54 → 28-29 KB; powered on with them
     44.5/41.1/42.1 → 28.6/25.1/26.3 KB in use (the most 52.2 → 40.2/28.2/36.2 KB).
     The standard pages rig (8 pages of 10): 4 messages each way before, 96.2 KB
     powered on (69.7 in use); 1 now, 76.2 (51.8). Saved rigs (Save rig, sent as
     target 5, Load rig, one rig after another): at most 120.2 → 104.2 KB, the gear
     rig's 104.2 → 68.2.
   - App: slot A 613244 → 611164 bytes.
   - Checked by `test_rules` (a toggle with 2+ messages is advanced and round-trips;
     working memory and its refusal), `test_all` (the source read in flash through
     Save rig's pieces, READ, an edit, a save and a restart; Factory reset on the
     factory rig; a kept snapshot's record), `test_editor_model` (the editor's
     message) and `upload_heap_selftest` (`SHAPE=` takes a list: `gear,memory`).

77. **Firmware slots where the slot record says; the editor grows them (SysEx
   protocol 15).** Done, verified in host tests and on the emulator (nemu with
   `flashWrites`: `sim/dfu_selftest.mjs`); not yet on a real pedal. `SYSEX-DFU.md`,
   "Growing the slots".
   - **The slot record's second format** (`dfu/meta.nim`): the first's 40 bytes, then
     each slot's place (address, size), the saved rigs' floor, room for later fields
     (carried through every record written), its own CRC. A first-format record reads
     as the fixed places (A 0x010000, B 0x0B0000, 640 KB each).
   - **The bootloader** (version 2, tagged `ICAPBOOT` in the boot region) boots from
     the record's places, checks each is sane (aligned, past the boot region, inside
     16 MB, clear of the record, not overlapping), falls back to the other slot, then
     the fixed places, then BOOTSEL. It needs flashing by hand once (below); until
     then the firmware runs on the bootloader before, with the slots it has.
   - **The slot size is one build setting** (`ICAP_SLOT_KB`, 640 KB): B is linked at
     0x010000 + it. `ICAP_SLOT_KB=704 ICAP_BUILD_DIR=csource/build-704 ./build_pico.sh`
     builds the bigger one the tests grow to. The uf2 holds the bootloader, slot A and a
     record with B not placed; slot B's image and the updater come besides it.
   - **The updater** (`src/icap_updater.nim`, 65 KB, slot A only): takes a firmware
     into B and nothing else; a pedal running from B gets it first when its slots
     change. Left alone on trial it goes back to B after three boots.
   - **SysEx (protocol 15)**: BEGIN of target 6 says the firmware's slot size and
     whether it's deflated (8 KB segments, each its own raw deflate stream, inflated
     straight into the slot); ROOM (`0x2D`) moves saved rigs up out of the new B's way
     a few at a time (`rig_store.make_room`, power-cut safe) and raises the floor;
     INFO says the bootloader's version, B's place, A's size, the floor, the lowest
     rig, and whether it's the updater (the rig's id moves to 84); NAK 13 (no room),
     14 (the bootloader can't), 15 (the running A wouldn't fit).
   - **The editor** makes room, goes through the updater from B, deflates to a pedal
     on protocol 15, and says a pedal on the bootloader before needs flashing by hand
     once for other slots (a 640 KB firmware still updates over USB).
   - **Flash by hand once** (to get the new bootloader): 1200-baud touch on the
     pedal's serial port (or BOOTSEL), then `picotool load -x csource/build/icaptain.uf2`.
     It writes the bootloader, slot A and the record only: the rig, settings, saved
     rigs and kept state stay.
   - Sizes: the app 618,580 bytes of 640 KB (94%); the updater 65,120; the
     bootloader 29,308 (27,220 before). `inflate.nim` decodes a bit at a time in
     locals: a deflated update's inflating, 4.2 s of the emulator's CPU before, 2.2 s.

78. **A long rig name stays on one line.** Done, checked on both simulator engines
   (a 51-character name: home, Setup > Rig, Load rig, a saved rig, Load this rig?,
   Rig saved).
   - The title bar (home, Setup > Rig, a saved rig) cuts it before the battery and
     ends it in "..." (the fonts have no ellipsis): a label `ellipsize`d is now one line
     high in whatever font it has (`scene.nim`); LVGL only cuts a label to its height,
     and one as high as its text wrapped onto a second line under the bar.
   - The rig's name large on home (no log, nothing to say), each line of "Rig saved" /
     "Rig loaded", and Load rig's rows are cut to their width the same way
     (`render.cut_to`, measured in the font, never inside a character).
   - Load rig gets 23 characters of a saved rig's name from core0: one longer is cut
     to 20 and "..." (it was cut with no sign); a confirm quotes at most 24
     characters (`quoted_label`).
   - A rig uploaded in the first millisecond after power-on had its radio settings
     never applied (`radio_at` 0 is "none"); now at least 1. The host test that
     tripped over it now and then waits for them.

79. **v0.2's snapshots gone (program format 16).** Done. No v1 document reached
   them since snapshots were folded into groups (a group's `store`, recalled by
   `apply`, lowers to ordinary memories and `set`s: SCHEMA-V1 §3); now the rest
   is gone too:
   - the tree's `snapshots` and its `store` / `recall` with a snapshot
     (`dsl/schema.md` §2.8, `schema.json`, the authoring grammar and validator):
     the compiler refuses them as unknown actions, as v1's lowering already did;
   - the program's snapshot table, `OP_STORE` / `OP_RECALL` (the opcodes after
     them move down) and three header slots (`H_SNAPSHOTS`, `H_SNAPSHOTS_OFF`,
     `H_SNAP_VALUES`; the header is 33 words, the slots after them move down).
     `FORMAT_VERSION` 16: older firmware refuses the program ("unsupported
     version") and the editor offers the update. As with each format before a
     release, a pedal updated doesn't run its stored format 15 program, nor
     load a saved rig holding one, until the rig is sent again from the editor;
   - the runtime's slots (`snap_values`, `snap_stored`, store, recall) and
     `Runtime.keep`'s `KeptSnapshot`s: what a program replaced live keeps is its
     memories and knobs;
   - the kept state's snapshot records (`live_store.nim`, body layout 2: a body
     of layout 1 isn't read, so a rig's kept state from before starts afresh, as
     after any update);
   - the reference engine's `store` / `recall`, and the v0.2 evals made of them
     (E11 mute-solo, E14 user-scene: `dsl/evals/README.md` says what does them in v1);
   - **Working memory**: a program's is now its memories, knobs and timers and
     those three lists' own (`working_memory`: 3 lists, 5 before, so every program
     16 bytes less: the demo rigs 52-204 bytes). No rig the editor takes comes near
     `WORKING_MEMORY_MAX` (8 KB, kept): its program and its source fill their 16 KB
     first, at about 2.3 KB (141 timers, the source filling the config) or 1 KB
     (116 memories kept by a group's `store`). It bounds only a v0.2 tree sent by
     `rulesc` (about 2000 memories or 500 timers), whose replacement live needs
     about 48 KB by its sizes (the old working memory, 16 bytes kept a memory,
     the new one): not measured, far under the 124.2.
     The heap selftest's `memory` shape is the most memories, not the most working
     memory.
   - App: slot A 618,932 -> 611,796 bytes (7,136 saved; 93% of the 640 KB slot).
   - Heap (`upload_heap_selftest`, before -> after): no rig the editor makes had
     snapshots, so nothing is saved there: in use after each upload within 0.2 KB of
     before (the most 58.2 KB), the uploads' break at most 76.0 -> 80.0 KB (one 4 KB
     step of the break, the heap laid out a little differently; 44 KB under the
     124.2), saved rigs and power-on the same (at most 104.0 and 76.0 KB, std_pages),
     core0's stack 3904 -> 3848 bytes at most.
   - `dfu_selftest`'s rigs saved on the previous protocol's firmware (format 15)
     are their configs alone: it refuses a format 16 program.
   - Checked by `test_rules` (working memory from the header with memories and
     timers, and its refusal; a program replaced live; a v0.2 `store` / `recall`
     refused), `test_all` (`test_live_store`: a memory's 9 bytes, a layout-1 body
     not read) and the node selftests.

80. **Pads you play (program format 17); the rig's state when USB comes up.**
   Done.
   - **A controller's pad as a control** (CONTROLLERS.md, "Pads you play";
     `dsl/SCHEMA-V1.md` §5): `{"kind": "pad", "gear": "mpk", "part": "a1",
     "on": {...}, "light": ...}`. A Note On (velocity above 0) on the pad's note
     and its gear's channel presses it, a Note Off or velocity 0 lets it go;
     held and double-tapped as a footswitch (`gestures.nim`, the slots after
     the switches'). The pedal lights it with Akai's color message (the nearest
     palette entry; lit on channel 7, unlit on the nearest brightness, channel
     1 for 10%; blinking on channel 15; dark velocity 0), with the rig's state
     and then on change, everywhere it sends. `CK_PAD`: its index is the pad's
     channel, note and refresh (`program.pad_index`); `FORMAT_VERSION` 17 (older firmware
     refuses the program, the editor offers the update); `verify` checks each
     control's kind. Always advanced (`split`). A pad with a control can't be
     pressed, read or given `do` (its color is the pedal's).
   - **Finding the controller**: while the rig has pad controls, a Device
     Inquiry every 3 s over USB; the controller answers while an Akai Identity
     Reply (manufacturer `47`) has come in the last 7 s; one after none for 7 s
     sends the pads' lights again; while it isn't answering, the lights again as
     their gear's `refresh` says (whole seconds, 0 never to 31, 2 left out;
     `io_core.pads_tick`, `identity_reply`, `player.pads_due`). The pedal only
     reads replies: it never answers as Akai. The refresh rides in the pad
     control's index, above its channel and note (`program.pad_index`).
   - **The indicator** (only while the rig has pad controls): `PAD` on the
     title bar left of the battery while the controller answers, a dim `PAD?`
     while it doesn't (not known: Cubasis passes no SysEx, and the pads work);
     the stream's EVENT 14 (protocol 16) says the same to an editor, which shows
     "connected" or "?" by the controller's pads (`io_core.pads_state`,
     `CoreStatus.pads`, `render.update_header`).
   - **INFO's config CRC** (protocol 16): the CRC the config ends with (of the
     blob before it), not the whole blob's (with its own CRC in: always CRC-32's
     residue, 0x2144DF1C) (`config_io.blob_size_crc`).
   - **Its own color messages heard back** (a host routing the pedal's output
     into it, as Cubasis can): a Note On that is exactly a color message the
     pedal sent a pad in the last second (`player.PAD_ECHO_MS`) is ignored, so
     an echo can't press a pad (and run away: light, echo, press, light...).
   - **USB coming up after power-on** (on its battery, the cable plugged in
     later; in gear mode, a MIDI device ready): the rig's state is sent as at
     power-on (`queue_resync`: each toggle's, list's and knob's messages, and the
     pads' lights; not the start steps). Before, it went only at power-on and a
     rig loaded, so it was lost when USB wasn't up yet. Each HAL has
     `usb_ready` (the pico's `usb_mounted`; the emulator: never, so none there;
     the host engine: always). On the pico this also covers a pedal powered by
     USB whose computer enumerates it after the power-on state went out.
   - App: slot A 611,788 -> 618,492 bytes (94% of the 640 KB slot).
   - Checked by `test_rules` ("pads you play", the echo), `test_all` (`test_live_store`:
     USB coming up, the Device Inquiry, the refresh, the Akai reply and its
     stopping, the indicator, the output looped back in; `test_sysex`: INFO's CRC),
     `test_editor_model`, `node sim/pad_controls_selftest.mjs` (both engines) and
     `node sim/editor_pads_selftest.mjs` (Chrome).

81. **A firmware update erases in 64 KB blocks.** Done, verified in host tests and on
   the emulator (`sim/dfu_selftest.mjs`); not yet timed on a pedal. `SYSEX-DFU.md`, "The running firmware" and
   "How long it takes".
   - Receiving a firmware (`dfu/receive.nim`, the app's and the updater's) erased each
     4 KB sector as the data reached it: ~150 erases at ~45 ms, ~7 s of a ~22 s update.
     Now, where a 64 KB block starts and the image's sectors cover all of it, the whole
     block goes in one erase (the SDK's `flash_range_erase` gives an aligned 64 KB to
     the ROM as a block erase, 0xD8: ~150 ms typical); 4 KB sectors at the edges (a
     slot that doesn't start on a block, the image's last part). This build's image
     into either slot: 9 blocks and 6 sectors, ~1.6 s (~3.9 s at 400 ms a block); the
     updater's 64 KB, one block. About 5 s less: an update should take ~17 s instead of ~22.
   - Safety as before: the slot's marked invalid at BEGIN, so a block erased up to
     60 KB ahead of its data loses nothing a power cut didn't already; nothing past the
     sector the image ends in is erased, so never the saved rigs, the kept state, the
     record, the program or the config. A block's erase holds up one ACK ~150 ms (2 s
     at a W25Q16JV's worst), inside the editor's 1.5 s; longer costs a resend.
   - ROOM's moves (`rig_store`) still erase 4 KB sectors: each saved rig's sectors sit
     among others' in use.
   - The emulator logs each flash erase as the ROM does it, block or sector
     (`nemu_erase_n` / `nemu_erase_log`, `NemuCore.takeErases()`); `dfu_selftest`
     checks every update's erases against the slot (blocks where they can be, nothing
     outside it but the slot record's sector), tears a block by a power cut part way
     through its erase (the old firmware starts, and the update goes through), and
     prints each update's erases and their time on a pedal (`--bench`). The host
     model logs its erases too (`flash_sim_erases`): `test_dfu` checks blocks and
     sectors for an aligned slot, one between blocks, and a torn block.

82. **A MiniLab 3 beside the pedal: knobs and faders moving gear knobs, its screen, RGB
   pads (program format 18, protocol 17).** Done, verified in host tests and on both
   simulator engines with a fake MiniLab; nothing yet on a real one (every MiniLab byte is
   the community's, unverified: `CONTROLLERS.md`, which now also holds PADS.md's "Pads
   you play" and "Finding the controller").
   - **The rig**: a controller's knobs and faders are gear parts (`dials`, `faders`:
     `{"id", "name", "cc"}`), the gear's `controller` says whose messages it takes
     (`"akai"`, the default; `"minilab3"`) and `encoding` how its knobs send a turn
     (`"absolute"`, the default; `"relative"`; `"twos_complement"`). A control
     `{"kind": "dial" | "fader", "gear", "part", "knob": {"gear", "part"}}` makes one move a
     gear knob (one with a CC). `dsl/SCHEMA-V1.md` §2, §5.
   - **The program** (`FORMAT_VERSION` 18; older firmware refuses it, the editor offers
     the update): a controllers block (header word 33: each controller's dialect, channel
     and encoding; each dial or fader's kind, controller, CC and the param it moves); a
     control record's word 15, a pad's controller and its place on it; a param's word 11,
     the memory it is. A knob a footswitch edits is now linked to its memory: one value,
     wherever it's changed from (`runtime.knob_set`, `set_value`, `restore`).
   - **Turning** (`player.dial_in`): relative and two's complement as sent; absolute as the
     change from the last value heard (the first after the rig's state, or after the
     controller answers again, only says where it is); a turn of 127 over the knob's whole
     range, the remainder kept. A fader picks its knob up only when it gets there (soft
     takeover), and lets go when the knob changes from elsewhere. Its CC heard back within
     a second, exactly as sent, isn't a turn.
   - **The MiniLab's screen**: any change to a knob a MiniLab control moves (the MiniLab,
     the pedal's knob editing, a step, a group, the rig's state) sends it a popup: the gear
     and knob, the value, its bar scaled from the knob's range; one a pass (at power-on, the
     first knob's).
   - **The pedal's screen**: a MiniLab turn shows the knob (the knob-editing panel over the
     home screen, no hint, the switches playing as ever, the encoder its own) for 2 s after
     the last turn, with Status on change or always; never off (`Status.view_on`,
     `KnobEditView.view`, `render.update_main`). Editing that knob already: its edit screen
     updates.
   - **Its pads**: lit with the palette color as 7-bit RGB (`controllers.minilab_rgb`), lit at
     100%, unlit at the rig's unlit brightness, floored as the LEDs are; blinking solid; over
     USB only.
   - **Finding it**: the Device Inquiry as for the MPK; an Identity Reply naming Arturia
     (00 20 6B) after none for 7 s sends the MiniLab its init and its pads' colors again,
     and resets the knobs' baselines (`io_core.answered_at`, per dialect). The stream's
     EVENT 14 (protocol 17) is 1 plus a bit for each dialect answering (Akai 1, Arturia 2):
     an MPK answering is 2 as before. The pedal never answers as Arturia.
   - The pedal's knob view on a MiniLab turn needs no change to the mirror (it's in the
     Status core1 takes).
   - App: slot A 628,940 bytes (96% of the 640 KB slot).
   - Checked by `test_rules` ("a MiniLab 3's knobs, faders and pads"), `test_all`
     (`test_live_store`: the init, Arturia's reply, the popup, the 2 s view per Status),
     `test_editor_model` ("a MiniLab 3"), `node sim/minilab_selftest.mjs` (both engines) and
     `node sim/editor_minilab_selftest.mjs` (Chrome).

83. **The MiniLab 3 as the owner's behaves: its DAW-mode numbers, absolute knobs past their
   ends, its init only when it's newly there, popups only answering a turn, text for the
   rest; a gear's pads on a channel of their own (`pad_channel`).** Done, verified in host
   tests and on both simulator engines with a fake MiniLab that behaves as the owner's did
   (its probe's report, 2026-12-26: `CONTROLLERS.md`, its table now saying what was checked
   on the unit and what's left). Program format unchanged (18), protocol unchanged (17).
   - **The rig**: gear's `pad_channel` (1..16; left out, the gear's `channel`) is the channel
     its pads send on: a MiniLab 3's are on 10 while its knobs and faders are on 1 (an MPK's
     are on their own channel too). A pad you play, a "Press a pad" step and the pedal's own
     Pad record go by it (a Pad record read back finds the gear by its pads' channel).
     Refused on gear without pads and on the Pedal. `dsl/SCHEMA-V1.md` §2. The editor's
     Pads section has "Pads' channel" (ADVANCED-EDITOR.md).
   - **Known gear** (`db/gear/arturia_minilab3.json`, `controllers.nim`'s table): knobs 1–8
     CC 86, 87, 89, 90, 110, 111, 116, 117 and faders 1–4 CC 14, 15, 30, 31 on channel 1,
     absolute; pads 1–16 notes 36–51 on channel 10; the unit's capture its source (high),
     the community's kept (low).
   - **Absolute knobs** (`controllers.absolute_turn`): the change from the last, and an end
     heard again a step past it (turned on past its top a MiniLab knob sends 127 again, and
     the host can't set it), so the pedal's knob never sticks where the MiniLab's does; a
     first message at an end is a step too, elsewhere only where it is.
   - **Its init** goes only when it may be newly there (power-on, USB coming up, Arturia's
     reply after none, but not the reply to the inquiry that went with the init:
     `io_core.lab_init_due`), once the rig plays a MiniLab, never on a rig loaded: the MiniLab answers each with its bank report and a "Bank A" popup of its
     own. Nothing goes to its screen for 1.5 s after (`MINILAB_INIT_HOLD_MS`, kept across
     a rig loaded).
   - **Its screen** (`player.dial_in`, `knob_changes`, `lab_screen`): each knob or fader
     message from it is answered at once with the knob's popup (it shows no other); a change
     from anywhere else goes as its plain text ("Muff Level" / "64", `minilab_text`) for
     2 s, then its resting text, the rig's name and the page's (io_core gives it, looked
     at every 200 ms), sent after the init, on a rig loaded and a page change; plain text
     no more than one every 50 ms, the latest last. Before, every change popped up,
     unsolicited, which the MiniLab never showed.
   - App: slot A 630,868 bytes (96% of the 640 KB slot; +1.9 KB).
   - Checked by `test_rules` ("a MiniLab 3's knobs, faders and pads"), `test_all`
     (`test_live_store`), `test_editor_model` ("a MiniLab 3"), `node sim/minilab_selftest.mjs`
     (both engines) and `node sim/editor_minilab_selftest.mjs` (Chrome: the row's popup,
     then its text, a footswitch's change as text, the pads' channel).

84. **A MiniLab 3's popup names the knob as the pedal does; the pedal's view of it in its
   editing color.** Done, verified in host tests, on both simulator engines and on the
   owner's pedal and MiniLab (2026-12-27, bridged on a Mac).
   - **The popup's line 1** (and its text for other changes) is the knob's name as the
     pedal's knob screen shows it (`player.knob_name`: `knob_info`'s name, a TH-U Guitar's
     "Muff Level"), not the gear and knob together ("TH-U Guitar Muff Level"), which the
     MiniLab scrolled and hid before it was read.
   - **The pedal's 2 s view** of a knob a MiniLab turned is in the color editing it on the
     pedal gives it (`player.view_rgb`: the first switch whose knobs to edit have it, the
     rig's color for it, else its place's), not always the first place's orange.
   - Checked by `test_rules` ("a MiniLab 3's knobs, faders and pads"), `test_all`
     (`test_live_store`), `node sim/minilab_selftest.mjs` (a switch's second knob turned:
     teal) and `node sim/editor_minilab_selftest.mjs`; their rigs' gear now named as the owner's are
     ("Guitar", its knobs "Muff Level" and "Muff Tone").

85. **A MiniLab 3's pads, knobs, faders and encoder the same as the pedal's own controls; its
   knobs and faders turn knobs as an expression pedal does; its main encoder a part of its
   own (program format 19).** Done, verified in host tests and on both simulator engines with
   a fake MiniLab (not yet on the owner's). Program format 19, protocol unchanged (17).
   - **The same as** (`same_as`, CONTROLLERS.md, "The same as"): a pad the same as a footswitch
     (or a jack set up as a switch), a knob or fader the same as an expression jack that's
     rocked, the MiniLab's encoder the same as the pedal's. Its input goes in below the rig as
     the pedal's own control's would (`player.take_follows` to `io_core`'s `ctl_sw`, `ctl_turn`,
     `ctl_push` beside the editor's drive, and `drive_jack` for a jack): steps, holds and double
     taps by the pedal's timing, knob editing, the Setup menus, pages, the encoder's use. A pad
     follower shows the footswitch's LED as `push_pixels` draws it, menus and knob editing
     included (`player.follow_light`, sent on change, RGB on a MiniLab, Akai's palette on an
     Akai). A knob moves the jack's position by its turn (never jumping), a fader picks it up
     (soft takeover); the jack itself moved takes it back (the last wins). A MiniLab's popup
     for one names the knob the jack turns first (the program's dial name), shown once the
     jack has turned it, else "Expression 1". Same shape only, one level only: `v1.same_target`
     and the editor (`model.same_refusal`) refuse the rest, saying why.
   - **Knobs and faders turn knobs as an expression pedal** (`on.change` knob steps to the
     `position`, and `range`, replacing `knob: {gear, part}`, which the check now names gone):
     a position 0..127, each knob over its range, the first leading (changed elsewhere, the
     position goes to it). A relative 0..10 knob's first turn now sends where it went (it
     had sent nothing till it was known).
   - **The encoder** (`encoders: [{id, name, cc, push_cc}]`, Known gear's CC 28 and 118 from
     the owner's capture, 2026-12-26): 64 plus the clicks (62 taken as −2: to check), pushed
     127 and 0; without `same_as` it turns knobs as a relative knob does.
   - **Program format 19**: a control's word 16 its same (`same_word`); a dial's entry 8 words
     (its kind, its first param and count, its same, its push's CC, its popup's name).
   - **Read back from the pedal** (`document.merge`): a controller's control of any kind, a
     follower included, comes from the rig's source.
   - **The editor**: a knob's, fader's or encoder's panel has its CC read only, Same as… (picked
     on the pedal's drawing), Moving it turns (the knobs, "+ Add a knob", the first leading)
     and its Range; a pad's has Same as…; a linked cell a small link mark with that control's
     label; the pedal control's panel lists what's the same as it. The MiniLab's encoder is
     a cell of its own. A dial cell names its knob as the pedal's knob screen does ("Muff
     Level 70"). ADVANCED-EDITOR.md.
   - App: slot A 638,684 bytes (97% of the 640 KB slot; 16 KB to spare).
   - Checked by `test_rules` (the MiniLab suite: followers' input and lights, a knob against a
     jack and its popup, a fader's pickup against the jack, a knob turning two knobs over a
     range, the encoder of its own, the refusals, read back from the pedal), `test_all`
     (`test_live_store`: a pad playing a standard footswitch and showing its LED, a held pad's
     knob editing, a knob moving the jack's knob with its popup, the encoder setting the
     brightness and opening Setup), `test_editor_model`, `node sim/minilab_selftest.mjs` (both
     engines) and `node sim/editor_minilab_selftest.mjs` (Chrome).

86. **A footswitch the same as a pad.** Done, verified in host tests and on the simulator (the
   editor's, host engine and the emulator; not yet on the owner's pedal). Program format 19
   (unchanged since 85), protocol unchanged (17).
   - **The rig**: `{"kind": "switch", "index": 6, "same_as": {"kind": "pad", "gear": "lab",
     "part": "p5"}}` (a pad the rig plays, not itself the same as anything): pressing the
     footswitch runs the pad's steps (its own gestures: holds, double taps), its LED shows the
     pad's light, its label is its own, else the pad's label, else the pad's name. In the menus
     and knob editing it keeps the pedal's own roles. It keeps its `page`; nothing else of its
     own. Always advanced: read back from the pedal, it comes from the source.
   - **The player** (`Player.init`): a switch whose control is the same as a pad plays the
     pad's control (`switch_ctl`); its label from its own (`switch_own`).
   - **The editor**: a footswitch's panel has Same as…, picking a pad under the pedal; its
     cell the link mark; the pad's panel lists it.
   - App: slot A 639,204 bytes (97% of the 640 KB slot; +0.5 KB).
   - Checked by `test_rules` ("a footswitch the same as a pad": its steps, LED and label; the
     refusals; read back from the pedal), `test_all` (`test_live_store`: pressed on the pedal,
     the pad's steps), `test_editor_model` and `node sim/editor_minilab_selftest.mjs`
     (Chrome: Same as… on Footswitch 9 picking Pad 2, its press playing the pad's step).

87. **Found on the owner's pedal (85 and 86 tried there, 2026-12-27): the large status's lines
   counted as they wrap; a jack follower's popup not followed by text.** Done, verified in host
   tests and on both simulator engines; 85 and 86 on the owner's pedal with its MiniLab bridged
   on a Mac and turns and presses sent as the MiniLab's (pads the same as SEL, TREM and MUFF:
   states, toggling, knob editing held and ended; the encoder: Setup held, its menu turned, held
   back; a knob and a fader the same as jack 1; footswitch 4 the same as a pad).
   - **The large status** (Status on change, a knob moving) took its font by its width over the
     room's, but the label wraps at spaces: "TH-U Guitar Muff Level 14" fitted three lines at 40
     by width and took four, clipped. `render.fit_status` counts the lines as they wrap
     (`wrapped_lines`).
   - **A knob the same as a jack** answered its turn with a popup, and another MiniLab knob
     moving the same gear knob then sent it as text for a change from elsewhere, after each
     popup: `player.jack_answer` takes the jack's knob as shown for every dial of it.
   - App: slot A 639,948 bytes (97% of the 640 KB slot).
   - Checked by `test_all` ("the large status": wrapped at its words) and `node
     sim/minilab_selftest.mjs` (knob 2 turning the Volume knob 1's jack turns: no text).
   - A left click of the MiniLab's encoder sends 62, taken as two steps back (value − 64): the
     owner confirmed it; one click since 89.

88. **Mirroring: any control mirrors another of its shape (program format 20); a jack set up
   as a switch pressed.** Done, verified in host tests and on both simulator engines.
   - **What mirrors what** (CONTROLLERS.md, "Mirroring"): pressed (a footswitch, a pad, a
     jack set up as a switch) any other pressed; turned (a jack that's rocked, a controller's
     knob, fader or encoder, and the pedal's encoder) any other turned; the pedal's encoder
     only by a controller's. One level. New: a footswitch mirroring a footswitch (its
     presses the other's, `FK_SWITCH`; its LED that one's, `follow_light`; its label that
     one's) or a jack set up as a switch (its control played); a pad mirroring a pad (its
     gestures, its light); a jack mirroring a footswitch, a pad, a jack, a knob; a knob,
     fader or encoder mirroring another (its turn moves that one's position, `dial_lead`, the
     popup that one's knob); the pedal's encoder mirroring a jack or a knob (a step a detent;
     its turns the program's, the encoder's use "midi").
   - **The program**: `same_word` names a dial (`SAME_DIAL`, `same_dial`) and a jack set up
     as a switch (`SAME_PRESS`); `verify` checks a mirrored dial is there and mirrors nothing.
     Format 20.
   - **A jack set up as a switch** (its control `press`, `release` or states, no `change`)
     never pressed in an advanced rig: the player raised only its `change`. Now pressed at
     `EXP_ON_PCT` and let go at `EXP_OFF_PCT` (as a standard one), so a pad mirroring one
     presses it too.
   - **The editor**: "Mirrors a pad or switch" (a footswitch, a pad), "Mirrors a switch, pad
     or knob" (a jack), "Mirrors a knob or expression pedal" (a knob, a fader, the pedal's
     encoder), "Mirrors an encoder, knob or pedal" (a controller's encoder): a mode beside
     its others, picking on the drawing (a controller's knobs and faders too); "Mirrored by"
     on what's mirrored; a link mark on jacks and the encoder too.
   - App: slot A 642,516 bytes (98% of the 640 KB slot; +2.5 KB).
   - Checked by `test_rules` (each new pairing, the jack's presses, the refusals),
     `test_editor_model` ("mirroring: one shape", "mirroring a controller's knob") and
     `node sim/editor_minilab_selftest.mjs` (Chrome: modes, footswitch 9 mirroring
     footswitch 3, Knob 2 mirroring Knob 1 picked on the drawing).

89. **A controller's encoder: one click a message, either way.** Done, verified in host tests and
   on both simulator engines. The owner's MiniLab sends 65 a click right and 62 a click left;
   taken as value − 64, a left click went two steps (the menus, the brightness, a knob). Now
   `player.clicks`: above 64 one up, below one down. (A turn's speed-up, if it sends bigger
   values turned fast, is lost: unseen in the owner's capture.) The editor's drawing sends a
   MiniLab's encoder a message a click (65, 63), and in Play the pedal's encoder and a
   controller's are dragged to turn them, clicked to push and held to hold (the pedal times it).
   - Checked by `test_rules` (62: one click left), `test_live_store` (the brightness a step down).

90. **Another board's firmware says so.** Done, verified (the DIY build, 642,500 B; the STD10's
   unchanged: a constant). INFO's firmware flag 3 ("another chip's firmware") is set for an RP2040
   build for a board other than the STD10 (`-d:icap_board`) too: the editor carries only the
   STD10's image, and offered it to a DIY RP2040 board would have flashed pins driven as the
   STD10's (GP6–8, SPI1). It now connects with its build aside, as to an ESP32-S3.
   - Checked by building `-d:icap_board=diy`; the editor's side is the ESP32-S3's, already
     checked (`editor_connect_selftest`).

91. **A knob the encoder or a jack moves shows as one a controller turns.** Done, verified in host
   tests and on both simulator engines. They had a status line of their own ("TH-U Guitar Muff
   Level 49", `KNOB_STATUS_MS`, 1.5 s), while a controller's knob got the knob screen (its name,
   gear, value and a bar, `Player.viewing`, 2 s); with a jack and a MiniLab knob on one knob the
   two looked different, and the controller's kept the screen for its 2 s after the jack moved.
   Now `io_core.knobs_moved` (the CCs the encoder's and the jacks' pass sent: what the status line
   took) shows the knob screen for `VIEW_MS`: the newer of it and a controller's wins (by which
   came last, not the clock: two in one millisecond). Its name,
   gear, range and color come from the rig's param for the knob, if there is one; a continuous jack
   in the program now has one, its first knob over the knob's own range (`v1.lower_control`: the
   bar is the knob's). A jack in the config's record (the only control on its knob): the knob's
   name as the rig says it, the record's range. The status line's knob text is gone (nothing
   else used it); the Status setting still says whether the screen shows.
   - App: slot A 643,332 bytes (+800).
   - Checked by `test_sysex` (a standard jack: its knob on the screen, not the status; a jack
     in the program: "Mix" of "Delay", the knob's range; a MiniLab knob's, then a jack's at once).

92. **The built-in demo rigs written again.** Done, verified in host tests. 91 gave a continuous
   jack in the program a param of its own, so the demo rigs built into the firmware
   (`demo_rigs_data.nim`, from `dsl/examples` by `tools/demo_rigs.nim`) were no longer what the
   editor sends for them now; written again, nothing else changed. (Gear's `device`, the gear
   list's id the editor keeps, needs nothing here: it goes in the rig's source, which the pedal
   keeps as bytes and never reads.)
   - App: slot A 643,340 bytes (+8).
   - Checked by `test_editor_model` ("the firmware's demo rigs": each is what the editor would
     send now).

93. **A controller's pads, knobs, faders and encoders its own on each page.** Done, verified in host
   tests and on both simulator engines. They were the same on every page (a `page` on one
   refused); now each can be its own on each page, as a footswitch is (CONTROLLERS.md, "Pages").
   A pad needed nothing of the firmware's: it was one control already, its steps and light by
   page as a paged footswitch's (`v1.lower_slot`, which kept a pad's note and controller now). A
   knob, fader or encoder is a dial record a page: program format 21 (a dial's word 9 its page,
   -1 every page; at most 128 dials, was 32), `Player.dial_of` taking the page's, nothing on a
   page without one (not `on_midi` either). Its copies share what the controller's knob last sent
   (an absolute knob moves from where it is; a fader moved for one page is picked up again on
   the others), and a MiniLab's screen announces a knob changed elsewhere only for the page's.
   Also in this build: the rig's source kept deflated (source format 1, `rules/source_pack.nim`;
   the demo rigs' with it), which the firmware only keeps and hands back.
   - App: slot A 646,268 bytes (643,340 at 92).
   - Checked by `test_rules` ("pages: a knob, a fader or a pad its own on each page"),
     `test_editor_model`, `editor_minilab_selftest` (the panel's "The same on every page").

94. **Each controller its own pages; a mirror of one page's control.** Done, verified in host
   tests and on both simulator engines. Pages were the rig's, a controller's pads and knobs
   following the pedal's page; now a controller has pages of its own (its gear's `pages`) and the
   pedal's are its footswitches' alone (CONTROLLERS.md, "Pages"). Program format 22: each
   controller's record its page memory (`<gear>.page`, a list of its built in as the Pedal's page
   is) and its pages' names (CONTROLLER_WORDS 5); a dial's page is its controller's
   (`Player.controller_page`), and a MiniLab with pages shows its own page's name on its screen.
   A mirror can name a page (`same_as.page`): pressed, it's lowered as a copy of that page's
   control (`v1.lower_mirror`; a footswitch it copies is the program's), so it acts on that page
   whatever page shows; turned, it names that page's dial record. Without one, a knob mirroring
   one that's its own on each page turns the one on its controller's page (`SAME_FOLLOW`).
   - App: slot A 647,532 bytes (646,268 at 93).
   - Checked by `test_rules` ("mirrors: one page's control", "pages: ... its controller's
     pages"), `test_editor_model` ("pages: a controller's own"), `editor_minilab_selftest`
     (its Pages, its tabs, the simulator following).

95. **The screen never goes dark.** The owner, 2026-12-29: brightness below 40 turned the
   backlight off (MAX's way: the screen off, the LEDs still lit), including while a menu or the
   brightness popup was up, so dimming could leave you reading a black screen. Now the backlight
   follows the 2.8-gamma curve over the whole range, as faint as it goes (1%) at the bottom and at
   0, never off (`io_core.display_backlight`). A rig's "go dark" (the screensaver example) leaves
   the LEDs off and the screen faint.

96. **The review's fixes on the pedal** (the owner, 2026-12-29).
   - Confirms start on No (`ask_confirm`), so a double click or a push too many never confirms
     a reset, a delete or a load. A question whose Yes changes nothing ("Keep it disabled?", "No
     room: delete one?") still starts on Yes.
   - Factory reset says what it does: the factory rig (it named the Clovis Comet) and the pedal's
     own settings, saved rigs staying.
   - The palette edits as the editor's: + copies the last color, and only the last color, unused,
     can go ("Remove color N"). Insert after, delete with renumbering and the black slot went: they
     moved other colors' numbers, which a rig's program (its colors compiled in) and the editor
     didn't follow.
   - An extra message's off message follows its on message only while it's the one the on message
     implies (a CC's 0, a note's off): one set in the editor (a program change, another CC) stays
     through the pedal's edits. Changing the type still derives it.
   - The menus list only what the board has (`Ui.has_battery`, `has_din`, `has_radio`, `radio_id`,
     as the editor's `pedal_setting_rows`): no battery rows on a board without one, no DIN thru
     without DIN, no wireless without a radio, no Wireless ID for BLE MIDI.
   - Setup up, the expression pedals are quiet, as the switches are; back home, a pedal picks up
     from where it is (no jump sent for a move made meanwhile).
   - Checked by `test_all` ("only the last color goes", the off message kept, "Setup up: the pedal
     quiet"), the confirms through `test_rig_store`, `test_pages`, `test_live_store` (No first, Yes
     turned to).

97. **One hold time** (the owner, 2026-12-29: ADVANCED-EDITOR.md, "Holding a switch"). Knob editing
   holds for the rig's `hold_ms`, as When held and "held" do: every program says
   `param_edit.hold_ms` (it said 2 s unless the rig's `edit_knobs.hold_ms` did, which is gone),
   and `hold_ms` is 1 s unless the rig says (it was 0.5 s). A switch's `edit_knobs` is its whole
   say: without one, holding it edits none (the editor's default of the first three knobs is gone
   with the Holding it choice). The demo rigs are built again with it (their switches' knobs
   written out, so they edit as before).

98. **A record and more steps** (the owner, 2026-12-29: UNIFIED-CONFIG.md, "A record and more
   steps"). A switch that turns a toggle as a record does, with more steps the program runs, is
   both: `Switch.more` (in the config's binary form and JSON) says the program has steps for it
   too; its edges go to the program (`io_core.sw_more`), whose `OP_SW_EDGE` (a new op) runs the
   record's press or release where the steps say, in order among their messages (`SwitchSet.at`,
   `Player.take_routed(upto)`). Everything else is the record's, as a standard switch's: its menus,
   its LED, its group, its state kept. Its menus say "More steps: editor's" and offer "Drop its
   steps…" (`more` cleared). Without a program that fits, the record runs alone. Groups one at a
   time (b12dd26) need no firmware: a group's number is its switches' records' `group`, as it was.
   The demo rigs are built again with it.

99. **A control run as a record and as the program, the same** (the owner, 2026-12-29: the first
   step of running every control through the program). `tests/test_both_ways.nim` (in `test_all`)
   plays each example rig and random records (every shape the pedal's menus make, read into a
   document as the editor reads a pedal's) both ways, as records on the engine and all the
   program's (`split`'s `all_program`), and compares the MIDI sent, the LEDs and the page after
   every step: taps, holds, double taps, the gear's feedback, the pedals, the encoder, time passing,
   pages, groups. Where they differed, the record's way was the right one, and the program follows it:
   - A group one at a time turns its others off *before* the new one goes on (the program sent the
     new one's on first: for a moment the gear had two on).
   - A pedal moved sends a knob only when what it sends changes (two positions a range puts on one
     value sent it twice).
   - After a boot or a rig loaded (`H_RESYNC`), a toggle only momentaries turn and a knob only
     pedals move aren't sent, as their records' aren't: a momentary's off could read as a tap to some
     gear (tap tempo), and where a pedal stands isn't known till it moves (the program sent its
     knob's 64). The runtime's knobs loop skips a pedal's own too.
   And two the engine had wrong, each against itself on the page showing: a switch its group turned
   off on a page that isn't showing went off but kept its LED lit when its light follows the gear
   (`FB_MIDI`), and a momentary let go on another page than it was pressed on sent no off if the
   gear had said it was off meanwhile. Both now do as on the page showing. The demo rigs are built
   again with it.

100. **Every control through the program** (the owner, 2026-12-29: "go ahead with the compiler").
   The pedal compiles its own records (the config's switches, encoder, push and jacks) into a
   second section of the program (`rules/standard.nim`) whenever the config changes, and one
   runtime runs both sections (UNIFIED-CONFIG.md, "The pedal's records, run as the program"). The
   engine no longer runs a switch, the encoder or a jack. It keeps the config, MIDI out, the log
   and thru, the tuner, the pads' clock, the battery and the brightness. Program format 23
   (`HEADER_WORDS` 35: the switches block, `H_SWITCHES`; controls up to 64 in all, the runtime's
   masks 64 bits). The status block's switch states, lights and labels are the program's (`sw_led`,
   the jacks' and the encoder's values gone from it), and so are the LEDs. The live store's format 3
   keeps only the program's memories, the pedal's own section's among them. An advanced program
   out of date leaves only the pedal's section running (`Runtime.editor_on`). The table reads
   became a call (`Program.rec`: inlined, they doubled `verify`). The engine's own switch, encoder,
   jack, page, feedback and kept-state code is gone (`engine.nim`, 764 lines to 160): the app is
   647,884 B of its 655,360 B slot (7.3 KB to spare). `test_both_ways` compares the pedal's section with the
   compiler's program for the same records, step by step.
   The section is small enough for the heap: three new ops (`OP_CASE`, a jump by a state's value,
   for a record's page; `OP_CALL`, a subroutine, each record's messages for what it is now, called
   by its press, its group, the resync and the editor's steps; `OP_FOLLOW`, the gear's off and on
   values turning a memory off and on), the code that puts a switch on or off for the editor's
   steps only where the editor's steps do, and the bytes written straight out: the biggest
   standard rig (8 pages of 10 toggles, each with feedback and a message either way) is 13.6 KB,
   from 33. Its old section is let go before its new one's made (`Runtime.std_kept`), the
   compile's lists sized at once (grown, their old copies left holes under the section kept), and
   a saved rig loaded lets the old rig's runner go before its config's read. The program's
   outbox and the resync's queue give their room back once a resync's worth has gone out (they
   kept it: the biggest standard rig's resync is 160 messages). On the emulator that rig peaks at
   119.5 KB of the heap's 139.5 (`upload_heap_selftest`'s limit 123.5) and keeps 62.7 KB.
   The tests of the engine's switches, encoder, jacks, pages, groups and pads run against the
   pedal's section now (`tests/test_standard.nim`); the rest, covered elsewhere, are gone.
   A record and more steps (98) is gone: such a switch is advanced again, set up in the editor
   (`Switch.more`, `OP_SW_EDGE`, the `record` step and "Drop its steps…" removed). The demo rigs are
   built again with it.

101. **75 KB off the app** (the owner, 2026-12-29: "do 1, 2, 4 and 5" of a size review). The app is
   572,804 B of its 655,360 B slot: 80 KB to spare, from 7.3. Nothing on the screen changes:
   - Nim's panics on (`--panics:on`, `build_pico.sh`): a Defect (an index out of range, a nil)
     ends the program where it happens instead of raising an exception nothing catches, so no
     unwinding code follows every call (33.4 KB). Ending the program on the pedal is the SDK's
     `_exit`, a breakpoint with no debugger, a hard fault: `isr_hardfault` (`hal/pico/recovery.nim`)
     drops to BOOTSEL, or restarts a firmware on trial. Before, a Defect on core1 most likely left
     the screen frozen while core0 played on.
   - The bold 28 and 40 fonts compressed (lv_font_conv without `--no-compress`, `LV_USE_FONT_COMPRESSED`;
     `lv_font_fmt_txt.c` at `-Os`, out of the hot files): 18.5 KB, drawing about 1.4% slower.
   - One kerning table per typeface: the class mappings are the same at every size and the
     values scale with it, so the regular 14 and 18 use the 28's and the bold 14, 18 and 28 the
     40's (`.kern_scale`): at most 0.19 px from their own, 15.7 KB.
   - No newlib stdio: Nim's runtime writes its messages with `fwrite`/`fflush`, renamed for
     `system.nim.c` to stubs that drop them (`csource/icap_stdio.c`: the pedal has no stderr), and
     the USB host's one `snprintf` is done by hand (7.7 KB).
   Link-time optimization (17.6 KB more) waits for a dual-core run and the real pedal (TODO.md).

102. **Link-time optimization** (the owner, 2026-12-29: "commit lto"). The Nim and LVGL sources are
   compiled `-flto` and optimized across files at the link (`-flto=auto -Os`; the hot files keep their
   `-O3`), not the SDK's (LTO there breaks its `--wrap` of `puts` and the like). The app is 554,444 B:
   98 KB to spare, 17.9 KB less than 101's, and about 5 to 7% fewer instructions on both cores
   (`emu_bench`). The code the cores share keeps its barriers: its rings and seqlocks are volatile with
   full fences, the config mailbox the SDK's spin lock, the flags volatile; inlined, each copy keeps
   its `dmb`. Checked on the emulator (every selftest, dual-core, as the build without) and on the
   owner's pedal (16 minutes of CC and PITCH floods, screens cycled, uploads and saved rigs under
   load: no fault, no reply missed); the owner's own check by hand is still to come.


103. **A mirror stream started under a MIDI flood comes whole** (the real pedal, 2026-12-29: a
   stream asked for while ~900 CCs a second came in sent its first ~9 KB, then nothing, flood
   over or not, till a new MIRROR_SUB 2; the first stream after boot never did). A stream's
   start sends the log ahead (LOGFILL) as it stood when it started, and its SYNC carries the
   entries since. Under a flood the log ran on while those went (with the EVENT stream on USB
   too, the mirror gets a fraction of it), so the SYNC carried most of a full log (1000 entries,
   ~7 KB): it never fit the 4 KB ring, and core1 tried it again every pass, sending nothing.
   Now the LOGFILLs go on up to where the log stands until a SYNC would carry at most 128 of its
   entries (`SYNC_LOG_MAX`, `mirror.nim`'s `preload_step`: ~1.4 KB at worst). The stream's
   format is the same. `tests/test_mirror.nim` starts a stream with the log full and 1000
   entries a second coming in, and `sim/mirror_lockstep.mjs` asks for a new stream in a flood on
   the emulator (3000 CCs a second there: its tap takes the pedal's MIDI as fast as it's made)
   and checks the mirror the same, during it and after.

104. **Group names on the pedal, and its menus' names** (the owner, 2026-12-30: one name per
   thing, "Unlit means 0 brightness", and the groups named on the pedal as in the editor).
   - The config's system settings gain `group_names` (a list of strings, Group 1's first, at most 8;
     the pedal's keyboard makes up to 12 characters, as a page name's: SYSEX.md, "The config's binary form"): what the pedal
     calls each exclusive group. None or "" is "Group n"; a name that is the default goes as none,
     and empty ones at the end are dropped. They're the rig's (in the fingerprint, edited on the
     pedal a rig edit). `split` sends each numbered group's name; `merge` puts a name the pedal
     has that isn't the one sent back in the document's group (cleared: "Group n").
   - Setup > Rig > **Groups** (after Pages): each group a switch is in, by name; one opened has
     its Name (the keyboard, as a page's: empty is "Group n") and its footswitches ("FS1, FS2, FS3";
     more than three "FS1, FS2 +k"). A switch's Group row shows the group's name.
   - The brightness settings without "unlit": the system's `unlit_level` is `off_level`, a
     switch's `lit_level` / `unlit_level` / `unlit_color` are `on_level` / `off_level` /
     `off_color` (the document's `display.unlit` is `display.off_level`, a light's `unlit` is its
     `off`). The menus: a switch's On brightness, Off brightness and Off color, the rig's Off
     brightness; a level of 0 reads "0%", never "off", and a switch's own default "rig's 10%".
   - One name per thing in the menus: Footswitch n (FSn where it's short), Expression pedal n
     (EXP n), the Encoder and the Encoder press, the Pedal; "Follows the gear" (yes, no, no LED),
     "Starts at", "Same on every page", "Thru: USB to USB" / "Thru: DIN and USB", Rig > Footswitches.
   The config's layout changes (its field names): a rig from an earlier build is refused and sent
   again. `tests/test_group_names.nim` (in `test_all`) checks the names both ways, the menus and
   the binary and JSON forms; `tests/test_editor_model.nim` an editor's group named and renamed.

105. **One MIDI byte parser** (a structural review, 2026-12-29). The running-status parser of
   incoming MIDI was copied into the Pico's, the ESP32-S3's and the host engine's HALs; it's one
   pure `MidiParser.feed` now (`models/midi.nim`: a byte in, what it completes out), and each HAL
   queues what it gives through hal.nim's `midi_byte`. Its behavior is the copies' (they were
   the same): channel messages with running status, a note on of velocity 0 a note off, pitch
   bends only while the tuner's up, real-time bytes anywhere (the clock, Start, Continue and Stop
   kept, the rest dropped), SysEx and system common ending the running status (whole SysEx
   messages are the SysexAssembler's), channel pressure, poly aftertouch and stray data bytes
   dropped. `tests/test_all.nim` tests it once. The app is 328 B smaller.
   With it, the `-d:rules_demo` build goes (`io_core.nim`: the demo pedal's program and config
   built in, run when flash held none, for the simulator and benches before rigs could be sent
   to it): nothing used it any more, and the demo pedal is a demo rig (Load rig) on every build.

106. **8 KB off the app** (the owner, 2026-12-30: "the cheap size savings first", from 101's size
   review). The app is 546,292 B, 8,184 B less than 102's 554,476, the updater 58,588 B (944 less),
   the bootloader 28,372 B. Nothing on the screen changes:
   - The regular 28 compressed (5,616 B): its bitmaps run-length coded as lv_font_conv codes them
     (`tools/font_compress.py`: lv_font_conv's coder and LVGL's decoder ported, every glyph decoded
     back bit for bit before anything's written, and the coder's output byte for byte lv_font_conv's
     on a font of each size). It draws the hold ring's gear and back arrow. The 14 and 18 draw most
     of the text, so they stay plain: compressed, they'd save 2.6 KB and cost ~4.5% more instructions
     over `emu_bench`'s kind of session.
   - The icons' alpha masks packed (`ui/glyphs.nim`: runs of clear and solid pixels as a value and a
     length, the rest as they are, 2,584 B to 816; checked lossless at compile time and expanded into
     the image as before): 1,632 B.
   - The CRC-32 a nibble at a time (`dfu/crc32.nim`: a 16-entry table, 64 B, not 1 KB): 936 B in the
     app, about twice the work a byte. Measured on the emulator: the mirror stream's start costs
     core1 0.03% of a core more, a raw update sends at the same 107 KB/s (the link's pace), a deflated
     one at 91.4 KB/s, not 93.7 (~0.1 s more an update). A normal boot reads no CRC.
   Screens compared pixel for pixel on the emulator before and after (76 shots of a session: home, the
   switches, Setup's menus, the hold rings, knob editing with its knob and turning arrows, with the
   factory rig and band-rig): the same, but for what moves with time (a ring's fill, a blink, the log's
   clock), as the instructions a pass take moved.

107. **576 KB slots, and slots that shrink** (the owner, 2026-12-30: "smaller slots, so a 2 MB board
   has more room for saved rigs"). `ICAP_SLOT_KB` is 576: B at 0x0A0000, the saved rigs from 0x130000,
   776 KB on 2 MB (194 sectors, 32 more than 640 KB slots left; on an 8 MB chip the 6 MB past 2 MB
   besides, as before). The app is 546,428 B of 589,824 (42 KB to spare; 550,660 with 104 and 105 merged), the updater 58,620 B; the
   704 KB build (`ICAP_SLOT_KB=704 ICAP_BUILD_DIR=csource/build-704`) stays the one the tests grow to.
   `RIGS_OFFSET` (`dfu/layout.nim`) is now the lowest the floor ever goes, fixed (0x130000), not the
   end of this build's B: a firmware reads every rig wherever its slots are, and the floor in the slot
   record says where they start. The first format's fixed floor is `V1_RIGS_OFFSET` (0x150000).
   - **Shrinking** (SYSEX-DFU.md, "Shrinking the slots"): a pedal on bigger slots updated to smaller ones
     needs no room (its new B ends below the floor), so the editor's update is growing's without ROOM:
     from A, the new B straight in; from B, the updater first. The record that confirms the new firmware
     lowers the floor to just above its B (`meta.lowered`, in `receive.confirm`'s record: trial cleared
     and floor lowered at once), and the pedal rescans its store, the freed sectors usable from then on.
     Never on trial, or by a trial that fails (the firmware the bootloader goes back to has the floor it
     knows); a first-format record never. Nothing moves: every rig stays where it was, and the old slots'
     sectors left above the new B read as free until a rig's saved there.
   - Accepted: after the confirm, the 640 KB firmware back in charge (only if the bootloader goes back to
     it, the confirmed slot damaged) wouldn't see rigs saved below 0x150000, and its next update into B
     would erase them.
   - The owner's pedal (640 KB, bootloader 2) updates to this through the editor's normal path:
     `sim/dfu_selftest.mjs` runs it from 7bd4f49's build (`build/slots-640.uf2`, `sim/old_firmware.sh
     7bd4f49 slots-640`) from A and from B, with five saved rigs right above its slots, and a power cut
     at each step of both (`--only=shrinkA,shrinkB,shrinkCuts`): every rig kept, the floor lowered once
     confirmed. Protocol 14's firmware (bootloader 1) gets this build by hand, once, as 704 KB did.
   `tests/test_dfu.nim` (shrinking from A and B, not lowered on trial nor by a failed trial, the first
   format never) and `tests/test_rig_store.nim` (a full store on 640 KB slots, the floor lowered by the
   HELLO that confirms the smaller slots, every rig kept, the freed sectors used); their fixtures place
   the slots as this build or the first format has them, as the pedal would.

108. **An encoder the program runs, its use Page, turns the pages; an encoder's knob read back
   starts where it does; a pad on a page takes its color while another shows** (found by
   `tests/test_both_ways.nim`, given the encoder's uses and push modes, 2026-12-30). An encoder with
   `"turn": "page"` whose push has steps of its own is the program's (`split`: its use Page, its
   `rotate` stepping the program's page), but the pedal gave the program an encoder's turns only
   with the use MIDI, so turning it did nothing. Now with the use Page the program gets them a
   detent at a time (`io_core`): a page a detent, stopping at the ends, as a standard encoder's. And
   a pedal's MIDI encoder read into a document (`merge`) didn't write its knob's `start` when it was
   the range's middle; to the program a knob with none isn't known, so the same encoder as the
   program's sent nothing for it at load, where the record sends its value. `merge` writes it
   always. A standard pad switch with pages kept one color for the switch (`standard.nim`), so it
   took its host's color only while its page showed (else a pad on another page, with another note,
   would have shown it): a pad's page come back showed what it had before, or another page's pad's
   color, where the program's pad shows the last its host sent. Now a paged pad has a color of its
   own on each page, taken whatever page shows. `tests/test_pages.nim` ("an encoder the program
   runs"), `tests/test_rules.nim` ("the encoder moving a knob") and `tests/test_standard.nim` ("pads
   on pages") check them; `test_both_ways`'s random rigs now have pads, the Tuner switch, every
   encoder use, every push mode, the encoder pushed and the pads' colors from their host.

110. **One list of rigs: the pedal's and the editor's** (the owner, 2026-12-30: "I think we only
   want the examples"; both places keep generally the same rigs, but only the open one is copied).
   - **No demo rigs in the firmware.** Load rig listed three of the editor's examples after the
     saved rigs ("Demo: Band rig", deflated in the firmware: `tools/demo_rigs.nim`,
     `demo_rigs_data.nim`, 11.6 KB of flash). They're gone: the editor's Examples are where rigs
     to start from are. A pedal with no editor has its saved rigs and the factory rig (New rig);
     Load rig (and its "No saved rigs yet" note) shows only on a pedal that keeps rigs (none on
     the ESP32-S3). `tools/zlib_raw.nim` (the demos' deflate) goes with them.
   - **The rig it plays keeps its saved copy up to date when another takes its place**: Load rig
     and New rig in its menus, and an editor's rig of another id (a config upload). Its copy is
     the newest saved rig of its id (a rig with no id: of its name); `keep_open_rig` saves it
     again first, as Save rig would, when it's changed since (its fingerprint, the version it was
     synced to, or edited), so an edit made on the pedal never leaves its copy stale. Nothing's
     written for a copy as it is, for a rig with no copy (one never saved stays unsaved), for Load
     rig on its own copy (that goes back to how it was saved: "goes back to how it was saved"), or
     when another saved rig (another id) has its name (that one is never written over by itself:
     the copy stays as it was). No room for both: the old copy goes first only if that makes room,
     else it stays. One save a switch is enough: the rig played is in the config's region through
     a power cut. The confirmations say so ("its saved copy is updated first", else "Save rig
     first to keep it").
   - **A rig is its id, whatever its name**: a save (Save rig, the switch's, or one sent as
     target 5) replaces the saved rigs of its name and those of its id (it was renamed since), so
     a rig has one copy.
   - **New rig is a rig of its own**: core0 makes it (CMD_NEW_RIG, after the rig played keeps its
     copy), the factory rig with a new id (16 hex digits from the pedal's unique ID, the time and
     the rig it played), never synced; it kept the rig's id before, so an editor took it as an
     edit of the open rig. An editor connected opens it as another rig.
   `tests/test_rig_store.nim` checks each (and power cuts at every flash operation of that save,
   with room and without), `sim/saved_rigs_selftest.mjs` the menus' Load rig and New rig and an
   editor's upload on both engines. The app is 8.9 KB smaller (558116 B, now 549204 B).
   In the editor (no protocol change): Your rigs is one list, its rigs and a connected pedal's by
   id, marked only where one is in one place; the rig opened while connected is played and kept
   on the pedal, the only one copied; Delete takes a rig from both, Remove from pedal from the
   pedal alone (PEDAL-CONNECT.md, "Your rigs: one list"; `sim/editor_rigs_selftest.mjs`).

111. **The tuner's own When it opens / When it closes** (the owner, 2026-12-31: a switch that mutes
   everything and opens the tuner, the mute coming off however the tuner closes). The Pedal's
   built-in Tuner has steps of its own, written on the Pedal under its id with a toggle's keys
   (`"gear": {"pedal": {"tuner": {"do_on": [...], "do_off": [...]}}}`, `dsl/SCHEMA-V1.md` §4),
   the one thing about a built-in part a document writes. They run once each time it opens or
   closes, whatever does it: a step (in that step's place, nested as a toggle's own steps are), the
   pedal's own Tuner switch (its record's step, so the program's steps run for a standard switch
   too), a click or the hold leaving its screen, Setup > Tuner, an editor. Not for a step leaving it
   as it was, and not for how it is when the pedal starts or a rig arrives (`Player.set_tuner`, as
   `set_power`). Steps opening and closing it in a loop are refused, as a toggle's are (`loops`:
   the tuner's steps are its toggle's in `pedal_gear`); the runtime's nesting cap stays behind that.
   - **Program format 24**: a header slot, `H_TUNER` (36 header words), the tree's `tuner_changed`
     (an If on `{"pedal": "tuner"}`: `do_on`, else `do_off`). `OP_SET_TUNER` runs it when it changes
     the tuner, `Runtime.tuner_changed` when the pedal did (`set_pedal`, every pass). Neither runs
     while the editor's section is out of date. The reference engine does the same
     (`dsl/engine/icapn_engine.nim`), held to it by the eval `dsl/v1/evals/tuner-steps.json`.
   - In the editor: Screen's panel ends with Tuner, its When it opens and When it closes (the same
     steps editor as the rig's own steps; `do_on:pedal/tuner` / `do_off:pedal/tuner`, written down
     only while one has a step), there with no screen too; a problem in them is Screen's.
   `tests/test_rules.nim` (the eval, once per change, nested, the loops and what's refused),
   `tests/test_tuner.nim` (on the pedal: the Tuner switch's record, the pedal closing and opening it,
   a step, nothing for the tuner up as the rig arrives), `tests/test_both_ways.nim` (every third
   random rig with the tuner's steps, from its first step: see its note on the load),
   `tests/test_editor_model.nim`, `sim/tuner_selftest.mjs` (both engines: opened by the Tuner switch
   and a step, closed by a click of the encoder, its hold and the switch) and
   `sim/editor_onemode_selftest.mjs` (Screen's Tuner, a step added). The app is 264 B bigger
   (541228 B, now 541492 B of the 589824 B slot).

112. **The screen in the owner's IR_Black, its text in Jost** (the owner, 2026-12-30: the editor and
   the pedal after their VS Code theme; "Toggles on the pedal should use the ir_black neon green").
   `ui/render.nim` and `ui/scene.nim`: the grays a little purple (the header `#1e0b2b`), a purple
   (`#7b1fa8`) under white text for what's selected, IR_Black's neon green (`#a8ff60`) for rings,
   arcs, a toggle on, the battery good and in tune, crimson (`#dc143c`) for warnings. The fonts
   (`csource/icap_font_*.c`, now `jost_*`) are Jost Medium and Bold with FontAwesome's symbols,
   made by `tools/make_fonts.sh` (was LVGL's Montserrat); the bold 28 and 40 compressed as before.
   No format change. Tests: `sim/tuner_selftest.mjs` and `sim/usb_role_selftest.mjs` look for the
   new colors. The app is about 6 KB smaller than with Montserrat (534948 B before the tuner's steps).

113. **A rig for more footswitches than the board has runs on it** (found drawing the editor's
   Band rig, ten switches, for the six-switch ESP32-S3 SuperMini: every advanced control dark,
   "rules out of date"). `io_core.check_rules` asked whether the program runs every advanced
   switch in the config, the board's or not; the player has a control only for the board's, so
   a switch past the board's last counted as missing and the whole program as out of date. Now
   only the board's switches are asked; the config's others do nothing there (as the editor says
   of what a device lacks). No format change; a rig sized to its board runs as before. Test:
   `tests/test_pages.nim` ("a rig for more switches than the board has": switch 1 runs the
   program on the SuperMini while switch 9 is the program's too; fails without the fix).

114. **28 KB off the app** (the owner, 2026-12-30: "the cheap size savings are worth doing", the rest
   of 101's size review). The app is 507,204 B, 27,784 B less than 534,988 (4d44f7f): 82,620 B to
   spare in its 576 KB slot, 17,084 B under a 512 KB one (the slot size stays the owner's call: TODO.md,
   "Smaller slots"). The updater and bootloader are as they were. Nothing on the screen changes:
   - `io_core` and `ui/model` compiled `-Os`, out of the hot files (`csource/CMakeLists.txt`): 13,888 B
     and 9,128 B. Measured on the emulator (`emu_bench.mjs`'s session, the instructions each function
     ran, as PERF.md's "Code size and optimization"): `io_core`'s cost 2.6% more instructions,
     `ui/model`'s 1.6%, the same instructions per byte saved, so both went. Together: dual-core, core0
     runs 3.8% more (502.7 M to 521.6 M over the session; about 0.5 M a second, 0.35% of the core) and
     core1 0.9% more (173.9 M to 175.4 M); one core, the busy phases 3.6% and idle 4.7% more; `bench.mjs`'s
     idle pass 57.6 k to 60.3 k instructions, a switch to its MIDI the same (median 657 µs to 662 µs,
     one core), core0's deepest stack 240 B less; `mirror_perf.mjs`'s core1 the same. The costs are
     mostly calls where `-O3` had inlined (the LED colors' `led_of_look`, the program's `std_is_on`, the
     UI model's `[]`, memcpy for copies).
   - `io_core.tick` never inlined (`{.noinline.}`): `-Os` inlined it into each of the main loop's call
     sites (one core and two): 2,744 B. `sim/bench.mjs` counts the passes by its entry (and now finds
     its symbols under LTO's `.constprop.0`-style names, which it hadn't since 102).
   - The bold 14 and 18 compressed as the bold 28 and 40 are (`tools/make_fonts.sh`: lv_font_conv
     without `--no-compress`; their bitmaps byte for byte what `tools/font_compress.py` makes): 2,048 B.
     They draw the headers' titles and a value being edited, and cost core1 about 0.2% more over the
     session.
   - Not done: the regular 14 and 18 compressed (2,240 B) would cost core1 27% more instructions
     (173.9 M to 221.4 M) and the one-core busy phases 10%: they draw the lists and the log. `-Oz` builds
     the same code as `-Os` for the RP2040 (GCC 15.3); one LTO partition (`-flto-partition=one`) makes
     the app 4.6 KB bigger. The icons' masks (already packed, 816 B, 106) as 4-bit alpha would save at
     most a few hundred bytes and change their edges; the CRC-32 is a nibble at a time since 106.
   - Found: `publish_status`'s comparison of the status block with the last one sent (Nim's `==` on
     `Status`, field by field, each name a char at a time) is about 15% of the instructions of
     `emu_bench.mjs`'s session (12 k a pass), the program's `word_of` 11%. The first is 115.
   Screens compared pixel for pixel on the emulator before and after (130 shots of a session with the
   factory rig and band-rig: home, every switch, holds, the encoder, Setup's menus, knob editing with
   its arrows, the log; and 72 of every Setup menu entered, each row edited and turned): the same, but
   for what moves with time (a ring's fill, a blink, the log's clock), as the instructions a pass
   take moved.

115. **core0 a tenth lighter: the status block compared as memory** (the owner, 2026-12-31, after 114's
   finding). Every pass core0 builds the status block core1 shows (`publish_status`) and sends it if
   it differs from the last one sent. Nim's own `==` on `Status` compared it field by field and each
   array (the switches' labels, the saved rigs' names and serials, the knobs' names: most of its
   ~1.7 KB) an element at a time, about 15% of everything `emu_bench.mjs`'s session ran. `xcore.==`
   on `Status` compares the same fields, but an array of plain values (integers, chars, bools, or
   arrays of them) as memory at once (`equal_mem`): equal elements are equal bytes for those types,
   and the padding between fields is never compared, so what's sent, and when, is as before. The app
   is 1,304 B smaller too (505,900 B: 83,924 B to spare in 576 KB, 18,388 B under 512 KB).
   - Measured on the emulator (`emu_bench.mjs`): two cores, core0 450.0 M instructions over the
     session, 13.7% fewer than 114's 521.6 M and 10.5% fewer than before it (502.7 M), core1 the same
     (174.2 M); one core, busy 300.6 M to 277.0 M, idle 151.0 M to 132.9 M. `bench.mjs` (one core):
     the idle pass 60.3 k to 53.1 k instructions (core0 busy 12.1% to 10.6%), a switch to its MIDI
     the same (median 662 µs). The comparison is now newlib's `memcmp`, 5.5% of the session (it goes
     a byte at a time where the names sit at offsets not a multiple of 4).
   - Not changed: the program's `word_of` (`rules/program.nim`, 11%: about 7 M calls over the
     session) is a few instructions a call, out of line under `-Os`; its cost is how often the
     program's tables are read each pass, not the helper, so no change there is obviously cheap.
   Screens compared pixel for pixel as in 114 (130 + 72 shots): the same, but for the log's clock.
   Test: `tests/test_all.nim` ("the status block's ==": a change in any one field, down to an
   array's last element, makes two unequal, as Nim's `==` says; equal copies are equal).

116. **Expression pedals calibrated, heel to toe** (the owner, 2026-12-31, from the market survey:
   pedals that won't reach 0 or 127). The jack's calibration (`Expression.cal_min`, `cal_max`, the
   pedal's own, never the rig's) existed but nothing set it, and the jack was read at 7 bits before
   it: a pedal reading 10..115 stretched to 0..127 skipped a value in ten. Now every HAL's
   `read_adc` gives the ADC's 12-bit counts and `jack_input.nim` takes them through the
   calibration to the 0..127 position the rig reads (rounded; 0 and 4095 is the full range, as
   before); a calibration is kept only with its toe at least an eighth of the range past its heel
   (`MIN_CAL_SPAN`). Both a standard pedal's record and the program read the calibrated position
   now (an advanced pedal read it raw), and an advanced pedal's record keeps its calibration in
   the blob (it was reset to the default). Knob editing from a pedal reads it too.
   - **On the pedal:** an expression pedal's settings (continuous, or advanced) have **Calibrate**:
     "Rock it heel to toe", Now (the reading, as a percentage of the ADC's range) and Heel to toe
     (the lowest and highest so far), then **Save** (once they're far enough apart) or **Cancel**,
     and **Reset to full range** while it's calibrated. Core0 sends core1 the jack's counts while
     Calibrate is up (as for Controls' sweep); it's a pedal setting (the config's stream event says
     its own settings changed).
   - **Over SysEx (protocol 18):** CALIBRATE (jack, on/off) has the stream say the jack's reading,
     lowest and highest since (EVENT 15, the ADC's counts), the jack quiet meanwhile; SETTINGS 11 +
     2j and 12 + 2j are jack j's heel and toe (read, and written all or none: NAK 6 for one too
     narrow). INPUT 4's position is now as the rig reads it (after calibration; a controller's
     mirror of a jack too), so a dial the same as a jack doesn't go through it twice; the stream's
     jack is still as read (before calibration). SYSEX.md, "Calibrating a jack".
   - **In the editor:** a continuous expression pedal's panel has Calibration while a pedal or
     the simulator runs: what's kept, Calibrate… (live reading, Save / Cancel), Reset to full range
     (ADVANCED-EDITOR.md). The simulator's slider is the jack's 12-bit reading, so it calibrates as
     a real pedal does; the editor puts the simulator's calibration back each time it restarts.
   - **Format:** the config blob's format is 2 (`CONFIG_FORMAT`: the calibration's units changed),
     so a config from an earlier build is refused and sent again; the rig's fingerprint holds the
     calibration at the new full range (0, 4095).
   Tests: `tests/test_expression.nim` (in `test_all`: the math, every position reached, a standard
   pedal's knob, the blob, SETTINGS and CALIBRATE, the menus' Calibrate, Save, Cancel, Reset),
   `sim/expression_selftest.mjs` (both engines: calibrated over SysEx from 20%..80% of the jack,
   every value reached, a narrow one refused, reset), `sim/editor_expression_selftest.mjs`
   (Chrome: the panel's Calibrate… on the simulator's slider, Save, kept through a change and a
   restart, not in the rig, Reset). The app is 4.0 KB bigger (534988 B, now
   538988 B of the 589824 B slot).

117. **An expression pedal's curve** (the owner, 2026-12-31): Linear (as before), Logarithmic or
   Exponential, per expression pedal, the rig's. `Expression.curve` (`ExpressionCurve`), applied
   by `jack_input.position_of` to the calibrated reading at the ADC's 12 bits, before the knob's
   range (`min`, `max`; reversed is those swapped), so a standard pedal's record and the program
   read it the same: logarithmic is `4095 - (4095 - f)² / 4095` (rises fast from the heel, half
   way 95 of 127), exponential `f² / 4095` (fine near the heel, half way 32); integer math, no
   table. A pedal used as a switch has none (its thresholds stay put). Driven positions (an
   editor's INPUT, a controller's mirror) are as set: already the rig's.
   - **Format:** the document's expression control has `curve` ("linear", "logarithmic",
     "exponential"; left out, linear; refused otherwise; none on a mirror); the record has it
     (the JSON's `curve`, left out when linear), an advanced pedal's placeholder record too; the
     blob's layout changed (`CONFIG_LAYOUT`: a config from an earlier build is refused and sent
     again), and with it every rig's fingerprint.
   - **On the pedal:** a continuous pedal's settings have **Curve** (linear / logarithmic /
     exponential) under Heel and Toe; it's the rig's (edited), and `merge` writes it back.
   - **In the editor:** a continuous pedal's panel has **Curve** under its range, with its ⓘ
     (ADVANCED-EDITOR.md); set up as a switch or mirroring, it goes.
   Tests: `tests/test_expression.nim` ("expression pedals: curves": the math, a standard pedal
   and its reversed range, the record, the blob, merge, the program's reading it, the menus),
   `tests/test_both_ways.nim` (random rigs' continuous pedals get a curve: records and program the
   same), `tests/test_editor_model.nim` (upload and back, standard and advanced, a mirror),
   `sim/expression_selftest.mjs` (half way on both engines), `sim/editor_expression_selftest.mjs`
   (the panel's Curve). The app is 160 B bigger (538988 B, now 539148 B).

118. **A Sweep step** (the owner, 2026-12-31): a gear's knob from where it is to a value over a
   time in ms, optionally back again, so a footswitch can swell a volume or move a wah without a
   pedal. `{"op": "sweep", "gear", "part", "to", "ms", "back"}` (dsl/SCHEMA-V1.md §6): `ms` 1 to
   30000 (the program's memories are 16 bits), `to` clamped to the knob's range, `back` true or
   false; a knob that sends a CC (not a number, not the Pedal's).
   - **How it runs:** lowered onto the program's timers (`v1.lower_sweeps`, `sweep_tick`): each
     swept knob gets memories (where it started and goes, how long, how far, back and returning)
     and a timer that every 10 ms moves the time on and sets the knob part way, sent only when the
     value changes (so at most every 10 ms, and a slow one only as often as it changes). Part way
     is the program's new `lerp` (OP_LERP: n of d of the way from a to b, rounded half away from
     zero; the reference engine has the same), so `FORMAT_VERSION` is 25: an earlier firmware
     refuses the program ("unsupported version") and the editor offers the update.
   - **Stopping:** anything else setting the knob cancels its sweep first: its expression pedal
     moved (even to the value it has), a Set step, a group applied. Starting a sweep of a knob
     already sweeping starts from where it's got to. Turning the knob from a switch's knob editing
     or a controller's dial doesn't stop it (those write the knob natively; not asked for).
   - **In the editor:** the step Sweep a knob (to, over … ms, and back, with its ⓘ;
     ADVANCED-EDITOR.md); one on a number or the Pedal's is a problem ("sends nothing").
   Tests: `dsl/v1/evals/sweep.json` (test_rules: the runtime and the reference engine the same,
   up, down and back, values sent as they change, the pedal stopping it, a slow one),
   `tests/test_expression.nim` ("a Sweep step": on the pedal, a footswitch's sweep up and back,
   each value once and 10 ms apart at least, the pedal moving stops it; what the step must say),
   `tests/test_editor_model.nim` ("the Sweep step"), `sim/expression_selftest.mjs` (both engines),
   `sim/editor_expression_selftest.mjs` (the step's fields). The app is 352 B bigger (539148 B, now
   539500 B of 589824 B).

119. **The rig's tempo: Tap tempo, MIDI clock and a beat to blink with** (the owner, 2026-12-31;
   phase A, everything but the editor; UNIFIED-CONFIG.md, "Tempo"; `tempo.nim`, the clock that
   was the pads' moved there and made the rig's).
   - **The tempo:** one per rig, the document's `tempo` (40..300 BPM, 120 when left out), the
     config's `system.tempo`. The one playing is the Pedal's built-in knob `tempo` (read as
     any knob, set by a `knob` step, lowered to `set_tempo`), the runtime's and kept with the
     rig's state (the memory `~tempo`, live_store, with the rig's tempo it started from: a rig
     whose tempo's been changed since, by an editor or the menus, starts at its new one), so a rig
     comes back at the tempo it was left at.
   - **Tap tempo** (`{"op": "tap_tempo"}`): the average of the last 4 intervals, a whole BPM;
     a gap of 2 s starts over; beside a gear's own tap in one press. A switch whose press is
     only that, its light one color, is standard: the new mode **tap tempo**
     (`"send_mode": "tap_tempo"`). A tap pops the tempo up as a knob moved does.
   - **Clock out** per port (`clock_out`: `usb`, `din`, `wireless`; the config's `clock_usb`,
     `clock_din`, `clock_air`; off by default): 0xF8, 24 a quarter note, all the time, straight
     to the port (not the queue or the log), on the µs timer. core0's loop wakes for each tick:
     a one-shot alarm on the RP2040 (`idle_wake_at`), the wait cut short on the ESP32-S3, the
     host engine's next pass then. On the emulator (dual core, 0.1 ms stamps) each tick is
     within 0.33 ms of a perfect grid (0.14 ms rms) at 100 BPM, the pass it lands in the
     lateness (at the 4 ms cadence alone it was 1.5 ms, intervals 24 to 28 ms); on the host
     engine, exact. Start, Stop and Continue: the new **Transport** step only
     (`{"op": "transport", "message": "start" | "stop" | "continue"}`, every port), never
     by itself: a real-time message has no channel, so not Send MIDI.
   - **Clock in:** a clock heard on any port has the tempo while it runs (whole BPM, 0.75 BPM
     hysteresis): taps and steps setting it change nothing meanwhile; stopped (500 ms without
     a tick), the last tempo stays. The pads' beat is the same beat.
   - **Thru** now passes real-time messages as it does the rest (before, none), but the clock
     on a port sending its own (the pedal's goes there instead, at the tempo it follows);
     Start, Stop and Continue pass.
   - **The blink:** a light's `"blink": "tempo"` flashes with the beat (lit a quarter of it,
     150 ms at most; the rig's off brightness between; off, as it is); a switch or pad whose
     press has a Tap tempo step has it unless `"blink": false`. The record's `tempo_light`
     (tap tempo: on unless turned off; toggle, momentary, page and Tuner switches: off unless
     on). The program's control blink is 2 for it (`BLINK_TEMPO`).
   - **On the pedal:** Setup > Rig > **Tempo** ("120 BPM") opens Tempo: the tempo, set with the
     encoder (the rig's and the one playing); "Following MIDI clock" while one runs; **Clock
     out: USB**, **Clock out: DIN**, **Clock out: wireless** (those the board has; DIN and
     wireless one wire on the STD10: DIN's shown). A switch's mode **tap tempo**, and
     **Blink with tempo** on a switch that can (on for tap tempo, off for the others).
   - **In the editor** (phase B; ADVANCED-EDITOR.md): Settings' **Tempo** and **MIDI clock out**
     (the ports the device has), the steps **Tap tempo** and **Start / Stop / Continue**, a
     footswitch LED's **Blink with tempo**, the Pedal's Tempo wherever a knob or number is picked
     (in BPM). No live tempo of its own: a real pedal's would need a stream event.
   - **Formats:** the program's `FORMAT_VERSION` is 26 (`OP_SET_TEMPO`, `OP_TAP_TEMPO`,
     `OP_TRANSPORT`, the value `PV_TEMPO`); the config's layout changed (`CONFIG_LAYOUT`: the
     system's tempo and clock flags, a switch's `tempo_light`), and with it
     every rig's fingerprint (the tempo and the clock flags are the rig's). The JSON config:
     `system.tempo`, `clock_usb` / `clock_din` / `clock_air` (when on), a switch's
     `"send_mode": "tap_tempo"` and `tempo_light`, a real-time message `"realtime"`. SysEx
     itself unchanged.
   Tests: `tests/test_tempo.nim` (in `test_all`: taps, the beat, the clock out's rate and
   spacing, clock in and its priority, thru, the pedal's Tap tempo switch and its light, the
   kept tempo, the menus, the format round trip), `dsl/v1/evals/tempo.json` (test_rules: the
   runtime and the reference engine the same), `tests/test_both_ways.nim` (random rigs get Tap
   tempo switches, lights with the tempo, a tempo and clock out), `tests/test_editor_model.nim`
   (the Pedal's Tempo), `sim/tempo_selftest.mjs` (both engines: taps, the clock out's rate and
   jitter, clock in, thru, the blink, the tempo kept across a restart on the emulator),
   `sim/editor_tempo_selftest.mjs` (Chrome: the editor's, and the pedal live). The app is
   7624 B bigger (509724 B, now 517348 B of 589824 B).

120. **A second USB MIDI port for the controllers** (2027-01-01; CONTROLLERS.md, "Where it goes").
   - **USB:** the MIDI interface has two cables (`csource/usb_descriptors.c`, written out by hand:
     two embedded jacks in and two out, each named): cable 0 "iCap'n MIDI Controller" as before,
     cable 1 **"iCap'n Controllers"**. TinyUSB's stream calls keep one message in progress for
     every cable and read without the cable, so both ways go as USB-MIDI packets
     (`usb_midi.nim`: running status, SysEx, real time inside it); the port `PORT_CTL`, the
     output `OUT_CONTROLLERS` ({PORT_CTL, PORT_AIR}). The ESP32-S3 the same over TinyUSB; one
     port on QEMU and in gear mode (the controllers' traffic to the device).
   - **What goes there:** the pads' lights (USB's share; DIN's stays), a MiniLab's SysEx, the
     Device Inquiry. The rest stays on the main port (gear, clock, thru, the editor, TUNER, a
     Pad-mode footswitch's notes). Heard on either port; nothing on the Controllers port is
     passed thru, and the only frame of ours answered there is CONTROLLERS.
   - **SysEx:** protocol 19: **CONTROLLERS** (0x2F), answered on the port that asked by
     **CONTROLLER_LIST** (0x49): a count byte, then each controller's dialect, name length and
     ASCII name (SYSEX.md, "The rig's controllers"); EVENT 6's route bit 4 the Controllers port.
   - **Formats:** the program's `FORMAT_VERSION` is 27 (a controller's record is 6 words: its
     name, a string index). Config unchanged.
   - **The simulators:** the emulator's rings `ICAPCTLO` / `ICAPCTLI`, the host engine's
     `icap_ctl_*`, `takeMidi(PORT_CONTROLLERS)` / `sendMidi(bytes, PORT_CONTROLLERS)`; the editor
     passes the computer's devices to and from the Controllers port (a pedal without one: its
     USB port), and the plugin has a second MIDI output, "Controllers" (apple/PLUGIN.md).
   Tests: `test_all` (the packets; `test_live_store`'s "the Controllers port"), `test_rules`,
   `sim/pad_controls_selftest.mjs`, `sim/minilab_selftest.mjs`, `sim/connect_selftest.mjs` (both
   engines: what goes where, a pedal with two ports), `sim/editor_connect_selftest.mjs`,
   EngineKit's `swift test`. The app is 1976 B bigger (519320 B of 589824 B); RAM +2.6 KB static
   (the Controllers port's SysEx and input buffers, its sim rings).

121. **The controllers' dot and notes** (2027-01-01; CONTROLLERS.md, "Finding the controller"). The
   title bar's `PAD` / `PAD?` is a dot left of the battery: green while the rig's controllers
   answer, gray while one doesn't (the editor's "connected" / "?" beside a controller's cells the
   same dot). The hint's place ("Hold for setup", "Hold to go back") says "<gear> connected" or
   "<gear> disconnected" for 3 s when a controller's maker starts or stops answering, and
   "disconnected" again every 15 s while one isn't (none the first 15 s of a rig). core1 gets the
   note in the shared state (`ctl_note`, 48 bytes). Tests: `test_live_store`'s "the controller's
   notes", the editor's pads and MiniLab selftests.

122. **A new USB product ID for the two ports** (2027-01-02). macOS and iOS keep a USB MIDI device's ports
   by its IDs, so a pedal updated to the second port (120) still showed one port on a Mac that knew it:
   its descriptor declared both, CoreMIDI kept the old layout. The product ID is now `0x4D4A` (the
   placeholder `0x4D49` had one port) and the device release 1.01, so every computer reads the ports
   fresh; the old entry stays behind as an offline device. Change the product ID again whenever the ports
   change.

123. **Shorter USB names** (2027-01-02). The pedal is "iCap'n" (it was "iCap'n MIDI Controller"), its
   ports "iCap'n" and "Controllers", which macOS shows as "iCap'n Controllers" (it put the device's name in
   front: "iCap'n MIDI Controller iCap'n Controllers"). The names are kept by the IDs too (122), so the
   product ID is `0x4D4B` and the release 1.02. Still to check on the pedal: the names on a Mac, an iPhone
   and Windows.

124. **Rig > Tempo drawn, lists rebuilt when their rows change** (2027-01-02). Rig > Tempo came up blank:
   `render.list_screen` left it out. A test now checks that every screen with rows is drawn as a list. A
   list whose rows kept their count but changed kind (Pages after the first Add page, its notes becoming
   pages) kept the old rows' look until it was left. The list is now built again when any row's kind,
   chevron or note value changes, compared in place each frame. The menus' notes are sentences ("No saved
   rigs yet. Save rig keeps this one.").
