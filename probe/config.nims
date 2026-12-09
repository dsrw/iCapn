## Probe is pico-only (standalone read-only discovery firmware). These switches
## match build_pico.sh; a bare `nim c -c -d:pico` stays self-consistent.
switch("mm", "orc")
switch("styleCheck", "off")

when defined(pico):
  switch("define", "release")
  switch("cpu", "arm")
  switch("os", "any")
  switch("threads", "off")
  switch("define", "useMalloc")
  switch("define", "checkAbi")
  switch("define", "checks:off")
  switch("opt", "size")
