# Karax (vendored)

[Karax](https://github.com/karaxnim/karax) 1.5.0, MIT (see LICENSE), the Nim
virtual-DOM framework the web editor and the simulator page are written in.
Only the `karax/` modules are here (not its `tools/`). Builds pass
`--path:web/vendor/karax`.

One local change, in `karax/vdom.nim`: `toTag` and `toEventName` are built
at run time (`let`) instead of as constants. Nim 2.4's JS backend miscompiles
those constant `cstring` arrays, so every element came out as `<slot>` or
`<template>`.
