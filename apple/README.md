# iCap'n for iPhone, iPad and Mac

The editor (`web/editor/app/`) in a native app: one target, for iOS and iPadOS, and for the Mac
through Mac Catalyst. The hard parts of the editor stay web (the pedal, the panel's forms, the
simulator); what's around them is UIKit:

- **The toolbar.** The page's own top bar is hidden, and the app's bar does its work: the rig
  (a menu: your rigs, Rename, New, Duplicate, Delete, Examples, Open a file, Save as a file),
  Undo and Redo, Connect (a menu once connected: Update, Disconnect), Select or Play (a
  segmented control), + (Group, Gear), what keeps a rig from the pedal (a menu of problems),
  and the panel. On an iPhone, Undo, Redo, Select/Play and + go in a bottom toolbar.
- **The panel** (the pedal's screen and what's selected) is a web view of its own in a native
  container: a column that springs in and out at the right on an iPad or a Mac, a sheet on an
  iPhone (half height with the pedal still usable above it, or full; its bar is what's selected,
  and Done), up when something's selected, as the page's own panel did over the pedal.
- **MIDI** is CoreMIDI (`MIDIBridge.swift`), given to the page as Web MIDI (`midi-shim.js`), so
  `pedal.js` connects as it does in Chrome; WKWebView has no Web MIDI of its own.
- **Save as a file** goes to the system's file exporter; links out open in the browser.

## The tuner (AUv3)

`iCapnTuner` is an Audio Unit extension embedded in the app: **iCap'n: Tuner** (`aumf`,
`tunr`, `ICap`), for AUM, Loopy Pro and other hosts. Bypassed (the audio through, nothing
analyzed) until the pedal says its tuner is open; then it detects the pitch (YIN) and
sends it to the pedal as PITCH, a SysEx frame of ours (`TUNER.md`, `SYSEX.md`). Its code is the Swift
package `TunerKit` (the detector, the MIDI, the audio unit); the extension only makes the
unit (`TunerFactory`). `cd TunerKit && swift test` runs its tests on a Mac, the audio unit
rendered in-process. It has no view of its own yet.

## How the panel works

The page opens the panel with `window.open('panel.html')`; the app's `createWebViewWith` gives
it a web view in the panel. That web view shares the page's process and JavaScript, so the
editor (Karax, `main.nim`) goes on drawing its right side as before, then `native.js` moves the
element into the panel's document after each draw. A hidden stand-in keeps its place in the page
(Karax finds children by position). What the editor looks up by id or selector, and listens for
on `window`, it does in both documents (`icapQ`, `icapById`, `icapListen`); in a browser there's
one document and these are the usual calls.

The page tells the app what its toolbar shows (`native_state` in `main.nim`: a JSON message to
`icapApp`, only when it changes); the app's buttons call `icap_app_do(action, arg)`.
`node sim/editor_app_selftest.mjs` checks the page's half in Chrome (the app faked, the panel a
popup).

## Build

```sh
brew install xcodegen          # once
web/editor/build.sh            # the editor (and sim/web/build.sh's output, which it uses)
cd apple && xcodegen           # iCapn.xcodeproj (not kept in git)
open iCapn.xcodeproj           # run on an iPhone, iPad or "My Mac"
```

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
needs a team (Xcode: Signing & Capabilities). The bundle ids `com.icapn.editor` (and the tuner's
`com.icapn.editor.tuner`) are placeholders. A host finds the tuner once the app has been run.

## Debug builds

- `ICAPN_EDITOR_URL=https://host:8767/web/editor/app/`: the page from a server instead
  (`tools/serve.py`) — edit, rebuild the editor, reload, without rebuilding the app.
- `ICAPN_TEST_SCRIPT='js'`: run in the page two seconds after it loads (on a simulator:
  `SIMCTL_CHILD_ICAPN_TEST_SCRIPT=... xcrun simctl launch ...`); it can post
  `{type: 'log', text}` to `icapApp`, which the app writes to stderr.
- `ICAPN_SNAPSHOT=/path.png`: the window as a picture five seconds after it loads.
- The web views are inspectable (Safari > Develop).

## Not done yet

- A real pedal through the app (the MIDI bridge lists the pedal's ports; connecting, uploads and
  updates aren't tried yet).
- An app icon, a launch screen, menus in the Mac's menu bar beyond the standard ones
  (Undo and Redo there, keyboard shortcuts as `UIKeyCommand`s; the page's own keys, V, H, ⌘Z, should
  work while it has the focus: not tried on the Mac yet).
- Bluetooth MIDI pairing (CABTMIDICentralViewController) for the ESP32-S3 boards.
