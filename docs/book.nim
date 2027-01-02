## The docs' table of contents (docs/build.sh builds them into build/docs). Each entry is a
## page's .nim under book/ (`md` of the Markdown beside it).
import nimibook

var book = init_book_with_toc:
  entry "Introduction", "index"
  section "Getting started", "start":
    entry "The editor", "start/editor"
    entry "Connecting a pedal", "start/connecting"
  section "Setting up a rig", "rigs":
    entry "Switches", "rigs/switches"
    entry "Gear", "rigs/gear"
  section "The pedal", "pedal":
    entry "Its menus", "pedal/menus"
  section "The apps", "apps":
    entry "The tuner plugin", "apps/tuner"
  section "Reference", "reference":
    entry "MIDI and SysEx", "reference/midi"

nimibook_cli(book)
