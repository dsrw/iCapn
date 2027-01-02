## The naming convention (CLAUDE.md, "Code style"), checked over our Nim
## sources (not vendored code): types PascalCase; constants and our enum
## values SCREAMING_SNAKE_CASE; everything else snake_case, including the
## names we call in other people's code. Also the editor's ⓘ texts and hints
## (CLAUDE.md, "Writing for users"): not too long, and without the shorthand
## patterns that rule names. Included by test_all.nim.
##
## Declarations are read with Nim's own parser (`parse_stmt`, at compile
## time); every identifier in the code (not strings or comments) is checked
## for camelCase, which catches calls into other code too (`buildHtml`).

import std/[unittest, macros, os, strutils, sequtils]

const STYLE_ROOT = current_source_path().parent_dir.parent_dir

const STYLE_DIRS = ["src", "sim", "tests", "tools", "web", "dsl", "probe"]

const STYLE_ALLOWED = [
  # name, why it's spelled the way it is
  ("NimMain", "Nim's own entry point (C symbol), imported by name"),
  ("SLOT_LEN", "a template standing in for dfu/layout's constant SLOT_LEN on the ESP32"),
  ("JNull", "json_min's JKind mirrors std/json's JsonNodeKind, so code runs on either"),
  ("JBool", "json_min's JKind mirrors std/json's JsonNodeKind"),
  ("JInt", "json_min's JKind mirrors std/json's JsonNodeKind"),
  ("JString", "json_min's JKind mirrors std/json's JsonNodeKind"),
  ("JArray", "json_min's JKind mirrors std/json's JsonNodeKind"),
  ("JObject", "json_min's JKind mirrors std/json's JsonNodeKind"),
  ("ffDecimal", "std/strutils' FloatFormatMode: another's enum value keeps its spelling"),
  ("srcDir", "a nimble package file's key"),
]

proc style_files(): seq[string] =
  ## Our Nim sources, relative to the repo root (vendored code and build
  ## output left out).
  for d in STYLE_DIRS:
    for f in walk_dir_rec(STYLE_ROOT / d, relative = true):
      let p = d / f
      if "vendor" in p.split('/') or "node_modules" in p.split('/') or
          "nimcache" in p: continue
      if p.ends_with(".nim") or p.ends_with(".nims") or p.ends_with(".nimble"):
        result.add p
  for f in walk_dir(STYLE_ROOT, relative = true):
    if f.path.ends_with(".nims") or f.path.ends_with(".nimble"): result.add f.path

proc is_screaming(s: string): bool =
  s.len > 0 and s[0] in {'A' .. 'Z'} and s.all_chars_in_set({'A' .. 'Z', '0' .. '9', '_'})

proc is_pascal(s: string): bool =
  s.len > 0 and s[0] in {'A' .. 'Z'} and s.all_chars_in_set(Letters + Digits)

proc is_snake(s: string): bool =
  s.len > 0 and s[0] in {'a' .. 'z', '_'} and s.all_chars_in_set({'a' .. 'z', '0' .. '9', '_'})

proc is_camel(s: string): bool =
  ## Starts lowercase and has a capital after: `buildHtml`, `ws2812_T1`.
  s.len > 0 and s[0] in {'a' .. 'z'} and s.any_it(it in {'A' .. 'Z'})

proc allowed(name: string): bool =
  if name.starts_with("nnk"): return true   # std/macros' NimNodeKind values keep their spelling
  for (n, _) in STYLE_ALLOWED:
    if n == name: return true

# --- declarations, from the parsed code (at compile time) -----------------

proc decl_name(n: NimNode): string =
  case n.kind
  of nnkIdent, nnkSym: n.str_val
  of nnkPostfix: decl_name(n[1])
  of nnkPragmaExpr: decl_name(n[0])
  else: ""   # `$`, `[]=` and the like (accent-quoted): operators

proc pragma_has(n: NimNode, names: open_array[string]): bool =
  ## Whether a declaration's name (`x {.importc.}`) carries one of these pragmas.
  var n = n
  if n.kind == nnkPostfix: n = n[1]
  if n.kind != nnkPragmaExpr: return false
  for p in n[1]:
    let k = if p.kind in {nnkExprColonExpr, nnkCall} and p.len > 0: p[0] else: p
    if k.kind == nnkIdent and k.str_val in names: return true

type StyleCheck = object
  file: string
  bad: seq[string]

proc flag(c: var StyleCheck, n: NimNode, what, name: string) =
  if allowed(name): return
  c.bad.add c.file & "(" & $n.line_info_obj.line & "): " & what & " " & name

proc check_value(c: var StyleCheck, n: NimNode, what: string) =
  ## A proc, variable, parameter or field: snake_case.
  let name = decl_name(n)
  if name.len == 0 or is_snake(name): return
  if what == "parameter" and name.len == 1 and name[0] in {'A' .. 'Z'}: return   # `T: typedesc`
  if what in ["let", "var"] and is_screaming(name) and pragma_has(n, ["importc"]):
    return   # a C constant, by its C name
  c.flag(n, what, name)

proc check_identdefs(c: var StyleCheck, n: NimNode, what: string) =
  if n.kind in {nnkIdentDefs, nnkVarTuple}:
    for i in 0 ..< n.len - 2: c.check_value(n[i], what)

proc walk(c: var StyleCheck, n: NimNode)

proc walk_fields(c: var StyleCheck, n: NimNode) =
  case n.kind
  of nnkIdentDefs:
    for i in 0 ..< n.len - 2: c.check_value(n[i], "field")
  of nnkRecList, nnkRecWhen, nnkElifBranch, nnkElse, nnkOfBranch, nnkRecCase:
    for k in n: c.walk_fields(k)
  else: discard

proc walk_type(c: var StyleCheck, name: string, body: NimNode) =
  case body.kind
  of nnkEnumTy:
    for v in body:
      let f = if v.kind == nnkEnumFieldDef: v[0] else: v
      let vn = decl_name(f)
      if vn.len > 0 and not is_screaming(vn): c.flag(f, "enum value", vn)
  of nnkObjectTy:
    c.walk_fields(body[2])
  of nnkRefTy, nnkPtrTy, nnkDistinctTy:
    if body.len > 0: c.walk_type(name, body[0])
  of nnkTupleTy:
    for d in body: c.walk_fields(d)
  else: c.walk(body)

proc walk_params(c: var StyleCheck, params: NimNode) =
  if params.kind != nnkFormalParams: return
  for i in 1 ..< params.len: c.check_identdefs(params[i], "parameter")

proc walk(c: var StyleCheck, n: NimNode) =
  case n.kind
  of nnkConstSection:
    for d in n:
      if d.kind == nnkConstDef:
        let name = decl_name(d[0])
        if name.len > 0 and not is_screaming(name): c.flag(d[0], "constant", name)
        c.walk(d[^1])
  of nnkVarSection, nnkLetSection:
    let what = if n.kind == nnkVarSection: "var" else: "let"
    for d in n:
      c.check_identdefs(d, what)
      if d.len > 0: c.walk(d[^1])
  of nnkTypeSection:
    for d in n:
      if d.kind != nnkTypeDef: continue
      let name = decl_name(d[0])
      if name.len > 0 and not is_pascal(name): c.flag(d[0], "type", name)
      c.walk_type(name, d[2])
  of RoutineNodes - {nnkLambda, nnkDo}:
    c.check_value(n[0], "routine")
    c.walk_params(n[3])
    c.walk(n[^1])
  of nnkLambda, nnkDo:
    c.walk_params(n[3])
    c.walk(n[^1])
  of nnkForStmt:
    for i in 0 ..< n.len - 2:
      if n[i].kind == nnkVarTuple:
        for v in n[i]: c.check_value(v, "for variable")
      else: c.check_value(n[i], "for variable")
    c.walk(n[^1])
  of nnkProcTy:
    if n.len > 0: c.walk_params(n[0])
  else:
    for k in n: c.walk(k)

proc declaration_problems(): seq[string] =
  for f in style_files():
    var c = StyleCheck(file: f)
    c.walk(parse_stmt(static_read(STYLE_ROOT / f), f))
    result.add c.bad

const DECLARATION_PROBLEMS = declaration_problems()

# --- every identifier in the code (at run time) -----------------------------

proc code_idents(s: string): seq[(int, string)] =
  ## The identifiers in Nim source, with their lines: strings, characters and
  ## comments skipped; an interpolated string's names are left out too.
  var i = 0
  var line = 1
  template at(k: int): char = (if i + k < s.len: s[i + k] else: '\0')
  while i < s.len:
    let ch = s[i]
    if ch == '\n':
      inc line; inc i
    elif ch == '#':
      if at(1) == '[' or (at(1) == '#' and at(2) == '['):
        var depth = 0
        while i < s.len:
          if s[i] == '#' and at(1) == '[': inc depth; i += 2
          elif s[i] == ']' and at(1) == '#':
            dec depth; i += 2
            if depth == 0: break
          else:
            if s[i] == '\n': inc line
            inc i
      else:
        while i < s.len and s[i] != '\n': inc i
    elif ch == '"':
      if at(1) == '"' and at(2) == '"':
        i += 3
        while i < s.len and not (s[i] == '"' and at(1) == '"' and at(2) == '"'):
          if s[i] == '\n': inc line
          inc i
        i += 3
        while i < s.len and s[i] == '"': inc i
      else:
        let raw = i > 0 and s[i - 1] in IdentChars
        inc i
        while i < s.len and s[i] != '"' and s[i] != '\n':
          if s[i] == '\\' and not raw: inc i
          inc i
        inc i
    elif ch == '\'' :
      if at(1) == '\\':                  # '\n', '\'', '\x41'
        var j = i + 3
        while j < s.len and s[j] != '\'' and j < i + 6: inc j
        i = j + 1
      elif at(2) == '\'': i += 3
      else: inc i
    elif ch in Digits:
      while i < s.len and s[i] in IdentChars + {'\''}: inc i
    elif ch in IdentStartChars:
      var j = i
      while j < s.len and s[j] in IdentChars: inc j
      result.add (line, s[i ..< j])
      i = j
    else: inc i

# --- the editor's words for users (CLAUDE.md, "Writing for users") ----------

const
  USER_TEXT_DIR = "web/editor/app"
  INFO_MAX_WORDS = 90   ## an ⓘ's bubble: options each a paragraph or two
  HINT_MAX_WORDS = 45   ## a hint under a field: a sentence or three
  USER_TEXT_PATTERNS = [
    # what, why it's flagged
    (";", "a semicolon joining two thoughts: make it two sentences"),
    ("that one's", "a pronoun chain: name the thing"),
    ("this one's", "a pronoun chain: name the thing"),
    ("lit as it is", "a coined phrase: \"its LED matches\""),
    ("Ticked,", "a sentence with no subject: \"Tick a device to …\""),
    ("Held,", "a sentence with no subject: \"A hold …\""),
    ("Held (", "a sentence with no subject: \"Hold the switch for …\""),
    ("Pressed,", "a sentence with no subject: \"Pressing it …\""),
  ]

proc text_words(n: NimNode): int =
  ## The most words a text can come to: its literals counted, a branch (if, case) its longest, anything
  ## computed (a name) as two.
  case n.kind
  of nnkStrLit, nnkTripleStrLit, nnkRStrLit: n.str_val.split_whitespace.len
  of nnkInfix:
    if n[0].kind == nnkIdent and n[0].str_val == "&": text_words(n[1]) + text_words(n[2]) else: 2
  of nnkPar, nnkStmtListExpr, nnkStmtList: (if n.len > 0: text_words(n[^1]) else: 0)
  of nnkIfExpr, nnkIfStmt, nnkCaseStmt, nnkElifExpr, nnkElifBranch, nnkElseExpr, nnkElse, nnkOfBranch:
    var m = 0
    for k in n:
      if k.kind in {nnkElifExpr, nnkElifBranch, nnkElseExpr, nnkElse, nnkOfBranch, nnkStmtList}: m = max(m, text_words(k))
      elif n.kind in {nnkElifExpr, nnkElifBranch, nnkElseExpr, nnkElse, nnkOfBranch} and k == n[^1]: m = max(m, text_words(k))
    m
  else: 2

proc text_literals(n: NimNode, into: var seq[string]) =
  if n.kind in {nnkStrLit, nnkTripleStrLit, nnkRStrLit}: into.add n.str_val
  else:
    for k in n: text_literals(k, into)

type UserTextCheck = object
  file: string
  bad: seq[string]

proc check_text(c: var UserTextCheck, n: NimNode, what: string, max_words: int) =
  let at = c.file & "(" & $n.line_info_obj.line & "): " & what
  let words = text_words(n)
  if words > max_words: c.bad.add at & ": " & $words & " words, more than " & $max_words
  var lits: seq[string]
  text_literals(n, lits)
  for l in lits:
    for (pat, why) in USER_TEXT_PATTERNS:
      if pat in l: c.bad.add at & ": \"" & pat & "\", " & why

proc walk_text(c: var UserTextCheck, n: NimNode) =
  ## `info(…)` and `hint(…)` calls (a hint's second argument is its ⓘ), and constants named *_WORDS.
  if n.kind in {nnkCall, nnkCommand} and n.len >= 2 and n[0].kind == nnkIdent:
    case n[0].str_val
    of "info": c.check_text(n[1], "ⓘ", INFO_MAX_WORDS)
    of "hint":
      c.check_text(n[1], "hint", HINT_MAX_WORDS)
      if n.len >= 3: c.check_text(n[2], "ⓘ", INFO_MAX_WORDS)
    else: discard
  if n.kind == nnkConstDef:
    let name = decl_name(n[0])
    if name.ends_with("_WORDS") or name.ends_with("_NOTE"): c.check_text(n[^1], name, INFO_MAX_WORDS)
  for k in n: c.walk_text(k)

proc user_text_problems(): seq[string] =
  for f in style_files():
    if not f.starts_with(USER_TEXT_DIR) or not f.ends_with(".nim"): continue
    var c = UserTextCheck(file: f)
    c.walk_text(parse_stmt(static_read(STYLE_ROOT / f), f))
    result.add c.bad

const USER_TEXT_PROBLEMS = user_text_problems()

suite "naming":
  test "declarations: types PascalCase, constants and enum values SCREAMING_SNAKE_CASE, the rest snake_case":
    for p in DECLARATION_PROBLEMS: checkpoint p
    check DECLARATION_PROBLEMS.len == 0

  test "no camelCase in the code, ours or what we call":
    var bad: seq[string]
    for f in style_files():
      for (line, name) in code_idents(read_file(STYLE_ROOT / f)):
        if is_camel(name) and not allowed(name): bad.add f & "(" & $line & "): " & name
    for p in bad: checkpoint p
    check bad.len == 0

suite "words for users":
  test "the editor's ⓘ texts and hints: short, and none of the shorthand (CLAUDE.md, \"Writing for users\")":
    for p in USER_TEXT_PROBLEMS: checkpoint p
    check USER_TEXT_PROBLEMS.len == 0
