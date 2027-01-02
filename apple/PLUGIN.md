# The "iCap'n" plugin: the pedal's firmware as a MIDI plugin

Two Audio Unit extensions come with the app, from one code base:

- **iCap'n Tuner** (`aumf`, `tunr`): the tuner and the SysEx bridge (`apple/README.md`,
  `TUNER.md`). It was the only plugin and was called "iCap'n".
- **iCap'n** (`aumi`, `icap`, `ICap`): a MIDI plugin with the firmware in it, and the editor in
  its window. This note covers it.

## What it is

The pedal without the pedal. The plugin runs the firmware's own code, the same code the browser's
simulator runs on the host engine (`sim/host/`), but compiled natively. The host's MIDI goes in as a
pedal's USB port takes it, and what the firmware sends comes back out the plugin's MIDI output.
In AUM, Loopy Pro or Cubasis you route a controller (a MiniLab 3, another iCap'n) to it, and its
output to your gear, and the rig does what it would on a pedal: pages, groups, steps, controllers
mirrored, knobs turned. That's useful with no iCap'n hardware at all, for setups that span
controllers.

It has two MIDI outputs, as the pedal has two USB ports (CONTROLLERS.md, "Where it goes"):
**iCap'n**, what the rig sends its gear, and **Controllers** (cable 1), what it sends the
controllers it plays (their pads' lights, a MiniLab's screen and colors, the Device Inquiry): route
that one to the controller. What the host sends the plugin on cable 1 goes in on the engine's
Controllers port; everything else on its main one (`IcapAudioUnit`, `IcapEngine`'s
`fromControllers` / `toControllers`).

## One device

The plugin's window holds the editor, and it edits the plugin's own engine only, as This device
(the owner, 2027-01-01: the plugin is for running a rig without hardware; a pedal is edited in the
app, which runs beside the host: Split View on an iPad, or a switch of apps, both reaching the
pedal at once).

- **The engine:** the editor connects to it as it loads, a port named "iCap'n plugin" (pedal.js,
  in the plugin, looks at that port alone, never a pedal plugged in). Syncing, the mirrored
  screen and Play work as they do with a pedal. There's no Disconnect: while it's connected the bar
  shows nothing of it, and a lost link shows Looking…, or Reconnect if it isn't back. The engine says it's an STD10, but
  the editor takes it for This device (the host engine runs This device as an STD10 anyway, its
  footswitches not drawn).
- **No hardware offered:** the device menu, Add gear's iCap'n devices and Start a rig's Connect
  aren't there; an example opens drawn for This device.
- **A rig made for hardware** (one of the app's, over iCloud Drive) keeps its device: drawn for
  it, with a note ("the plugin runs it as This device") whose button draws it for This device, and
  a device menu of the two. Nothing changes the rig until one's picked.

## How it's built

- **The engine** (`apple/build_engine.sh`) is `sim/host/api.nim` with `-d:sim_host -d:useLvgl
  -d:icap_native`.
  - Nim makes the C once. Each platform compiles that C, LVGL and the fonts into
    `libicapengine.a`, and the platforms go into `apple/EngineKit/IcapEngine.xcframework` (not
    in git) with `include/icap_engine.h`. The platforms: the Mac (for `swift test`), iOS, its
    simulator and Mac Catalyst, all arm64.
  - LVGL's pool is 64 KB on a 64-bit host and 24 KB on the pedal (`vendor/lv_conf.h`): LVGL's
    objects are about twice the size there, and the pedal's pool ran out before the display was
    made.
- **EngineKit** (`apple/EngineKit`, a Swift package):
  - `IcapEngine` runs the firmware on its own queue and clock, a pass every 4 ms as on the pedal.
    The host's MIDI comes in through `fromHost` and the editors' through `midiIn`. Its own
    SysEx (`F0 7D`) goes to every editor listening (`listen`), and everything else goes to the
    host (`toHost`), a controller's SysEx included.
  - `IcapAudioUnit` is the AU. Its render block only moves bytes between the host and the
    engine's rings (`ByteRing`), under locks it only tries, so the audio thread never waits. A
    message it couldn't hand on waits for the next cycle.
  - `fullState` holds the rig: what an upload left (the program and the config), so a project
    reopens with its rig.
  - The board is the STD10's, so any rig runs, its screen included (the device a rig is drawn
    for is the editor's alone).
  - The engine's unique ID is made once per device (UserDefaults), so an editor knows it as one
    pedal.
- **The window** (`iCapnPlugin/PluginViewController.swift`) is a WKWebView with the editor as a
  browser shows it: its own top bar, and a short window's layout at the plugin's 800 × 300.
  - It's made only while the window is open, so a closed window costs nothing but the engine.
  - The page comes from the app's copy (`SiteSchemeHandler.bundled` looks in the app around the
    extension), and its MIDI from the app's `MIDIBridge` and `midi-shim.js`, plus the engine's
    port (`MIDIBridge.local`).
  - `window.icapPlugin` tells the page where it is (`in_plugin` in the editor). In the plugin, the
    page connects as it loads (no MIDI permission to wait for; a Disconnect remembered from a browser
    doesn't count), to the engine's port only (`pedal.js`).

## Tests

- `apple/build_engine.sh && cd apple/EngineKit && swift test`: the engine on a Mac, which
  - boots, plays the first-run rig and answers HELLO with INFO,
  - splits its output between the host and the editors, the controllers' on their own output
    (a CONTROLLERS asked there answered there),
  - restores what it keeps;
  
  and the audio unit rendered in-process as a host drives it (MIDI scheduled in, the MIDI
  output, its two outputs' names, `fullState` round trips).
- `node sim/editor_plugin_selftest.mjs` (Chrome): the page in the plugin, with a fake Web MIDI
  holding the ports the bridge lists. It checks that the page
  - connects on load to the engine and syncs its rig, its example drawn for This device,
  - stays on the engine with a pedal plugged in,
  - keeps a rig made for the STD10 drawn for it, with the note and its button,
  - shows no Disconnect, and connects though a Disconnect is remembered,
  - never connects on load in a browser that hasn't connected before.
- `xcodebuild` for the simulator and Catalyst builds the app and both plugins (README, "Build").

## Open, and known limits

- **One engine per process.** The firmware's state is global, so every instance of the plugin in
  one host session shares the engine and its rig. The last state a host restores is the one that
  plays, and two plugin windows are two editors on one pedal. Separate rigs per instance would
  need the firmware's state made per instance, or a process per instance.
- **The engine doesn't pause** while the app edits a pedal: both run their rigs, so with the
  pedal and the plugin both routed to gear, the gear gets both. Route one or the other.
- **A controller's SysEx goes only to the host** (its screen text, pad colors, the Device
  Inquiry). Cubasis drops it, so with Cubasis a MiniLab's screen stays blank. Passing it to the
  hardware directly, as the tuner's bridge does, is the next step.
- **Not yet tried in a host.** No host has loaded it: `auval` on the Mac doesn't see an unsigned
  build, and an iPhone needs a team (README, "Build"). Whether Cubasis takes `aumi` plugins, and
  how it routes them, is still to check.
- **Saved rigs** in the plugin are the app's (README, "Rigs": iCloud Drive's folder, or the app
  group's without iCloud). The rig a project plays is still the project's (`fullState`).
