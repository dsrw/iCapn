#!/usr/bin/env python3
"""fm_device.py -- run FMKit job batches on the Mac (fmrun CLI) or the iPhone.

    run_jobs(jobs, target="mac"|"phone") -> [result dict, ...]

Phone transport: the batch file is copied into the FMRunner app's Documents
folder with `devicectl device copy to`, the app is launched with
`--batch <file>` and `--console`, and the "@@RESULT@@ {json}" lines it prints
are parsed. One launch per batch (the app exits when the batch is done).
"""
from __future__ import annotations

import json
import os
import pathlib
import subprocess
import tempfile
import time
import uuid

HERE = pathlib.Path(__file__).resolve().parent
FMRUN = HERE / ".build" / "debug" / "fmrun"
DEVICE = os.environ.get("FM_DEVICE", "00008140-000205101ABB001C")
BUNDLE = "io.github.dsrw.icapn.fmrunner"
ENV = dict(os.environ, DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer")


def _parse(stdout: str) -> list[dict]:
    out = []
    for line in stdout.splitlines():
        i = line.find("@@RESULT@@ ")
        if i >= 0:
            out.append(json.loads(line[i + len("@@RESULT@@ "):]))
    return out


def run_mac(jobs: list[dict], timeout=1800) -> list[dict]:
    p = subprocess.run([str(FMRUN), "-"], input=json.dumps({"jobs": jobs}),
                       capture_output=True, text=True, timeout=timeout, env=ENV)
    res = _parse(p.stdout)
    if len(res) < sum(max(1, j.get("repeat", 1)) for j in jobs):
        res.append({"ok": False, "error": "fmrun: missing results",
                    "stderr": p.stderr[-2000:]})
    return res


def run_phone(jobs: list[dict], timeout=1800, retries=2) -> list[dict]:
    name = f"batch-{uuid.uuid4().hex[:8]}.json"
    with tempfile.TemporaryDirectory() as d:
        src = pathlib.Path(d) / name
        src.write_text(json.dumps({"jobs": jobs}))
        for attempt in range(retries + 1):
            cp = subprocess.run(
                ["xcrun", "devicectl", "device", "copy", "to", "--device", DEVICE,
                 "--source", str(src), "--destination", f"Documents/{name}",
                 "--domain-type", "appDataContainer", "--domain-identifier", BUNDLE],
                capture_output=True, text=True, timeout=120, env=ENV)
            if cp.returncode != 0:
                err = cp.stderr[-1500:] or cp.stdout[-1500:]
                time.sleep(5)
                continue
            p = subprocess.run(
                ["xcrun", "devicectl", "device", "process", "launch", "--console",
                 "--terminate-existing", "--device", DEVICE, BUNDLE, "--batch", name],
                capture_output=True, text=True, timeout=timeout, env=ENV)
            res = _parse(p.stdout)
            if res:
                return res
            err = (p.stderr[-1500:] or p.stdout[-1500:])
            time.sleep(5)
    return [{"ok": False, "error": "phone transport failed", "detail": err}]


def run_jobs(jobs: list[dict], target: str = "mac", **kw) -> list[dict]:
    if target.startswith("llama-"):  # open-weight model via llama.cpp on the Mac
        import llama
        return llama.run_jobs(jobs, target)
    if target.startswith("deepseek-"):  # DeepSeek API (teacher for training data)
        import deepseek
        return deepseek.run_jobs(jobs, target)
    return run_phone(jobs, **kw) if target == "phone" else run_mac(jobs, **kw)


if __name__ == "__main__":
    import sys
    target = sys.argv[1] if len(sys.argv) > 1 else "mac"
    jobs = [{"id": "hello", "prompt": "Say hi in three words."},
            {"id": "guided", "prompt": "Pick a colour for a reverb pedal LED.",
             "schema": {"type": "object", "name": "Pick", "properties": [
                 {"name": "colour", "schema": {"type": "string", "enum": ["white", "blue", "green"]}},
                 {"name": "level", "schema": {"type": "integer", "min": 0, "max": 127}}]}}]
    t = time.time()
    for r in run_jobs(jobs, target):
        print(json.dumps(r))
    print(f"wall {time.time() - t:.1f}s")
