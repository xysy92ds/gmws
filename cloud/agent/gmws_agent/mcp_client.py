"""GMWS MCP 客户端：TCP + 4 字节大端长度前缀 + UTF-8 JSON（JSON-RPC 2.0 的 MCP tools 子集）。

帧协议与设备侧（addons/gmws_mcp/mcp_server.gd）、mock（tests/mock_editor.py）三方一致；
单一真相源 schemas/gmws_tools.json。
"""
from __future__ import annotations

import json
import socket
import struct
from typing import Any, Optional


class McpError(RuntimeError):
    """JSON-RPC error 帧。"""

    def __init__(self, code: int, message: str, data: Any = None) -> None:
        super().__init__(f"[{code}] {message}")
        self.code = code
        self.data = data


class ToolError(McpError):
    """tools/call 返回 isError=true（工具执行失败，协议帧本身成功）。"""

    def __init__(self, tool: str, text: str) -> None:
        super().__init__(-32000, f"{tool}: {text}")
        self.tool = tool
        self.text = text


def frame_encode(obj: dict) -> bytes:
    """编码一帧：4B 大端长度 + UTF-8 JSON。"""
    payload = json.dumps(obj, ensure_ascii=False).encode("utf-8")
    return struct.pack(">I", len(payload)) + payload


def frame_decode(buf: bytes) -> tuple[dict, bytes]:
    """解码一帧；(结果, 剩余字节)。帧不完整时 (None, 剩余)。"""
    if len(buf) < 4:
        return None, buf
    (length,) = struct.unpack(">I", buf[:4])
    if len(buf) < 4 + length:
        return None, buf
    obj = json.loads(buf[4 : 4 + length].decode("utf-8"))
    return obj, buf[4 + length :]


class McpClient:
    """单连接 MCP 客户端（ADR-004）。"""

    def __init__(self, host: str = "127.0.0.1", port: int = 8765, timeout: float = 30.0) -> None:
        self._sock = socket.create_connection((host, port), timeout=timeout)
        self._sock.settimeout(timeout)
        self._rx = b""
        self._id = 0
        self._closed = False

    def close(self) -> None:
        if not self._closed:
            self._closed = True
            self._sock.close()

    def __enter__(self) -> "McpClient":
        return self

    def __exit__(self, *exc: object) -> None:
        self.close()

    def _recv_exact(self, n: int) -> bytes:
        buf = self._sock.recv(n)
        if not buf:
            raise McpError(-32001, "connection closed by server")
        return buf

    def _recv_msg(self) -> dict:
        while True:
            try:
                msg, self._rx = frame_decode(self._rx)
            except json.JSONDecodeError as e:
                raise McpError(-32700, f"bad server frame: {e}") from e
            if msg is not None:
                return msg
            chunk = self._recv_exact(4096)
            if not chunk:
                raise McpError(-32001, "connection closed mid-frame")
            self._rx += chunk

    def _request(self, method: str, params: Optional[dict] = None, notify: bool = False) -> Any:
        self._id += 1
        frame: dict[str, Any] = {"jsonrpc": "2.0", "method": method}
        if params is not None:
            frame["params"] = params
        if not notify:
            frame["id"] = self._id
        self._sock.sendall(frame_encode(frame))
        if notify:
            return None
        msg = self._recv_msg()
        if "error" in msg:
            err = msg["error"]
            raise McpError(int(err.get("code", -32603)), str(err.get("message", "rpc error")), err.get("data"))
        return msg.get("result")

    def initialize(self) -> dict:
        return self._request(
            "initialize",
            {
                "protocolVersion": "2025-03-26",
                "clientInfo": {"name": "gmws-agent", "version": "0.1.0"},
                "capabilities": {},
            },
        )

    def tools(self) -> list[dict]:
        return list(self._request("tools/list", {})["tools"])

    def call_tool(self, name: str, arguments: Optional[dict] = None) -> dict:
        """返回 MCP result 字典 {content:[...], isError:bool}；工具失败抛 ToolError。"""
        result = self._request("tools/call", {"name": name, "arguments": arguments or {}})
        if result.get("isError"):
            text = "; ".join(c.get("text", "") for c in result.get("content", []))
            raise ToolError(name, text)
        return result

    def tool_text(self, name: str, arguments: Optional[dict] = None) -> str:
        result = self.call_tool(name, arguments)
        return "\n".join(c.get("text", "") for c in result.get("content", []))
