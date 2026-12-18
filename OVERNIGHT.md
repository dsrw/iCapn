# Overnight: the iPhone / iPad / Mac app (first version)

`apple/` (see its README): the editor in a native app, one target for iOS, iPadOS and the Mac
(Mac Catalyst). As asked, the hard parts stay web and what's around them is native:

- **Toolbar**: the rig menu (your rigs, Rename, New, Duplicate, Delete, Examples, Open, Save as
  a file to the system's exporter), Undo / Redo, Connect, Select / Play as a segmented control,
  + Group / Gear, a ⚠ menu of what keeps the rig from the pedal, and the panel button. The page's
  top bar is hidden in the app. iPhone: Undo, Redo, Select/Play and + move to a bottom toolbar.
- **Panel**: a web view of its own in a native container. iPad and Mac: a column that springs
  in and out at the right. iPhone: a sheet (half height with the pedal usable above it, or full)
  that comes up when you select something, titled with what's selected, with Done.
  The editor still draws it: the page `window.open`s the panel, and its right side moves into
  that document (`web/editor/app/native.js`). No editor UI was rewritten.
- **MIDI**: CoreMIDI, handed to the page as Web MIDI, so `pedal.js` is unchanged.

## Checked

- Built for the iPad and iPhone simulators (iOS 18.6) and for the Mac (Catalyst), and run on
  all three. Selecting a switch or gear shows it in the native panel, the link lines draw, and
  the iPhone sheet comes up with its title.
- `node sim/editor_app_selftest.mjs` (new): the page's half in Chrome with the app faked —
  the panel in its own window, a selection and an edit there, Undo, keys typed in the panel,
  the pedal's screen drawing there, the toolbar's calls, the sheet opening at a selection.
- The browser editor is unchanged: editor_onemode, editor_sync and play selftests pass;
  test_all 296 OK.
- On this Mac the app's MIDI bridge sees the pedal's ports and the Mate's. **Nothing was sent
  to the pedal** (you were asleep): Connect, uploads and updates through the app are untried.

## For you to try

1. `brew install xcodegen` (if needed), `web/editor/build.sh`, `cd apple && xcodegen && open iCapn.xcodeproj`.
2. Run on "My Mac" and on an iPad / iPhone simulator. On a phone, set a team under Signing.
3. Connect to the pedal from the Mac app; try an upload.
4. Look at the Mac's toolbar in the title bar. My window captures don't include it, so I
   haven't seen it.

## Also tonight (pushed before the app)

Knob editing (782fd74): names on the knobs' switches (shared words dropped, or your own), the
knob switches and arrows placed where you drag them, a colour per knob, and the held switch
blinking its lit colour on the screen too. Program format 14: the pedal needs the new firmware
(the editor offers it on Connect).
