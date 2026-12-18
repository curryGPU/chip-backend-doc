#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
OUT_DIR="${REPO_ROOT}/examples/results/01_stdcell_delay"
mkdir -p "${OUT_DIR}"

"${REPO_ROOT}/examples/run_in_orfs.sh" '
  {
    openroad -no_init -exit /workspace/examples/01_stdcell_delay/measure_stdcell.tcl
    echo ""
    openroad -no_init -exit /workspace/examples/01_stdcell_delay/measure_sky130_asap7.tcl
    echo ""
    openroad -no_init -exit /workspace/examples/01_stdcell_delay/measure_asap7.tcl
    echo ""
    openroad -no_init -exit /workspace/examples/01_stdcell_delay/two_stage_rc.tcl
  } | tee /workspace/examples/results/01_stdcell_delay/summary.txt
'
