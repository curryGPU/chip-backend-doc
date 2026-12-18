#!/usr/bin/env bash
# 在 Nangate45 上运行 aes_cipher_top 全流程（base 基准 + 密度/层容量对照实验），
# 导出高清版图并保存轻量化指标摘要。
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
OUT_DIR="${REPO_ROOT}/examples/results/03_aes_pnr"
mkdir -p "${OUT_DIR}"

"${REPO_ROOT}/examples/run_in_orfs.sh" '
  WORK="/workspace/examples/03_aes_pnr/work"
  mkdir -p "${WORK}"

  echo "=== [AES 1/3] Running base full RTL->GDS ==="
  t0=$(date +%s)
  make -C /OpenROAD-flow-scripts/flow \
    DESIGN_CONFIG=/OpenROAD-flow-scripts/flow/designs/nangate45/aes/config.mk \
    WORK_HOME="${WORK}" \
    FLOW_VARIANT=base \
    NUM_CORES=32 \
    finish > "${WORK}/base_flow.log" 2>&1
  t1=$(date +%s)
  echo "base_elapsed_sec=$((t1 - t0))" > /workspace/examples/results/03_aes_pnr/timings.txt

  python3 /workspace/examples/common_extract_metrics.py \
    --work-home "${WORK}" --platform nangate45 --design aes --variant base \
    --out-json /workspace/examples/results/03_aes_pnr/metrics.json \
    --out-txt  /workspace/examples/results/03_aes_pnr/stage_summary.txt

  ODB_FILE="${WORK}/results/nangate45/aes/base/6_final.odb" \
  OUT_PNG="${WORK}/s8-04-aes-layout.png" \
  VIEW_MODE="routing" \
  openroad -gui -no_init -exit /workspace/examples/export_layout_png.tcl

  cat > "${WORK}/fastroute_noadj.tcl" << "FEOF"
set_global_routing_layer_adjustment metal2-metal3 0.0
set_global_routing_layer_adjustment metal4-$::env(MAX_ROUTING_LAYER) 0.0
FEOF

  cat > "${WORK}/fastroute_tuned.tcl" << "FEOF"
set_global_routing_layer_adjustment metal2-metal3 0.5
set_global_routing_layer_adjustment metal4-$::env(MAX_ROUTING_LAYER) 0.25
FEOF

  echo "=== [AES 2/3] Running dense_noadj ==="
  t0=$(date +%s)
  make -C /OpenROAD-flow-scripts/flow \
    DESIGN_CONFIG=/OpenROAD-flow-scripts/flow/designs/nangate45/aes/config.mk \
    WORK_HOME="${WORK}" \
    FLOW_VARIANT=dense_noadj \
    FLOORPLAN_DEF= \
    CORE_UTILIZATION=70 \
    CORE_ASPECT_RATIO=1 \
    CORE_MARGIN=2 \
    PLACE_DENSITY=0.82 \
    FASTROUTE_TCL="${WORK}/fastroute_noadj.tcl" \
    GLOBAL_ROUTE_ARGS="-allow_congestion -verbose" \
    NUM_CORES=32 \
    route > "${WORK}/dense_noadj.log" 2>&1 || true
  t1=$(date +%s)
  echo "dense_noadj_elapsed_sec=$((t1 - t0))" >> /workspace/examples/results/03_aes_pnr/timings.txt

  python3 /workspace/examples/common_extract_metrics.py \
    --work-home "${WORK}" --platform nangate45 --design aes --variant dense_noadj \
    --out-json /workspace/examples/results/03_aes_pnr/metrics_dense_noadj.json \
    --out-txt  /workspace/examples/results/03_aes_pnr/stage_dense_noadj.txt

  echo "=== [AES 3/3] Running balanced_adj ==="
  t0=$(date +%s)
  make -C /OpenROAD-flow-scripts/flow \
    DESIGN_CONFIG=/OpenROAD-flow-scripts/flow/designs/nangate45/aes/config.mk \
    WORK_HOME="${WORK}" \
    FLOW_VARIANT=balanced_adj \
    FLOORPLAN_DEF= \
    CORE_UTILIZATION=55 \
    CORE_ASPECT_RATIO=1 \
    CORE_MARGIN=2 \
    PLACE_DENSITY=0.68 \
    FASTROUTE_TCL="${WORK}/fastroute_tuned.tcl" \
    GLOBAL_ROUTE_ARGS="-allow_congestion -verbose" \
    NUM_CORES=32 \
    route > "${WORK}/balanced_adj.log" 2>&1 || true
  t1=$(date +%s)
  echo "balanced_adj_elapsed_sec=$((t1 - t0))" >> /workspace/examples/results/03_aes_pnr/timings.txt

  python3 /workspace/examples/common_extract_metrics.py \
    --work-home "${WORK}" --platform nangate45 --design aes --variant balanced_adj \
    --out-json /workspace/examples/results/03_aes_pnr/metrics_balanced_adj.json \
    --out-txt  /workspace/examples/results/03_aes_pnr/stage_balanced_adj.txt

  # 同布局下 layer_adjustment=0.0 vs 0.5/0.25 的直接 GRT 对照
  {
    echo "=== ADJ = 0.0 / 0.0 ==="
    CTS_ODB="${WORK}/results/nangate45/aes/dense_noadj/4_cts.odb" \
    CTS_SDC="${WORK}/results/nangate45/aes/dense_noadj/4_cts.sdc" \
    ADJ_LOW=0.0 ADJ_HIGH=0.0 \
      openroad -no_init -exit /workspace/examples/03_aes_pnr/grt_adj_compare.tcl 2>&1
    echo ""
    echo "=== ADJ = 0.5 / 0.25 ==="
    CTS_ODB="${WORK}/results/nangate45/aes/dense_noadj/4_cts.odb" \
    CTS_SDC="${WORK}/results/nangate45/aes/dense_noadj/4_cts.sdc" \
    ADJ_LOW=0.5 ADJ_HIGH=0.25 \
      openroad -no_init -exit /workspace/examples/03_aes_pnr/grt_adj_compare.tcl 2>&1
  } > /workspace/examples/results/03_aes_pnr/grt_adj_compare.txt
'
