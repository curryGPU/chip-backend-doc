#!/usr/bin/env bash
# 统一在 openroad/orfs Docker 容器中运行命令，自动 source 环境并映射当前用户权限
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ORFS_IMAGE="${ORFS_IMAGE:-openroad/orfs@sha256:1293f4c35c3035974dbd9cc4ef9e78796e78ccc28eb513ab1e351f24573c7490}"

if ! command -v docker >/dev/null 2>&1; then
  echo "[ERROR] 未找到 docker，请先安装 Docker 并拉取 ${ORFS_IMAGE}" >&2
  exit 1
fi

if [ "$#" -eq 0 ]; then
  echo "用法: $0 <在容器内执行的 bash 命令字符串>" >&2
  exit 1
fi

# 支持通过 WORK_MOUNT 挂载额外宿主机临时目录
EXTRA_ARGS=()
if [ -n "${WORK_MOUNT:-}" ]; then
  mkdir -p "${WORK_MOUNT}"
  EXTRA_ARGS+=(-v "${WORK_MOUNT}:${WORK_MOUNT}")
fi

docker run --rm \
  --user "$(id -u):$(id -g)" \
  -e HOME=/tmp \
  -e QT_QPA_PLATFORM=offscreen \
  -e ORFS_FLOW=/OpenROAD-flow-scripts/flow \
  -v "${REPO_ROOT}:/workspace" \
  "${EXTRA_ARGS[@]}" \
  -w /workspace \
  "${ORFS_IMAGE}" \
  bash -lc "source /OpenROAD-flow-scripts/env.sh >/dev/null && $*"
