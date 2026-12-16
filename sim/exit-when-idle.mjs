// How the node tools end: with `code`, once nothing is left to run.
//
// Not process.exit(): called while V8 is compiling on a background thread
// (Sparkplug or Maglev, plentiful after a run of the emulator), it can hang for
// good (node 24). process.exit() shuts the platform's worker threads down and
// waits for them without tearing the heap down first; a compile that is waiting
// for a garbage collection (CollectionBarrier::AwaitCollectionBackground) waits
// for the main thread, which is now waiting for it. The tool prints its last
// line and sits there at 0% CPU. Leaving the event loop instead tears the
// isolate down first, which wakes such a thread.
//
// So a tool sets the exit code and lets node finish. If something still keeps
// the loop alive (a timer, a server, a child: a leak), it says what after
// `graceMs` and exits anyway, rather than hang silently.
export function exitWhenIdle(code, graceMs = 5000) {
  process.exitCode = code;
  setTimeout(() => {
    console.log('FAIL still running after the end:', process.getActiveResourcesInfo().join(', '));
    process.exit(code || 1);
  }, graceMs).unref();
}
