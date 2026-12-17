## A small, dependency-free JSON reader/writer for config persistence.
##
## The SPEC (§3a, §11) wants enu-style `to_json_hook`/`from_json_hook`
## serialization but explicitly *not* enu's desktop `jsony`/`chroma` stack. This
## module is a compact recursive-descent parser plus a string builder that only
## needs to handle what iCap'n emits: objects, arrays, strings, integers,
## booleans and null. It allocates a small tree (`JVal`) on parse; serialization
## streams straight into a `string`, so writes never build a tree.
##
## It is deliberately lenient on read (unknown keys are simply kept in the tree
## and ignored by the model loaders, preserving forward-compat per §3a) and
## strict-enough on the subset we produce.

import std/strutils
import ./results

type
  JKind* = enum
    JNull, JBool, JInt, JString, JArray, JObject

  JVal* = ref object
    case kind*: JKind
    of JNull: discard
    of JBool: bval*: bool
    of JInt: ival*: int
    of JString: sval*: string
    of JArray: items*: seq[JVal]
    of JObject: fields*: seq[(string, JVal)]

  JsonError* = object
    msg*: string
    pos*: int

  ParseResult* = Result[JVal, JsonError]

# --- constructors ----------------------------------------------------------

proc jnull*(): JVal = JVal(kind: JNull)
proc jbool*(b: bool): JVal = JVal(kind: JBool, bval: b)
proc jint*(i: int): JVal = JVal(kind: JInt, ival: i)
proc jstr*(s: string): JVal = JVal(kind: JString, sval: s)
proc jarr*(): JVal = JVal(kind: JArray)
proc jobj*(): JVal = JVal(kind: JObject)

proc add*(self: JVal, v: JVal) =
  assert self.kind == JArray
  self.items.add v

proc `[]=`*(self: JVal, key: string, v: JVal) =
  assert self.kind == JObject
  for i in 0 ..< self.fields.len:
    if self.fields[i][0] == key:
      self.fields[i][1] = v
      return
  self.fields.add (key, v)

# --- accessors (safe; never raise) -----------------------------------------

proc get*(self: JVal, key: string): JVal =
  ## Field by name, or `nil` if absent / not an object.
  if self == nil or self.kind != JObject: return nil
  for (k, v) in self.fields:
    if k == key: return v
  nil

proc get_str*(self: JVal, key, fallback: string): string =
  let v = self.get(key)
  if v != nil and v.kind == JString: v.sval else: fallback

proc get_int*(self: JVal, key: string, fallback: int): int =
  let v = self.get(key)
  if v != nil and v.kind == JInt: v.ival else: fallback

proc get_bool*(self: JVal, key: string, fallback: bool): bool =
  let v = self.get(key)
  if v != nil and v.kind == JBool: v.bval else: fallback

# --- serialization (streaming into a string) -------------------------------

proc escape_into(s: string, dst: var string) =
  dst.add '"'
  for c in s:
    case c
    of '"': dst.add "\\\""
    of '\\': dst.add "\\\\"
    of '\n': dst.add "\\n"
    of '\r': dst.add "\\r"
    of '\t': dst.add "\\t"
    else: dst.add c
  dst.add '"'

proc to_string_into(self: JVal, dst: var string) =
  if self == nil:
    dst.add "null"; return
  case self.kind
  of JNull: dst.add "null"
  of JBool: dst.add (if self.bval: "true" else: "false")
  of JInt: dst.add $self.ival
  of JString: escape_into(self.sval, dst)
  of JArray:
    dst.add '['
    for i, it in self.items:
      if i > 0: dst.add ','
      to_string_into(it, dst)
    dst.add ']'
  of JObject:
    dst.add '{'
    for i, (k, v) in self.fields:
      if i > 0: dst.add ','
      escape_into(k, dst)
      dst.add ':'
      to_string_into(v, dst)
    dst.add '}'

proc to_json_string*(self: JVal): string =
  ## Compact JSON (no whitespace) — FAT-friendly and small.
  to_string_into(self, result)

# --- parsing ---------------------------------------------------------------

type Parser = object
  ## Where the parse is. The text is passed alongside (an `openArray`), not
  ## kept here: holding it would copy it, and a config section can be most of
  ## the heap's headroom.
  i: int

proc slice(s: open_array[char], a, b: int): string =
  ## `s[a .. b]` as a string (short: a number, a \u escape).
  result = new_string(b - a + 1)
  for k in a .. b: result[k - a] = s[k]

proc has(s: open_array[char], word: string, at: int): bool =
  if at + word.len > s.len: return false
  for k, ch in word:
    if s[at + k] != ch: return false
  true

proc fail(p: Parser, msg: string): ParseResult =
  ParseResult.err(JsonError(msg: msg, pos: p.i))

proc skip_ws(p: var Parser, s: open_array[char]) =
  while p.i < s.len and s[p.i] in {' ', '\t', '\n', '\r'}:
    inc p.i

proc parse_value(p: var Parser, s: open_array[char]): ParseResult

proc parse_string_raw(p: var Parser, s: open_array[char]): Result[string, JsonError] =
  type R = Result[string, JsonError]
  inc p.i # opening quote
  var acc = ""
  while p.i < s.len:
    let c = s[p.i]
    if c == '"':
      inc p.i
      return R.ok(acc)
    elif c == '\\':
      inc p.i
      if p.i >= s.len: break
      case s[p.i]
      of '"': acc.add '"'
      of '\\': acc.add '\\'
      of '/': acc.add '/'
      of 'n': acc.add '\n'
      of 'r': acc.add '\r'
      of 't': acc.add '\t'
      of 'b': acc.add '\b'
      of 'f': acc.add '\f'
      of 'u':
        # Keep it simple: accept \uXXXX, emit as-is for the BMP ASCII range.
        if p.i + 4 < s.len:
          let code = parse_hex_int(s.slice(p.i + 1, p.i + 4))
          if code < 128: acc.add chr(code)
          p.i += 4
      else: acc.add s[p.i]
      inc p.i
    else:
      acc.add c
      inc p.i
  R.err(JsonError(msg: "unterminated string", pos: p.i))

proc parse_object(p: var Parser, s: open_array[char]): ParseResult =
  inc p.i # '{'
  let o = jobj()
  p.skip_ws(s)
  if p.i < s.len and s[p.i] == '}':
    inc p.i
    return ParseResult.ok(o)
  while true:
    p.skip_ws(s)
    if p.i >= s.len or s[p.i] != '"':
      return p.fail("expected object key")
    let key = p.parse_string_raw(s)
    if key.is_err: return ParseResult.err(key.error)
    p.skip_ws(s)
    if p.i >= s.len or s[p.i] != ':':
      return p.fail("expected ':'")
    inc p.i
    let val = p.parse_value(s)
    if val.is_err: return val
    o[key.value] = val.value
    p.skip_ws(s)
    if p.i >= s.len: return p.fail("unterminated object")
    if s[p.i] == ',': inc p.i; continue
    if s[p.i] == '}': inc p.i; break
    return p.fail("expected ',' or '}'")
  ParseResult.ok(o)

proc parse_array(p: var Parser, s: open_array[char]): ParseResult =
  inc p.i # '['
  let a = jarr()
  p.skip_ws(s)
  if p.i < s.len and s[p.i] == ']':
    inc p.i
    return ParseResult.ok(a)
  while true:
    let v = p.parse_value(s)
    if v.is_err: return v
    a.add v.value
    p.skip_ws(s)
    if p.i >= s.len: return p.fail("unterminated array")
    if s[p.i] == ',': inc p.i; continue
    if s[p.i] == ']': inc p.i; break
    return p.fail("expected ',' or ']'")
  ParseResult.ok(a)

proc parse_value(p: var Parser, s: open_array[char]): ParseResult =
  p.skip_ws(s)
  if p.i >= s.len: return p.fail("unexpected end of input")
  let c = s[p.i]
  case c
  of '{': return p.parse_object(s)
  of '[': return p.parse_array(s)
  of '"':
    let str = p.parse_string_raw(s)
    if str.is_err: return ParseResult.err(str.error)
    return ParseResult.ok(jstr(str.value))
  of 't':
    if s.has("true", p.i): p.i += 4; return ParseResult.ok(jbool(true))
    return p.fail("invalid literal")
  of 'f':
    if s.has("false", p.i): p.i += 5; return ParseResult.ok(jbool(false))
    return p.fail("invalid literal")
  of 'n':
    if s.has("null", p.i): p.i += 4; return ParseResult.ok(jnull())
    return p.fail("invalid literal")
  else:
    if c == '-' or c in {'0'..'9'}:
      let start = p.i
      if c == '-': inc p.i
      while p.i < s.len and s[p.i] in {'0'..'9'}: inc p.i
      var is_float = false
      if p.i < s.len and s[p.i] == '.':
        is_float = true
        inc p.i
        while p.i < s.len and s[p.i] in {'0'..'9'}: inc p.i
      if p.i < s.len and s[p.i] in {'e', 'E'}:
        is_float = true
        inc p.i
        if p.i < s.len and s[p.i] in {'+', '-'}: inc p.i
        while p.i < s.len and s[p.i] in {'0'..'9'}: inc p.i
      let tok = s.slice(start, p.i - 1)
      if is_float:
        # We only model integers in config; truncate a float defensively.
        return ParseResult.ok(jint(int(parse_float(tok))))
      return ParseResult.ok(jint(parse_int(tok)))
    return p.fail("unexpected character")

proc parse_json*(s: open_array[char]): ParseResult =
  ## Parse a complete JSON document. Trailing whitespace is allowed.
  var p = Parser(i: 0)
  let v = p.parse_value(s)
  if v.is_err: return v
  p.skip_ws(s)
  if p.i != s.len:
    return p.fail("trailing content after document")
  v
