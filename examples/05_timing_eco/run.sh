#!/usr/bin/env bash
# 基于 03_aes_pnr 产出的 5_1_grt 数据库运行端到端时序 ECO 实验
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
OUT_DIR="${REPO_ROOT}/examples/results/05_timing_eco"
mkdir -p "${OUT_DIR}"

AES_ODB="${REPO_ROOT}/examples/03_aes_pnr/work/results/nangate45/aes/base/5_1_grt.odb"
if [ ! -f "${AES_ODB}" ]; then
  echo "[INFO] 未检测到 AES base 结果，先运行 03_aes_pnr..."
  bash "${REPO_ROOT}/examples/03_aes_pnr/run.sh"
fi

"${REPO_ROOT}/examples/run_in_orfs.sh" '
  WORK="/workspace/examples/03_aes_pnr/work/results/nangate45/aes/base"
  ODB_FILE="${WORK}/5_1_grt.odb" \
  SDC_FILE="${WORK}/5_1_grt.sdc" \
  openroad -no_init -exit /workspace/examples/05_timing_eco/eco_demo.tcl \
  > /workspace/examples/results/05_timing_eco/before_after_eco.txt 2>&1
'
cat "${OUT_DIR}/before_after_eco.txt" | grep -E "===|BEFORE|AFTER|worst slack|tns|Total|Removed|Resized|Inserted|Cloned|Swaps|slack \(" | head -n 60
