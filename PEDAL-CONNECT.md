# Connecting the editor to a pedal

The plan for driving a real pedal from the editor the way it drives the
simulator. The pedal's side is built (`FIRMWARE-CHANGES.md` 1, 20–24; the
protocol is `SYSEX.md`), and so is a client for it, `sim/pedal-link.mjs`,
which the simulators have as `core.link`. The editor doesn't use it yet: its
Connect button is disabled.

## What it should do

- **Play:** pressing a switch on the pedal lights it in the editor; gear in the
  editor follows what the pedal sends **and what it hears**, from any source:
  USB, DIN, or the radio (a pedal plugged into a real rig through a Mate).
  Clicking a switch in the editor presses it on the pedal.
- **Edit:** pressing a switch on the pedal opens it in the editor (on the page
  the pedal is on). The pedal doesn't act on the press: no MIDI, no state
  change. Same for the jacks and the encoder.
- **Settings** apply to the pedal: the rig's (palette, screen) as part of the
  rig, the pedal's own (brightness, wireless, MIDI thru) to both sides when
  changed while connected.
- **One simulator at a time.** Connected, the editor's simulator stops; the
  pedal is the pedal. Disconnected, the simulator boots with the document as
  it is. Connecting and disconnecting are one click each, and the editor
  reconnects by itself to the last pedal when it reappears (unplugged and
  plugged back, rebooted after flashing).

## One interface for the simulator and the pedal

The editor already drives the simulator through a handful of calls: inputs
(press, release, turn, move, push), MIDI in and out, LEDs, and booting with a
config and program. A connected pedal is a second implementation of the same
interface, so Play and Edit don't care which one they have.

The transport underneath is the host's: Web MIDI (Chrome, Edge) in a browser,
the iOS app's own MIDI in the app, a radio link through a Mate. The editor
only needs bytes in and bytes out.

## Rig and pedal

- **The rig** is the document: gear, groups, pages, controls, the palette and
  the screen settings. It syncs when the editor connects (below).
- **The pedal's own settings** aren't synced: the editor and the pedal can
  each keep their own. A change made while connected goes to both (SETTINGS
  frames). The pedal keeps its own when a config is uploaded, whatever the
  config says, so a rig never resets them.

Every setting the pedal keeps outside its controls, and whose it is:

| setting | whose | why, and what to watch |
|---|---|---|
| palette | rig | lights are palette numbers; pedals don't share palettes |
| show state, log MIDI (both/out/in/none) | rig | the home screen's layout; editing them on the pedal is a rig edit |
| encoder use | rig | what the encoder does on the home screen; editing it on the pedal is a rig edit |
| name | rig | the pedal shows the rig's name; the pedal itself is known by its unique ID |
| brightness (and min/max) | pedal | the room you're in, not the rig |
| show battery, battery charging | pedal | the hardware |
| radio on, wireless ID | pedal | pairs with a Mate. Changing the ID while connected through that radio cuts the connection: say so first |
| MIDI thru USB, thru DIN | pedal | how it's cabled. A rig that leans on thru (a DAW's clock to DIN gear) works only on a pedal set up for it |
| default channel | gone | the pedal drops it (FIRMWARE-CHANGES 3): every control has its own channel |
| a jack's calibration | pedal | fits the expression pedal plugged in; an upload keeps the pedal's (standard and program-run jacks alike) |
| boot message | rig, later | MIDI sent at power-on (a looper's resync ping) is about the gear. Today it's a pedal setting the editor doesn't show and the simulator never sends; it becomes the document's `start` actions once those are lowered |

## Syncing the rig

There's no save to the pedal and no load from it. Connecting syncs, and
while connected every edit goes to the pedal as it's made (a moment after the
last change); an edit made on the pedal (its settings menu) comes back to the
editor as an undo step.

When the editor connects and the two rigs differ, it shows a dialog:

| the two rigs | the dialog says | choices |
|---|---|---|
| the same rig, one side has changed since the other's version | which side is newer (the pedal's, or this editor's) | keep the newer, keep the older, rename |
| the same rig, both sides changed since they last matched | both changed, loudly | keep the pedal's, keep this one, rename |
| no common ancestor (another rig, a new file) | they're different; neither is called newer | keep the pedal's, keep this one, rename |

- **Rename** keeps both: the rig you don't take stays in the editor under a
  new name, so nothing is lost. (That makes the editor a place with several
  rigs, not one draft: the name menu becomes a list of your rigs.)
- **Newer means descended from**, not a later clock: the pedal has no clock.
  Each rig has an id, made when it's created (the side kept under a new name
  in a conflict gets a new one; changing a rig's name doesn't), and a version, a fingerprint of its content. The editor keeps each rig's
  recent versions; the pedal keeps the id and version it was last synced to,
  and notes when it's edited on the pedal. So:
  - the pedal's rig unchanged since its synced version, and that version is
    in the editor's history: the editor's is newer;
  - the pedal's rig edited since its synced version, and the editor's is
    still that version: the pedal's is newer;
  - both moved on: both changed;
  - different ids: different rigs.
- **The fingerprint** covers only the rig: the pedal's controls, palette,
  advanced source and the rig's part of `system.json`, never brightness or
  wireless. The editor computes it in the pedal's own form (split, then a
  round trip through `config_io`, the pedal's own code), so a rig and the
  config it became compare equal. It's `src/icaptain/rig.nim`
  (`rig_fingerprint`; the editor's upload carries it as `fingerprint`), and
  `SYSEX.md` says exactly what it covers.
- **The rig's id and history travel in the document** (`editor`), so a rig
  saved on the computer and opened in the iOS app still knows where it stands
  with a pedal.

## The protocol, in outline

On top of `SYSEX.md`'s commands (its "Connecting an editor" has the frames):

- **Which rig.** The pedal stores the rig's id and the version it was synced
  to with its config (`system.json`'s `rig_id`, `rig_version`), and a mark
  when the rig is edited on the pedal (`rig_edited`). An upload is a sync:
  the pedal takes its fingerprint as the version. INFO has all of it.
- **Who's there.** INFO adds the pedal's unique ID (the RP2040's flash ID),
  and the board descriptor becomes readable (another READ target): switch
  count, jacks, encoder, screen, label length. The editor draws the pedal it
  finds and refuses gracefully when the firmware is too old for the rig.
- **Watching.** The editor subscribes; the pedal then streams input events,
  its LED colours when they change, every MIDI message it sends and hears
  (with where it came from: USB, DIN, radio), page changes, and a note when
  its config changes. A subscription has a lease: an editor that goes quiet
  is dropped, and the pedal goes back to playing with its screen unlocked.
- **Driving.** Commands to press, release, turn, move and push, and to switch
  the pedal between playing and editing (editing: report inputs, don't act).
  SHOW puts a screen up (a control's settings, the list, home, setup) and
  holds it there.
- **Settings.** The pedal's own settings read and written on their own,
  without a whole config upload.

## Open questions

- **A second USB MIDI port for the editor.** If the editor and a DAW share
  the pedal's one port, the DAW sees the editor's SysEx stream, and on
  Windows only one program can open a MIDI port at all. A second port
  ("iCap'n editor") would keep the two apart. It changes the USB descriptors.
- **Simulator state on disconnect.** Booting fresh is simplest; carrying over
  the pedal's page and gear state would feel smoother.
- **Several editors at once** (the computer and the phone): probably one at a
  time, the second told the pedal is busy.
