// The editor tests' web server and Chrome, each on a port the system picks.
//
// Not a port picked at random from a range: another server or Chrome may hold
// it (one left running by another checkout's test, say). The server then
// fails to bind, but the port still answers, so the test drives that other
// checkout's editor (an older one: no click setting, clicks that select); or
// it finds another Chrome's page. Port 0 can't collide. The server runs in
// this process (as tools/serve.py would: the files of `root`, no caching), so
// it can't outlive the test either.
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { readFile, readFileSync, rmSync, openSync, closeSync } from 'node:fs';
import { join, normalize, extname, resolve } from 'node:path';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const TYPES = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.css': 'text/css',
  '.json': 'application/json', '.wasm': 'application/wasm', '.svg': 'image/svg+xml', '.png': 'image/png',
};

// The files under `root` over HTTP on 127.0.0.1: { port, stop }.
export function server(root) {
  root = resolve(root);
  const srv = createServer((req, res) => {
    let path = decodeURIComponent(new URL(req.url, 'http://x').pathname);
    if (path.endsWith('/')) path += 'index.html';
    const file = join(root, normalize(path));
    if (!file.startsWith(root)) { res.writeHead(403).end(); return; }
    readFile(file, (err, data) => {
      if (err) { res.writeHead(404).end(); return; }
      res.writeHead(200, { 'Content-Type': TYPES[extname(file)] ?? 'application/octet-stream', 'Cache-Control': 'no-store' });
      res.end(data);
    });
  });
  return new Promise((resolve, reject) => {
    srv.on('error', reject);
    srv.listen(0, '127.0.0.1', () => resolve({
      port: srv.address().port,
      stop: () => { srv.close(); srv.closeAllConnections(); },
    }));
  });
}

// Chrome, headless, with its own `profile` (deleted when Chrome exits); the WebSocket of its one page.
// `extra`: more of Chrome's flags. A cold machine (a CI runner, several Chromes starting at once) can
// take a while: up to 30 s a try, and a Chrome that exits or never answers is started again (3 tries),
// its last words said if it fails.
export async function chrome(path, profile, extra = []) {
  let said = '';
  for (let attempt = 1; attempt <= 3; attempt++) {
    // (Its stderr to a file, not a pipe: a pipe kept open would keep node from exiting when idle.)
    const log = `${profile}.log`;
    const fd = openSync(log, 'w');
    const proc = spawn(path, ['--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`,
      '--no-first-run', '--no-default-browser-check', ...extra, 'about:blank'], { stdio: ['ignore', 'ignore', fd] });
    closeSync(fd);
    let exited = false;
    // The profile goes with Chrome: ~170 MB each, and the tests run often.
    // Its helpers can still be writing as it exits (ENOTEMPTY): retry, and never fail a test over it.
    proc.on('exit', () => {
      exited = true;
      try { rmSync(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 100 }); } catch {}
      try { rmSync(log, { force: true }); } catch {}
    });
    for (let i = 0; i < 300 && !exited; i++) {
      await sleep(100);
      let port;
      try { port = Number(readFileSync(join(profile, 'DevToolsActivePort'), 'utf8').split('\n')[0]); } catch { continue; }
      try {
        const page = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === 'page');
        if (!page) continue;
        const ws = new WebSocket(page.webSocketDebuggerUrl);
        await new Promise((r, j) => { ws.addEventListener('open', r); ws.addEventListener('error', j); });
        return { proc, ws };
      } catch {}
    }
    try { said = readFileSync(log, 'utf8').slice(-2000); } catch {}
    proc.kill();
    await new Promise((r) => (exited ? r() : proc.once('exit', r)));
    console.log(`  (Chrome didn't start, try ${attempt} of 3${exited ? ', it exited' : ''})`);
  }
  throw new Error('Chrome did not start' + (said ? ': ' + said.trim().split('\n').slice(-5).join(' | ') : ''));
}
