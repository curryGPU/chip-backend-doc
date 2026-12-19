export PLATFORM = nangate45
export DESIGN_NAME = VX_tcu_fedp_tfr

VORTEX_DIR = /workspace/examples/06_vortex_gpu/work/vortex
GEN_INC    = /workspace/examples/06_vortex_gpu/work/gen_inc_tcu

export VERILOG_FILES = \
  $(VORTEX_DIR)/hw/rtl/VX_gpu_pkg.sv \
  $(VORTEX_DIR)/hw/rtl/tcu/VX_tcu_pkg.sv \
  $(VORTEX_DIR)/hw/rtl/libs/VX_csa_32.sv \
  $(VORTEX_DIR)/hw/rtl/libs/VX_csa_42.sv \
  $(VORTEX_DIR)/hw/rtl/libs/VX_csa_tree.sv \
  $(VORTEX_DIR)/hw/rtl/libs/VX_find_first.sv \
  $(VORTEX_DIR)/hw/rtl/libs/VX_ks_adder.sv \
  $(VORTEX_DIR)/hw/rtl/libs/VX_lzc.sv \
  $(VORTEX_DIR)/hw/rtl/libs/VX_onehot_mux.sv \
  $(VORTEX_DIR)/hw/rtl/libs/VX_pipe_register.sv \
  $(VORTEX_DIR)/hw/rtl/libs/VX_popcount.sv \
  $(VORTEX_DIR)/hw/rtl/libs/VX_wallace_mul.sv \
  $(sort $(wildcard $(VORTEX_DIR)/hw/rtl/tcu/tfr/*.sv))

export VERILOG_INCLUDE_DIRS = \
  $(GEN_INC) \
  $(VORTEX_DIR)/hw/rtl \
  $(VORTEX_DIR)/hw/rtl/libs \
  $(VORTEX_DIR)/hw/rtl/tcu \
  $(VORTEX_DIR)/hw/rtl/tcu/tfr

export SYNTH_HDL_FRONTEND = slang
export VERILOG_DEFINES = -D ASIC -D YOSYS -D NDEBUG -D VX_CFG_XLEN=32 -D VX_CFG_XLEN_32

export SDC_FILE = /workspace/examples/06_vortex_gpu/tcu_constraint.sdc
export CORE_UTILIZATION = 50
export CORE_ASPECT_RATIO = 1
export CORE_MARGIN = 2
export PLACE_DENSITY_LB_ADDON = 0.20
export TNS_END_PERCENT = 100
export SWAP_ARITH_OPERATORS = 1
export OPENROAD_HIERARCHICAL = 1
