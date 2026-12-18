#!/usr/bin/env python3
"""Convert iCap'n's gear records (db/gear/*.json, db/SCHEMA.md) into the proposed OpenMIDI format.

    python3 tools/gear_to_proposal.py [out_dir]     (default db/proposal/converted)

Writes <out_dir>/<brand>/<id>.yaml, one per record, and prints what didn't map cleanly.
It proves the format holds our data; the files aren't shaped for upstream (no mapping.json
entries, our ids as file names). Check them with db/proposal/tools/validate.py.

A record's gear (dsl/SCHEMA-V1.md) maps so: toggles to cc entries of kind toggle, knobs to
kind range, lists on a CC to kind choice, lists by program change to programs.named, actions
to kind trigger (or momentary, with a release), pads to notes. Roles are guessed from names
(tap, tuner, the looper's buttons, blocks...), so they want a person's look.
"""

from __future__ import annotations

import collections
import json
import re
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
GEAR_DIR = ROOT / "db" / "gear"

DEVICE_TYPE = {
    "modeller": "guitar_processor", "pedal": "effect", "controller": "midi_controller",
    "synth": "synth", "other": "others", "amp": "amp", "looper": "looper", "plugin": "plugin", "app": "app",
}
KIND_CONFIDENCE = {"official": "high", "capture": "high", "mirror": "medium", "community": "medium",
                   "forum": "low", "inferred": "low"}
PRESET_LISTS = {"preset", "patch", "rig", "memory", "channel"}
BLOCK_WORDS = re.compile(
    r"\b(amp|cab|drive|dist\w*|od|fuzz|comp\w*|delay|dly|reverb|rvb|chorus|flang\w*|phaser|trem\w*|wah|"
    r"eq|gate|noise|ns|n-s|nr|pitch|mod\w*|fx ?\d*|efx|rev|dst|overdrive|boost\w*|pre|send|loop block|looper block|stomp ?[a-z0-9]?|"
    r"ir|vol|filter|octave|harmon\w*|whammy|rotary|vibe|synth|"
    r"slot ?[a-z0-9]+|block ?[a-z0-9]+|effect ?[a-z0-9]+|[a-z]{1,4} ?\d)\b")

gaps: dict[str, list[str]] = collections.defaultdict(list)


def gap(kind: str, where: str) -> None:
    gaps[kind].append(where)


def slug(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", "", text.lower()) or "unknown"


def guess_role(name: str, part: str) -> dict:
    """A role (and slot) from a part's name: only where the name says it plainly."""
    n = name.lower()
    looper = "loop" in n or part.startswith("loop") or n in ("record", "overdub", "play once", "undo")
    number = re.search(r"(\d+)\s*$", n)
    track = re.match(r"track (\d+) (start|play|stop|undo|clear)$", n)
    if track:
        role = {"start": "looper_play", "play": "looper_play"}.get(track.group(2), f"looper_{track.group(2)}")
        return {"role": role, "slot": f"track {track.group(1)}"}
    if re.search(r"\btap\b", n):
        return {"role": "tap_tempo"}
    if "tuner" in n:
        return {"role": "tuner"}
    if looper:
        if n in ("looper", "looper x") or re.fullmatch(r"looper (on|on/off|block)", n):
            return {"role": "block_toggle", "slot": n}
        if re.search(r"\b(volume|level)\b", n):
            return {"role": "volume", "slot": name}
        if re.search(r"\bonce\b|one shot", n):
            return {"role": "looper_once"}
        # A switch doing two things ("record / overdub") gets the role of the first it names.
        found = []
        for word, role in (("half", "looper_half_speed"), ("speed", "looper_half_speed"), ("delete", "looper_clear"),
                           ("reverse", "looper_reverse"), ("once", "looper_once"), ("overdub", "looper_overdub"),
                           ("dub", "looper_overdub"), ("record", "looper_record"), ("rec", "looper_record"),
                           ("redo", "looper_redo"), ("undo", "looper_undo"), ("clear", "looper_clear"),
                           ("erase", "looper_clear"), ("stop", "looper_stop"), ("play", "looper_play"),
                           ("start", "looper_play")):
            match = re.search(rf"\b{word}\b", n)
            if match:
                found.append((match.start(), role))
        if found:
            return {"role": min(found)[1]}
    if re.search(r"\b(next|prev\w*)\s+(snapshot|scene)", n) or re.search(r"\b(snapshot|scene)\s*(up|down|\+|-)", n):
        return {"role": "scene_up" if re.search(r"next|up|\+", n) else "scene_down"}
    if (re.search(r"\b(next|prev\w*)\s+(preset|patch|rig|program)", n)
            or re.fullmatch(r"(preset|patch)\s*(up|down|\+|-|back|forward)", n)):
        return {"role": "preset_up" if re.search(r"next|up|\+|forward", n) else "preset_down"}
    if re.fullmatch(r"bank\s*(up|\+|forward)|next bank", n):
        return {"role": "bank_up"}
    if re.fullmatch(r"bank\s*(down|-|back)|prev(ious)? bank", n):
        return {"role": "bank_down"}
    if re.fullmatch(r"(block|effect|stomp)\s*\d+", n):
        return {"role": "block_toggle", "slot": n}
    if re.fullmatch(r"(ctrl|fs)\s*[a-z0-9]+( slot)?|footswitch\s*[a-z0-9]+|effect button [iv]+", n):
        return {"role": "footswitch", "slot": name}
    if re.fullmatch(r"(quick (para|knob)|external|ext)\s*\d+|(top|middle|bottom) knob", n):
        return {"role": "parameter", "slot": n}
    if re.search(r"\b(freeze|infinity|infinite|hold)\b", n):
        return {"role": "freeze"}
    if re.fullmatch(r"drum (play|start/stop)|rhythm (play|start/stop)", n):
        return {"role": "drum_play"}
    if re.search(r"\bview\b|\bmenu\b|^home$", n):
        return {"role": "view"}
    if n == "gain":
        return {"role": "gain"}
    if re.fullmatch(r"page (left|right|next|prev\w*|up|down|\+|-)", n):
        return {"role": "page_next" if re.search(r"right|next|\+", n) else "page_prev"}
    if re.search(r"\b(exp|expression|pedal)\s*\d*\b", n) and "toe" not in n:
        return {"role": "expression", **({"slot": int(number.group(1))} if number else {})}
    if re.fullmatch(r"(fs|footswitch|switch)\s*\d+|fs\d+|exp toe switch", n):
        return {"role": "footswitch", "slot": name}
    if re.fullmatch(r"knob\s*\d+|param\w*\s*\d+", n):
        return {"role": "parameter", "slot": int(number.group(1))}
    if re.search(r"\b(volume|level)\b", n):
        return {"role": "volume", "slot": name}
    if re.search(r"\bwah\b", n) and "on" not in n:
        return {"role": "wah"}
    if re.search(r"\bmix\b", n):
        return {"role": "mix"}
    if n in ("bypass", "on", "engage", "on/off", "power", "preset on"):
        return {"role": "bypass"}
    return {}


def label(name: str) -> dict:
    return {"label": name} if len(name) <= 8 else {}


def fact(part: dict) -> dict:
    return {k: part[k] for k in ("source", "confidence") if k in part}


def cc_entry(name: str, cc: int, low: int, high: int, kind_type: str, description: str, **fields) -> dict:
    entry = {"name": name, "value": cc, "description": description, "type": kind_type, "min": low, "max": high}
    entry.update(fields)
    return entry


def convert(record: dict) -> tuple[str, dict]:
    rid = record["id"]
    gear = record.get("gear") or {}
    om = record.get("openmidi") or {}
    brand = om.get("brand") or slug(record.get("maker", ""))

    doc: dict = {"brand": record.get("maker", ""), "device_name": record.get("model", "")}
    if record.get("kind"):
        doc["device_type"] = DEVICE_TYPE.get(record["kind"], "others")
    doc["midi_channel"] = {"instructions": ""}
    doc["pc"] = {"description": ""}
    doc["instructions"] = record.get("notes", "")
    cc: list[dict] = []
    notes: list[dict] = []
    named: list[dict] = []

    for toggle in gear.get("toggles", []):
        name = toggle.get("name", toggle["id"])
        role = guess_role(name, toggle["id"])
        if not role and BLOCK_WORDS.search(name.lower()):
            role = {"role": "block_toggle", "slot": name.lower()}
        if not role:
            gap("toggle with no role guessed (left without one)", f"{rid}: {name}")
        if "cc" not in toggle:
            gap("toggle without a CC (steps only): not a control", f"{rid}: {name}")
            continue
        on, off = toggle.get("on", 127), toggle.get("off", 0)
        cc.append(cc_entry(name, toggle["cc"], 0, 127, "group", f"{off} off, {on} on.",
                           **label(name), **role, kind="toggle", off_value=off, on_value=on, **fact(toggle)))

    for knob in gear.get("knobs", []):
        name = knob.get("name", knob["id"])
        low, high = knob.get("min", 0), knob.get("max", 127)
        extra = {"channel": knob["channel"]} if "channel" in knob else {}
        cc.append(cc_entry(name, knob["cc"], low, high, "variable", "", **label(name), **guess_role(name, knob["id"]),
                           kind="range", **extra, **fact(knob)))

    for lst in gear.get("lists", []):
        name = lst.get("name", lst["id"])
        send = lst.get("send")
        options = lst.get("options", [])
        list_role = ({"role": "scene_select"} if re.search(r"scene|snapshot", f"{lst['id']} {name}".lower())
                     else {"role": "setlist_select"} if "setlist" in lst["id"]
                     else {"role": "bank_select"} if lst["id"] == "bank" else {})
        if send == "pc":
            role = {"role": "preset_select"} if lst["id"] in PRESET_LISTS else list_role
            if not role:
                gap("program-change list with no role guessed", f"{rid}: {name}")
            for option in options:
                named.append({"pc": option["value"], "name": option["name"], **label(option["name"]), **role,
                              **fact(option)})
            gap("presets: only the record's trimmed list (programs.named); the numbering is in prose", f"{rid}: {name}")
        elif isinstance(send, dict) and "cc" in send:
            values = [o["value"] for o in options]
            choices = []
            for index, option in enumerate(options):
                choice = {"value": option["value"], "name": option["name"], **label(option["name"]), **fact(option)}
                if list_role.get("role") == "scene_select":
                    choice["slot"] = index + 1
                choices.append(choice)
            cc.append(cc_entry(name, send["cc"], min(values), max(values), "group", "", **label(name), **list_role,
                               kind="choice", choices=choices, **fact(lst)))
        else:
            # Each option sends messages of its own: one entry per option, nothing tying them together.
            gap("list whose options are each on their own CC: no way to say they're one exclusive list",
                f"{rid}: {name}")
            for index, option in enumerate(options):
                messages = option.get("send") or []
                if len(messages) != 1 or "cc" not in messages[0]:
                    gap("list option sending several messages", f"{rid}: {name} / {option['name']}")
                    continue
                message = messages[0]
                role = dict(list_role)
                if role.get("role") == "scene_select":
                    role["slot"] = index + 1
                cc.append(cc_entry(f"{name}: {option['name']}", message["cc"], message["value"], message["value"],
                                   "fixed", "", **label(option["name"]), **role, kind="trigger",
                                   send=message["value"], **fact({**lst, **option})))

    for action in gear.get("actions", []):
        name = action.get("name", action["id"])
        sends, release = action.get("send", []), action.get("release")
        role = guess_role(name, action["id"])
        if len(sends) != 1:
            gap("action sending several messages: no sequence in the format", f"{rid}: {name}")
            continue
        message = sends[0]
        if "pc" in message:
            named.append({"pc": message["pc"], "name": name, **label(name), **role, **fact(action)})
            continue
        if release:
            if len(release) != 1 or release[0].get("cc") != message["cc"]:
                gap("action releasing on another message than it pressed", f"{rid}: {name}")
                continue
            cc.append(cc_entry(name, message["cc"], 0, 127, "fixed", "", **label(name), **role, kind="momentary",
                               press=message["value"], release=release[0]["value"], **fact(action)))
        else:
            cc.append(cc_entry(name, message["cc"], 0, 127, "fixed", "", **label(name), **role, kind="trigger",
                               send=message["value"], **fact(action)))

    for pad in gear.get("pads", []):
        name = pad.get("name", pad["id"])
        notes.append({"name": name, "number": pad["note"], "min": 0, "max": 127, **label(name),
                      "kind": "momentary", "press": 127, "release": 0, **fact(pad)})
        gap("pad: note on to press, note off to release (note off isn't a velocity); its colour feedback "
            "(Akai's protocol) has no protocol file yet", f"{rid}: {name}")

    doc["cc"] = cc
    if notes:
        doc["notes"] = notes
    if not cc:
        gap("no cc entries (OpenMIDI's own validator wants one)", rid)

    # The new fields.
    if record.get("covers"):
        doc["firmware"] = record["covers"]
        gap("covers is prose (firmware plus the settings it assumes): firmware wants a version range", rid)
    if om.get("model"):
        doc["covers"] = [om["model"], *om.get("also", [])]
    if "channel" in gear:
        doc["channel"] = {"default": gear["channel"]}
    if gear.get("name") and gear["name"] != record.get("model"):
        gap("the gear's own short name (gear.name) has no field", f"{rid}: {gear['name']}")
    if named:
        doc["programs"] = {"first_pc": min(n["pc"] for n in named), "named": named}
    if record.get("notes"):
        gap("notes (what it sends back, set-up, what's trimmed) stay prose in instructions; sends and quirks "
            "would need a person to split them out", rid)

    first = record.get("source")
    sources = sorted(record.get("sources", []), key=lambda s: s.get("id") != first)
    doc["sources"] = []
    for source in sources:
        entry = {"id": source["id"], "kind": source["kind"], "title": source.get("ref", source["id"])}
        if source.get("url"):
            entry["url"] = source["url"]
        if source.get("confidence") and source["confidence"] != KIND_CONFIDENCE.get(source["kind"]):
            entry["confidence"] = source["confidence"]
        if source.get("note"):
            entry["note"] = source["note"]
        doc["sources"].append(entry)
    if first and sources and sources[0].get("id") != first:
        gap("the record's default source isn't one of its sources", rid)
    doc["generated"] = {"by": "agent", "reviewed": False,
                        "note": "converted from iCap'n's db/gear record by tools/gear_to_proposal.py"}
    return f"{brand}/{rid}.yaml", doc


class Dumper(yaml.SafeDumper):
    pass


def str_presenter(dumper, data):
    style = "|" if "\n" in data else None
    return dumper.represent_scalar("tag:yaml.org,2002:str", data, style=style)


Dumper.add_representer(str, str_presenter)


def main(argv: list[str]) -> int:
    out_dir = Path(argv[1]) if len(argv) > 1 else ROOT / "db" / "proposal" / "converted"
    records = sorted(GEAR_DIR.glob("*.json"))
    for path in records:
        record = json.loads(path.read_text())
        rel, doc = convert(record)
        target = out_dir / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        header = f"# Converted from db/gear/{path.name} (iCap'n) by tools/gear_to_proposal.py: not for upstream as is.\n"
        target.write_text(header + yaml.dump(doc, Dumper=Dumper, sort_keys=False, allow_unicode=True, width=100))
    print(f"{len(records)} records converted into {out_dir}")
    print("\nWhat didn't map cleanly:")
    for kind, wheres in sorted(gaps.items(), key=lambda kv: -len(kv[1])):
        shown = ", ".join(wheres[:6]) + (f", ... ({len(wheres)} in all)" if len(wheres) > 6 else "")
        print(f"- {kind}: {shown}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
