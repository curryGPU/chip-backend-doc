# 芯片后端设计入门讲义 —— 可复现实验代码与依赖

本目录提供与讲义各章节配套的 **6 组可复现 EDA 实验**，所有讲义正文中的实测数据、时序报告片段、版图截图与对照指标均由本目录脚本在 Docker 容器内真实运行产出。

## 1. 环境与依赖

### 1.1 EDA 工具镜像（必需）

全部综合、静态时序分析（OpenSTA）及布局布线（OpenROAD-flow-scripts, ORFS）实验均基于官方预构建 Docker 镜像运行，无需在宿主机手动编译 EDA 工具：

```bash
docker pull openroad/orfs@sha256:1293f4c35c3035974dbd9cc4ef9e78796e78ccc28eb513ab1e351f24573c7490
```

本仓库验证通过的工具链版本（亦记录于 `examples/Dockerfile`）：
- **Docker 镜像**：`openroad/orfs@sha256:1293f4c35c3035974dbd9cc4ef9e78796e78ccc28eb513ab1e351f24573c7490`
- **OpenROAD**：`26Q4-2853-g93e80ffb10`（含 `+GUI` 离屏截图支持）
- **Yosys**：`0.68+post`

如需固定本地镜像标签，可执行：
```bash
docker build -t orfs-lab:local -f examples/Dockerfile .
```

### 1.2 宿主机 Python 绘图与分析依赖（可选）

仅重新生成 `figures/s*.pdf` 矢量图或转换高清版图格式时需要：
```bash
pip install -r examples/requirements.txt
# 或使用 uv:
uv pip install -r examples/requirements.txt
```
主要依赖：`matplotlib>=3.8.0`、`numpy>=1.24.0`（以及系统的 Noto Sans CJK 字体，用于中文图注渲染）。

## 2. 一键复现与单步运行

全部脚本通过 `examples/run_in_orfs.sh` 自动挂载仓库目录、以当前宿主机 UID/GID 运行并 `source /OpenROAD-flow-scripts/env.sh`。

- **一键复现全部 6 组实验**：
  ```bash
  bash examples/run_all.sh
  ```
- **单独运行某一组实验**：
  ```bash
  bash examples/01_stdcell_delay/run.sh
  bash examples/02_multiclock_sdc/run.sh
  bash examples/03_aes_pnr/run.sh
  bash examples/04_tinyrocket_sram_pnr/run.sh
  bash examples/05_timing_eco/run.sh
  bash examples/06_vortex_gpu/run.sh
  ```

运行完成后，大体积中间数据库（`examples/*/work/`、`*.odb`、`*.gds`、`*.spef`、`*.def`）保留在本地并由 `.gitignore` 忽略；轻量级实测摘要与指标 JSON 保存在 `examples/results/` 中供核查。

## 3. 实验目录与讲义章节映射

| 实验目录 | 核心内容与工艺平台 | 对应讲义章节 | 主要结果文件 |
|---|---|---|---|
| `01_stdcell_delay/` | Nangate45 / SKY130 / ASAP7 基本门特性、驱动强度权衡与两级反相器 RC 级联实测 | 第 1、2 章（`s0-01`、`s0-02`） | `results/01_stdcell_delay/summary.txt` |
| `02_multiclock_sdc/` | `asap7/ethmac` 多时钟设计漏写 vs 恢复 `set_clock_groups` 的 OpenSTA 报告对比 | 第 13 章（`s2-04-sdc`） | `results/02_multiclock_sdc/before_after.txt` |
| `03_aes_pnr/` | `nangate45/aes` 完整 RTL→GDS、高密度压测与 `layer_adjustment` 拥塞收敛对照 | 第 20、22、30 章（`s5-01`、`s6-01`、`s8-04`） | `results/03_aes_pnr/stage_summary.txt`, `congestion_compare.txt` |
| `04_tinyrocket_sram_pnr/` | `nangate45/tinyRocket`（含 `fakeram45_64x32` SRAM 宏）全流程、SRAM 路径与 PDN IR Drop 对照 | 第 19、30 章（`s4-02`、`s8-04`） | `results/04_tinyrocket_sram_pnr/stage_summary.txt`, `sram_path.rpt`, `ir_compare.txt` |
| `05_timing_eco/` | 基于 `aes` 全局布线数据库的 OCV $\pm 5\%$ 降额违例暴露与 `repair_timing` 增量 ECO 闭环 | 第 14、24 章（`s2-05`、`s7-01`） | `results/05_timing_eco/before_after_eco.txt` |
| `06_vortex_gpu/` | 开源 RISC-V GPU Vortex（Nangate45 + `read_slang`）四级渐进实验：`VX_pending_size`、`VX_multiplier`、`VX_tcu_fedp_tfr` 全流程 PnR 与 `VX_core_top` 综合/SRAM 估算/双周期 STA | 第 5、6、16、17、29 章（`s0-05`、`s0-06`、`s3-02`、`s3-03`、`s8-03`） | `results/06_vortex_gpu/ladder_summary.txt`, `tcu_stage_summary.txt`, `core_stat_summary.txt`, `core_sram_area.rpt`, `core_sta.rpt` |
