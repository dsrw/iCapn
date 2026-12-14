# Firmware changes the new editor needs

A running list, kept while the editor's layout rethink is built (prototype in
`web/editor/proto/`). Not all of these block the editor; each says whether it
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
2. **Reload config and program, then redraw the current screen**, without a
   reboot and without resetting state (effects' memories, the current snapshot,
   switch states), so flipping between Edit and Play is not a reset.
   - Verify: does writing the config over SysEx apply live today? Does loading a
     new rules program need a reboot? If it does, that is the first blocker.

## Gear

3. **Explicit channels only.** The editor always writes a channel on every
   message; the pedal-wide default channel stays as a device setting for
   controls set up on the pedal itself (merge turns "default" into a number when
   a document is opened). No firmware change; noted so nobody removes the device
   setting.
4. **On/off values.** An on/off CC with editable on and off values (not just
   127/0). Verify what standard switches send; advanced steps can already send
   any value.
5. **Per-gear output: USB, DIN or both.** Verify whether the firmware can send a
   message to one output only. If not, it needs a per-message (or per-gear)
   destination. Doesn't block: everything can go to both until then.
6. **Actions while held.** An action with a press message and a release message
   (looper record while held, note on/off). Verify the rules runtime has release
   events for every control kind that can run an action.
7. **Gear state follows incoming MIDI.** An on/off or an option changed on the
   gear itself updates the pedal's memory of it (and so lights and groups).
   Already on ADVANCED-EDITOR.md's "Not yet" list.

## Controls

8. **Encoder and expression pedals drive a gear's knob.** The encoder (when set
   to send MIDI) and expression pedals send a knob's CC over its range. Verify
   what standard expression/encoder configs can express; the rules runtime may
   be needed for ranges.
   The encoder's use (send MIDI, scroll the log, brightness) is a System
   setting on the device today; the editor shows and sets it on the encoder
   itself. Verify it round-trips through split/merge.
9. **Encoder push runs steps**, like a footswitch (the prototype's push does
   "Delay: tap tempo"). Verify an advanced encoder's push is a full control in
   the rules runtime; holding it must still always open setup.
10. **"When the pedal starts" steps** replace the raw boot message: run a list of
   steps (apply a group, send an action) at power-on. Needs a start hook in the
   rules program.
