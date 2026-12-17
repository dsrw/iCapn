#!/usr/bin/env python3
"""Serve the repo over HTTP for the editor and the simulator.

    python3 tools/serve.py [port]        # default 8767, on all interfaces

Then open http://localhost:<port>/web/editor/app/ or /sim/web/. From another
machine, put it behind HTTPS (`tailscale serve --bg <port>`): Safari runs
the page without its JIT over plain HTTP to a remote address, and the
simulator crawls.

A rebuild still shows on a plain reload: every file goes with
`Cache-Control: no-cache` and an ETag (its size and modification time), so the
browser asks each time and gets a 304 with no body when nothing changed. Text
and wasm go gzipped to browsers that take it (the editor's app.js is about
3.3 MB, 0.44 MB gzipped; the host engine 1.06 MB, 0.37 MB); each file is
compressed once per change. The firmware's parts (sim/web/assets/*.gz) are
gzipped already and go as they are.
"""

import gzip
import http.server
import io
import os
import sys
import threading

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

COMPRESSIBLE = {".js", ".mjs", ".css", ".html", ".json", ".wasm", ".svg", ".txt", ".md", ".map"}
MIN_GZIP = 1024              # smaller files go as they are
_gz_cache = {}               # path -> (etag, gzipped bytes)
_gz_lock = threading.Lock()


def gzipped(path, etag):
    with _gz_lock:
        hit = _gz_cache.get(path)
        if hit and hit[0] == etag:
            return hit[1]
    with open(path, "rb") as f:
        data = gzip.compress(f.read(), compresslevel=6)
    with _gz_lock:
        _gz_cache[path] = (etag, data)
    return data


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    def send_head(self):
        path = self.translate_path(self.path)
        if not os.path.isfile(path):
            return super().send_head()   # directories (index.html, listings), 404s
        st = os.stat(path)
        etag = '"%x-%x"' % (st.st_size, st.st_mtime_ns)
        if etag in [t.strip() for t in self.headers.get("If-None-Match", "").split(",")]:
            self.send_response(304)
            self.send_header("ETag", etag)
            self.end_headers()
            return None
        ext = os.path.splitext(path)[1].lower()
        gz = (ext in COMPRESSIBLE and st.st_size >= MIN_GZIP and
              "gzip" in self.headers.get("Accept-Encoding", ""))
        if gz:
            body = gzipped(path, etag)
        else:
            with open(path, "rb") as f:
                body = f.read()
        self.send_response(200)
        self.send_header("Content-Type", self.guess_type(path))
        self.send_header("Content-Length", str(len(body)))
        self.send_header("ETag", etag)
        self.send_header("Vary", "Accept-Encoding")
        if gz:
            self.send_header("Content-Encoding", "gzip")
        self.end_headers()
        return io.BytesIO(body)

    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8767
    server = http.server.ThreadingHTTPServer(("0.0.0.0", port), Handler)
    print(f"serving {ROOT} at http://localhost:{port}/ (gzip; revalidated, not cached blind)")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
