# Runs the AgenticOS API on one dual-stack socket. Uvicorn given --host :: with a single
# worker listens on IPv6 only, so Railway's IPv4 healthcheck is refused; a socket made here
# with IPV6_V6ONLY off takes both, for one worker or several.
import os
import socket

import uvicorn
from uvicorn.supervisors import Multiprocess

port = int(os.environ.get("PORT") or 8000)
try:
    workers = max(1, int(os.environ.get("UVICORN_WORKERS") or 1))
except ValueError:
    print(f"[railway] UVICORN_WORKERS '{os.environ['UVICORN_WORKERS']}' is not a number, using 1", flush=True)
    workers = 1

sock = socket.socket(socket.AF_INET6, socket.SOCK_STREAM)
sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
sock.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
sock.bind(("::", port))
sock.set_inheritable(True)

config = uvicorn.Config(
    "app.main:app",
    workers=workers,
    timeout_worker_healthcheck=60,
    ws="websockets-sansio",
    # Railway's edge is the only way in, and it sets X-Forwarded-Proto: links the API
    # builds then say https.
    proxy_headers=True,
    forwarded_allow_ips="*",
)
server = uvicorn.Server(config)
print(f"[railway] API listening on :{port} (IPv4 and IPv6), {workers} worker(s)", flush=True)
if workers > 1:
    Multiprocess(config, target=server.run, sockets=[sock]).run()
else:
    server.run(sockets=[sock])
