## A tiny `Result[T, E]` for MCU-friendly error handling.
##
## The SPEC (§11) asks for `results`-style error handling and "avoid exceptions
## on the hot path". We ship a minimal local version rather than pull in the
## `results` nimble package, so the firmware has zero external Nim deps and
## compiles identically on host and on the Pico.

type
  Result*[T, E] = object
    ## Either an `ok` value of type `T` or an `err` value of type `E`.
    case is_ok*: bool
    of true:
      value*: T
    of false:
      error*: E

proc ok*[T, E](_: typedesc[Result[T, E]], value: T): Result[T, E] =
  Result[T, E](is_ok: true, value: value)

proc err*[T, E](_: typedesc[Result[T, E]], error: E): Result[T, E] =
  Result[T, E](is_ok: false, error: error)

template is_err*[T, E](self: Result[T, E]): bool =
  not self.is_ok

proc get*[T, E](self: Result[T, E]): T =
  ## Unwrap the value; asserts on an error result. Use only where an error is a
  ## genuine bug, never on the hot path.
  assert self.is_ok, "called get on an error Result"
  self.value

proc value_or*[T, E](self: Result[T, E], fallback: T): T =
  if self.is_ok: self.value else: fallback
