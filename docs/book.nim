## The docs' table of contents (docs/build.sh builds them into build/docs). Each entry is a
## page's .nim under book/ (`md` of the Markdown beside it). Screenshots: docs/shots.
import nimibook

var book = init_book_with_toc:
  entry "Introduction", "index"
  section "Getting started", "start":
    entry "The pedal at a glance", "start/glance"
    entry "Your first rig", "start/first_rig"
    entry "Connecting the editor", "start/connecting"
  section "The pedal", "pedal":
    entry "Playing", "pedal/playing"
    entry "Footswitches", "pedal/footswitches"
    entry "The encoder", "pedal/encoder"
    entry "Expression pedals", "pedal/expression"
    entry "Pages", "pedal/pages"
    entry "Groups", "pedal/groups"
    entry "Tempo", "pedal/tempo"
    entry "The tuner", "pedal/tuner"
    entry "The Setup menu", "pedal/setup"
    entry "Saved rigs", "pedal/saved_rigs"
    entry "Pedal settings", "pedal/settings"
    entry "MIDI connections", "pedal/connections"
    entry "Controllers", "pedal/controllers"
    entry "Updating the firmware", "pedal/firmware"
  section "The editor", "editor":
    entry "A tour", "editor/tour"
    entry "Rigs", "editor/rigs"
    entry "Gear", "editor/gear"
    entry "Footswitches", "editor/footswitches"
    entry "States", "editor/states"
    entry "Steps", "editor/steps"
    entry "Conditions", "editor/conditions"
    entry "LEDs", "editor/leds"
    entry "Groups", "editor/groups"
    entry "Pages", "editor/pages"
    entry "Expression pedals and the encoder", "editor/expression"
    entry "Rig steps and timers", "editor/rig_steps"
    entry "The screen", "editor/screen"
    entry "Settings", "editor/settings"
    entry "Controllers", "editor/controllers"
    entry "Devices", "editor/devices"
    entry "Connecting and the simulator", "editor/connecting"
  section "The apps", "apps":
    entry "The iPhone, iPad and Mac app", "apps/app"
    entry "The tuner plugin", "apps/tuner"
    entry "The iCap'n plugin", "apps/plugin"

nimibook_cli(book)
