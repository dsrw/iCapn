"""mlx_student_server.py -- serve a fine-tuned student (MLX base model + LoRA adapter) with
JSON-schema-enforced output, for scoring it in the same pipeline as every other model.

Runs in .venv-mlx (mlx-lm + llguidance). Each step's logits are masked by an llguidance matcher
compiled from the request's JSON schema, so output always parses and fits (as with llama.cpp's
grammar and lamq_server.py). Speaks the subset of /v1/chat/completions llama.py uses.

    .venv-mlx/bin/python -I mlx_student_server.py <base model> --adapter <dir> --port 8091
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

import llguidance
import llguidance.hf
import llguidance.mlx
import llguidance.numpy
import mlx.core as mx
import numpy as np
from mlx_lm import load as mlx_load
from mlx_lm.models.cache import make_prompt_cache

GB = 1 << 30
PREFILL_CHUNK = 512
S: dict = {}


def load(model_ref: str, adapter: str | None, mem_gb: float):
    mx.set_memory_limit(int(mem_gb * GB))  # a runaway allocation fails the request, not the Mac
    mx.set_cache_limit(int(0.5 * GB))
    model, tok = mlx_load(model_ref, adapter_path=adapter)
    hf_tok = getattr(tok, "_tokenizer", tok)
    eos = set(getattr(tok, "eos_token_ids", None) or [hf_tok.eos_token_id])
    S.update(model=model, tok=tok, hf_tok=hf_tok, eos=eos,
             llg_tok=llguidance.hf.from_tokenizer(hf_tok, eos_token=min(eos)))


def encode(messages: list[dict]) -> list[int]:
    return S["tok"].apply_chat_template(messages, add_generation_prompt=True, tokenize=True)


def step(ids: list[int], cache) -> mx.array:
    logits = S["model"](mx.array([ids]), cache=cache)[0, -1]
    mx.eval(logits)
    return logits


def sample(logits: mx.array, temp: float, top_p: float) -> int:
    if temp <= 0:
        return int(mx.argmax(logits))
    x = np.array(logits.astype(mx.float32)) / temp
    x -= x.max()
    p = np.exp(x)
    p /= p.sum()
    order = np.argsort(-p)
    keep = order[: int(np.searchsorted(np.cumsum(p[order]), top_p)) + 1]
    q = p[keep] / p[keep].sum()
    return int(keep[int(np.searchsorted(np.cumsum(q), S["rng"].random()))])


def generate(body: dict) -> dict:
    ids = encode(body["messages"])
    temp = float(body.get("temperature", 0.0))
    top_p = float(body.get("top_p", 1.0))
    S["rng"] = np.random.default_rng(body.get("seed", 0))
    max_tokens = int(body.get("max_tokens", 2048))
    rf = body.get("response_format") or {}
    matcher = mask = None
    if rf.get("type") == "json_schema":
        grammar = llguidance.LLMatcher.grammar_from_json_schema(
            rf["json_schema"]["schema"], defaults={"whitespace_flexible": False})
        matcher = llguidance.LLMatcher(S["llg_tok"], grammar)
        if matcher.is_error():
            raise ValueError("grammar: " + matcher.get_error())
        mask = llguidance.numpy.allocate_token_bitmask(1, S["llg_tok"].vocab_size)
    cache = make_prompt_cache(S["model"])
    t0 = time.time()
    mx.reset_peak_memory()
    try:
        for i in range(0, len(ids) - 1, PREFILL_CHUNK):  # prefill all but the last token
            S["model"](mx.array([ids[i:min(i + PREFILL_CHUNK, len(ids) - 1)]]), cache=cache)
            mx.eval([c.state for c in cache])
        logits = step(ids[-1:], cache)
        out: list[int] = []
        stop = "length"
        while len(out) < max_tokens:
            if matcher is not None:
                llguidance.numpy.fill_next_token_bitmask(matcher, mask, 0)
                logits = llguidance.mlx.apply_token_bitmask(logits[None, :], mask)[0]
            t = sample(logits, temp, top_p)
            if t in S["eos"]:
                stop = "stop"
                break
            out.append(t)
            if matcher is not None:
                if not matcher.consume_token(t):
                    raise RuntimeError("matcher rejected a sampled token: " + matcher.get_error())
                if matcher.is_stopped():
                    stop = "stop"
                    break
            logits = step([t], cache)
        text = S["hf_tok"].decode(out, skip_special_tokens=True)
        return {"choices": [{"message": {"role": "assistant", "content": text}, "finish_reason": stop}],
                "usage": {"prompt_tokens": len(ids), "completion_tokens": len(out)},
                "timings": {"secs": round(time.time() - t0, 2),
                            "peak_gb": round(mx.get_peak_memory() / GB, 2)}}
    finally:
        del cache
        mx.clear_cache()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def _send(self, code: int, obj: dict):
        data = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        self._send(200 if self.path == "/health" else 404, {"status": "ok"})

    def do_POST(self):
        if self.path != "/v1/chat/completions":
            return self._send(404, {"error": "not found"})
        try:
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            r = generate(body)
            print(json.dumps({"prompt": r["usage"]["prompt_tokens"], "out": r["usage"]["completion_tokens"],
                              **r["timings"]}), flush=True)
            self._send(200, r)
        except Exception as e:  # report, keep serving
            print("error:", repr(e), file=sys.stderr, flush=True)
            self._send(500, {"error": repr(e)})


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("model")
    ap.add_argument("--adapter", default=None)
    ap.add_argument("--port", type=int, default=8091)
    ap.add_argument("--mem-gb", type=float, default=8.0, help="MLX memory limit")
    a = ap.parse_args()
    load(a.model, a.adapter, a.mem_gb)
    print("ready", flush=True)
    HTTPServer(("127.0.0.1", a.port), Handler).serve_forever()  # one request at a time


if __name__ == "__main__":
    main()
