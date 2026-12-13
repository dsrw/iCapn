#!/usr/bin/env python3
"""Serve the repo over HTTP for the editor and the simulator, telling browsers
not to cache, so a rebuild shows on a plain reload.

    python3 tools/serve.py [port]        # default 8767, on all interfaces

Then open http://localhost:<port>/web/editor/app/ or /sim/web/. From another
machine, put it behind HTTPS (`tailscale serve --bg <port>`): Safari runs
the page without its JIT over plain HTTP to a remote address, and the
simulator crawls.
"""

import http.server
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


class NoCacheHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8767
    server = http.server.ThreadingHTTPServer(("0.0.0.0", port), NoCacheHandler)
    print(f"serving {ROOT} at http://localhost:{port}/ (no cache)")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
