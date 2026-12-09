#!/usr/bin/env python3
"""
repair.py -- validate -> repair loop for the iCap'n authoring pipeline.

Given a generator and a prompt, generate a candidate tree, validate it, and if it
fails feed the structured validator errors back to the generator as a repair
request, up to N times. Returns a structured trace (every attempt's errors) and
whether the tree became valid after repair -- the spike's primary metric.

Generator-agnostic: works with ClaudeStandIn (live) or the offline generators.
"""
from __future__ import annotations

import json
import re

import validate as V

SYSTEM_PROMPT = None  # built by build_system_prompt()


# --------------------------------------------------------------------------
# JSON extraction (tolerant of ```json fences / prose)
# --------------------------------------------------------------------------
def extract_json(text: str):
    """Return (tree, error_str). Pulls the first balanced {...} object."""
    if text is None:
        return None, "empty response"
    text = text.strip()
    fence = re.search(r"```(?:json)?\s*(.+?)```", text, re.DOTALL)
    if fence:
        text = fence.group(1).strip()
    # fast path
    try:
        return json.loads(text), None
    except Exception:
        pass
    # find first balanced object
    start = text.find("{")
    if start < 0:
        return None, "no JSON object found in response"
    depth = 0
    in_str = False
    esc = False
    for i in range(start, len(text)):
        c = text[i]
        if in_str:
            if esc:
                esc = False
            elif c == "\\":
                esc = True
            elif c == '"':
                in_str = False
        else:
            if c == '"':
                in_str = True
            elif c == "{":
                depth += 1
            elif c == "}":
                depth -= 1
                if depth == 0:
                    try:
                        return json.loads(text[start:i + 1]), None
                    except Exception as e:
                        return None, f"JSON parse error: {e}"
    return None, "unbalanced JSON object in response"


# --------------------------------------------------------------------------
# prompts
# --------------------------------------------------------------------------
def build_system_prompt(schema: dict, few_shot: list | None = None) -> str:
    parts = [
        "You are an authoring assistant for the iCap'n MIDI foot-controller DSL.",
        "You translate a plain-English pedal description into ONE JSON config tree.",
        "The tree is a bounded reactive-rules IR (NOT a general program): the only",
        "control-flow node is `if`; expressions are pure; colors are \"RRGGBB\" hex.",
        "",
        "Rules that the validator enforces (get these right):",
        "  - every effect referenced (effect.ref, group members, scene effects) must",
        "    have a matching entry in `bindings`.",
        "  - every state read/written ({\"get\":id}, set/toggle/cycle target, binding.state,",
        "    group.state) must be declared in `state`.",
        "  - a radio group binds an ENUM state; its member keys are that enum's values.",
        "  - scenes referenced by apply_scene/clear_scene must exist; if the scene is",
        "    chosen from an enum state, every enum value should name a defined scene.",
        "  - switch control indices are unique; a switch has <= 3 params.",
        "",
        "Output ONLY the JSON config tree (via the emit_config tool when available).",
        "Here is the JSON Schema the tree must satisfy:",
        "```json",
        json.dumps(schema, indent=1),
        "```",
    ]
    if few_shot:
        parts.append("\nWorked examples (prompt -> tree):")
        for ex in few_shot:
            parts.append("PROMPT: " + ex["prompt"])
            parts.append("TREE: " + json.dumps(ex["tree"], separators=(",", ":")))
    return "\n".join(parts)


def build_repair_message(errors, bad_raw: str) -> str:
    return (
        "The config you produced is INVALID. Here are the structured validator "
        "errors (JSON Pointer paths into your tree):\n\n"
        + V.format_errors(errors)
        + "\n\nYour previous output was:\n"
        + bad_raw
        + "\n\nReturn a corrected COMPLETE config tree that fixes every error above. "
        "Change only what the errors require."
    )


# --------------------------------------------------------------------------
# the loop
# --------------------------------------------------------------------------
def run_with_repair(generator, system, initial_user, schema=None,
                    max_retries=2, prompt_id=None):
    schema = schema or V.load_schema()
    messages = [{"role": "user", "content": initial_user}]
    history = []
    tree = None

    for attempt in range(max_retries + 1):
        raw = generator.complete(system, messages, prompt_id=prompt_id)
        messages.append({"role": "assistant", "content": raw})

        tree, perr = extract_json(raw)
        if perr:
            errors = [{"severity": "error", "code": "parse", "path": "/",
                       "message": perr, "hint": "return a single valid JSON object."}]
            warnings = []
        else:
            res = V.validate(tree, schema)
            errors = res["errors"]
            warnings = res["warnings"]

        history.append({
            "attempt": attempt,
            "parsed": perr is None,
            "errors": errors,
            "warnings": warnings,
            "valid": perr is None and not errors,
        })

        if tree is not None and not errors:
            return {
                "ok": True,
                "tree": tree,
                "attempts": attempt + 1,
                "repaired": attempt > 0,
                "valid_after_repair": True,
                "history": history,
                "warnings": warnings,
            }

        if attempt < max_retries:
            messages.append({"role": "user",
                             "content": build_repair_message(errors, raw)})

    return {
        "ok": False,
        "tree": tree,
        "attempts": max_retries + 1,
        "repaired": max_retries > 0,
        "valid_after_repair": False,
        "history": history,
        "warnings": history[-1]["warnings"] if history else [],
    }
