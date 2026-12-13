"""deepseek.py -- run FMKit-style jobs on DeepSeek's API (a teacher for training data).

Targets: "deepseek-flash", "deepseek-pro", and either with "-nothink" (thinking disabled).
Each job's schema goes out as a strict `json_schema` response format, which DeepSeek enforces
(tested: a request contradicting the schema still gets a schema-valid answer), so output is
guaranteed to parse and fit, like llama.cpp's grammar.

The key is read from ~/.config/icapn/deepseek.env (DEEPSEEK_API_KEY=...) and never printed.
Spending is capped: every call's cost is estimated from its token usage at peak prices
(conservative) and added to runs/deepseek-spend.json; once the total reaches DEEPSEEK_CAP_USD
(default 4) further calls fail without being sent.
"""
from __future__ import annotations

import fcntl
import re
import threading
import json
import os
import pathlib
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor

import jsonschema

import llama

HERE = pathlib.Path(__file__).resolve().parent
URL = "https://api.deepseek.com/chat/completions"
MODELS = {"flash": "deepseek-flash", "pro": "deepseek-v4-pro"}
# USD per 1M tokens at peak (off-peak is half): cache hit, cache miss, output.
PRICES = {"deepseek-flash": (0.006, 0.30, 1.20), "deepseek-v4-pro": (0.044, 1.32, 3.96)}
SPEND = HERE / "runs" / "deepseek-spend.json"
CAP = float(os.environ.get("DEEPSEEK_CAP_USD", "4"))
PARALLEL = 4
DEADLINE = 150       # seconds for one request, no matter what the socket does (DeepSeek holds busy
DEADLINE_PRO = 300   #   requests open with keep-alive lines, and a car's link can look up but carry nothing)
NET_TRIES = 8        # attempts per request once the network is back
NET_OUTAGE = 3600    # how long to wait for the network to come back before giving up on a request


def _unfence(text: str) -> str:
    m = re.fullmatch(r"\s*```(?:json)?\s*(.*?)\s*```\s*", text, re.S)
    return m.group(1) if m else text


def _post(data: bytes, hdr: dict, deadline: float) -> tuple[int, bytes]:
    """POST with a hard overall deadline (a thread, since socket timeouts reset on every keep-alive byte)."""
    box: dict = {}

    def go():
        try:
            req = urllib.request.Request(URL, data, hdr)
            with urllib.request.urlopen(req, timeout=60) as r:
                box["r"] = (r.status, r.read())
        except urllib.error.HTTPError as e:
            box["r"] = (e.code, e.read())
        except BaseException as e:
            box["e"] = e
    t = threading.Thread(target=go, daemon=True)
    t.start()
    t.join(deadline)
    if t.is_alive():
        raise TimeoutError(f"no complete reply within {deadline}s")
    if "e" in box:
        raise box["e"]
    return box["r"]


def _reachable() -> bool:
    """A real round trip to DeepSeek (free endpoint), with a short deadline."""
    box = {}

    def go():
        try:
            req = urllib.request.Request("https://api.deepseek.com/user/balance",
                                         headers={"Authorization": f"Bearer {_key()}"})
            with urllib.request.urlopen(req, timeout=10) as r:
                box["ok"] = r.status == 200 and bool(r.read())
        except Exception:
            box["ok"] = False
    t = threading.Thread(target=go, daemon=True)
    t.start()
    t.join(15)
    return box.get("ok", False)


def _wait_for_network() -> bool:
    """Return once DeepSeek answers again (True), or after NET_OUTAGE seconds of silence (False)."""
    t0, pause = time.time(), 5
    while time.time() - t0 < NET_OUTAGE:
        if _reachable():
            return True
        time.sleep(pause)
        pause = min(pause * 2, 60)
    return False


def _key() -> str:
    p = pathlib.Path.home() / ".config" / "icapn" / "deepseek.env"
    for line in p.read_text().splitlines():
        if line.startswith("DEEPSEEK_API_KEY="):
            return line.split("=", 1)[1].strip()
    raise RuntimeError(f"DEEPSEEK_API_KEY not found in {p}")


def _spend(add: float = 0.0) -> float:
    """Add to the running total (file-locked: several runner processes share it); return it."""
    SPEND.parent.mkdir(parents=True, exist_ok=True)
    with open(SPEND, "a+") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        f.seek(0)
        raw = f.read()
        d = json.loads(raw) if raw.strip() else {"usd": 0.0, "calls": 0}
        if add:
            d["usd"] += add
            d["calls"] += 1
            f.seek(0)
            f.truncate()
            f.write(json.dumps(d))
        fcntl.flock(f, fcntl.LOCK_UN)
    return d["usd"]


def cost(model: str, usage: dict) -> float:
    hit_p, miss_p, out_p = PRICES[model]
    hit = usage.get("prompt_cache_hit_tokens", 0)
    miss = usage.get("prompt_cache_miss_tokens", usage.get("prompt_tokens", 0) - hit)
    return (hit * hit_p + miss * miss_p + usage.get("completion_tokens", 0) * out_p) / 1e6


def run_one(job: dict, model: str, think: bool) -> dict:
    out = {"id": job.get("id")}
    w0 = time.time()
    if _spend() >= CAP:
        out.update(ok=False, error=f"spend cap ${CAP} reached", wall=0.0)
        return out
    schema = llama.job_schema(job)
    system = job.get("instructions") or "You are a helpful assistant."
    if schema is not None and job.get("include_schema", True):
        system += "\n\nRespond with JSON matching this schema:\n" + json.dumps(schema)
    body = {"model": model,
            "messages": [{"role": "system", "content": system}, {"role": "user", "content": job["prompt"]}],
            "max_tokens": job.get("max_tokens", 2048) + (0 if not think else 24576)}  # thinking can run ~5K+ on big layouts
    if not think:
        body["thinking"] = {"type": "disabled"}
    if job.get("greedy") or "seed" not in job:
        body["temperature"] = 0
    else:
        body.update(temperature=job.get("temperature", 0.7), top_p=0.9, seed=job["seed"])
    if schema is not None:
        body["response_format"] = {"type": "json_schema", "json_schema": {"name": "out", "strict": True, "schema": schema}}
    data = json.dumps(body).encode()
    hdr = {"Authorization": f"Bearer {_key()}", "Content-Type": "application/json"}
    deadline = DEADLINE_PRO if model == "deepseek-v4-pro" else DEADLINE
    tries, bad_replies, net_wait = 0, 0, 0.0
    while True:
        t0 = time.time()
        try:
            status, raw = _post(data, hdr, deadline)
        except Exception as e:  # dropped, timed out, or a link that is up but carries nothing
            tries += 1
            out.setdefault("net_errors", []).append(repr(e)[:120])
            w = time.time()
            reachable = _wait_for_network()
            net_wait += time.time() - w
            if not reachable or tries > NET_TRIES:
                out.update(ok=False, network=True, error=f"network: {e!r}")
                break
            continue
        if status in (429, 500, 502, 503, 504) and tries < NET_TRIES:
            tries += 1
            out["busy"] = out.get("busy", 0) + 1  # the server, not the network
            time.sleep(min(60, 5 * tries))
            net_wait += min(60, 5 * tries)
            continue
        if status != 200:
            out.update(ok=False, error=f"HTTP {status}: {raw[:400]!r}")
            break
        try:
            resp = json.loads(raw)
        except json.JSONDecodeError:  # a body cut off in transit
            tries += 1
            if tries > NET_TRIES:
                out.update(ok=False, network=True, error="network: truncated response")
                break
            continue
        out["secs"] = round(time.time() - t0, 2)
        u = resp.get("usage", {})
        c = cost(model, u)
        _spend(c)
        out["usd"] = round(out.get("usd", 0) + c, 6)
        out["tok"] = {"prompt": u.get("prompt_tokens"), "output": u.get("completion_tokens"),
                      "reasoning": (u.get("completion_tokens_details") or {}).get("reasoning_tokens"),
                      "cache_hit": u.get("prompt_cache_hit_tokens")}
        text = _unfence(resp["choices"][0]["message"].get("content") or "")
        if schema is not None:
            try:  # "strict" is not a hard guarantee on big schemas: check the answer here too
                jsonschema.validate(json.loads(text), schema)
            except (json.JSONDecodeError, jsonschema.ValidationError):
                bad_replies += 1  # an empty or cut-off reply from the model (rare): ask again
                out["retried"] = bad_replies
                if bad_replies <= 3:
                    continue
                out.update(ok=False, error=f"invalid or off-schema JSON from model: {text[:200]!r}")
                break
            out["json"] = text
        else:
            out["text"] = text
        out["ok"] = True
        break
    out["net_wait"] = round(net_wait, 1)
    out["wall"] = round(time.time() - w0, 2)
    return out


def run_jobs(jobs: list[dict], target: str) -> list[dict]:
    name = target.split("-", 1)[1]
    think = not name.endswith("-nothink")
    model = MODELS[name.removesuffix("-nothink")]
    work = [j for j in jobs for _ in range(max(1, j.get("repeat", 1)))]
    with ThreadPoolExecutor(PARALLEL) as ex:
        return list(ex.map(lambda j: run_one(j, model, think), work))


def balance() -> str:
    req = urllib.request.Request("https://api.deepseek.com/user/balance",
                                 headers={"Authorization": f"Bearer {_key()}"})
    d = json.loads(urllib.request.urlopen(req, timeout=30).read())
    return ", ".join(f"{b['total_balance']} {b['currency']}" for b in d.get("balance_infos", []))


if __name__ == "__main__":
    print("balance:", balance(), "| estimated spend so far: $%.4f" % _spend())
