# Connecting the editor to a pedal

The plan for driving a real pedal from the editor the way it drives the
simulator. The pedal's side is built (`FIRMWARE-CHANGES.md` 1, 20–24; the
protocol is `SYSEX.md`), and so is a client for it, `sim/pedal-link.mjs`,
which the simulators have as `core.link`. The editor's side is built and
hooked up: Connect in the editor's top bar, after Undo and Redo (Chrome, Edge; USB only for now).
- `web/editor/app/connect.nim` decides which rig is newer and what the dialog
  says. It also keeps the rig's sync history and turns a pedal's config back
  into a document. It's pure Nim, tested natively by
  `tests/test_connect_editor.nim`.
- `web/editor/app/pedal.js` is a real pedal over Web MIDI, with the
  simulator's surface (below).
- `sim/connect_selftest.mjs` runs the two end to end on a fake Web MIDI wired
  to a simulated pedal, on both engines. It covers connecting, every sync
  case, uploading, the stream, editing mode, PAGE, unplugging and plugging
  back in, the lease, and Disconnect while it's looking for the pedal again
  (it stays let go); after each letting go, nothing of the pedal code is left
  running.
- `sim/editor_connect_selftest.mjs` runs the editor itself in headless Chrome
  with a fake Web MIDI piped to a second simulated pedal on the page: Connect,
  a new pedal taking the rig, an edit going over ("Sending…"), a press on the
  pedal opening its switch (in Select, not Play), the page
  tabs moving the pedal (SysEx PAGE) and its page the tabs, the pedal's own
  settings, an edit in the pedal's menus coming back, unplugging and back, the
  rigs while connected (a new one, or the pedal's deleted, going without a
  dialog), a rig this editor doesn't have (Send and keep, then Open), and
  Disconnect, after which a reload doesn't connect.
- `sim/editor_onemode_selftest.mjs` runs the same one mode on the editor's own
  simulator: Select and Play (their buttons, V, H, Esc) and each modifier, a press on the simulator
  selecting its switch, the tabs and the simulator's page, Undo keeping
  what's been played, a rig that can't run leaving the last one running, Play
  showing only what's live and its clicks (and taps) applying groups and
  flipping gear, and a touch screen starting in Play.

## What it should do

- **One mode.** The pedal always plays, connected or not: pressing a switch on
  it lights it in the editor; gear in the editor follows what the pedal sends
  **and what it hears**, from any source: USB, DIN, or the radio (a pedal
  plugged into a real rig through a Mate). Clicking a switch in the editor
  presses it on the pedal or selects it (Play or Select, at load:
  `ADVANCED-EDITOR.md`, "The pedal"). Edits go to it as they're made.
- **A press on the pedal** plays, whatever the editor's setting: it never
  selects there (the pedal is always in Play).
- **Its page** is the editor's: the tabs follow it, and a tab moves it (PAGE).
- **Groups and gear, in Play:** a click applies a group on it, or turns gear
  with one on/off part on or off, as a step would (DO).
- **Settings** apply to the pedal: the rig's (palette, screen) as part of the
  rig, the pedal's own (brightness, wireless, MIDI thru) to both sides when
  changed while connected.
- **One simulator at a time.** Connected, the editor's simulator stops; the
  pedal is the pedal. Disconnected, the simulator boots with the document as
  it is. Connecting and disconnecting are one click each, and the editor
  reconnects by itself to the last pedal when it reappears (unplugged and
  plugged back, rebooted after flashing). After Disconnect it stays
  disconnected, reloaded too, till Connect.

## One interface for the simulator and the pedal

The editor already drives the simulator through a handful of calls: inputs
(press, release, turn, move, push), MIDI in and out, LEDs, and booting with a
config and program. A connected pedal is a second implementation of the same
interface, so the editor doesn't care which one it has.

The transport underneath is the host's: Web MIDI (Chrome, Edge) in a browser,
the iOS app's own MIDI in the app, a radio link through a Mate. The editor
only needs bytes in and bytes out.

## The pedal's firmware

A pedal's firmware the editor doesn't carry (INFO's firmware flag 3: another chip's,
the ESP32-S3's, or since FIRMWARE-CHANGES 90 another board's, an RP2040 build with
`-d:icap_board` other than the STD10) is never compared or offered the STD10's: it
could drive that board's pins wrong. Connected, the rig is drawn for the pedal's
board when it names none (ADVANCED-EDITOR.md, "The device").

The editor ships with its firmware: the uf2 `build_pico.sh` built
(`sim/icaptain-sim.uf2`), which `sim/web/build.sh` (`sim/web/pack.mjs`) splits
into files beside `sim.bundle.js` (`sim/web/assets/`, each named by its
content): a small description (`firmware.<hash>.json`: version, build, the
slots and their CRCs, the slot size) and the flash's runs, each gzipped
(`fw-<offset>.<hash>.gz`: the bootloader, slot A, the slot record), with slot
B's image and the updater's beside them (`fw-b.<hash>.gz`,
`fw-updater.<hash>.gz`: `sim/icaptain-sim-b.bin`, `sim/icap-updater.bin`).
`window.IcapFirmware` (`sim/firmware.mjs`'s `remoteFirmware`) fetches the
description when a pedal connects (`load()`; `get()` after), one slot's image
(or the updater's) only when an update sends it (`image(slot)`,
`updaterImage()`, CRC-checked), and the uf2's runs, made back into it byte for
byte, for **Download the firmware** (`uf2()`). CI builds the editor, the
host engine and the firmware from the same commit, and a local
`sim/web/build.sh` ships whatever `build_pico.sh` built last. So the editor
works only with a pedal running that build:

- Connecting, it compares the build id in INFO (`SYSEX.md`) with the one it
  carries. The same: connected, as below. The host engine says build 0 and
  isn't compared, nor is another chip's firmware (INFO's firmware flags, bit
  3: the ESP32-S3 boards, `ESP32-S3.md`), which the editor neither carries nor
  updates; it has no screen to mirror either.
- Another build: the pedal is held but not used (`pedal.js` state
  `'firmware'`): nothing is read, synced, subscribed or driven, and the
  simulator carries on. A dialog says "The pedal runs 0.1.0 (build
  …); this editor needs 0.1.0 (build …)", offers **Update the pedal**
  when the pedal can take a firmware over SysEx (INFO's firmware flags,
  `SYSEX-DFU.md`), and always **Download the firmware** (the carried uf2) with
  the usual steps: hold BOOTSEL while plugging it in, copy the file onto the
  RPI-RP2 drive. The top bar shows "Needs an update" until it's done or let go.
- A pedal that doesn't answer protocol 5's HELLO at all (older firmware, or
  not a pedal) gets the same steps and the download ("The pedal didn't
  answer").
- **Update the pedal** (`pedal.update()`, `SYSEX-DFU.md`) sends the slot
  image for the slot it isn't running, with a progress bar ("Keep it plugged
  in"), at the pace the pedal's INFO says: 1 KB chunks, four in flight, from
  protocol 7; a pedal on protocol 6 (the firmware before) gets 256 bytes one
  at a time, as it always did, so the editor still updates it. To a pedal on
  protocol 15 it goes deflated (8 KB segments, the browser's
  `CompressionStream`), a third smaller.
- **Slots of another size** (the carried firmware's slot size isn't the
  pedal's: INFO's B place, protocol 15; SYSEX-DFU.md, "Growing the slots"):
  saved rigs in the way of the new slot B are moved up first (ROOM); if they
  don't fit, nothing is changed and the dialog says to delete a few saved
  rigs. From slot A the firmware goes into B at its new place; from slot B the
  updater goes into A first, the pedal restarts into it, and the firmware
  goes into B from it (`firmware.pedal.resize`; the dialog says it restarts
  twice). A pedal running the updater (an update cut short) is held and
  offered **Update the pedal**, which finishes it (`firmware.pedal.updater`);
  left alone, it goes back to the firmware it had in a minute or two. A pedal
  on the bootloader before (INFO's bootloader version 1: protocol 14's
  firmware, or this one updated onto it) isn't offered the update when the
  slots would change (`firmware.pedal.bootOld`): by hand, once, which gives it
  the new bootloader and keeps everything it has; the same slots update over
  USB as ever. The browser's
  console says how long it took and how fast (every 10%, then the total). It
  waits for the pedal to come back on the new build: then it's connected,
  synced as usual, and the dialog closes ("The pedal's firmware is updated.").
  Otherwise the dialog says what happened and that it still runs the firmware
  it had: the cable pulled part way, the firmware refused (damaged on the way,
  not for its slot), or a new firmware that didn't start (the pedal went back
  to the one before by itself).
- Updated by hand, the pedal comes back under the same unique ID and is
  found again, now on the right firmware.
- Pedals flashed before the bootloader (FIRMWARE-CHANGES 41) can't take an
  update over USB: the first time is by hand.
- **Never into another flash map.** The carried firmware says which layout
  it's for (`layout`, `sim/firmware.mjs`), and INFO which one the pedal's
  slots are on (its firmware flags, bit 4: `SYSEX.md`). A pedal on the first
  layout (960 KB slots, before saved rigs, FIRMWARE-CHANGES 59) isn't offered
  **Update the pedal** (`firmware.pedal.layoutChanged`, and `update()`
  refuses it whatever it's given): the dialog says the update can't go
  over USB, so it's by hand, once, its rig and settings kept, and offers the download (`SYSEX-DFU.md`, "Flashing by hand, once").

## Rig and pedal

- **The rig** is the document: gear, groups, pages, controls, the palette and
  the screen settings. It syncs when the editor connects (below).
- **The pedal's own settings** aren't synced: the editor and the pedal can
  each keep their own. A change made while connected goes to both (SETTINGS
  frames). The pedal keeps its own when a config is uploaded, whatever the
  config says, so a rig never resets them.

Every setting the pedal keeps outside its controls, and whose it is. The
pedal's menus split the same way: Setup's Rig holds the rig's (with its
controls, MIDI Teach and New rig), and MIDI, Display and System the pedal's
own (FIRMWARE-CHANGES 56); `tests/test_all.nim` checks every row against the
fingerprint.

| setting | whose | why, and what to watch |
|---|---|---|
| palette | rig | lights are palette numbers; pedals don't share palettes |
| the home screen: switches, status, log MIDI (both/out/in/none) | rig | the home screen's layout; editing them on the pedal is a rig edit |
| off brightness | rig | how bright the rig's lights are when off, unless a switch says |
| encoder use | rig | what the encoder does on the home screen; editing it on the pedal is a rig edit |
| name | rig | the pedal shows the rig's name; the pedal itself is known by its unique ID |
| group names | rig | what the pedal calls each exclusive group (Setup > Rig > Groups); a name edited there is the document's group's |
| brightness (and min/max) | pedal | the room you're in, not the rig |
| show battery, battery charging | pedal | the hardware |
| radio on, wireless ID | pedal | pairs with a Mate. Changing the ID while connected through that radio cuts the connection: say so first |
| MIDI thru USB, thru DIN | pedal | how it's cabled. A rig that leans on thru (a DAW's clock to DIN gear) works only on a pedal set up for it |
| USB host mode (off: a computer; on: gear) | pedal | how it's cabled, from the next power-on (USB-HOST.md). Turned on, the editor loses the pedal at its restart: holding switch 1 while powering on brings it back |
| default channel | gone | the pedal drops it (FIRMWARE-CHANGES 3): every control has its own channel |
| a jack's calibration | pedal | fits the expression pedal plugged in; an upload keeps the pedal's (standard and program-run jacks alike) |
| boot message | rig | MIDI sent at power-on (a looper's resync ping) is about the gear: the document's `start` steps (FIRMWARE-CHANGES 31) |

## Syncing the rig

There's no save to the pedal and no load from it. Connecting syncs, and
while connected every edit goes to the pedal as it's made (a moment after the
last change); an edit made on the pedal (its settings menu) comes back to the
editor as an undo step ("Kept in step", below).

The rig open in the editor is the one the pedal plays. When the editor
connects, or another rig is opened, made or deleted while connected, and the
pedal holds another rig, that rig is checked: if it's one of the editor's
rigs, as they last matched and not changed on the pedal since, sending the
open rig loses nothing, so it goes without a question. Opening another while
connected, the same goes for a rig the pedal keeps a saved copy of: the pedal
brings that copy up to date before the next rig takes its place (`SYSEX.md`,
"Saved rigs"). And the rig opened, if the pedal keeps a copy of it that
differs, is asked about first (the same dialog: "Your rigs", below). (Rigs are told apart
by id, not name: two rigs can share a name, and a rig keeps its id when
renamed.) Otherwise the editor shows a dialog:

| the two rigs | the dialog says | choices |
|---|---|---|
| the same rig, one side has changed since the other's version | which side is newer (the pedal's, or this editor's) | keep the newer, keep the older, keep both |
| the same rig, both sides changed since they last matched | both changed, loudly | keep the pedal's, keep this one, keep both |
| another rig the editor doesn't have (made elsewhere, deleted here) | the pedal has a rig this editor doesn't | send this one and keep the pedal's here, open the pedal's, send this one and replace the pedal's |

- **Keep both**, for the same rig, keeps both, so nothing is lost, and the
  pedal isn't changed. The pedal's rig comes into the editor under its own
  name and id; this editor's is the one renamed: kept as another of your
  rigs, under a new name and a new id. (That makes the editor a place with
  several rigs, not one draft: the name menu is a list of your rigs.)
- **Send and keep**, for another rig, adds the pedal's rig to your rigs
  (under its own id; its name, or a free one if a rig has it), not opened,
  and sends the open rig to the pedal. **Open** opens the pedal's rig as
  another of your rigs; the one you had stays as it is. Neither renames the
  rig you had.
- **A pedal as it came** has no rig id, has never been synced, and has never
  been edited in its menus. It takes this editor's rig without a dialog,
  whatever its firmware starts with.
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
  with a pedal:

  ```json
  "editor": { "id": "3f9c0a1b2c4d5e6f", "synced": ["5485e935", "e7080235"] }
  ```

  - `synced` holds the versions this rig was synced to a pedal at: 8 hex
    digits as INFO gives them, oldest first, newest last.
  - It's capped at 20 (`SYNCED_CAP`), and a version already there moves to
    the end.
  - A sync is either an upload (record the fingerprint the editor computed,
    which is the one the pedal takes) or taking the pedal's rig (record its
    fingerprint).
  - `playable` keeps only `editor.id`, so the history never reaches the
    program or the config. The id goes to `system.json`'s `rig_id` and isn't
    in the fingerprint; the name is.
  - The history grows by syncs, not by edits. A pedal synced to version V is
    still "older" after any number of edits here, until 20 later syncs push V
    out. After that it counts as both changed, which is safe.
- **A version this editor never synced** (another editor's), on the same rig
  id, counts as both changed.
- **A pedal's rig read back** (`doc_from_pedal`: `rules/document.merge` on its
  config) is the same rig in the editor's form. Its fingerprint can differ
  from the pedal's, though: `merge` spells out the pedal's standard switches
  as gear, which would land in the advanced source. `split` leaves the source
  out when it holds nothing `merge` wouldn't make again from the records, so
  a rig set up in the pedal's menus comes back exactly. A rig with more than
  that (an advanced source of its own) can still differ after one trip, so
  the editor never splits a rig it took to send it back: it keeps what the
  pedal holds for it and sends that, which the pedal has ("Kept in step").
  The tests check that every example settles after one trip.

### Kept in step

While connected, the rig changes on both sides, and each takes the other's
changes without a fight. The simulator is kept in step the same way (its
menus are the pedal's): the same code (`main/live.nim`'s `Live`), the same
messages, the same tests.

- **A change here** goes to the pedal as an upload: the config, then the
  program (only if the pedal doesn't hold it already). A config of the rig it
  has changes nothing on the pedal but which version it's synced to: the
  menus, the switches and the program carry on.
- **A change on the pedal** (its menus; a stream `config` event with the rig
  flag) is read back and taken here, as an undo step (a run of them, a value
  turned several detents, is one step). It never goes back as a change: the
  editor keeps what the pedal holds for the rig it took (its config and
  program) and, the document unchanged since, that's what it sends. Once the
  pedal's menus are free, that config goes once (no program: it has it), to
  say they're in step: the pedal takes it as the version it's synced to
  (no longer "edited"), changing nothing else, so the next connect finds
  them the same. The document notes which version it stands for
  (`editor.held`: that fingerprint, and a hash of the rig as taken), so
  connecting again, even after a reload, finds them the same while it's
  unchanged here. Undo sends the rig as it was.
- **The pedal's menus in use**: a value being changed (or a name, a color, a
  question, MIDI Teach), or any menu touched in the last 2.5 s. An upload
  then waits: the pedal refuses it (NAK `SE_BUSY`, at BEGIN, or at COMMIT if
  someone started meanwhile) and the editor sends it again every second till
  they're done, saying so once. Nothing the pedal's user is doing is ended or
  undone by the editor. (An editor's own screens on the pedal aren't anyone's
  menus.)
- **Both at once.** The conflict rule: *a change being made on the pedal wins
  that setting; otherwise the last change wins.* Concretely, an editor change
  waiting for the pedal's menus, and a change made there meanwhile, are
  merged setting by setting against the rig both last agreed on
  (`rig.merge_rig`): each side's changes are kept, and a setting both changed
  is the pedal's. The merged rig is taken here (one undo step) and sent.
  Otherwise there's an order: the editor takes a change the pedal made before
  sending its own (it never sends a rig older than the pedal's), and the
  pedal's next change is taken on top of the editor's.
- **Another rig on the pedal** (Load rig in its menus: a rig whose id isn't
  the open one's) isn't taken into the open rig: it opens here (`took_other`).
  One of your rigs as the pedal has it opens as it is; one the pedal has
  another version of comes in as the pedal has it, and yours is kept beside it
  under another name; one that isn't yours comes in as a new rig. New rig in
  its menus keeps the rig's id: it's a change to the open rig, as any edit.
- **No "connect the editor" in between.** The config and the program of one
  upload come one after the other; the pedal's advanced controls wait for the
  other half (as long as an upload session lasts, 10 s, and while the pedal's
  menus hold it off) rather than say they need the editor.

## The Pedal object (`web/editor/app/pedal.js`)

A classic script, loaded after `sim.bundle.js`. Connecting first fetches what
it compares with and runs the screen on, if the page hasn't yet:
`IcapFirmware.load()` (it can't connect without: reason `no-firmware`) and
`IcapMirror.load()` (the host engine; the editor already has it unless it
runs the emulator, `?engine=nemu`). The bundle puts
`sim/pedal-link.mjs` on the page as `IcapLink`: that's the one line in
`sim/web/sim-entry.mjs`. It defines `IcapPedal`, and is CommonJS too, for the
node test. A pedal has the simulator's surface, so `js_sim.nim`'s `JsSim`
procs work on it unchanged.

**Finding and connecting:**

- `IcapPedal.available()` returns `{ok, reason, message}`. It can say:
  - `no-webmidi`: Safari has no Web MIDI, and Firefox needs a site add-on.
    Use Chrome or Edge.
  - `insecure`: the page isn't https or localhost.
- `await IcapPedal.connect({onLeds, onState, onError, lastId, uniqueId, leaseS = 10, timeoutMs = 1500})`
  asks for MIDI access with SysEx and finds the pedal's ports. The USB
  product is "iCap'n MIDI Controller", matched by `/icap'?n/i`; an output and
  the input of the same name are one pedal. It asks each one who it is and
  keeps the one with `uniqueId`, else the last one (`lastId`, remembered in
  `localStorage`), else the first that answers. Then it reads the board and
  subscribes with a lease.
- It rejects with a `PedalConnectError` whose `reason` is one of:
  - `no-sysex`: the permission was refused; the message says where to allow it;
  - `not-found`: nothing is plugged in;
  - `no-answer`: something is plugged in but didn't answer, maybe firmware
    too old to connect.

**What the editor reads:**

- `pedal.info`: INFO, kept fresh. It has `uniqueId`, `firmware`,
  `programFormat`, `mode`, `subscribed`, `locked`, `rules` and `config`, and
  `rig: {id, version, fingerprint, edited}`.
- `pedal.board`: the board descriptor.
- `pedal.state`: `connected`, `lost` or `closed`. `onState(state, pedal)`
  says each change.

**The simulator's surface:**

- `switchDown/Up(i)`, `encoderDown/Up()`, `encoderTurn(dir, steps)` and
  `setExpression(j, f)` go to the pedal as INPUT. A refusal goes to `onError`.
- `takeMidi()` returns the MIDI the pedal sent since the last call, on every
  port, taken from the stream. Raw MIDI on the port is ignored, so nothing
  counts twice.
- `sendMidi(bytes)` sends MIDI to the pedal.
- `onLeds(colors)` gets all of them on any change, batched per stream frame.
- `getLeds()`, plus `start()` and `bootFast()`, which do nothing.
- `stop()` lets go of the pedal: back to playing, its screen unlocked, the
  stream off, and no reconnecting.
- `pedal.link` has the simulator link's calls, kept across reconnects:
  `subscribe(fn)`, `setMode`, `showScreen`, `releaseScreen`, `setPage`,
  `readInfo`, `readSettings` and `writeSettings`, and the inputs. On a pedal,
  `subscribe` adds a listener to its one stream instead of taking the stream
  over.
- `await pedal.upload({program, config})` returns `{ok, replies, error}` and
  refreshes `info`:
  - it sends DATA in INFO's chunks, up to its window ahead of their ACKs
    (1 KB, four, over USB from protocol 7; one at a time before, and over the
    radio), through the link's `sendData`;
  - a lost or garbled frame or answer (no answer, NAK 10, NAK 3 for the ones
    after it) sends again from the first the pedal hasn't got; it gives up
    after `tries` goes with nothing more taken;
  - if the COMMIT's answer is lost, it checks what the pedal now holds;
  - an empty program clears the pedal's.

  This is unlike `link.upload`, which sends everything at once (in the last
  INFO's chunks) because the simulators' rings pace it.
- `await pedal.readRig()` returns `{config, program}`: the config blob as
  bytes (binary, SYSEX.md), ready for `doc_from_pedal`. `upload` takes the
  config as bytes too.

**A bad link.** Every frame carries a check (SysEx protocol 4: SYSEX.md, "A
link that loses or garbles frames"). The link sends a request again, the same
frame, when its answer is lost or garbled or the pedal says NAK 10, up to
`tries` (4) times, and the pedal answers a resend rather than doing it twice.
After that the request fails with "The pedal didn't get that. Check the
cable.", which reaches `onError` (inputs, settings, SHOW, MODE) or the
upload's `error`; the editor says it. Inputs go one at a time, so a press sent
again can't land after its release. A gap in the stream (a lost or garbled
EVENT frame) makes the pedal subscribe again, and the pedal then sends every
light, jack and the page as they are. `connect_selftest` runs an upload,
settings, presses and a read over a cable that drops, flips and cuts frames.

**Its screen, live** (MIRROR.md). Connected to a pedal on the firmware the
editor carries, the Pedal makes a mirror: the same firmware's core1 on the
host engine (`IcapMirror`, `sim.bundle.js`: the editor's own engine, fetched
as it loads), fed the stream the pedal sends
(MIRROR_SUB, with the connection's lease; a mirror that loses its place asks
for a new start by itself). `hasScreen` is true; `attachScreen(imageData,
canvasId)` gives it the page's canvas, and `lcd.dirty` copies each new frame
in, as the simulator's does. The canvas dims with the pedal's backlight
(EVENT 12, `backlight` %). With no mirror (no IcapMirror on the page, or
`mirror: false`) `hasScreen` is false, `lcd.dirty` never turns true, and the
editor shows a note where the screen goes instead. SHOW still puts screens up
on the pedal itself, and the mirror shows them.

**Reconnecting.** When the pedal's ports go, the state is `lost`. When ports
come back, it looks for the same unique ID; while the pedal is gone it also
retries every few seconds, since a radio link has no ports to watch. Found
again, it takes up the stream, the mode and the SHOW in force, and says
`connected` again.

The keep-alive is our own, not the link's interval: a HELLO every third of
the lease. Two unanswered HELLOs mean the pedal has gone quiet, so it's lost.
Another pedal plugged in meanwhile isn't taken. Each `connected` means:
decide the sync again, because the pedal may have been edited or reflashed
meanwhile.

**Other devices, passed through.** `thruPorts()` lists the computer's other MIDI
devices ({name, input, output, on}; the transport's `others()`), and
`setThru(names)` passes those to and from the pedal's Controllers port (CONTROLLERS.md,
"Where it goes"; a pedal without one, its USB port) while it's connected (only
what changed opens or closes, so the editor calls it every second, as devices
come and go): everything but the pedal's own SysEx (`F0 7D`) and active sensing,
each way, and never a device's echo of what it was just sent (`Thru`). Let go
(`close`), none are. With no pedal connected, `IcapPedal.LocalMidi` passes the
same devices to and from the editor's simulator's Controllers port (its
`takeMidi(PORT_CONTROLLERS)` out to them, theirs in by `sendMidi(bytes, PORT_CONTROLLERS)`), on its own Web MIDI access: `check()` takes it only
where it's already allowed (never a prompt as the page loads), `allow()` asks
(Settings' Allow MIDI; without SysEx). The editor moves the devices to whichever
plays the rig, never both. A controller on the computer rather than the pedal
(CONTROLLERS.md, "Finding the controller").

**Colors.** A real pedal's LED colors come from the stream as shown, dimmed
by the pedal's own brightness. Don't send the simulator's `brightness: 100`
(`link_full_brightness`) to a real pedal: brightness is the pedal's own
setting.

## In the editor (`main/pedal_connect.nim`)

- **Connect** (the top bar over the pedal, after Redo) is enabled where `IcapPedal.available()` is; else
  disabled, saying why ("Connecting needs Chrome or Edge"). Connected, the
  bar shows a green dot and Disconnect; lost, "Looking…" and "Use the
  simulator". A failed connect says why in a line (MIDI not allowed, no pedal
  found, no answer). On load the editor goes back to the last pedal by
  itself, but only if MIDI is already allowed (it never prompts unasked)
  and Disconnect wasn't the last thing done (`icapn-pedal-off`).
- **One simulator at a time.** Connected, the emulator stops and the pedal
  takes its place behind the same calls (presses, the encoder's buttons, the
  jacks, the MIDI log, the lights on the drawing). The pedal's screen, live,
  takes the simulator's place, in the drawing and at the top of Screen's panel (its
  buttons, scrolling and clicking it there drive the pedal); without a mirror the drawing's
  screen says "On the pedal" and the panel that the pedal's own screen shows it.
  `restart_sim` never boots the emulator while a
  pedal is connected or lost, and the simulator's full brightness isn't sent
  to a real pedal. Disconnect boots a fresh simulator with the rig as it is.
- **On each connect** (and opening, making or deleting a rig while
  connected): a pedal holding another of your rigs as they last matched
  (`pedal_rig_kept`), or the rig just deleted here, takes the open rig, no
  dialog. Otherwise the sync case from `connect.nim`: connecting to a pedal
  whose rig is another of yours, changed on the pedal, opens that rig first. Same: nothing to do. A new pedal: this rig goes to it. Anything
  else: the pedal's rig is read and the dialog shown (a modal; loud for both
  changed; "Disconnect instead" as the way out). The choice runs its `plan`.
- **Live sync** ("Kept in step"; `Live`, one for the pedal and one for the
  simulator). Every change goes to the pedal as an upload (changes made while
  one is on its way go next, together), then is noted in the rig's history
  without an undo step (undo and redo keep the history). An edit in the
  pedal's menus is read back and taken as an undo step; in the simulator's
  menus, the same. A rig the pedal can't run (a problem to fix) isn't sent:
  it keeps the last one that could. "Sending…" shows in the Pedal bar while an
  upload's on its way (after a quarter of a second), "Waiting for the pedal's
  menus…" while they hold one off. A `Live` has two states, each move one
  small proc: the way out (`Outgoing`: idle; a change queued behind a read;
  an upload under way; one under way with another change to go next; waiting
  for the pedal's menus, sent again every second) and the way in (`Incoming`:
  idle; changed in its menus, not read yet; being read; being read and
  changed again meanwhile). They're independent: an upload and a read can be
  under way at once, but nothing's sent while a change from the pedal waits
  to be read.
- **One mode.** A real pedal is put in playing mode when it connects and stays
  there (the firmware still has editing mode, MODE 1; the editor doesn't use
  it), and its screen is never taken over (no SHOW, but MIDI Teach's
  release). The button under its screen (Screen's panel) does what holding its push does, at
  once (INPUT 5: setup from home, else back), and shows which (EVENT 13: a
  gear at home, else an arrow; a gear until the stream says). Its switches pressed on it select them here (`follow_press`: with
  Select on, not while a text field has focus, gear's
  being picked, a group's gear chosen, or a dialog or menu is open; a press
  the stream marks as driven by an editor, or one the editor made in the last
  second, doesn't). The same for the simulator's.
- **Pages.** The editor's page is the pedal's: its page events move the tabs
  (not while a tab's PAGE is unanswered: those are from before), and a tab
  sends PAGE (`link.setPage`, the simulator's too). A page the pedal doesn't
  have yet (just added) is refused; after the upload that brings it
  (`page_in_step`, after every upload) the editor sends it again. A pedal not
  yet synced (another rig on it) is left on its page.
- **Play on the rig.** In Play (or ⌘-click in Select, or ⌥-click either way),
  a group clicked is applied on the pedal and gear with one on/off part
  flipped (DO, `link.applyGroup` / `link.toggleGear`, the simulator's too),
  as a step would. Gear a standard switch turns on and off isn't the
  program's (the pedal runs that switch by itself), so that switch is pressed
  instead (`document.standard_switch`). Refused (a group just added, not on
  the pedal yet; one that can't be applied), it says so.
- **Your rigs: one list, here and on the pedal** (protocol 11: Setup > Rig >
  Save rig and Load rig, `SYSEX.md`, "Saved rigs"). The rigs menu (the rig's
  name, "Your rigs, examples, files") lists the rigs here (this browser's
  storage, or the app's files: `apple/README.md`, "Rigs") and, connected to a
  pedal that keeps rigs, the rigs it keeps (RIGS, read as it connects, as the
  menu opens and after another rig goes to it), one row a rig by its id
  (`rig_rows`). A rig in both places has no mark; only the exceptions do:
  *Only here*, *Only on the pedal* (after the rigs here), *Only here (the
  pedal is full)*. Not connected, the list is the rigs here alone, unmarked:
  no pedal's list is kept or guessed. The plugin's own engine keeps none
  (its rigs are the app's: `apple/PLUGIN.md`), so with it the list is the
  rigs here.
  - **Only the open rig is copied.** Connecting reads the pedal's list and
    copies nothing by itself; the rig the pedal plays is checked as before
    ("Syncing the rig"). A rig opened while connected is played on the pedal
    and kept there too (`keep_on_pedal`): once the pedal plays it, it's saved
    there if the pedal has no copy of it. A copy it has the pedal keeps up to
    date itself, when another rig takes its place (`SYSEX.md`, "Saved rigs";
    FIRMWARE-CHANGES 110), so the open rig, while connected, is the same in
    both places, and one not opened while connected can stay in one.
  - **Opening one in both places** whose copies differ (the pedal's copy is
    checked as the rig the pedal plays is, by fingerprint and history) brings
    up the same dialog, about that copy (`copy_choice`): the pedal's copy
    taken here (and played as the pedal keeps it), or this one played and
    kept over it. The same copy: it's sent, no question.
  - **Opening one only on the pedal** reads it off the pedal: it becomes one
    of yours under its own id (named so it isn't taken for another of
    yours), the pedal plays it as it keeps it, and it's in both places.
  - **A full pedal** still plays the rig opened; it's only here then (its row
    says *Only here (the pedal is full)*) and a message says to remove a rig
    from the pedal. Room made from the list keeps it there.
  - **A name the pedal keeps for another rig** (it keeps one rig of each
    name): the rig opened is renamed first (a toast says so), never the
    other lost.
  - **Delete** (a row's ×, or Delete this rig) takes the rig from both places
    (Undo brings it back to both: the pedal's copy saved there again; the
    open rig, opened again, kept there as it is here). There's no deleting it
    here alone while connected. A row in both places also has **Remove from
    pedal**: the rig stays here, *Only here* (Undo saves it there again). A
    row only on the pedal: × deletes it there. Not connected, × deletes the
    rig here (the pedal, next connected, still lists its copy).
  - One transfer at a time: a save waits for an upload on its way, and an
    upload for the saves and for another rig's upload still on its way
    (`save_on`, `pedal_uploads`).
  - `node sim/editor_rigs_selftest.mjs` (Chrome) checks the list connected and
    not, opening each kind, Delete with Undo, Remove from pedal and a full
    pedal; `sim/saved_rigs_selftest.mjs` the pedal's side.
- **The pedal's own settings** head Settings while one is connected, and
  only then: the rows are what its board has (`pedal_setting_rows`: a radio's
  only with a radio, DIN thru only with DIN, the battery's only with a
  battery), read with SETTINGS_READ and written one by one with
  SETTINGS_WRITE; a change made on the pedal is read again. "USB connects
  to" (every pedal) is a choice, said to take effect at the pedal's next
  power-on, with the way back from gear.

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
  its LED colors when they change, every MIDI message it sends and hears
  (with where it came from: USB, DIN, radio), page changes, and a note when
  its config changes. A subscription has a lease: an editor that goes quiet
  is dropped, and the pedal goes back to playing with its screen unlocked.
- **Driving.** Commands to press, release, turn, move and push, to switch
  the pedal between playing and editing (editing: report inputs, don't act;
  the editor no longer uses it), and to go to a page (PAGE, protocol 8).
  SHOW puts a screen up (a control's settings, the list, home, setup) and
  holds it there.
- **Settings.** The pedal's own settings read and written on their own,
  without a whole config upload.
- **MIDI Teach.** SEND_MIDI has the pedal send a gear's messages, so gear in
  its MIDI learn mode takes them; SHOW's MIDI Teach screen shows the one being
  sent, at its place in the pedal's own list (FIRMWARE-CHANGES 40).

## Open questions

- **A second USB MIDI port for the editor.** If the editor and a DAW share
  the pedal's one port, the DAW sees the editor's SysEx stream, and on
  Windows only one program can open a MIDI port at all. A second port
  ("iCap'n editor") would keep the two apart. It changes the USB descriptors.
- **Simulator state on disconnect.** Booting fresh is simplest; carrying over
  the pedal's page and gear state would feel smoother.
- **Several editors at once** (the computer and the phone): probably one at a
  time, the second told the pedal is busy. Not built.
  - INFO's `subscribed` flag at connect says another editor holds the pedal,
    or that our own lease hasn't run out yet. `pedal.js` connects anyway.
  - The pedal has one stream (`stream.on`, one lease). Every editor on a
    shared port hears it, and either one's SUBSCRIBE off ends it for both.
- **A Mate's port.** A pedal over the radio shows up under the Mate's port
  name, not "iCap'n". `connect` only looks at names matching `/icap'?n/i`
  (its `match` option). The Mate's name should match too, or `connect` should
  ask each port with a HELLO (harmless: the ID is non-commercial 0x7D).
- **LED colors as shown.** The stream's colors are dimmed by the pedal's
  brightness, so the editor draws a dim room's pedal dim. Streaming them
  before brightness (a firmware change) would show the rig's own colors.
- **A rig's first trip through a pedal** changes its fingerprint (above). A
  `merge` that left the pedal's untouched default switches out of the source
  would make the round trip exact.
