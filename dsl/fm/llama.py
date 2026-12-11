"""llama.py -- run FMKit-style jobs on an open-weight model through llama.cpp.

Target names look like "llama-qwen4b". One llama-server runs at a time (port
8089); asking for another model restarts it. Each job's schema descriptor (the
FMKit dialect) is translated to JSON Schema, which llama-server compiles to a
grammar, so output is guaranteed to parse and fit, like Apple's guided
generation. The schema is also shown to the model in the system prompt (Apple
does the same by default).
"""
from __future__ import annotations

import json
import pathlib
import subprocess
import time
import urllib.error
import urllib.request

HERE = pathlib.Path(__file__).resolve().parent
MODELS = {
    "qwen4b": "Qwen3.5-4B-Q4_K_M.gguf",
    "qwen2b": "Qwen3.5-2B-Q4_K_M.gguf",
    "gemma-e2b": "gemma-4-E2B-it-Q4_0.gguf",
    "gemma-e4b": "gemma-4-E4B_q4_0-it.gguf",
}
PORT = 8089
URL = f"http://127.0.0.1:{PORT}"
CTX = 32768
_server: dict = {"model": None, "proc": None}


def to_json_schema(node: dict, defs: dict | None = None) -> dict:
    """FMKit schema descriptor -> JSON Schema (property order kept: it is the generation order)."""
    if "ref" in node:
        return {"$ref": f"#/$defs/{node['ref']}"}
    out: dict
    if "anyOf" in node:
        out = {"anyOf": [to_json_schema(x) for x in node["anyOf"]]}
    else:
        t = node.get("type")
        if t == "object":
            props, req = {}, []
            for p in node.get("properties", []):
                s = to_json_schema(p["schema"])
                if p.get("description"):
                    s = {**s, "description": p["description"]}
                props[p["name"]] = s
                if not p.get("optional"):
                    req.append(p["name"])
            out = {"type": "object", "properties": props, "required": req, "additionalProperties": False}
        elif t == "string":
            out = {"type": "string"}
            if "enum" in node:
                out["enum"] = node["enum"]
            if "pattern" in node:
                out["pattern"] = node["pattern"]
        elif t == "integer":
            out = {"type": "integer"}
            if "min" in node:
                out["minimum"] = node["min"]
            if "max" in node:
                out["maximum"] = node["max"]
        elif t == "array":
            out = {"type": "array", "items": to_json_schema(node["items"])}
            if "min" in node:
                out["minItems"] = node["min"]
            if "max" in node:
                out["maxItems"] = node["max"]
        elif t in ("boolean", "number"):
            out = {"type": t}
        else:
            raise ValueError(f"unknown schema node {node}")
    if node.get("description") and "description" not in out:
        out["description"] = node["description"]
    return out


def job_schema(job: dict) -> dict | None:
    if "schema" not in job:
        return None
    s = to_json_schema(job["schema"])
    if job.get("defs"):
        s["$defs"] = {d["name"]: to_json_schema(d) for d in job["defs"]}
    return s


def _up() -> bool:
    try:
        with urllib.request.urlopen(URL + "/health", timeout=2) as r:
            return r.status == 200
    except Exception:
        return False


def ensure_server(model: str):
    if _server["model"] == model and _up():
        return
    stop_server()
    subprocess.run(["pkill", "-f", f"llama-server.*--port {PORT}"], capture_output=True)
    path = HERE / "models" / MODELS[model]
    log = open(HERE / "runs" / f"llama-server-{model}.log", "w")
    _server["proc"] = subprocess.Popen(
        ["llama-server", "-m", str(path), "--port", str(PORT), "-c", str(CTX), "-ngl", "99",
         "--jinja", "-np", "1", "--no-webui"], stdout=log, stderr=subprocess.STDOUT)
    _server["model"] = model
    for _ in range(240):
        if _up():
            return
        if _server["proc"].poll() is not None:
            raise RuntimeError(f"llama-server exited; see runs/llama-server-{model}.log")
        time.sleep(0.5)
    raise RuntimeError("llama-server did not come up")


def stop_server():
    p = _server.get("proc")
    if p and p.poll() is None:
        p.terminate()
        try:
            p.wait(10)
        except subprocess.TimeoutExpired:
            p.kill()
    _server.update(model=None, proc=None)


def run_one(job: dict, model: str) -> dict:
    out = {"id": job.get("id")}
    w0 = time.time()
    schema = job_schema(job)
    system = job.get("instructions") or "You are a helpful assistant."
    if schema is not None and job.get("include_schema", True):
        system += "\n\nRespond with JSON matching this schema:\n" + json.dumps(schema)
    body = {"messages": [{"role": "system", "content": system}, {"role": "user", "content": job["prompt"]}],
            "max_tokens": job.get("max_tokens", 2048),
            "chat_template_kwargs": {"enable_thinking": False}}
    if job.get("greedy") or "seed" not in job:
        body["temperature"] = 0
    else:
        body.update(temperature=job.get("temperature", 0.7), top_p=0.9, seed=job["seed"])
    if schema is not None:
        body["response_format"] = {"type": "json_schema", "json_schema": {"name": "out", "schema": schema}}
    req = urllib.request.Request(URL + "/v1/chat/completions", data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json"})
    try:
        t0 = time.time()
        with urllib.request.urlopen(req, timeout=600) as r:
            resp = json.loads(r.read())
        out["secs"] = round(time.time() - t0, 2)
        text = resp["choices"][0]["message"]["content"]
        u = resp.get("usage", {})
        out["tok"] = {"prompt": u.get("prompt_tokens"), "output": u.get("completion_tokens")}
        if schema is not None:
            json.loads(text)  # must parse
            out["json"] = text
        else:
            out["text"] = text
        out["ok"] = True
    except urllib.error.HTTPError as e:
        out.update(ok=False, error=f"HTTP {e.code}: {e.read()[:500]!r}")
    except Exception as e:
        out.update(ok=False, error=repr(e))
    out["wall"] = round(time.time() - w0, 2)
    return out


def run_jobs(jobs: list[dict], target: str) -> list[dict]:
    model = target.split("-", 1)[1]
    ensure_server(model)
    res = []
    for j in jobs:
        for k in range(max(1, j.get("repeat", 1))):
            res.append(run_one(j, model))
    return res
