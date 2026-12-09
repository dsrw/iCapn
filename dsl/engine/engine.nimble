# iCap'n DSL engine — standalone host PROOF (spike).
# Clean-room: imports nothing from icaptain/src/icaptain.

version       = "0.1.0"
author        = "iCap'n contributors"
description    = "Host interpreter + eval runner for the iCap'n DSL v0.1 IR (proof)"
license       = "MIT"

requires "nim >= 2.0.0"

task test, "Run every eval spec in evals/ through the host interpreter":
  exec "nim c -r --hints:off --warnings:off eval_runner.nim"

task validate, "Validate the DSL trees against dsl/schema.json (JSON-Schema subset)":
  exec "python3 -I validate.py ../schema.json " &
       "../examples/demo-pedal.json " &
       "../evals/eval-solo-boost.json ../evals/eval-radio-channels.json ../evals/eval-looper.json"
