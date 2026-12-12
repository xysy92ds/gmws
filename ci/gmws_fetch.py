"""素材拉取闭环：URL/本地路径 → /sdcard 临时文件 → asset_import 进工程。

用法：
  PYTHONPATH=cloud/agent python3 ci/gmws_fetch.py <url或本地路径> [res://目标路径] [--port 8765]
示例：
  python3 ci/gmws_fetch.py https://example.com/ball.png res://assets/ball.png
  python3 ci/gmws_fetch.py /sdcard/Download/ball.png
"""
import argparse
import os
import sys
import tempfile
import urllib.request

sys.path.insert(0, "cloud/agent")
from gmws_agent.mcp_client import McpClient, ToolError  # noqa: E402

TMP_DIR = "/sdcard/Download/DSH-Go"


def fetch(url: str) -> str:
    """下载 URL 到手机存储临时文件，返回绝对路径。"""
    os.makedirs(TMP_DIR, exist_ok=True)
    name = url.rsplit("/", 1)[-1].split("?")[0] or "asset.bin"
    dst = os.path.join(TMP_DIR, "gmws-" + name)
    req = urllib.request.Request(url, headers={"User-Agent": "GMWS/0.1"})
    with urllib.request.urlopen(req, timeout=60) as r, open(dst, "wb") as f:
        f.write(r.read())
    return dst


def main() -> int:
    ap = argparse.ArgumentParser(description="GMWS 素材拉取（URL → 工程）")
    ap.add_argument("source", help="http(s) URL 或 /sdcard 本地路径")
    ap.add_argument("dest", nargs="?", default="", help="res:// 目标路径（缺省 res://assets/<文件名>）")
    ap.add_argument("--port", type=int, default=8765)
    a = ap.parse_args()
    try:
        abs_path = fetch(a.source) if a.source.startswith("http") else a.source
    except Exception as e:  # noqa: BLE001
        print(f"✗ 下载失败: {e}", file=sys.stderr)
        return 2
    try:
        c = McpClient("127.0.0.1", a.port, timeout=30)
        c.initialize()
        out = c.tool_text("asset_import", {"source": abs_path, "dest": a.dest})
        print("✓", out)
        return 0
    except (OSError, ToolError) as e:
        print(f"✗ 导入失败: {e}", file=sys.stderr)
        return 1
    finally:
        try:
            c.close()
        except Exception:  # noqa: BLE001
            pass


if __name__ == "__main__":
    raise SystemExit(main())
