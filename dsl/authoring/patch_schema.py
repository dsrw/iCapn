#!/usr/bin/env python3
"""
patch_schema.py -- produce a GBNF-round-trippable COPY of the canonical
dsl/schema.json WITHOUT editing the shared canonical file.

The canonical schema COMPILES to GBNF fine (make_grammar.py, exit 0). These
patches only close the small set of places where the *generated grammar* is
narrower than the schema's intent, so that valid hand-written trees round-trip.
Each patch is documented in SCHEMA-GBNF-NOTES.md and is the proposed minimal
re-encoding for the canonical schema.

Writes: schema.patched.json  (next to this file)
"""
import copy
import json
import pathlib

HERE = pathlib.Path(__file__).resolve().parent
SRC = HERE.parent / "schema.json"
OUT = HERE / "schema.patched.json"

# Each patch: (jsonpointer-ish path list, new subschema, rationale)
PATCHES = [
    (
        ["$defs", "stateDecl", "properties", "default"],
        {"type": ["boolean", "integer", "string"]},
        "Empty schema `{}` (match-anything) compiles to the converter's `object` "
        "primitive, so the grammar only accepts a JSON object for a state default; "
        "real defaults are bool/int/string (e.g. false, 64, \"champ\"). Re-encode "
        "as an explicit scalar union so the grammar accepts them.",
    ),
]


def apply_patch(schema, path, value):
    node = schema
    for key in path[:-1]:
        node = node[key]
    node[path[-1]] = value


def main():
    schema = json.loads(SRC.read_text())
    patched = copy.deepcopy(schema)
    for path, value, _why in PATCHES:
        apply_patch(patched, path, value)
    OUT.write_text(json.dumps(patched, indent=2))
    print(f"wrote {OUT} ({len(PATCHES)} patch(es))")


if __name__ == "__main__":
    main()
