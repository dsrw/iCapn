// Loads the Nim emulator's wasm module (build.sh -> nemu.wasm). Browser-safe:
// give it the module's bytes (or a compiled WebAssembly.Module).
//
// The module is built for WASI but needs nothing from it: Nim's runtime only
// links stdio for its fatal-error path. The stubs below satisfy the imports.

export async function loadNemu(bytesOrModule) {
  let memory = null;
  const wasi = {
    fd_write: (fd, iovs, n, nwritten) => {
      // write what Nim prints (fatal errors) to the console
      const dv = new DataView(memory.buffer);
      let s = '', total = 0;
      for (let i = 0; i < n; i++) {
        const p = dv.getUint32(iovs + i * 8, true), len = dv.getUint32(iovs + i * 8 + 4, true);
        s += new TextDecoder().decode(new Uint8Array(memory.buffer, p, len));
        total += len;
      }
      dv.setUint32(nwritten, total, true);
      (fd === 2 ? console.error : console.log)(s);
      return 0;
    },
    fd_close: () => 0,
    fd_seek: () => 0,
    clock_time_get: () => 0,
    proc_exit: (code) => { throw new Error('nemu: exit ' + code); },
  };
  const inst = bytesOrModule instanceof WebAssembly.Module
    ? await WebAssembly.instantiate(bytesOrModule, { wasi_snapshot_preview1: wasi })
    : (await WebAssembly.instantiate(bytesOrModule, { wasi_snapshot_preview1: wasi })).instance;
  const x = inst.exports;
  memory = x.memory;
  x._initialize();
  x.nemu_init();
  return x;
}
