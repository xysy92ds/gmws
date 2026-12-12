"""M2 实机验收（V7/V8/V9）：手机上的编辑器开好后，一条命令验收运行/日志/截图。

用法：PYTHONPATH=cloud/agent python3 ci/m2_accept.py [--host 127.0.0.1] [--port 8765]
只做诊断，不建工程、不写用户文件（不调 project_new/file_write/scene_*）。
"""
import argparse
import sys
import time

sys.path.insert(0, "cloud/agent")
from gmws_agent.mcp_client import McpClient, ToolError  # noqa: E402

STEPS = []


def step(name, fn):
    try:
        r = fn()
        STEPS.append((name, "OK", str(r)[:220].replace("\n", " | ")))
    except ToolError as e:
        STEPS.append((name, "isError", str(e.text)[:220].replace("\n", " | ")))
    except Exception as e:  # noqa: BLE001
        STEPS.append((name, "EXC", f"{type(e).__name__}: {e}"[:220]))


def main() -> int:
    ap = argparse.ArgumentParser(description="GMWS M2 实机验收（只读诊断）")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8765)
    a = ap.parse_args()
    try:
        c = McpClient(a.host, a.port, timeout=20)
    except OSError as e:
        print(f"✗ 连不上 {a.host}:{a.port}（编辑器/插件未启用？）: {e}", file=sys.stderr)
        return 2
    print("initialize:", c.initialize()["serverInfo"])
    tools = c.tools()
    print(f"tools: {len(tools)}")
    step("editor_status", lambda: c.tool_text("editor_status"))
    step("run_project", lambda: c.tool_text("run_project"))
    time.sleep(3)
    step("logs_tail", lambda: c.tool_text("logs_tail", {"lines": 30}))
    step("screenshot", lambda: c.tool_text("screenshot"))
    step("stop_project", lambda: c.tool_text("stop_project"))
    c.close()
    for name, st, detail in STEPS:
        print(f"[{st}] {name}: {detail}")
    ok = all(st == "OK" for _, st, _ in STEPS)
    print("\nM2 结果：", "全部通过 ✅" if ok else "有失败项，按上面明细处理（V7/V8/V9 见 docs/PLAN.md）")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
