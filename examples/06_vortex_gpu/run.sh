#!/usr/bin/env bash
# 在 Nangate45 上复现开源 RISC-V GPU Vortex（Apache 2.0）的四级渐进后端实验：
#   Rung 1: VX_pending_size (SIZE=16)       — Yosys read_slang 综合与映射
#   Rung 2: VX_multiplier (32x32, LAT=1)    — Yosys read_slang 综合与映射
#   Rung 3: VX_tcu_fedp_tfr (TFR FP16 TCU)  — ORFS 完整 RTL->GDS + 版图导出
#   Rung 4: VX_core_top (RV32IM, 1c/4w/4t)  — 分层综合 + SRAM 黑盒估算 + 双周期 OpenSTA
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
WORK="${SCRIPT_DIR}/work"
OUT_DIR="${REPO_ROOT}/examples/results/06_vortex_gpu"
FIG_DIR="${REPO_ROOT}/figures"

VORTEX_REPO="https://github.com/vortexgpgpu/vortex.git"
VORTEX_COMMIT="15a81813cb8b92efdff1cc7dcd809378bb2b74be"

mkdir -p "${WORK}" "${OUT_DIR}" "${FIG_DIR}"

if [ -d "${WORK}/vortex/.git" ] && [ "$(git -C "${WORK}/vortex" rev-parse HEAD)" = "${VORTEX_COMMIT}" ]; then
  echo "=== [0/4] Reusing Vortex @ ${VORTEX_COMMIT:0:8} ==="
else
  echo "=== [0/4] Cloning Vortex @ ${VORTEX_COMMIT:0:8} ==="
  rm -rf "${WORK}/vortex"
  git init "${WORK}/vortex"
  git -C "${WORK}/vortex" remote add origin "${VORTEX_REPO}"
  git -C "${WORK}/vortex" fetch --depth 1 origin "${VORTEX_COMMIT}"
  git -C "${WORK}/vortex" checkout --detach FETCH_HEAD
fi

echo "vortex_commit=${VORTEX_COMMIT}" > "${OUT_DIR}/timings.txt"

mkdir -p "${WORK}/gen_inc_tcu" "${WORK}/gen_inc_core"
XLEN=32 python3 "${WORK}/vortex/ci/gen_config.py" \
  --config "${WORK}/vortex/VX_config.toml" \
  --output "${WORK}/gen_inc_tcu/VX_config.vh" \
  --format verilog --resolved \
  -DVX_CFG_XLEN=32 -DVX_CFG_XLEN_32 \
  -DVX_CFG_NUM_CORES=1 -DVX_CFG_NUM_WARPS=4 -DVX_CFG_NUM_THREADS=4 \
  -DVX_CFG_EXT_F_DISABLE -DVX_CFG_EXT_TCU_ENABLE -DVX_CFG_TCU_TYPE=TFR \
  -DSYNTHESIS -DASIC -DYOSYS -DNDEBUG
XLEN=32 python3 "${WORK}/vortex/ci/gen_config.py" \
  --config "${WORK}/vortex/VX_types.toml" \
  --output "${WORK}/gen_inc_tcu/VX_types.vh" \
  --format verilog --resolved

XLEN=32 python3 "${WORK}/vortex/ci/gen_config.py" \
  --config "${WORK}/vortex/VX_config.toml" \
  --output "${WORK}/gen_inc_core/VX_config.vh" \
  --format verilog --resolved \
  -DVX_CFG_XLEN=32 -DVX_CFG_XLEN_32 \
  -DVX_CFG_NUM_CLUSTERS=1 -DVX_CFG_NUM_CORES=1 \
  -DVX_CFG_NUM_WARPS=4 -DVX_CFG_NUM_THREADS=4 \
  -DVX_CFG_EXT_F_DISABLE \
  -DSYNTHESIS -DASIC -DYOSYS -DNDEBUG
XLEN=32 python3 "${WORK}/vortex/ci/gen_config.py" \
  --config "${WORK}/vortex/VX_types.toml" \
  --output "${WORK}/gen_inc_core/VX_types.vh" \
  --format verilog --resolved

"${REPO_ROOT}/examples/run_in_orfs.sh" '
  set -euo pipefail
  V="/workspace/examples/06_vortex_gpu/work/vortex"
  G_CORE="/workspace/examples/06_vortex_gpu/work/gen_inc_core"
  W="/workspace/examples/06_vortex_gpu/work"
  OUT="/workspace/examples/results/06_vortex_gpu"
  SUM="/workspace/examples/06_vortex_gpu/summarize.py"
  LIB="/OpenROAD-flow-scripts/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib"
  TECH_LEF="/OpenROAD-flow-scripts/flow/platforms/nangate45/lef/NangateOpenCellLibrary.tech.lef"
  MACRO_LEF="/OpenROAD-flow-scripts/flow/platforms/nangate45/lef/NangateOpenCellLibrary.macro.mod.lef"

  mkdir -p "${W}/r1_pending" "${W}/r2_mul" "${W}/r3_tcu" "${W}/r4_core"

  echo "=== [1/4] Rung 1: VX_pending_size (SIZE=16) synth ==="
  cat > "${W}/r1_pending/synth.ys" <<EOF
read_liberty -lib ${LIB}
read_slang -D SYNTHESIS -D ASIC -D YOSYS -D NDEBUG --compat=vcs --ignore-assertions \
  --top VX_pending_size -G SIZE=16 -I ${V}/hw/rtl -I ${V}/hw/rtl/libs \
  ${V}/hw/rtl/libs/VX_pending_size.sv
hierarchy -check -top VX_pending_size
proc; opt; fsm; opt; alumacc; wreduce; opt; techmap; opt
dfflibmap -liberty ${LIB}
abc -D 2000 -liberty ${LIB}
opt_clean -purge
tee -o ${W}/r1_pending/stat.rpt stat -liberty ${LIB}
EOF
  t0=$(date +%s%3N)
  /usr/bin/time -v yosys -q -s "${W}/r1_pending/synth.ys" -l "${W}/r1_pending/yosys.log" 2> "${W}/r1_pending/time.txt"
  t1=$(date +%s%3N)
  echo "r1_pending_ms=$((t1 - t0))" >> "${OUT}/timings.txt"

  echo "=== [2/4] Rung 2: VX_multiplier (32x32, LATENCY=1) synth ==="
  cat > "${W}/r2_mul/synth.ys" <<EOF
read_liberty -lib ${LIB}
read_slang -D SYNTHESIS -D ASIC -D YOSYS -D NDEBUG --compat=vcs --ignore-assertions \
  --top VX_multiplier -G A_WIDTH=32 -G B_WIDTH=32 -G LATENCY=1 \
  -I ${V}/hw/rtl -I ${V}/hw/rtl/libs \
  ${V}/hw/rtl/libs/VX_pipe_register.sv ${V}/hw/rtl/libs/VX_multiplier.sv
hierarchy -check -top VX_multiplier
proc; opt; fsm; opt; alumacc; wreduce; opt; techmap; opt
dfflibmap -liberty ${LIB}
abc -D 2000 -liberty ${LIB}
opt_clean -purge
tee -o ${W}/r2_mul/stat.rpt stat -liberty ${LIB}
EOF
  t0=$(date +%s%3N)
  /usr/bin/time -v yosys -q -s "${W}/r2_mul/synth.ys" -l "${W}/r2_mul/yosys.log" 2> "${W}/r2_mul/time.txt"
  t1=$(date +%s%3N)
  echo "r2_mul_ms=$((t1 - t0))" >> "${OUT}/timings.txt"

  echo "=== [3/4] Rung 3: VX_tcu_fedp_tfr full RTL->GDS ==="
  t0=$(date +%s)
  /usr/bin/time -v make -C /OpenROAD-flow-scripts/flow \
    DESIGN_CONFIG=/workspace/examples/06_vortex_gpu/tcu_config.mk \
    WORK_HOME="${W}/r3_tcu" \
    FLOW_VARIANT=base \
    NUM_CORES=32 \
    finish > "${W}/r3_tcu/finish.log" 2> "${W}/r3_tcu/time.txt"
  t1=$(date +%s)
  echo "r3_tcu_finish_sec=$((t1 - t0))" >> "${OUT}/timings.txt"

  python3 /workspace/examples/common_extract_metrics.py \
    --work-home "${W}/r3_tcu" --platform nangate45 --design VX_tcu_fedp_tfr --variant base \
    --out-json "${OUT}/tcu_metrics.json" \
    --out-txt  "${OUT}/tcu_stage_summary.txt"

  cat > "${W}/r3_tcu/extract_timing.tcl" <<TCEOF
read_lef ${TECH_LEF}
read_lef ${MACRO_LEF}
read_liberty ${LIB}
read_db ${W}/r3_tcu/results/nangate45/VX_tcu_fedp_tfr/base/6_final.odb
read_sdc ${W}/r3_tcu/results/nangate45/VX_tcu_fedp_tfr/base/6_final.sdc
read_spef ${W}/r3_tcu/results/nangate45/VX_tcu_fedp_tfr/base/6_final.spef
report_worst_slack -max
report_worst_slack -min
report_tns -max
report_checks -path_delay max -format full_clock_expanded -digits 3 -group_path_count 1
exit
TCEOF
  openroad -no_init -exit "${W}/r3_tcu/extract_timing.tcl" > "${OUT}/tcu_timing_path.rpt" 2>&1

  ODB_FILE="${W}/r3_tcu/results/nangate45/VX_tcu_fedp_tfr/base/6_final.odb" \
  OUT_PNG="${W}/s8-03-vortex-tcu-layout.png" \
  VIEW_MODE="routing" \
  openroad -gui -no_init -exit /workspace/examples/export_layout_png.tcl

  echo "=== [4/4] Rung 4: VX_core_top hierarchical synth + OpenSTA ==="
  cat > "${W}/r4_core/abc_map.script" <<ABCEOF
strash
&get -n
&nf {D}
&put
buffer
upsize {D}
dnsize {D}
stime -p
ABCEOF

  LIBS=$(ls ${V}/hw/rtl/libs/*.sv | grep -vE "VX_clockgate|VX_idle_clockgate|VX_pipe_clockgate|VX_scope_switch|VX_scope_tap" | tr "\n" " ")
  cat > "${W}/r4_core/synth.ys" <<EOF
read_liberty -lib ${LIB}
read_slang -D SYNTHESIS -D ASIC -D YOSYS -D NDEBUG -D VX_CFG_XLEN=32 -D VX_CFG_XLEN_32 \
  --keep-hierarchy --compat=vcs --ignore-assertions --top VX_core_top \
  --blackboxed-module VX_dp_ram_asic --blackboxed-module VX_sp_ram_asic \
  -I ${G_CORE} -I ${V}/hw/rtl -I ${V}/hw/rtl/interfaces -I ${V}/hw/rtl/libs \
  -I ${V}/hw/rtl/core -I ${V}/hw/rtl/mem -I ${V}/hw/rtl/vm -I ${V}/hw/rtl/cache \
  -I ${V}/hw/unittest/core \
  ${V}/hw/rtl/VX_gpu_pkg.sv ${V}/hw/rtl/VX_trace_pkg.sv \
  ${V}/hw/rtl/interfaces/*.sv ${LIBS} \
  ${V}/hw/rtl/core/*.sv ${V}/hw/rtl/mem/*.sv ${V}/hw/rtl/vm/*.sv ${V}/hw/rtl/cache/*.sv \
  ${V}/hw/syn/libs/no_mem/VX_dp_ram_asic.v ${V}/hw/syn/libs/no_mem/VX_sp_ram_asic.v \
  ${V}/hw/unittest/core/VX_core_top.sv
# 保持各黑盒实例自身位宽（与 Vortex hw/syn/yosys/run_synth.sh 一致）
setparam -unset WSELW t:VX_dp_ram_asic
setparam -unset WSELW t:VX_sp_ram_asic
read_verilog -sv -lib ${V}/hw/syn/libs/no_mem/VX_dp_ram_asic.v
read_verilog -sv -lib ${V}/hw/syn/libs/no_mem/VX_sp_ram_asic.v
hierarchy -check -top VX_core_top
proc; opt
fsm; opt
memory; opt
memory_map; opt
alumacc; wreduce; opt
share; opt
techmap; opt
write_json ${W}/r4_core/VX_core_top.json
dfflibmap -liberty ${LIB}
abc -markgroups -D 5000 -liberty ${LIB} -script ${W}/r4_core/abc_map.script
opt_clean -purge
tee -o ${W}/r4_core/stat_lib.rpt stat -liberty ${LIB}
write_verilog -noattr -noexpr ${W}/r4_core/VX_core_top_mapped.v
EOF

  t0=$(date +%s)
  /usr/bin/time -v yosys -q -s "${W}/r4_core/synth.ys" -l "${W}/r4_core/yosys.log" 2> "${W}/r4_core/time.txt"
  t1=$(date +%s)
  echo "r4_core_synth_sec=$((t1 - t0))" >> "${OUT}/timings.txt"

  python3 "${V}/hw/syn/yosys/sram_cost.py" "${W}/r4_core/VX_core_top.json" \
    --top VX_core_top \
    --modules VX_dp_ram_asic VX_sp_ram_asic \
    --width-ports wdata rdata \
    --addr-ports addr waddr raddr \
    --bit-area 0.1 --overhead 100.0 \
    > "${OUT}/core_sram_area.rpt"

  python3 "${SUM}" clean \
    "${W}/r4_core/VX_core_top_mapped.v" \
    "${W}/r4_core/VX_core_top_sta.v" \
    "${W}/r4_core/dummy_sram.lef"

  cat > "${W}/r4_core/run_sta.tcl" <<STAEOF
read_lef ${TECH_LEF}
read_lef ${MACRO_LEF}
read_lef ${W}/r4_core/dummy_sram.lef
read_liberty ${LIB}
read_verilog ${W}/r4_core/VX_core_top_sta.v
link_design VX_core_top
read_sdc /workspace/examples/06_vortex_gpu/core_constraint.sdc
report_worst_slack -max
report_worst_slack -min
report_tns -max
report_checks -path_delay max -format full_clock_expanded -digits 3 -group_path_count 1
exit
STAEOF

  {
    for per in 5.0 1.25; do
      echo "============================================================"
      echo "CORE_CLK_PERIOD = ${per} ns"
      echo "============================================================"
      CORE_CLK_PERIOD="${per}" openroad -no_init -exit "${W}/r4_core/run_sta.tcl" 2>&1
    done
  } > "${OUT}/core_sta.rpt"

  python3 "${SUM}" summary "${W}" "${OUT}"
'

python3 - "${WORK}/s8-03-vortex-tcu-layout.png" "${FIG_DIR}/s8-03-vortex-tcu-layout.jpg" <<'PYEOF'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
im.save(sys.argv[2], "JPEG", quality=88, optimize=True)
print(f"Saved {sys.argv[2]} ({im.size[0]}x{im.size[1]})")
PYEOF

echo "=== Done! Results saved to ${OUT_DIR} ==="
cat "${OUT_DIR}/ladder_summary.txt"
