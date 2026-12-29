# SPDX-License-Identifier: MIT
"""Opt-in Zero-Cloud LAN Beam (LocalSend-compatible discovery + instant Wi-Fi QR HTTP send/receive) for File Shelf."""

from __future__ import annotations

import asyncio
import html
import json
import mimetypes
import re
import secrets
import socket
import struct
import time
import urllib.parse
from pathlib import Path
from typing import Any, Callable

from reypanel.core.qr import encode_qr_matrix
from reypanel.core.xdg import get_user_dirs

LOCALSEND_MULTICAST_GROUP = "224.0.0.167"
LOCALSEND_MULTICAST_PORT = 53317
MAX_UPLOAD_BYTES = 256 * 1024 * 1024  # 256 MB safety cap per upload


def detect_lan_ip() -> str:
    """Detect local Wi-Fi/Ethernet IPv4 address without sending any network packets."""
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("10.255.255.255", 1))
        ip = s.getsockname()[0]
        s.close()
        if ip and not ip.startswith("127."):
            return ip
    except OSError:
        pass
    return "127.0.0.1"


def sanitize_filename(raw: str) -> str:
    name = Path(raw or "file").name
    name = re.sub(r"[^\w.\- ()+]", "_", name).strip(". ")
    return name[:120] or f"beam_{int(time.time())}.bin"


class _LocalSendDiscoveryProtocol(asyncio.DatagramProtocol):
    def __init__(self, on_peer: Callable[[dict[str, Any]], None], own_fingerprint: str) -> None:
        self._on_peer = on_peer
        self._own_fp = own_fingerprint

    def datagram_received(self, data: bytes, addr: tuple[str, int]) -> None:
        try:
            payload = json.loads(data.decode("utf-8", errors="ignore"))
        except Exception:
            return
        if not isinstance(payload, dict):
            return
        fp = str(payload.get("fingerprint") or "")
        if not fp or fp == self._own_fp:
            return
        alias = str(payload.get("alias") or payload.get("deviceModel") or addr[0]).strip()
        port = int(payload.get("port") or LOCALSEND_MULTICAST_PORT)
        proto = str(payload.get("protocol") or "http")
        self._on_peer(
            {
                "id": fp,
                "alias": alias,
                "ip": addr[0],
                "port": port,
                "protocol": proto,
                "deviceType": str(payload.get("deviceType") or "desktop"),
                "lastSeen": time.time(),
            }
        )


class LanBeamBackend:
    """Strictly opt-in local-LAN file beam server + LocalSend multicast peer discovery."""

    def __init__(self, on_file_received: Callable[[Path], None] | None = None) -> None:
        self._on_file_received = on_file_received
        self._running = False
        self._server: asyncio.AbstractServer | None = None
        self._udp_transport: asyncio.DatagramTransport | None = None
        self._announce_task: asyncio.Task[None] | None = None
        self._port: int = 0
        self._ip: str = "127.0.0.1"
        self._token: str = secrets.token_urlsafe(12)
        self._fingerprint: str = secrets.token_hex(8)
        self._shared_files: dict[str, Path] = {}
        self._peers: dict[str, dict[str, Any]] = {}
        self._recent_transfers: list[dict[str, Any]] = []

    @property
    def running(self) -> bool:
        return self._running

    def _receive_dir(self) -> Path:
        dl = get_user_dirs().get("DOWNLOAD", Path.home() / "Downloads")
        out = dl / "ReyPanel-Beam"
        out.mkdir(parents=True, exist_ok=True)
        return out

    def get_state(self) -> dict[str, Any]:
        now = time.time()
        active_peers = [
            {k: v for k, v in p.items() if k != "lastSeen"}
            for p in self._peers.values()
            if (now - p.get("lastSeen", 0)) < 90
        ]
        receive_url = f"http://{self._ip}:{self._port}/beam/{self._token}/" if self._running else ""
        qr_matrix: list[str] = []
        if receive_url:
            mat = encode_qr_matrix(receive_url)
            qr_matrix = ["".join("1" if c else "0" for c in row) for row in mat]
        return {
            "running": self._running,
            "ip": self._ip,
            "port": self._port,
            "receiveUrl": receive_url,
            "qrSize": len(qr_matrix),
            "qrMatrix": qr_matrix,
            "peers": active_peers,
            "transfers": self._recent_transfers[:8],
        }

    async def start(self) -> dict[str, Any]:
        if self._running:
            return self.get_state()
        self._ip = detect_lan_ip()
        self._token = secrets.token_urlsafe(12)
        self._server = await asyncio.start_server(self._handle_http, host="0.0.0.0", port=0)
        sockets = self._server.sockets
        self._port = int(sockets[0].getsockname()[1]) if sockets else 0
        self._running = True
        await self._start_localsend_discovery()
        return self.get_state()

    async def stop(self) -> dict[str, Any]:
        self._running = False
        if self._announce_task and not self._announce_task.done():
            self._announce_task.cancel()
            self._announce_task = None
        if self._udp_transport is not None:
            try:
                self._udp_transport.close()
            except Exception:
                pass
            self._udp_transport = None
        if self._server is not None:
            self._server.close()
            try:
                await self._server.wait_closed()
            except Exception:
                pass
            self._server = None
        self._shared_files.clear()
        return self.get_state()

    async def share_file(self, file_path: str) -> dict[str, Any]:
        """Generate a one-time LAN download URL + QR matrix for a local Shelf file."""
        p = Path(urllib.parse.unquote(file_path.replace("file://", ""))).expanduser()
        if not p.is_file():
            return {"ok": False, "error": "file_not_found"}
        if not self._running:
            await self.start()
        fid = secrets.token_urlsafe(8)
        self._shared_files[fid] = p
        url = f"http://{self._ip}:{self._port}/dl/{self._token}/{fid}/{urllib.parse.quote(p.name)}"
        mat = encode_qr_matrix(url)
        return {
            "ok": True,
            "name": p.name,
            "url": url,
            "qrSize": len(mat),
            "qrMatrix": ["".join("1" if c else "0" for c in row) for row in mat],
            "state": self.get_state(),
        }

    async def _start_localsend_discovery(self) -> None:
        """Join LocalSend UDP multicast 224.0.0.167:53317 safely to discover nearby LAN devices."""
        loop = asyncio.get_running_loop()
        try:
            sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            if hasattr(socket, "SO_REUSEPORT"):
                try:
                    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
                except OSError:
                    pass
            sock.bind(("", LOCALSEND_MULTICAST_PORT))
            mreq = struct.pack("4sl", socket.inet_aton(LOCALSEND_MULTICAST_GROUP), socket.INADDR_ANY)
            sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, mreq)
            sock.setblocking(False)

            def _on_peer(peer: dict[str, Any]) -> None:
                self._peers[peer["id"]] = peer

            transport, _ = await loop.create_datagram_endpoint(
                lambda: _LocalSendDiscoveryProtocol(_on_peer, self._fingerprint),
                sock=sock,
            )
            self._udp_transport = transport

            async def _announce_loop() -> None:
                hostname = socket.gethostname() or "ReyPanel"
                msg = json.dumps(
                    {
                        "alias": f"ReyPanel ({hostname})",
                        "version": "2.0",
                        "deviceModel": "Linux Wayland",
                        "deviceType": "desktop",
                        "fingerprint": self._fingerprint,
                        "port": self._port,
                        "protocol": "http",
                        "download": True,
                        "announce": True,
                    }
                ).encode("utf-8")
                try:
                    while self._running and self._udp_transport is not None:
                        try:
                            self._udp_transport.sendto(msg, (LOCALSEND_MULTICAST_GROUP, LOCALSEND_MULTICAST_PORT))
                        except OSError:
                            pass
                        await asyncio.sleep(15)
                except asyncio.CancelledError:
                    pass

            self._announce_task = asyncio.create_task(_announce_loop())
        except OSError:
            # Multicast unavailable on strict networks; QR HTTP Beam still works cleanly
            pass

    async def _handle_http(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        try:
            header_bytes = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), timeout=10.0)
        except Exception:
            writer.close()
            return

        try:
            lines = header_bytes.decode("utf-8", errors="ignore").split("\r\n")
            req_parts = lines[0].split(" ")
            if len(req_parts) < 2:
                writer.close()
                return
            method, raw_path = req_parts[0].upper(), req_parts[1]
            headers: dict[str, str] = {}
            for ln in lines[1:]:
                if ":" in ln:
                    k, v = ln.split(":", 1)
                    headers[k.strip().lower()] = v.strip()

            parsed = urllib.parse.urlsplit(raw_path)
            path = parsed.path

            # 1. Mobile Upload / Receive Page: GET /beam/<token>/
            if method == "GET" and path.rstrip("/") == f"/beam/{self._token}":
                body = self._render_mobile_portal().encode("utf-8")
                await self._send_response(writer, 200, "text/html; charset=utf-8", body)
                return

            # 2. Direct Upload Endpoint: POST /beam/<token>/upload?name=...
            if method == "POST" and path == f"/beam/{self._token}/upload":
                clen = int(headers.get("content-length") or 0)
                if clen <= 0 or clen > MAX_UPLOAD_BYTES:
                    await self._send_response(writer, 413, "application/json", b'{"ok":false,"error":"size"}')
                    return
                qs = urllib.parse.parse_qs(parsed.query)
                fname = sanitize_filename((qs.get("name") or ["upload.bin"])[0])
                dst = self._receive_dir() / fname
                if dst.exists():
                    dst = self._receive_dir() / f"{dst.stem}_{int(time.time())}{dst.suffix}"
                remaining = clen
                with dst.open("wb") as fh:
                    while remaining > 0:
                        chunk = await asyncio.wait_for(reader.read(min(65536, remaining)), timeout=30.0)
                        if not chunk:
                            break
                        fh.write(chunk)
                        remaining -= len(chunk)
                self._recent_transfers.insert(0, {"direction": "in", "name": dst.name, "path": str(dst), "ts": int(time.time())})
                self._recent_transfers = self._recent_transfers[:12]
                if self._on_file_received:
                    self._on_file_received(dst)
                await self._send_response(writer, 200, "application/json", json.dumps({"ok": True, "name": dst.name}).encode("utf-8"))
                return

            # 3. Direct File Download: GET /dl/<token>/<fid>/<filename>
            if method == "GET" and path.startswith(f"/dl/{self._token}/"):
                segs = path[len(f"/dl/{self._token}/") :].split("/")
                fid = segs[0] if segs else ""
                fp = self._shared_files.get(fid)
                if not fp or not fp.is_file():
                    await self._send_response(writer, 404, "text/plain", b"File expired or not found")
                    return
                ctype = mimetypes.guess_type(fp.name)[0] or "application/octet-stream"
                size = fp.stat().st_size
                hdr = (
                    f"HTTP/1.1 200 OK\r\n"
                    f"Content-Type: {ctype}\r\n"
                    f"Content-Length: {size}\r\n"
                    f'Content-Disposition: attachment; filename="{sanitize_filename(fp.name)}"\r\n'
                    f"Connection: close\r\n\r\n"
                ).encode("utf-8")
                writer.write(hdr)
                await writer.drain()
                with fp.open("rb") as fh:
                    while True:
                        buf = fh.read(65536)
                        if not buf:
                            break
                        writer.write(buf)
                        await writer.drain()
                self._recent_transfers.insert(0, {"direction": "out", "name": fp.name, "path": str(fp), "ts": int(time.time())})
                self._recent_transfers = self._recent_transfers[:12]
                return

            await self._send_response(writer, 404, "text/plain", b"Not Found")
        except Exception:
            pass
        finally:
            try:
                writer.close()
            except Exception:
                pass

    async def _send_response(self, writer: asyncio.StreamWriter, status: int, content_type: str, body: bytes) -> None:
        reason = {200: "OK", 404: "Not Found", 413: "Payload Too Large"}.get(status, "Error")
        hdr = (
            f"HTTP/1.1 {status} {reason}\r\n"
            f"Content-Type: {content_type}\r\n"
            f"Content-Length: {len(body)}\r\n"
            f"Connection: close\r\n\r\n"
        ).encode("utf-8")
        writer.write(hdr + body)
        await writer.drain()

    def _render_mobile_portal(self) -> str:
        tok = html.escape(self._token)
        links_html = ""
        for fid, fp in list(self._shared_files.items())[-8:]:
            if fp.is_file():
                safe_n = html.escape(fp.name)
                links_html += f'<a class="item" href="/dl/{tok}/{fid}/{urllib.parse.quote(fp.name)}">↓ {safe_n}</a>'
        if not links_html:
            links_html = '<div class="muted">No files shared from desktop yet.</div>'
        return f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>ReyPanel LAN Beam</title>
<style>
body{{margin:0;background:#07090f;color:#f5f5f7;font-family:system-ui,sans-serif;padding:24px;max-width:460px;margin:auto}}
.card{{background:#121622;border:1px solid #242b3d;border-radius:18px;padding:18px;margin-bottom:14px}}
h1{{font-size:18px;margin:0 0 8px;color:#19e3eb}}
.btn{{display:block;width:100%;padding:14px;border-radius:14px;border:0;background:#19e3eb;color:#06070a;font-weight:700;font-size:15px;cursor:pointer;margin-top:10px}}
input[type=file]{{width:100%;color:#c7c7cc}}
.item{{display:block;padding:10px 12px;border-radius:11px;background:#1c2233;color:#fff;text-decoration:none;margin-top:8px;font-size:14px}}
.muted{{color:#8e8e93;font-size:13px}}
#st{{margin-top:10px;font-size:13px;color:#30d158}}
</style></head><body>
<div class="card"><h1>ReyPanel LAN Beam</h1>
<div class="muted">Send directly to Desktop File Shelf over local Wi-Fi (zero cloud)</div>
<input id="f" type="file" multiple style="margin-top:14px">
<button class="btn" onclick="sendFiles()">Beam to Desktop</button>
<div id="st"></div></div>
<div class="card"><h1>Shared from Desktop</h1>{links_html}</div>
<script>
async function sendFiles(){{
  const inp=document.getElementById('f'), st=document.getElementById('st');
  if(!inp.files.length){{st.textContent='Choose at least one file';return;}}
  for(const file of inp.files){{
    st.textContent='Sending '+file.name+'...';
    const r=await fetch('/beam/{tok}/upload?name='+encodeURIComponent(file.name),{{method:'POST',body:file}});
    if(!r.ok){{st.textContent='Failed: '+file.name;return;}}
  }}
  st.textContent='Sent to ReyPanel File Shelf!';
}}
</script></body></html>"""
