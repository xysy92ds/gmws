#!/usr/bin/env bash
# GMWS 快速测试：无真机、无网络依赖，目标 <1 分钟（AGENTS.md B4）
set -euo pipefail
cd "$(dirname "$0")/.."
export PYTHONPATH="cloud/agent${PYTHONPATH:+:$PYTHONPATH}"
start=$SECONDS
echo "▸ python unittest（mock + E2E + 帧协议 + schema 同步）"
python3 -m unittest discover -s tests -t . -v 2>&1 | tail -8
elapsed=$(( SECONDS - start ))
echo "▸ 全部通过，耗时 ${elapsed}s（预算 60s）"
