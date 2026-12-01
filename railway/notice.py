# Shown instead of the API when it can't start (plan too small, a variable missing): the
# deploy stays up and says what to fix, where a crash loop would only show a failed deploy.
# Every path answers 200, the healthcheck's included.
import html
import os
import signal
import socket
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TITLE = os.environ.get("NOTICE_TITLE") or "AgenticOS can't start"
TEXT = os.environ.get("NOTICE_TEXT") or "Check the service variables and redeploy."
PAGE = (
    '<!doctype html><html lang="en"><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width,initial-scale=1">'
    f"<title>{html.escape(TITLE)}</title><style>body{{font:16px/1.5 system-ui,sans-serif;"
    "max-width:40rem;margin:15vh auto;padding:0 1.5rem;color:#1c1c1c}h1{font-size:1.4rem}</style>"
    f"</head><body><h1>{html.escape(TITLE)}</h1><p>{html.escape(TEXT)}</p>"
    "<p>The same message is in this service's deploy logs.</p></body></html>"
).encode()


class Handler(BaseHTTPRequestHandler):
    def _send(self, body: bool) -> None:
        self.send_response(200)
        self.send_header("content-type", "text/html; charset=utf-8")
        self.send_header("cache-control", "no-store")
        self.send_header("content-length", str(len(PAGE)))
        self.end_headers()
        if body:
            self.wfile.write(PAGE)

    def do_GET(self) -> None:
        self._send(True)

    def do_HEAD(self) -> None:
        self._send(False)

    def log_message(self, *args) -> None:
        pass


class DualStack(ThreadingHTTPServer):
    # Railway's healthcheck arrives over IPv4 and the private network over IPv6.
    address_family = socket.AF_INET6

    def server_bind(self) -> None:
        self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        super().server_bind()

    def handle_error(self, request, client_address) -> None:
        # Probes that hang up mid-request would print a traceback each time.
        pass


signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
port = int(os.environ.get("PORT") or 8000)
print(f"[railway] notice page up on :{port}: {TEXT}", flush=True)
DualStack(("::", port), Handler).serve_forever()
