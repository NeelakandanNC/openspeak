"""LSP-style length-prefixed JSON-RPC framing over stdio.

Wire format (per message):

    Content-Length: <n>\r\n
    \r\n
    <n bytes of UTF-8 JSON>

Designed to be robust against partial reads, embedded newlines in JSON
strings, and to never deadlock the Swift parent.
"""
from __future__ import annotations

import json
import sys
import threading
from dataclasses import dataclass
from typing import Any, Callable, Dict, Optional


@dataclass(frozen=True)
class RpcRequest:
    id: Optional[int]
    method: str
    params: Dict[str, Any]


class RpcError(Exception):
    """Raised by handlers to return a structured error to the client."""

    def __init__(self, code: int, message: str, data: Any = None) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.data = data


class RpcServer:
    """Blocking JSON-RPC server reading stdin, writing stdout.

    One reader thread parses frames; handlers run inline on the reader
    thread. The MOSS model is single-instance and not thread-safe, so
    serial dispatch is intentional.
    """

    def __init__(self) -> None:
        self._handlers: Dict[str, Callable[[Dict[str, Any]], Any]] = {}
        self._write_lock = threading.Lock()
        self._stop = threading.Event()
        # Use the underlying binary buffers; do NOT touch sys.stdin/stdout
        # in text mode or framing will be corrupted by newline translation.
        self._in = sys.stdin.buffer
        self._out = sys.stdout.buffer

    def register(self, method: str, handler: Callable[[Dict[str, Any]], Any]) -> None:
        self._handlers[method] = handler

    def serve_forever(self) -> None:
        while not self._stop.is_set():
            req = self._read_request()
            if req is None:
                return  # EOF — parent has closed stdin
            self._dispatch(req)

    def shutdown(self) -> None:
        self._stop.set()

    # ----- framing ---------------------------------------------------------

    def _read_request(self) -> Optional[RpcRequest]:
        headers: Dict[str, str] = {}
        while True:
            line = self._in.readline()
            if not line:
                return None
            line = line.rstrip(b"\r\n")
            if line == b"":
                break
            if b":" not in line:
                continue
            k, _, v = line.partition(b":")
            headers[k.decode("ascii").strip().lower()] = v.decode("ascii").strip()

        length_str = headers.get("content-length")
        if length_str is None:
            return None
        length = int(length_str)
        payload = self._read_exactly(length)
        if payload is None:
            return None

        try:
            doc = json.loads(payload.decode("utf-8"))
        except json.JSONDecodeError as exc:
            self._write_response(None, error=RpcError(-32700, f"parse error: {exc}"))
            return RpcRequest(id=None, method="", params={})

        return RpcRequest(
            id=doc.get("id"),
            method=str(doc.get("method", "")),
            params=dict(doc.get("params") or {}),
        )

    def _read_exactly(self, n: int) -> Optional[bytes]:
        buf = bytearray()
        while len(buf) < n:
            chunk = self._in.read(n - len(buf))
            if not chunk:
                return None
            buf.extend(chunk)
        return bytes(buf)

    def _write_response(
        self,
        req_id: Optional[int],
        result: Any = None,
        error: Optional[RpcError] = None,
    ) -> None:
        body: Dict[str, Any] = {"jsonrpc": "2.0", "id": req_id}
        if error is not None:
            body["error"] = {
                "code": error.code,
                "message": error.message,
                "data": error.data,
            }
        else:
            body["result"] = result
        encoded = json.dumps(body, ensure_ascii=False).encode("utf-8")
        header = f"Content-Length: {len(encoded)}\r\n\r\n".encode("ascii")
        with self._write_lock:
            self._out.write(header)
            self._out.write(encoded)
            self._out.flush()

    # ----- dispatch --------------------------------------------------------

    def _dispatch(self, req: RpcRequest) -> None:
        if not req.method:
            return
        handler = self._handlers.get(req.method)
        if handler is None:
            self._write_response(
                req.id,
                error=RpcError(-32601, f"method not found: {req.method}"),
            )
            return
        try:
            result = handler(req.params)
        except RpcError as exc:
            self._write_response(req.id, error=exc)
        except Exception as exc:  # noqa: BLE001 — surface anything to client
            self._write_response(
                req.id,
                error=RpcError(-32000, f"{type(exc).__name__}: {exc}"),
            )
        else:
            self._write_response(req.id, result=result)


def emit_event(method: str, params: Dict[str, Any]) -> None:
    """Push a server-initiated notification (id=null) to the client."""
    body = {"jsonrpc": "2.0", "method": method, "params": params}
    encoded = json.dumps(body, ensure_ascii=False).encode("utf-8")
    header = f"Content-Length: {len(encoded)}\r\n\r\n".encode("ascii")
    sys.stdout.buffer.write(header)
    sys.stdout.buffer.write(encoded)
    sys.stdout.buffer.flush()
