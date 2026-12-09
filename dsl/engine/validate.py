#!/usr/bin/env python3
"""Minimal JSON-Schema validator for the iCap'n DSL.

Covers exactly the keywords used by dsl/schema.json (draft 2020-12 subset):
type, const, enum, properties, required, additionalProperties, patternProperties,
items, oneOf, anyOf, $ref (to #/$defs/*), minimum, maximum, minItems, maxItems.

This is a PROOF tool (task 1), not a general-purpose validator. Run:
    python3 -I validate.py <schema.json> <instance.json> [more.json ...]
Exit code 0 = all valid.
"""
import json, sys, re

class V:
    def __init__(self, schema):
        self.root = schema
        self.errors = []

    def deref(self, node):
        if isinstance(node, dict) and "$ref" in node:
            ref = node["$ref"]
            assert ref.startswith("#/"), ref
            cur = self.root
            for part in ref[2:].split("/"):
                cur = cur[part]
            return cur
        return node

    def type_ok(self, t, val):
        if t == "object":  return isinstance(val, dict)
        if t == "array":   return isinstance(val, list)
        if t == "string":  return isinstance(val, str)
        if t == "integer": return isinstance(val, int) and not isinstance(val, bool)
        if t == "number":  return isinstance(val, (int, float)) and not isinstance(val, bool)
        if t == "boolean": return isinstance(val, bool)
        if t == "null":    return val is None
        return True

    def check(self, schema, val, path):
        schema = self.deref(schema)
        if not isinstance(schema, dict):
            return
        # type
        if "type" in schema:
            t = schema["type"]
            types = t if isinstance(t, list) else [t]
            if not any(self.type_ok(x, val) for x in types):
                self.errors.append(f"{path}: expected type {t}, got {type(val).__name__}")
                return
        if "const" in schema and val != schema["const"]:
            self.errors.append(f"{path}: expected const {schema['const']!r}, got {val!r}")
        if "enum" in schema and val not in schema["enum"]:
            self.errors.append(f"{path}: {val!r} not in enum {schema['enum']}")
        if "minimum" in schema and isinstance(val, (int, float)) and val < schema["minimum"]:
            self.errors.append(f"{path}: {val} < minimum {schema['minimum']}")
        if "maximum" in schema and isinstance(val, (int, float)) and val > schema["maximum"]:
            self.errors.append(f"{path}: {val} > maximum {schema['maximum']}")
        if "minItems" in schema and isinstance(val, list) and len(val) < schema["minItems"]:
            self.errors.append(f"{path}: {len(val)} items < minItems {schema['minItems']}")
        if "maxItems" in schema and isinstance(val, list) and len(val) > schema["maxItems"]:
            self.errors.append(f"{path}: {len(val)} items > maxItems {schema['maxItems']}")

        # object keywords
        if isinstance(val, dict):
            props = schema.get("properties", {})
            for r in schema.get("required", []):
                if r not in val:
                    self.errors.append(f"{path}: missing required key '{r}'")
            patterns = schema.get("patternProperties", {})
            addl = schema.get("additionalProperties", True)
            for k, v in val.items():
                sub = f"{path}.{k}"
                if k in props:
                    self.check(props[k], v, sub)
                    continue
                matched = False
                for pat, psch in patterns.items():
                    if re.search(pat, k):
                        self.check(psch, v, sub); matched = True; break
                if matched:
                    continue
                if addl is False:
                    self.errors.append(f"{path}: additional property '{k}' not allowed")
                elif isinstance(addl, dict):
                    self.check(addl, v, sub)

        # array keywords
        if isinstance(val, list) and "items" in schema:
            for i, item in enumerate(val):
                self.check(schema["items"], item, f"{path}[{i}]")

        # combinators
        if "oneOf" in schema:
            matches = []
            for idx, sub in enumerate(schema["oneOf"]):
                sv = V(self.root)
                sv.check(sub, val, path)
                if not sv.errors:
                    matches.append(idx)
            if len(matches) != 1:
                self.errors.append(f"{path}: matched {len(matches)} of oneOf (need exactly 1)")
        if "anyOf" in schema:
            ok = False
            for sub in schema["anyOf"]:
                sv = V(self.root)
                sv.check(sub, val, path)
                if not sv.errors:
                    ok = True; break
            if not ok:
                self.errors.append(f"{path}: matched none of anyOf")

def main():
    schema = json.load(open(sys.argv[1]))
    rc = 0
    for inst_path in sys.argv[2:]:
        inst = json.load(open(inst_path))
        v = V(schema)
        v.check(schema, inst, "$")
        if v.errors:
            rc = 1
            print(f"INVALID  {inst_path}")
            for e in v.errors:
                print("   -", e)
        else:
            print(f"valid    {inst_path}")
    sys.exit(rc)

if __name__ == "__main__":
    main()
