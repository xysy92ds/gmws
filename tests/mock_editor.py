"""GMWS mock 服务器：与设备侧（addons/gmws_mcp）同一套 JSON-RPC 2.0 MCP 子集。

内存模型：projects / scenes / logs / running。用途：
- 离线 E2E 测试（AGENTS.md B4：测试不依赖真机）
- 协议参考实现（帧、方法、错误语义与设备侧逐条对齐）
"""
from __future__ import annotations

import base64
import json
import socket
import threading
from typing import Any, Optional

from gmws_agent.mcp_client import frame_decode, frame_encode

#: 1x1 透明 PNG（screenshot 工具的 mock 产物）
PNG_1PX = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAADCBN/6"
    "AAAAFElEQVR42mM4U5uhgQAAhRU5jYdEHf8AAAAASUVORK5CYII="
)

TOOLS: list[dict] = [
    {"name": n, "description": n, "inputSchema": {"type": "object", "properties": {}}}
    for n in [
        "editor_status", "project_new", "project_open", "file_read", "file_write",
        "scene_new", "scene_add_node", "scene_set_prop", "scene_connect_signal",
        "run_project", "stop_project", "logs_tail", "screenshot", "asset_import", "file_delete", "scene_remove_node",
        "scene_inspect", "file_list", "resource_create", "resource_set",
        "run_status", "editor_reload", "file_write_batch", "project_sync",
        "runtime_status", "runtime_screenshot", "runtime_perf", "runtime_tree",
        "runtime_get", "runtime_set", "runtime_call", "runtime_eval",
        "input_tap", "input_swipe", "input_key",
    ]
]


class MockGodot:
    """内存版 Godot 编辑器 + MCP 服务（语义对齐 tools.gd，简化但同形）。"""

    def __init__(self) -> None:
        self.projects: dict[str, dict[str, str]] = {}
        self.current: Optional[str] = None
        self.scenes: dict[str, dict] = {}
        self.running = False
        self.logs: list[str] = []
        self.uptime_s = 0.0
        self._sock: Optional[socket.socket] = None
        self._thread: Optional[threading.Thread] = None
        self.port = 0

    # ---- 状态操作（工具实现）----

    def _projects_root(self) -> str:
        return "<mock-projects>"

    def editor_status(self) -> str:
        return (
            f"godot=mock project={self.current or '-'} "
            f"mcp=tcp://127.0.0.1:{self.port} running={self.running} log_lines={len(self.logs)}"
        )

    def project_new(self, name: str, title: str = "", template: str = "basic") -> str:
        if not name or not all(c.isalnum() or c in "_-" for c in name):
            raise ValueError("project_new: name 缺失或含非法字符")
        self.projects[name] = {
            "project.godot": f"config/name=\"{title or name}\"\n",
            ".gitignore": ".godot/\n",
            "icon.svg": "<svg/>",
            "main.tscn": "[gd_scene format=3]\n",
            "main.gd": "extends Node\n",
        }
        self.scenes = {}
        return f"project \"{name}\" created at {self._projects_root()}/{name} (5 files)"

    def project_open(self, name: str) -> str:
        if name not in self.projects:
            raise ValueError(f"project_open: 项目 {name} 不存在（先 project_new）")
        self.current = name
        return f"mock editor switched to project {name}"

    def file_read(self, path: str) -> str:
        if not path:
            raise ValueError("file_read: 缺 path")
        files = self.projects.get(self.current or "", {})
        rel = path[6:] if path.startswith("res://") else path
        if rel not in files:
            raise ValueError(f"file_read: 打不开 {path}")
        return files[rel]

    def file_write(self, path: str = "", content: str = "", create_dirs: bool = True) -> str:
        if not path:
            raise ValueError("file_write: 缺 path")
        self.projects.setdefault(self.current or "", {})[
            path[6:] if path.startswith("res://") else path
        ] = content
        return f"wrote {len(content)} bytes to {path}"

    def scene_new(self, name: str, root_type: str = "Node") -> str:
        if not name:
            raise ValueError("scene_new: 缺 name")
        if not name.endswith(".tscn"):
            name += ".tscn"
        key = name if name.startswith("res://") else "res://" + name
        self.scenes[key] = {"root": root_type, "nodes": {}, "connections": []}
        return f"created {key} (root {root_type})"

    def _get_scene(self, scene: str) -> dict:
        key = scene if scene.startswith("res://") else "res://" + scene
        if key not in self.scenes:
            raise ValueError(f"场景加载失败 {key}")
        return self.scenes[key]

    def scene_add_node(self, scene: str, node_name: str, node_type: str = "Node", parent: str = "") -> str:
        sc = self._get_scene(scene)
        if not node_name:
            raise ValueError("scene_add_node: 缺 node_name")
        full = f"{parent}/{node_name}" if parent else node_name
        sc["nodes"][full] = {"type": node_type, "props": {}}
        return f"added {node_name}({node_type}) under {parent or 'root'} in {scene}"

    def scene_set_prop(self, scene: str, node_path: str, property: str, value: Any) -> str:
        sc = self._get_scene(scene)
        node = sc["nodes"].get(node_path)
        if node is None:
            raise ValueError(f"scene_set_prop: 节点不存在 {node_path}")
        node["props"][property] = value
        return f"set {node_path}.{property} = {json.dumps(value, ensure_ascii=False)} in {scene}"

    def scene_connect_signal(self, scene: str, from_node: str, signal: str, to_node: str, method: str) -> str:
        sc = self._get_scene(scene)
        for p in (from_node, to_node):
            if p not in sc["nodes"]:
                raise ValueError(f"scene_connect_signal: 节点缺失 {p}")
        sc["connections"].append((from_node, signal, to_node, method))
        return f"connected {from_node}.{signal} -> {to_node}.{method} in {scene}"

    def run_project(self) -> str:
        self.running = True
        self.logs.append("[RUN] main scene started")
        return "main scene started (mock run)"

    def stop_project(self) -> str:
        self.running = False
        self.logs.append("[STOP] game stopped")
        return "game stopped"

    def logs_tail(self, lines: int = 50, level: str = "all") -> str:
        if not self.logs:
            raise ValueError("logs_tail: 无日志（游戏未运行过）")
        return "\n".join(self.logs[-max(1, lines):])

    def asset_import(self, source: str = "", dest: str = "", overwrite: bool = True) -> str:
        if not source or not source.startswith("/"):
            raise ValueError("asset_import: source 需绝对路径")
        if not dest:
            dest = "res://assets/" + source.rsplit("/", 1)[-1]
        if not dest.startswith("res://"):
            dest = "res://" + dest
        self.assets[dest] = f"<mock-asset {source}>"
        return f"imported {source} -> {dest}"

    def file_delete(self, path: str = "") -> str:
        if not path or not path.startswith("res://"):
            raise ValueError("file_delete: 仅允许 res:// 路径")
        rel = path[6:]
        files = self.projects.get(self.current or "", {})
        if rel not in files:
            raise ValueError(f"file_delete: 文件不存在 {path}")
        del files[rel]
        return f"deleted {path}"

    def scene_remove_node(self, scene: str = "", node_path: str = "") -> str:
        sc = self._get_scene(scene)
        if not node_path or node_path not in sc["nodes"]:
            raise ValueError(f"scene_remove_node: 节点不存在 {node_path}")
        del sc["nodes"][node_path]
        return f"removed {node_path} from {scene}"

    def resource_create(self, path: str = "", type: str = "", properties: dict | None = None) -> str:
        if not path or not type:
            raise ValueError("resource_create: 需要 path 与 type")
        self.resources[path] = {"type": type, "properties": properties or {}}
        return f"created {path} ({type})"

    def resource_set(self, path: str = "", property: str = "", value=None) -> str:
        if path not in self.resources:
            raise ValueError(f"resource_set: 资源不存在 {path}")
        self.resources[path]["properties"][property] = value
        return f"set {path}.{property}"

    def scene_inspect(self, scene: str = "") -> str:
        sc = self._get_scene(scene)
        lines = [f"{k} [{v['type']}]" for k, v in sc["nodes"].items()]
        return "\n".join(lines)

    def file_list(self, dir: str = "res://") -> str:
        files = self.projects.get(self.current or "", {})
        return "\n".join(sorted(files)) or "(空)"

    def run_status(self) -> str:
        return f"playing={self.running} run_id=r0 errors=0"

    def editor_reload(self, set_auto_reload: bool = True) -> str:
        return "reloaded: scan, rescan"

    def file_write_batch(self, files: dict | None = None, create_dirs: bool = True) -> str:
        files = files or {}
        for k, v in files.items():
            self.projects.setdefault(self.current or "", {})[k[6:] if k.startswith("res://") else k] = str(v)
        return f"wrote {len(files)} files"

    def project_sync(self, zip: str = "", preserve_addons: bool = True, exclude=None) -> str:
        return f"synced 0 files (skipped 0, failed 0) · {zip}"

    def runtime_status(self) -> str:
        return "run=r0 pid=1 uptime=1.0s fps=60 scene=res://main.tscn (Node2D)"

    def runtime_screenshot(self, path: str = "", crop=None, scale: float = 1.0, quality: int = 0, inline: bool = False) -> tuple[str, list[str]]:
        return "saved /mock/shots/shot.png (100x100, 10 bytes)", (["b64"] if inline else [])

    def runtime_perf(self) -> str:
        return "fps avg=60 min=59 max=61"

    def runtime_tree(self, max_depth: int = 5, max_nodes: int = 400) -> str:
        return "Main [Node2D] path=/root/Main"

    def runtime_get(self, path: str = "", property: str = "") -> str:
        return "hp=10"

    def runtime_set(self, path: str = "", property: str = "", value=None) -> str:
        return f"set {path}.{property} = {value}"

    def runtime_call(self, path: str = "", method: str = "", args=None) -> str:
        return f"{path}.{method}() -> null"

    def runtime_eval(self, expr: str = "", path: str = "", args=None) -> str:
        return f"{expr} -> 42"

    def input_tap(self, x: float = 0, y: float = 0, space: str = "logical", hold_ms: int = 60) -> str:
        return f"tap dispatched at ({x},{y})"

    def input_swipe(self, x1: float = 0, y1: float = 0, x2: float = 0, y2: float = 0, duration_ms: int = 300, steps: int = 10, space: str = "logical") -> str:
        return "swipe dispatched"

    def input_key(self, key: str = "", action: str = "", pressed: bool = False, hold_ms: int = 80) -> str:
        return f"key {key or action} dispatched"

    def screenshot(self, inline: bool = False) -> tuple[str, list[str]]:
        extra = [PNG_1PX.decode("ascii")] if inline else []
        return "saved user://gmws_screenshot.png (1x1)", extra

    # ---- JSON-RPC 分发（与设备侧同形；工具名 == 实例方法名）----

    def dispatch(self, method: str, params: dict) -> Any:
        if method == "initialize":
            return {
                "protocolVersion": "2025-03-26",
                "capabilities": {"tools": {"listChanged": False}},
                "serverInfo": {"name": "gmws-mcp", "version": "0.1.0"},
            }
        if method == "tools/list":
            return {"tools": [dict(t) for t in TOOLS]}
        if method == "tools/call":
            name = str(params.get("name", ""))
            args = params.get("arguments") or {}
            if not isinstance(args, dict):
                args = {}
            if name not in {t["name"] for t in TOOLS} or not hasattr(self, name):
                return {"content": [{"type": "text", "text": f"unknown tool: {name}"}], "isError": True}
            out = getattr(self, name)(**args)
            if isinstance(out, tuple):
                text, extra = out
            else:
                text, extra = out, []
            content = [{"type": "text", "text": text}] + [
                {"type": "text", "text": e} for e in extra
            ]
            return {"content": content, "isError": False}
        raise KeyError(f"unknown method: {method}")

    # ---- TCP 服务 ----

    def start(self, port: int = 0) -> int:
        self._sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self._sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self._sock.bind(("127.0.0.1", port))
        self._sock.listen(1)
        self.port = self._sock.getsockname()[1]
        self._thread = threading.Thread(target=self._serve, daemon=True)
        self._thread.start()
        return self.port

    def stop(self) -> None:
        if self._thread:
            self._sock.close()
            self._thread.join(timeout=2)
            self._thread = None
            self._sock = None

    def _serve(self) -> None:
        assert self._sock is not None
        while True:
            try:
                conn, _ = self._sock.accept()
            except OSError:
                return
            with conn:
                buf = b""
                while True:
                    chunk = conn.recv(4096)
                    if not chunk:
                        break
                    buf += chunk
                    while True:
                        msg, rest = frame_decode(buf)
                        if msg is None:
                            buf = rest
                            break
                        buf = rest
                        self._handle(conn, msg)

    def _handle(self, conn: socket.socket, msg: Any) -> None:
        if not isinstance(msg, dict):
            conn.sendall(frame_encode({"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "invalid JSON frame"}}))
            return
        mid, method = msg.get("id"), str(msg.get("method", ""))
        params = msg.get("params") or {}
        if not isinstance(params, dict):
            params = {}
        try:
            result = self.dispatch(method, params)
            conn.sendall(frame_encode({"jsonrpc": "2.0", "id": mid, "result": result}))
        except KeyError as e:
            conn.sendall(frame_encode({"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": str(e).split(": ", 1)[-1]}}))
        except ValueError as e:  # 工具层失败 → MCP isError 语义（不断帧）
            conn.sendall(frame_encode({"jsonrpc": "2.0", "id": mid, "result": {"content": [{"type": "text", "text": str(e)}], "isError": True}}))
        except Exception as e:  # noqa: BLE001
            conn.sendall(frame_encode({"jsonrpc": "2.0", "id": mid, "error": {"code": -32603, "message": f"internal: {e}"}}))
