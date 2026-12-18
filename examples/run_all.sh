#!/usr/bin/env bash
# 一键复现全部 5 组讲义配套实验（依赖 Docker 与固定版本的 openroad/orfs 镜像，见 run_in_orfs.sh）
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=== [1/5] 01_stdcell_delay: 标准单元门特性与两级级联延迟实测 ==="
bash "${SCRIPT_DIR}/01_stdcell_delay/run.sh"

echo "=== [2/5] 02_multiclock_sdc: 多时钟 ethmac SDC 时钟组对比 ==="
bash "${SCRIPT_DIR}/02_multiclock_sdc/run.sh"

echo "=== [3/5] 03_aes_pnr: Nangate45 AES 全流程与拥塞密度对照 ==="
bash "${SCRIPT_DIR}/03_aes_pnr/run.sh"

echo "=== [4/5] 04_tinyrocket_sram_pnr: 带 SRAM 宏的 tinyRocket 全流程与 IR Drop 对照 ==="
bash "${SCRIPT_DIR}/04_tinyrocket_sram_pnr/run.sh"

echo "=== [5/5] 05_timing_eco: OCV 降额暴露违例与 repair_timing ECO 闭环 ==="
bash "${SCRIPT_DIR}/05_timing_eco/run.sh"

echo "=== 全部实验完成，轻量汇总保存在 examples/results/ ==="
