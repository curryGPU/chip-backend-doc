#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
OUT_DIR="${REPO_ROOT}/examples/results/02_multiclock_sdc"
mkdir -p "${OUT_DIR}"

"${REPO_ROOT}/examples/run_in_orfs.sh" '
  WORK="/workspace/examples/02_multiclock_sdc/work"
  mkdir -p "${WORK}"
  if [ ! -f "${WORK}/results/asap7/ethmac/base/1_2_yosys.v" ]; then
    make -C /OpenROAD-flow-scripts/flow \
      DESIGN_CONFIG=/OpenROAD-flow-scripts/flow/designs/asap7/ethmac/config.mk \
      WORK_HOME="${WORK}" \
      NUM_CORES=16 \
      synth > "${WORK}/synth.log" 2>&1
  fi

  {
    echo "### 1. BEFORE: 漏写 set_clock_groups ###"
    ETHMAC_WORK="${WORK}" ETHMAC_MODE=before openroad -no_init -exit /workspace/examples/02_multiclock_sdc/sta_compare.tcl 2>&1
    echo ""
    echo "### 2. AFTER: 完整 constraint.sdc (含 set_clock_groups -logically_exclusive) ###"
    ETHMAC_WORK="${WORK}" ETHMAC_MODE=after openroad -no_init -exit /workspace/examples/02_multiclock_sdc/sta_compare.tcl 2>&1
  } > /workspace/examples/results/02_multiclock_sdc/before_after.txt
'
cat "${OUT_DIR}/before_after.txt" | grep -E "###|CASE:|worst slack|tns|>>|Startpoint|Endpoint|Path Group|slack \(|No paths|wb_clk_i|mtx_clk_pad_i|mrx_clk_pad_i" | head -n 90
