import ../../src/icaptain/[rig]
import ../../src/icaptain/models/[config, controls]
var base = default_config()
base.advanced_src = "abc"
var mine = base
var theirs = base
mine.system.unlit_level = 40
mine.switches[2].cc = 77
mine.advanced_src = "xyz"
theirs.switches[2].label = "PED"
theirs.switches[2].cc = 55
theirs.system.brightness = 30
let m = merge_rig(base, mine, theirs)
echo m.system.unlit_level, " ", m.switches[2].cc, " ", m.switches[2].label, " ", m.system.brightness, " ", m.advanced_src
