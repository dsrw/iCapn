import ../../src/icaptain/config_io
import ../../src/icaptain/models/config
var a = default_config()
var b = a
b.system.rig_edited = true
echo config_blob(a) == config_blob(b)
var c = default_config()
discard load_config_blob(config_blob(b), c)
echo c.system.rig_edited
