#!/usr/bin/env python3
"""
make_grammar.py -- compile dsl/schema.json -> GBNF via llama.cpp's
json_schema_to_grammar.py (vendored at vendor/).

This DE-RISKS the "is the schema grammar-compilable?" question for the iCap'n
on-device authoring path (research/ondevice-model.md 2a).

PIPELINE-PROOF ONLY. The shipped on-device decode path is Apple Foundation
Models (@Generable) or llama.cpp/MLX GBNF on real hardware; this script just
proves the *canonical schema* reduces to a grammar with the stock converter.

Usage:
    python make_grammar.py            # writes schema.gbnf next to this file
    python make_grammar.py --check    # also round-trips the examples (needs gbnf.py)
"""
import json
import pathlib
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
SCHEMA = HERE.parent / "schema.json"
PATCHED_SCHEMA = HERE / "schema.patched.json"
CONVERTER = HERE / "vendor" / "json_schema_to_grammar.py"
OUT = HERE / "schema.gbnf"
PATCHED_OUT = HERE / "schema.patched.gbnf"

ROUNDTRIP_FILES = (
    "engine/trees/demo-pedal.json",
    "evals/eval-solo-boost.json",
    "evals/eval-radio-channels.json",
    "evals/eval-looper.json",
)


def generate(schema_path) -> str:
    # Run the vendored converter in isolated mode (-I): it is third-party code,
    # keep it from importing anything from the cwd.
    proc = subprocess.run(
        [sys.executable, "-I", str(CONVERTER), str(schema_path)],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        sys.stderr.write(proc.stderr)
        raise SystemExit(f"converter failed (exit {proc.returncode})")
    return proc.stdout


def main(argv):
    # 1. canonical schema -> GBNF (the "does the shared schema compile?" artifact)
    grammar = generate(SCHEMA)
    OUT.write_text(grammar)
    nrules = sum(1 for ln in grammar.splitlines() if "::=" in ln)
    print(f"[canonical] {SCHEMA.name} -> {OUT.name}  "
          f"({nrules} rules) -- converter exit 0, schema IS GBNF-compilable")

    # 2. round-trippable patched copy -> GBNF
    import patch_schema
    patch_schema.main()
    pgrammar = generate(PATCHED_SCHEMA)
    PATCHED_OUT.write_text(pgrammar)
    print(f"[patched]   {PATCHED_SCHEMA.name} -> {PATCHED_OUT.name}")

    if "--check" in argv:
        import gbnf  # local
        g = gbnf.Grammar.from_text(pgrammar)
        psch = gbnf.load_schema(PATCHED_SCHEMA)
        print("round-trip (canonicalized tree accepted by patched grammar):")
        for name in ROUNDTRIP_FILES:
            tree = json.loads((HERE.parent / name).read_text())
            ok, why = gbnf.accepts_tree(g, tree, psch)
            print(f"  {'OK  ' if ok else 'FAIL'} {name}" + ("" if ok else f"  ({why})"))


if __name__ == "__main__":
    main(sys.argv[1:])
