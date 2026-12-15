#!/usr/bin/env python3
"""
gbnf.py -- a small, faithful recognizer for the GBNF subset that llama.cpp's
json_schema_to_grammar.py emits, plus a schema-driven JSON canonicalizer, used
to ROUND-TRIP iCap'n trees against the generated grammar (research/ondevice-
model.md 2a: "compile schema->GBNF and round-trip one example early").

Why a canonicalizer is needed (and is itself a finding):
  The generated grammar fixes object key ORDER (required keys first in schema
  order, then optional keys in schema order) and -- because the converter
  ignores `patternProperties` -- forbids the `^_` free-form comment keys that
  the canonical schema otherwise allows. So a hand-written tree is accepted by
  the grammar only after (1) reordering keys to grammar order and (2) dropping
  `_`-prefixed comment keys. Under real constrained decoding the model emits in
  grammar order by construction; this canonicalizer is the host-side equivalent
  that lets us verify existing trees. (schema.md 6 anticipates this "normalize
  to a fully-tagged form" step.)

NOT a production grammar engine -- a spike recognizer for the proof. The shipped
decode path is Apple @Generable / llama.cpp's own C++ grammar engine on device.

Recognition is packrat-style (memoized set-of-reachable-end-positions), so
ambiguity in the grammar (e.g. nullable `space`) stays polynomial.
"""
from __future__ import annotations

import json
import pathlib
import re
import sys
from collections import OrderedDict

HERE = pathlib.Path(__file__).resolve().parent
DEFAULT_SCHEMA = HERE.parent / "schema.json"


# --------------------------------------------------------------------------
# GBNF AST
# --------------------------------------------------------------------------
class Node:
    __slots__ = ()


class Lit(Node):
    __slots__ = ("s",)

    def __init__(self, s):
        self.s = s


class Klass(Node):
    __slots__ = ("negated", "ranges")

    def __init__(self, negated, ranges):
        self.negated = negated
        self.ranges = ranges  # list of (lo, hi) codepoint pairs

    def contains(self, ch):
        o = ord(ch)
        inside = any(lo <= o <= hi for lo, hi in self.ranges)
        return inside != self.negated


class Ref(Node):
    __slots__ = ("name",)

    def __init__(self, name):
        self.name = name


class Seq(Node):
    __slots__ = ("items",)

    def __init__(self, items):
        self.items = items


class Alt(Node):
    __slots__ = ("opts",)

    def __init__(self, opts):
        self.opts = opts


class Rep(Node):
    __slots__ = ("e", "lo", "hi")

    def __init__(self, e, lo, hi):
        self.e = e
        self.lo = lo
        self.hi = hi  # None = unbounded


# --------------------------------------------------------------------------
# GBNF parser (one rule body -> Node)
# --------------------------------------------------------------------------
class _P:
    def __init__(self, text):
        self.t = text
        self.i = 0
        self.n = len(text)

    def ws(self):
        while self.i < self.n and self.t[self.i] in " \t":
            self.i += 1

    def peek(self):
        return self.t[self.i] if self.i < self.n else ""

    def parse_body(self):
        node = self.parse_alt()
        self.ws()
        if self.i != self.n:
            raise ValueError(f"trailing input at {self.i!r}: {self.t[self.i:]!r}")
        return node

    def parse_alt(self):
        opts = [self.parse_seq()]
        self.ws()
        while self.peek() == "|":
            self.i += 1
            opts.append(self.parse_seq())
            self.ws()
        return opts[0] if len(opts) == 1 else Alt(opts)

    def parse_seq(self):
        items = []
        while True:
            self.ws()
            c = self.peek()
            if c == "" or c == "|" or c == ")":
                break
            items.append(self.parse_postfix())
        if not items:
            return Lit("")  # empty alternative (e.g. nullable `space`)
        return items[0] if len(items) == 1 else Seq(items)

    def parse_postfix(self):
        e = self.parse_atom()
        while True:
            c = self.peek()
            if c == "?":
                self.i += 1
                e = Rep(e, 0, 1)
            elif c == "*":
                self.i += 1
                e = Rep(e, 0, None)
            elif c == "+":
                self.i += 1
                e = Rep(e, 1, None)
            elif c == "{":
                e = self._parse_brace(e)
            else:
                break
        return e

    def _parse_brace(self, e):
        assert self.t[self.i] == "{"
        j = self.t.index("}", self.i)
        spec = self.t[self.i + 1:j]
        self.i = j + 1
        if "," in spec:
            lo_s, hi_s = spec.split(",", 1)
            lo = int(lo_s) if lo_s.strip() else 0
            hi = int(hi_s) if hi_s.strip() else None
        else:
            lo = hi = int(spec)
        return Rep(e, lo, hi)

    def parse_atom(self):
        c = self.peek()
        if c == "(":
            self.i += 1
            node = self.parse_alt()
            self.ws()
            if self.peek() != ")":
                raise ValueError("missing )")
            self.i += 1
            return node
        if c == '"':
            return self._parse_string()
        if c == "[":
            return self._parse_class()
        # rule reference
        m = re.match(r"[A-Za-z0-9_-]+", self.t[self.i:])
        if not m:
            raise ValueError(f"cannot parse atom at {self.t[self.i:]!r}")
        self.i += m.end()
        return Ref(m.group(0))

    def _read_escaped_char(self):
        # self.t[self.i] == '\\'
        self.i += 1
        c = self.t[self.i]
        self.i += 1
        simple = {"n": "\n", "t": "\t", "r": "\r", "b": "\b", "f": "\f",
                  '"': '"', "\\": "\\", "]": "]", "[": "[", "-": "-", "/": "/"}
        if c in simple:
            return simple[c]
        if c == "x":
            hx = self.t[self.i:self.i + 2]
            self.i += 2
            return chr(int(hx, 16))
        if c == "u":
            hx = self.t[self.i:self.i + 4]
            self.i += 4
            return chr(int(hx, 16))
        return c

    def _parse_string(self):
        assert self.t[self.i] == '"'
        self.i += 1
        out = []
        while True:
            c = self.t[self.i]
            if c == '"':
                self.i += 1
                break
            if c == "\\":
                out.append(self._read_escaped_char())
            else:
                out.append(c)
                self.i += 1
        return Lit("".join(out))

    def _parse_class(self):
        assert self.t[self.i] == "["
        self.i += 1
        negated = False
        if self.peek() == "^":
            negated = True
            self.i += 1
        chars = []
        while self.peek() != "]":
            if self.peek() == "\\":
                chars.append(self._read_escaped_char())
            else:
                chars.append(self.t[self.i])
                self.i += 1
        self.i += 1  # consume ]
        # fold into ranges, honoring a-z style spans
        ranges = []
        k = 0
        while k < len(chars):
            if k + 2 < len(chars) + 1 and k + 1 < len(chars) and chars[k + 1] == "-" and k + 2 < len(chars):
                lo = ord(chars[k])
                hi = ord(chars[k + 2])
                ranges.append((lo, hi))
                k += 3
            else:
                o = ord(chars[k])
                ranges.append((o, o))
                k += 1
        return Klass(negated, ranges)


# --------------------------------------------------------------------------
# Grammar + matcher
# --------------------------------------------------------------------------
class Grammar:
    def __init__(self, rules):
        self.rules = rules  # name -> Node

    @classmethod
    def from_text(cls, text):
        rules = {}
        # join continuation: each rule is one `name ::= body` line in this converter
        for line in text.splitlines():
            line = line.rstrip()
            if not line or "::=" not in line:
                continue
            name, body = line.split("::=", 1)
            rules[name.strip()] = _P(body.strip()).parse_body()
        return cls(rules)

    def accepts(self, s, start="root"):
        memo = {}

        def match(node, pos):
            key = (id(node), pos)
            hit = memo.get(key)
            if hit is not None:
                return hit
            memo[key] = frozenset()  # guard against ref cycles at same pos
            res = self._match(node, pos, s, match)
            res = frozenset(res)
            memo[key] = res
            return res

        ends = match(self.rules[start], 0)
        return len(s) in ends

    def _match(self, node, pos, s, match):
        if isinstance(node, Lit):
            if s.startswith(node.s, pos):
                return {pos + len(node.s)}
            return set()
        if isinstance(node, Klass):
            if pos < len(s) and node.contains(s[pos]):
                return {pos + 1}
            return set()
        if isinstance(node, Ref):
            target = self.rules.get(node.name)
            if target is None:
                raise KeyError(f"undefined rule {node.name!r}")
            return set(match(target, pos))
        if isinstance(node, Seq):
            cur = {pos}
            for item in node.items:
                nxt = set()
                for p in cur:
                    nxt |= match(item, p)
                if not nxt:
                    return set()
                cur = nxt
            return cur
        if isinstance(node, Alt):
            out = set()
            for opt in node.opts:
                out |= match(opt, pos)
            return out
        if isinstance(node, Rep):
            out = set()
            if node.lo == 0:
                out.add(pos)
            frontier = {pos}
            seen = {pos}
            k = 0
            cap = node.hi if node.hi is not None else (len(s) - pos + 1)
            while frontier and k < cap:
                nxt = set()
                for p in frontier:
                    for q in match(node.e, p):
                        if q != p:  # ignore nullable self-loops for unbounded progress
                            nxt.add(q)
                k += 1
                if k >= node.lo:
                    out |= nxt
                frontier = nxt - seen
                seen |= nxt
            return out
        raise TypeError(type(node))


# --------------------------------------------------------------------------
# Schema-driven canonicalizer (reorder keys to grammar order, drop `_` keys)
# --------------------------------------------------------------------------
class Canonicalizer:
    def __init__(self, schema):
        self.schema = schema
        self.defs = schema.get("$defs", {})

    def _resolve(self, sch):
        while isinstance(sch, dict) and "$ref" in sch:
            name = sch["$ref"].split("/")[-1]
            sch = self.defs[name]
        return sch

    def matches(self, v, sch):
        sch = self._resolve(sch)
        if not isinstance(sch, dict):
            return True
        if "const" in sch:
            return v == sch["const"]
        if "enum" in sch:
            return v in sch["enum"]
        for key in ("oneOf", "anyOf"):
            if key in sch:
                return any(self.matches(v, b) for b in sch[key])
        t = sch.get("type")
        if isinstance(t, list):
            base = {k: val for k, val in sch.items()
                    if k not in ("type", "oneOf", "anyOf")}
            return any(self.matches(v, {**base, "type": tt}) for tt in t)
        if t == "object" or (t is None and ("properties" in sch or "additionalProperties" in sch)):
            if not isinstance(v, dict):
                return False
            props = sch.get("properties", {})
            required = sch.get("required", [])
            if not all(r in v for r in required):
                return False
            if sch.get("additionalProperties") is False:
                allowed = set(props)
                for k in v:
                    if k.startswith("_"):
                        continue
                    if k not in allowed:
                        return False
            # discriminators: any const-typed prop must agree
            for pk, ps in props.items():
                ps = self._resolve(ps)
                if pk in v and isinstance(ps, dict) and "const" in ps and v[pk] != ps["const"]:
                    return False
            return True
        if t == "array":
            return isinstance(v, list)
        if t == "integer":
            return isinstance(v, int) and not isinstance(v, bool)
        if t == "number":
            return isinstance(v, (int, float)) and not isinstance(v, bool)
        if t == "string":
            return isinstance(v, str)
        if t == "boolean":
            return isinstance(v, bool)
        if t == "null":
            return v is None
        return True

    def canon(self, v, sch):
        sch = self._resolve(sch)
        if isinstance(sch, dict):
            for key in ("oneOf", "anyOf"):
                if key in sch:
                    for branch in sch[key]:
                        if self.matches(v, branch):
                            return self.canon(v, branch)
                    # no branch matched -> leave as-is (validator will flag)
                    return v
            t = sch.get("type")
            if isinstance(t, list):
                return v
            if (t == "object" or (t is None and "properties" in sch)) and isinstance(v, dict):
                props = sch.get("properties", {})
                required = [k for k in props if k in sch.get("required", [])]
                optional = [k for k in props if k not in sch.get("required", [])]
                out = OrderedDict()
                for k in required + optional:
                    if k in v:
                        out[k] = self.canon(v[k], props[k])
                # free additionalProperties entries (maps like bindings/scenes)
                ap = sch.get("additionalProperties")
                extra = [k for k in v if k not in props and not k.startswith("_")]
                for k in extra:
                    out[k] = self.canon(v[k], ap) if isinstance(ap, dict) else v[k]
                return out
            if (t == "object" or "additionalProperties" in sch) and isinstance(v, dict):
                ap = sch.get("additionalProperties")
                out = OrderedDict()
                for k in v:
                    if k.startswith("_"):
                        continue
                    out[k] = self.canon(v[k], ap) if isinstance(ap, dict) else v[k]
                return out
            if t == "array" and isinstance(v, list) and "items" in sch:
                return [self.canon(x, sch["items"]) for x in v]
        return v

    def canonical_json(self, tree):
        c = self.canon(tree, self.schema)
        return json.dumps(c, separators=(",", ":"))


# --------------------------------------------------------------------------
# convenience
# --------------------------------------------------------------------------
def load_schema(path=DEFAULT_SCHEMA):
    return json.loads(pathlib.Path(path).read_text())


def accepts_tree(grammar, tree, schema=None):
    """Canonicalize `tree` to grammar order, then test grammar acceptance.
    Returns (ok, detail)."""
    schema = schema or load_schema()
    canon = Canonicalizer(schema).canonical_json(tree)
    ok = grammar.accepts(canon)
    return ok, ("" if ok else f"grammar rejected canonical form ({len(canon)} bytes)")


if __name__ == "__main__":
    # Default to the round-trippable patched grammar/schema (see patch_schema.py).
    gpath = HERE / "schema.patched.gbnf"
    spath = HERE / "schema.patched.json"
    g = Grammar.from_text(gpath.read_text())
    schema = load_schema(spath)
    args = sys.argv[1:] or ["../engine/trees/demo-pedal.json"]
    for a in args:
        tree = json.loads((HERE / a if not a.startswith("/") else pathlib.Path(a)).read_text())
        ok, why = accepts_tree(g, tree, schema)
        print(f"{a}: {'ACCEPT' if ok else 'REJECT'} {why}")
