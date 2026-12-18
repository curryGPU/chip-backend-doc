#!/usr/bin/env bash
# 在 Nangate45 上运行带 SRAM 宏单元的 tinyRocket (RocketTile) 全流程 + PDN 条带间距 IR Drop 对照
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
OUT_DIR="${REPO_ROOT}/examples/results/04_tinyrocket_sram_pnr"
mkdir -p "${OUT_DIR}"

"${REPO_ROOT}/examples/run_in_orfs.sh" '
  WORK="/workspace/examples/04_tinyrocket_sram_pnr/work"
  mkdir -p "${WORK}"

  echo "=== [tinyRocket 1/3] Running base full RTL->GDS ==="
  t0=$(date +%s)
  make -C /OpenROAD-flow-scripts/flow \
    DESIGN_CONFIG=/OpenROAD-flow-scripts/flow/designs/nangate45/tinyRocket/config.mk \
    WORK_HOME="${WORK}" \
    FLOW_VARIANT=base \
    NUM_CORES=32 \
    finish > "${WORK}/base_flow.log" 2>&1
  t1=$(date +%s)
  echo "base_elapsed_sec=$((t1 - t0))" > /workspace/examples/results/04_tinyrocket_sram_pnr/timings.txt

  python3 /workspace/examples/common_extract_metrics.py \
    --work-home "${WORK}" --platform nangate45 --design tinyRocket --variant base \
    --out-json /workspace/examples/results/04_tinyrocket_sram_pnr/metrics.json \
    --out-txt  /workspace/examples/results/04_tinyrocket_sram_pnr/stage_summary.txt

  # 提取 SRAM 宏统计与真实 SRAM 接口关键路径
  ODB_FILE="${WORK}/results/nangate45/tinyRocket/base/6_final.odb" \
  SDC_FILE="${WORK}/results/nangate45/tinyRocket/base/6_final.sdc" \
  SPEF_FILE="${WORK}/results/nangate45/tinyRocket/base/6_final.spef" \
  openroad -no_init -exit /workspace/examples/04_tinyrocket_sram_pnr/extract_sram_paths.tcl \
    > /workspace/examples/results/04_tinyrocket_sram_pnr/sram_path.rpt 2>&1

  # 导出真实 OpenROAD 版图 PNG
  ODB_FILE="${WORK}/results/nangate45/tinyRocket/base/6_final.odb" \
  OUT_PNG="/tmp/s8-04-tinyrocket-layout.png" \
  VIEW_MODE="routing" \
  openroad -gui -no_init -exit /workspace/examples/export_layout_png.tcl

  # 2. PDN 条带间距对照实验
  cat > "${WORK}/pdn_sparse.tcl" << "EOF"
set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}
define_pdn_grid -name {grid} -voltage_domains {CORE} -pins {metal7}
add_pdn_stripe -grid {grid} -layer {metal1} -width {0.17} -pitch {2.4} -offset {0} -followpins
add_pdn_stripe -grid {grid} -layer {metal4} -width {0.48} -pitch {140.0} -offset {2}
add_pdn_stripe -grid {grid} -layer {metal7} -width {1.40} -pitch {80.0} -offset {2}
add_pdn_connect -grid {grid} -layers {metal1 metal4}
add_pdn_connect -grid {grid} -layers {metal4 metal7}
define_pdn_grid -name {CORE_macro_grid_1} -voltage_domains {CORE} -macro -orient {R0 R180 MX MY} -halo {2.0 2.0 2.0 2.0} -default
add_pdn_stripe -grid {CORE_macro_grid_1} -layer {metal5} -width {0.93} -pitch {10.0} -offset {2}
add_pdn_stripe -grid {CORE_macro_grid_1} -layer {metal6} -width {0.93} -pitch {10.0} -offset {2}
add_pdn_connect -grid {CORE_macro_grid_1} -layers {metal4 metal5}
add_pdn_connect -grid {CORE_macro_grid_1} -layers {metal5 metal6}
add_pdn_connect -grid {CORE_macro_grid_1} -layers {metal6 metal7}
define_pdn_grid -name {CORE_macro_grid_2} -voltage_domains {CORE} -macro -orient {R90 R270 MXR90 MYR90} -halo {2.0 2.0 2.0 2.0} -default
add_pdn_stripe -grid {CORE_macro_grid_2} -layer {metal6} -width {0.93} -pitch {40.0} -offset {2}
add_pdn_connect -grid {CORE_macro_grid_2} -layers {metal4 metal6}
add_pdn_connect -grid {CORE_macro_grid_2} -layers {metal6 metal7}
EOF

  cat > "${WORK}/pdn_dense.tcl" << "EOF"
set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}
define_pdn_grid -name {grid} -voltage_domains {CORE} -pins {metal7}
add_pdn_stripe -grid {grid} -layer {metal1} -width {0.17} -pitch {2.4} -offset {0} -followpins
add_pdn_stripe -grid {grid} -layer {metal4} -width {0.48} -pitch {28.0} -offset {2}
add_pdn_stripe -grid {grid} -layer {metal7} -width {1.40} -pitch {15.0} -offset {2}
add_pdn_connect -grid {grid} -layers {metal1 metal4}
add_pdn_connect -grid {grid} -layers {metal4 metal7}
define_pdn_grid -name {CORE_macro_grid_1} -voltage_domains {CORE} -macro -orient {R0 R180 MX MY} -halo {2.0 2.0 2.0 2.0} -default
add_pdn_stripe -grid {CORE_macro_grid_1} -layer {metal5} -width {0.93} -pitch {10.0} -offset {2}
add_pdn_stripe -grid {CORE_macro_grid_1} -layer {metal6} -width {0.93} -pitch {10.0} -offset {2}
add_pdn_connect -grid {CORE_macro_grid_1} -layers {metal4 metal5}
add_pdn_connect -grid {CORE_macro_grid_1} -layers {metal5 metal6}
add_pdn_connect -grid {CORE_macro_grid_1} -layers {metal6 metal7}
define_pdn_grid -name {CORE_macro_grid_2} -voltage_domains {CORE} -macro -orient {R90 R270 MXR90 MYR90} -halo {2.0 2.0 2.0 2.0} -default
add_pdn_stripe -grid {CORE_macro_grid_2} -layer {metal6} -width {0.93} -pitch {40.0} -offset {2}
add_pdn_connect -grid {CORE_macro_grid_2} -layers {metal4 metal6}
add_pdn_connect -grid {CORE_macro_grid_2} -layers {metal6 metal7}
EOF

  for pmode in sparse dense; do
    echo "=== [tinyRocket PDN] Running ${pmode} ==="
    var="pdn_${pmode}"
    mkdir -p "${WORK}/results/nangate45/tinyRocket/${var}" "${WORK}/logs/nangate45/tinyRocket/${var}" "${WORK}/reports/nangate45/tinyRocket/${var}" "${WORK}/objects/nangate45/tinyRocket/${var}"
    cp -a "${WORK}/results/nangate45/tinyRocket/base"/1_* "${WORK}/results/nangate45/tinyRocket/${var}/"
    cp -a "${WORK}/results/nangate45/tinyRocket/base"/2_[1-4]* "${WORK}/results/nangate45/tinyRocket/${var}/" 2>/dev/null || true
    make -C /OpenROAD-flow-scripts/flow \
      DESIGN_CONFIG=/OpenROAD-flow-scripts/flow/designs/nangate45/tinyRocket/config.mk \
      WORK_HOME="${WORK}" \
      FLOW_VARIANT="${var}" \
      PDN_TCL="${WORK}/pdn_${pmode}.tcl" \
      NUM_CORES=32 \
      finish > "${WORK}/${var}.log" 2>&1 || true
  done

  {
    for var in pdn_sparse base pdn_dense; do
      echo "============================================================"
      echo "PDN_VARIANT: ${var}"
      echo "============================================================"
      grep -E "Worstcase voltage|Average IR drop|Worstcase IR drop|Total wirelength|Number of violations|Overflow|Design area" \
        "${WORK}/logs/nangate45/tinyRocket/${var}/6_report.log" \
        "${WORK}/logs/nangate45/tinyRocket/${var}/5_1_grt.log" \
        "${WORK}/logs/nangate45/tinyRocket/${var}/5_2_route.log" 2>/dev/null || true
      grep -E "ir|power|wns|tns|ws|wirelength|drc_errors|utilization" \
        "${WORK}/logs/nangate45/tinyRocket/${var}/6_report.json" \
        "${WORK}/logs/nangate45/tinyRocket/${var}/5_2_route.json" 2>/dev/null || true
    done
  } > /workspace/examples/results/04_tinyrocket_sram_pnr/ir_compare.txt
'
