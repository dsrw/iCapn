# iCap'n for iPhone, iPad and Mac

The editor (`web/editor/app/`) in a native app: one target, for iOS and iPadOS, and for the Mac
through Mac Catalyst. The hard parts of the editor stay web (the pedal, the panel's forms, the
simulator); what's around them is UIKit:

- **The toolbar.** The page's own top bar is hidden, and the app's bar does its work: the rig
  (a menu: your rigs, Rename, New, Duplicate, Delete, Examples, Open a file, Save as a file),
  Undo and Redo, Connect (a menu once connected: Update, Disconnect), Select or Play (a
  segmented control), + (Group, Gear), what keeps a rig from the pedal (a menu of problems),
  and the panel. On an iPhone, Undo, Redo, Select/Play and + go in a bottom toolbar. Picking
  (the page's banner): its words over the title and Cancel (a group's gear: Done) in place of +,
  with a + beside it when the pick can take something new (gear for a step, a group).
- **What the page says** (its toast in a browser): something that went wrong is an alert (with
  what to do about it, e.g. Delete, beside Cancel; else OK); a status is a pill that rises in above
  the toolbar for a moment (the home indicator where there's none), over the sheet too, with its
  Undo if it has one (a swipe down puts it away: `NoticePill.swift`). The page marks which (main/state.nim `say` / `oops`; `native_state`'s notice).
- **The panel** (what's selected; the pedal's screen is on the left, in the pedal's drawing, and larger at the top of Screen's panel, a click on it in either mode) is a web view of its own in a native
  container: a column that springs in and out at the right on an iPad or a Mac, a sheet on an
  iPhone (half height with the pedal still usable above it, or full; its bar is what's selected,
  and Done), up when something's selected, as the page's own panel did over the pedal. The sheet
  moves (its heights, down to close) from its bar only: a drag that starts on the page scrolls it,
  or on its screen turns the encoder. Neither web view scrolls itself (no insets of its own): the
  page does, inside.
- **MIDI** is CoreMIDI (`MIDIBridge.swift`), given to the page as Web MIDI (`midi-shim.js`), so
  `pedal.js` connects as it does in Chrome; WKWebView has no Web MIDI of its own.
- **Save as a file** goes to the system's file exporter; links out open in the browser.
- **Rigs** are files, not the page's storage (below).

## Rigs

The app's and the iCap'n plugin's rigs are the same: files in the app's iCloud Drive folder
(**iCap'n** in Files, and on the Mac), one a rig, `<its name>.json` (the editor's document, as
Save as a file writes it), on every device signed in to the same iCloud account
(`iCapn/RigFolder.swift`, the plugin's too).

- **The page keeps none of them.** It's handed them all before it starts (`window.icapRigSeed`,
  added again before any reload, so a page never starts from older rigs), sends each edit to the
  app (which writes the file a moment after the edits stop), and hears of changes made elsewhere
  as another tab's (`icapRigsUpdate`, `web/editor/app/native.js`): another device, the app while
  the plugin's open, a file added, changed or deleted in Files (the folder's looked at every 2 s
  while the editor's open). Rigs kept in a page's localStorage before aren't read.
- **Names.** A rig renamed renames its file; another of the same name is `<name> 2.json`; what a
  file name can't hold (`/`, `:`) is `-`. A rig put in the folder by hand without an id gets one
  from its file name. Which rig was open and the list's order are the app's or the plugin's own.
- **A pedal's rigs.** Connected to a pedal that keeps rigs, the toolbar's rig menu lists its rigs
  with these, one row a rig by its id, the exceptions marked under their names (*Only here*,
  *Only on the pedal*), and Remove from pedal for the open one (`PEDAL-CONNECT.md`, "Your rigs:
  one list"). The files are the rigs here: one only on the pedal becomes a file when it's opened.
- **Edited on two devices while one was offline:** iCloud keeps both; the newer edit stays the
  rig, and the other becomes a rig of its own beside it, `<name> (from <device>)`, so nothing is
  lost and either can be deleted.
- **Without iCloud** (signed out, or iCloud Drive off for the app): the app group's folder, which
  the app and the plugin share on this device (not shown in Files). Whether the plugin can use
  the folder Files shows as On My iPhone is still to try on a phone.
- **Signing.** iCloud Documents (container `iCloud.com.icapn.editor`) and the app group
  (`group.com.icapn.editor`) are in `iCapn.entitlements` and `iCapnPlugin.entitlements`: a paid
  team's capabilities, which Xcode's automatic signing registers (Signing & Capabilities, on both
  targets). An unsigned build has neither and keeps its rigs in its own Documents folder.
- **Tests:** `apple/tests/run.sh` (on the Mac: a folder of the test's; writes, renames, clashing
  names, changes from outside, a file without an id, deletions both ways, an edit not yet
  written against one from outside) and `node sim/editor_app_selftest.mjs` (the page's side: the
  rigs it's handed, not its own storage, edits posted, rigs added, changed and deleted
  elsewhere). iCloud's conflicts need two devices.

## The plugins (AUv3)

Two Audio Unit extensions are embedded in the app, for AUM, Loopy Pro, Cubasis and other hosts:

- **iCap'n** (`iCapnPlugin`: `aumi`, `icap`): the firmware as a MIDI plugin, with the editor in
  its window: `PLUGIN.md`. Build its engine first: `apple/build_engine.sh`.
- **iCap'n Tuner** (`iCapnTuner`: `aumf`, `tunr`): the tuner and the bridge, below.

Both have a view (their principal class is an `AUViewController`), so their extension point is
`com.apple.AudioUnit-UI`. Under plain `com.apple.AudioUnit` iOS starts them as extensions without
a UI: the view service is refused ("listener failed to activate: Operation not permitted" in the
phone's log), the unit is never made, and the host says it failed to load (Cubasis: "Audio Unit
failed to load").

## The tuner plugin and the bridge

`iCapnTuner` is **iCap'n Tuner** (`aumf`, `tunr`, `ICap`; it was "iCap'n", the only plugin).
Two jobs (`TUNER.md`):

- **The tuner.** Bypassed (the audio through, nothing analyzed) until the pedal says its
  tuner is open; then it detects the pitch (YIN) and sends it to the pedal as PITCH, a SysEx
  frame of ours (`SYSEX.md`).
- **The bridge** (`TUNER.md`, "The bridge"). Cubasis drops all SysEx, and the pedal needs
  it both ways with its controllers (a MiniLab 3's screen text and pad colors, the Device
  Inquiry and its replies), so the plugin passes it itself, with a CoreMIDI client of its
  own, between each piece of gear and the pedal's Controllers port (or its one port): a row
  a device in the plugin's window, **None | SysEx | All** (nothing, SysEx both ways, or every
  message). The rig's controllers (the pedal's CONTROLLERS answer) start at SysEx, the rest at
  None; a pick is kept by the device's name. Our own frames (`F0 7D`) never go to other gear.
  It also hears TUNER and sends PITCH directly.

Its code is the Swift package `TunerKit`: the detector, the MIDI, the audio unit, and the
bridge (`SysExBridge.swift`: the rules, over a `BridgeMIDI` layer; `BridgeDevices.swift`: the
modes, CONTROLLERS and the editor's rule for the rig's controllers; `CoreMIDILayer.swift`:
CoreMIDI, UMP in (`MIDIInputPortCreateWithProtocol`) and `MIDISendEventList` out, `UMP.swift`
between UMP and bytes; `BridgeHub.swift`: one bridge for every instance in the process;
`BridgeMonitor.swift`: the test screen's log). The extension makes the unit and its window
(`PluginViewController`: an `AUViewController`, the extension's principal class).
`cd TunerKit && swift test` runs the tests on a Mac: the audio unit rendered in-process, and
the bridge's rules on a fake MIDI layer (nothing reaches CoreMIDI);
`ICAPN_COREMIDI_TEST=1 swift test` adds the CoreMIDI layer on this Mac's CoreMIDI, to and
from virtual ports the test makes (no gear).

### The bridge test

Under the list, **Bridge test ▸** opens a test screen for a five-minute check in Cubasis:
whether the plugin's MIDI client was made (and its OSStatus), every source and destination
it sees (and whether it's listening to each), a Device Inquiry to each piece of gear and
HELLO to the pedal's main port, the answers (INFO, Identity Replies) with when and which port, "MiniLab
text" (the sending half alone), and a timestamped log with a ♥ line every 5 seconds that
keeps going while the host is in the background. Copy log puts it all on the clipboard.
The steps, and what each outcome means: `TUNER.md`, "Testing the bridge".

## How the panel works

The page opens the panel with `window.open('panel.html')`; the app's `createWebViewWith` gives
it a web view in the panel. That web view shares the page's process and JavaScript, so the
editor (Karax, `main.nim`) goes on drawing its right side as before, then `native.js` moves the
element into the panel's document after each draw. A hidden stand-in keeps its place in the page
(Karax finds children by position). What the editor looks up by id or selector, and listens for
on `window`, it does in both documents (`icapQ`, `icapById`, `icapListen`); in a browser there's
one document and these are the usual calls.

The page tells the app what its toolbar shows (`native_state` in `main/native_app.nim`: a JSON
message to `icapApp`, only when it changes); the app's buttons call `icap_app_do(action, arg)`.
`node sim/editor_app_selftest.mjs` checks the page's half in Chrome (the app faked, the panel a
popup).

## Build

```sh
brew install xcodegen          # once
echo 'DEVELOPMENT_TEAM = <your team ID>' > apple/Local.xcconfig   # once: signing, kept across xcodegen (Team.xcconfig)
web/editor/build.sh            # the editor (and sim/web/build.sh's output, which it uses)
apple/build_engine.sh          # the "iCap'n" plugin's engine (EngineKit's xcframework, not in git)
cd apple && xcodegen           # iCapn.xcodeproj (not kept in git)
open iCapn.xcodeproj           # run on an iPhone, iPad or "My Mac"
```

Its schemes (`project.yml`): **iCapn** runs the app; **iCapnTuner** and **iCapnPlugin** run a
plugin, asking for its host as it starts (Cubasis, on a phone): Xcode's console then shows the
extension's log, and a crash or a failure to load stops it there.

The build copies the editor into the app (`copy_site.sh`: `web/editor/app/` and `sim/web/`, at
their repo paths, served as `icapn://app/...` by `SiteSchemeHandler.swift`), so rebuild the editor
before the app. From the command line:

```sh
xcodebuild -project iCapn.xcodeproj -scheme iCapn \
  -destination 'platform=iOS Simulator,name=iPad Air 11-inch (M3)' build
xcodebuild -project iCapn.xcodeproj -scheme iCapn \
  -destination 'platform=macOS,variant=Mac Catalyst' CODE_SIGN_IDENTITY=- build
```

Signing is automatic with no team: fine for the simulator and a Mac build run locally; a phone
needs a team (Xcode: Signing & Capabilities). The bundle ids `com.icapn.editor` (and the plugin's
`com.icapn.editor.tuner`) are placeholders. A host finds the plugin once the app has been run.

## Debug builds

- `ICAPN_EDITOR_URL=https://host:8767/web/editor/app/`: the page from a server instead
  (`tools/serve.py`) — edit, rebuild the editor, reload, without rebuilding the app.
- `ICAPN_TEST_SCRIPT='js'`: run in the page two seconds after it loads (on a simulator:
  `SIMCTL_CHILD_ICAPN_TEST_SCRIPT=... xcrun simctl launch ...`); it can post
  `{type: 'log', text}` to `icapApp`, which the app writes to stderr.
- `ICAPN_SNAPSHOT=/path.png`: the window as a picture five seconds after it loads.
- The web views are inspectable (Safari > Develop).

## Not done yet

- The plugin on a phone: neither the tuner nor the bridge has run in a host on a real iPhone
  or iPad yet. The bridge test (above) is the first check, in Cubasis.

- A real pedal through the app (the MIDI bridge lists the pedal's ports; connecting, uploads and
  updates aren't tried yet).
- An app icon, a launch screen, menus in the Mac's menu bar beyond the standard ones
  (Undo and Redo there, keyboard shortcuts as `UIKeyCommand`s; the page's own keys, V, H, ⌘Z, should
  work while it has the focus: not tried on the Mac yet).
- Bluetooth MIDI pairing (CABTMIDICentralViewController) for the ESP32-S3 boards.
