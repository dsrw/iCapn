"""lamq_server.py -- serve a LookAtMyQuant-packed model with JSON-schema-enforced output.

Runs in its own venv (.venv-lamq: `lookatmyquant` + `llguidance`). The LookAtMyQuant
runtime has no structured-output mode, so this drives its mlx_lm-compatible model
token by token and masks every step with an llguidance matcher compiled from the
request's JSON schema: the same "always parses and fits" guarantee llama.cpp gives
the other open models.

Speaks the subset of /v1/chat/completions that llama.py uses:
messages, max_tokens, temperature, top_p, seed, response_format.json_schema.

    .venv-lamq/bin/python -I lamq_server.py <model dir or HF repo> --port 8090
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
from runtime_mlx import runtime as lamq_rt
from runtime_mlx.inkling import generate as ink_gen

GB = 1 << 30
S: dict = {}


def load(model_ref: str, mem_gb: float):
    # Hard caps so a runaway allocation fails the request instead of swapping the Mac to a halt.
    mx.set_memory_limit(int(mem_gb * GB))
    mx.set_cache_limit(int(0.5 * GB))
    model, tok = lamq_rt.load(model_ref)
    hf_tok = getattr(tok, "_tokenizer", tok)
    end_msg = hf_tok.convert_tokens_to_ids("<|end_message|>")
    S.update(model=model, tok=tok, hf_tok=hf_tok, end_msg=end_msg,
             llg_tok=llguidance.hf.from_tokenizer(hf_tok, eos_token=end_msg))
    # The template's generation prompt ends at the model's role token; the answer goes in a
    # text message, so <|content_text|> is appended by us (thinking is off: effort "none").
    S["text_open"] = hf_tok.convert_tokens_to_ids(["<|content_text|>"])
    S["model_open"] = hf_tok.convert_tokens_to_ids("<|message_model|>")


def encode(messages: list[dict]) -> list[int]:
    ids = lamq_rt.encode_messages(S["tok"], messages, thinking=False)
    if ids[-1] != S["model_open"]:
        ids = ids + [S["model_open"]]
    return ids + S["text_open"]


def prefill(ids: list[int], cache) -> mx.array:
    """The runtime's own chunked prefill (state only) for all but the last token, then full
    logits for the last one."""
    inner = S["model"].inner
    if len(ids) > 1:
        _, cache, _, _ = ink_gen._prefill(inner, ids[:-1], cache, ordered=False,
                                          prefill_chunk=ink_gen.PREFILL_CHUNK, output_head=False)
        mx.eval(*cache.state)
    return step(ids[-1], cache)


def step(t: int, cache) -> mx.array:
    logits, _ = S["model"].inner.forward([t], cache=cache)
    logits = logits[0, -1]
    mx.eval(logits, *cache.state)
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
    matcher = None
    if rf.get("type") == "json_schema":
        grammar = llguidance.LLMatcher.grammar_from_json_schema(
            rf["json_schema"]["schema"], defaults={"whitespace_flexible": False})
        matcher = llguidance.LLMatcher(S["llg_tok"], grammar)
        if matcher.is_error():
            raise ValueError("grammar: " + matcher.get_error())
        mask = llguidance.numpy.allocate_token_bitmask(1, S["llg_tok"].vocab_size)
    cache = S["model"].inner.make_cache()
    t0 = time.time()
    mx.reset_peak_memory()
    try:
        return _decode(ids, cache, matcher, mask if matcher is not None else None,
                       temp, top_p, max_tokens, t0)
    finally:
        cache.close()
        del cache
        mx.clear_cache()


def _decode(ids, cache, matcher, mask, temp, top_p, max_tokens, t0) -> dict:
    logits = prefill(ids, cache)
    out: list[int] = []
    stop = "length"
    while len(out) < max_tokens:
        if matcher is not None:
            llguidance.numpy.fill_next_token_bitmask(matcher, mask, 0)
            logits = llguidance.mlx.apply_token_bitmask(logits[None, :], mask)[0]
        t = sample(logits, temp, top_p)
        if t == S["end_msg"]:
            stop = "stop"
            break
        out.append(t)
        if matcher is not None:
            if not matcher.consume_token(t):
                raise RuntimeError("matcher rejected a sampled token: " + matcher.get_error())
            if matcher.is_stopped():
                stop = "stop"
                break
        logits = step(t, cache)
    text = S["hf_tok"].decode(out, skip_special_tokens=True)
    return {"choices": [{"message": {"role": "assistant", "content": text}, "finish_reason": stop}],
            "usage": {"prompt_tokens": len(ids), "completion_tokens": len(out)},
            "timings": {"secs": round(time.time() - t0, 2),
                        "active_gb": round(mx.get_active_memory() / GB, 2),
                        "peak_gb": round(mx.get_peak_memory() / GB, 2)}}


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
    ap.add_argument("--port", type=int, default=8090)
    ap.add_argument("--mem-gb", type=float, default=8.0, help="MLX memory limit")
    a = ap.parse_args()
    load(a.model, a.mem_gb)
    print("ready", flush=True)
    srv = HTTPServer(("127.0.0.1", a.port), Handler)  # one request at a time
    srv.serve_forever()


if __name__ == "__main__":
    main()
