#!/usr/bin/env python3
"""
generator.py -- pluggable config-tree generators for the iCap'n authoring spike.

                    *** STAND-IN, NOT THE SHIPPED MODEL ***
The ClaudeStandIn below calls the Anthropic API purely as a convenient,
high-quality STAND-IN generator so we can exercise the full
schema -> validate -> repair -> eval pipeline end-to-end tonight. It is NOT the
on-device authoring model. Claude does not do GBNF-constrained decoding; here we
instead put the schema in the prompt and use tool/JSON output, then lean on the
validator+repair loop. The SHIPPED path (research/ondevice-model.md) is Apple
Foundation Models (@Generable guided generation) or an on-device Qwen-class model
with real llama.cpp/MLX GBNF decoding -- which needs the user's hardware and is
out of scope for this spike.

Generators implement: complete(system, messages, prompt_id=None) -> str (raw text
that should contain a JSON config tree).

  - ClaudeStandIn   : live Anthropic API (gated on ANTHROPIC_API_KEY)
  - ReplayGenerator : returns pre-baked golden trees (offline harness proof)
  - ScriptedGenerator: returns a fixed sequence of replies (deterministic repair-loop proof)
"""
from __future__ import annotations

import json
import os
import pathlib

HERE = pathlib.Path(__file__).resolve().parent


class Generator:
    name = "abstract"

    def complete(self, system: str, messages: list, prompt_id=None) -> str:
        raise NotImplementedError


# --------------------------------------------------------------------------
# Live Claude stand-in (gated on ANTHROPIC_API_KEY)
# --------------------------------------------------------------------------
class ClaudeStandIn(Generator):
    name = "claude-standin"

    def __init__(self, schema: dict, model: str | None = None):
        import anthropic  # imported lazily so the module loads without the SDK

        self.schema = schema
        # Default per the claude-api skill (Current Models): claude-opus-5-5.
        self.model = model or os.getenv("ANTHROPIC_MODEL", "claude-opus-5-5")
        self.client = anthropic.Anthropic()  # reads ANTHROPIC_API_KEY from env
        # A tool whose input_schema IS the DSL schema -> guides the model to emit a
        # single JSON object shaped like a config tree. NOTE: we use tool_choice
        # "auto" (never forced) -- forced tool_choice {type:"tool"} returns a 400 on
        # current models (claude-api skill). The tool + prompt instruction is enough.
        self.tool = {
            "name": "emit_config",
            "description": "Emit the complete iCap'n DSL config tree for the requested pedal.",
            "input_schema": _as_tool_schema(schema),
        }

    def complete(self, system, messages, prompt_id=None) -> str:
        resp = self.client.messages.create(
            model=self.model,
            max_tokens=16000,
            thinking={"type": "adaptive"},
            system=system + "\n\nAlways respond by calling the emit_config tool with the full config tree.",
            tools=[self.tool],
            tool_choice={"type": "auto"},
            messages=messages,
        )
        # A safety classifier may decline (HTTP 200, stop_reason "refusal").
        if getattr(resp, "stop_reason", None) == "refusal":
            return '{"_refusal": true}'
        for block in resp.content:
            if getattr(block, "type", None) == "tool_use" and block.name == "emit_config":
                return json.dumps(block.input)
        # fallback: the model answered in text -> let extract_json handle it
        return "".join(getattr(b, "text", "") for b in resp.content)


def _as_tool_schema(schema: dict) -> dict:
    """Anthropic tool input_schema wants a plain object schema at the top; strip
    $schema/$id/patternProperties that the tool-use validator dislikes. $defs/$ref
    are preserved (supported)."""
    s = dict(schema)
    s.pop("$schema", None)
    s.pop("$id", None)
    s.pop("patternProperties", None)
    s.pop("additionalProperties", None)  # relax; our validator enforces this precisely
    return s


# --------------------------------------------------------------------------
# Offline generators (no network) -- let the harness + repair loop run with no key
# --------------------------------------------------------------------------
class ReplayGenerator(Generator):
    """Returns a pre-baked tree per prompt_id. Proves harness + validator + scoring
    without a model: the 'generator' always emits the golden tree."""
    name = "replay-golden"

    def __init__(self, trees_by_id: dict):
        self.trees = trees_by_id

    def complete(self, system, messages, prompt_id=None) -> str:
        tree = self.trees.get(prompt_id)
        if tree is None:
            return "{}"
        return json.dumps(tree)


class ScriptedGenerator(Generator):
    """Returns a fixed list of replies in order (per prompt_id). Used to prove the
    repair loop deterministically: reply 1 is intentionally broken, reply 2 fixed."""
    name = "scripted"

    def __init__(self, scripts_by_id: dict):
        self.scripts = {k: list(v) for k, v in scripts_by_id.items()}

    def complete(self, system, messages, prompt_id=None) -> str:
        seq = self.scripts.get(prompt_id, [])
        if not seq:
            return "{}"
        item = seq.pop(0)
        return item if isinstance(item, str) else json.dumps(item)


def key_available() -> bool:
    return bool(os.getenv("ANTHROPIC_API_KEY"))
