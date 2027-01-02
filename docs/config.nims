# The docs build (docs/build.sh): this folder, and nimibook and what it needs (docs/deps.sh).
switch("noNimblePath")        # (only these: not a nimib installed elsewhere)
switch("path", this_dir())
for d in ["nimib", "nimibook", "mustache", "markdown", "parsetoml", "jsony", "fusion"]:
  switch("path", this_dir() & "/../build/docs-deps/" & d & "/src")
switch("hints", "off")
