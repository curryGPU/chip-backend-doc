# 芯片后端设计入门讲义

从零基础到跑通完整数字芯片后端流程（RTL $\to$ GDSII）的开源中文讲义与可复现实验仓库。

**中文** | [English](README_EN.md)

[![Docs License: CC BY-SA 4.0](https://img.shields.io/badge/Docs%20License-CC%20BY--SA%204.0-lightgrey.svg)](LICENSE)
[![Code License: MIT](https://img.shields.io/badge/Code%20License-MIT-blue.svg)](LICENSE-CODE)
[![Built with XeLaTeX](https://img.shields.io/badge/Built%20with-XeLaTeX-008080.svg)](main.tex)
[![EDA: OpenROAD / ORFS](https://img.shields.io/badge/EDA-OpenROAD%20%2F%20ORFS-orange.svg)](examples/)

---

## 项目简介

本讲义面向希望系统学习数字集成电路后端设计（Physical Design / Implementation）的读者，由零基础前置知识出发，以**静态时序分析**（STA）为主线串联逻辑综合、布局规划、电源网络、标准单元布局、时钟树综合、布线及签核全流程，并结合开源 EDA 工具链（OpenROAD / ORFS、Yosys、OpenSTA）与真实 GPU 项目案例完成闭环实战。

全书共 **9 个阶段、30 章 + 1 篇术语表附录**（编译成 [`chip-backend-notes.pdf`](https://github.com/curryGPU/chip-backend-doc/releases/latest/download/chip-backend-notes.pdf)），主要特色包括：

- **全流程贯通**：涵盖从 CMOS 开关、门延迟、Verilog/Linux/Tcl 基础到 RTL $\to$ GDSII 签核交付的完整知识体系。
- **以 STA 为核心**：用 5 个独立章节深入拆解时序路径、时钟建模、时序报告阅读、SDC 约束及 Corner/OCV 时序修复，解释后端各阶段优化的本质动机。
- **可复现配套实验**：[`examples/`](examples/) 提供 6 组基于 Docker (固定 digest 的 `openroad/orfs`) 的对照实验，涵盖 ASAP7、SkyWater sky130 与 Nangate45 等开源工艺平台。
- **真实开源 GPU 案例**：第 8 阶段专章剖析开源 RISC-V GPU 项目 Vortex（Apache 2.0）的 `read_slang` 分层综合、SRAM 黑盒估算、限界 ABC 映射、OpenSTA 分析与全流程 PnR 实践。
- **原生矢量排版**：使用 LaTeX + TikZ / PGFPlots / CircuiTikZ 绘制结构图与时序波形，并支持按章节并行缓存（`tikz-cache/`）与单章快速增量编译。

## 获取与阅读

## 获取与阅读

- **在线阅读**：<https://currygpu.github.io/chip-backend-doc/>（由 `make gitbook` 生成的 [`gitbook/`](gitbook/) 经 GitHub Actions 发布；也可直接用 GitBook Git Sync 导入）。
- **直接阅读成品 PDF**：从 [Releases](https://github.com/curryGPU/chip-backend-doc/releases/latest) 下载 [`chip-backend-notes.pdf`](https://github.com/curryGPU/chip-backend-doc/releases/latest/download/chip-backend-notes.pdf)（每个版本由 [`scripts/release.sh`](scripts/release.sh) 编译发布）。
- **建议学习节奏**：按每周投入 8–10 小时估算，全书学习与实验约需 **4 个月**（可根据背景跳过阶段 0 的部分基础章节）。

## 学习路线与目录

| 阶段 | 主题 | 核心内容 | 建议时长 |
| :--- | :--- | :--- | :--- |
| 0. 前置基础 | 电路与工具准备 | 数字电路、延迟模型、触发器、Verilog、Linux、Tcl | 1–2 周 |
| 1. 全景认识 | 制造、流程与文件 | 芯片制造、RTL $\to$ GDS 流程全景、PDK 与各类交换文件 | 1 周 |
| 2. 静态时序分析 STA ★ | 后端核心理论 | setup/hold、时钟特性、时序报告、SDC、Corner/OCV 修复 | 3 周 |
| 3. 逻辑综合 | RTL $\to$ 门级网表 | 综合原理、DC / Genus / Yosys 流程、面积与时序报告分析 | 2 周 |
| 4. 布局规划与电源 | Floorplan 与 PDN | Die/Core 规划、Macro 摆放、电源网络与 IR Drop | 2 周 |
| 5. 布局与时钟树 | Placement 与 CTS | 全局/详细布局、拥塞分析、时钟树综合与 skew 优化 | 2 周 |
| 6. 布线 | Routing 与 SI | 全局/详细布线、DRC 规则、寄生提取与串扰分析 | 1–2 周 |
| 7. 签核 | Signoff 与验证 | Signoff STA/ECO、DRC/LVS/LEC 形式验证、功耗与 EM/IR | 2 周 |
| 8. 综合实战 | 开源流程与项目剖析 | OpenROAD 环境搭建、跑通 gcd/AES/tinyRocket、Vortex 开源 GPU 案例 | 2–3 周 |

> ★ **STA 是后端最核心的部分**：后续综合、布局、CTS、布线与 ECO 阶段所做的大多数优化几乎都是为了实现时序收敛。

<details>
<summary><strong>展开查看完整章节目录（30 章 + 附录）</strong></summary>

- **前置基础（Part 0）**
  - 第 1 章：[从开关到逻辑门](chapters/s0-01-gates.tex)
  - 第 2 章：[延迟从哪来，时序违例怎么修](chapters/s0-02-delay.tex)
  - 第 3 章：[触发器、时钟与时序逻辑](chapters/s0-03-flipflop.tex)
  - 第 4 章：[常用数字电路功能模块](chapters/s0-04-building-blocks.tex)
  - 第 5 章：[Verilog 入门：读懂 RTL](chapters/s0-05-verilog.tex)
  - 第 6 章：[Linux 与 Tcl：后端工程师的日常工具](chapters/s0-06-linux-tcl.tex)
- **全景认识（Part 1）**
  - 第 7 章：[芯片是怎么造出来的](chapters/s1-01-how-chips-made.tex)
  - 第 8 章：[后端流程全景](chapters/s1-02-flow-overview.tex)
  - 第 9 章：[PDK、标准单元库与后端文件](chapters/s1-03-pdk-files.tex)
- **静态时序分析 STA（Part 2）**
  - 第 10 章：[STA 基础：时序路径与 setup/hold](chapters/s2-01-sta-basics.tex)
  - 第 11 章：[时钟：latency、skew、jitter、uncertainty](chapters/s2-02-clocks.tex)
  - 第 12 章：[读懂时序报告](chapters/s2-03-timing-report.tex)
  - 第 13 章：[SDC 时序约束](chapters/s2-04-sdc.tex)
  - 第 14 章：[工艺角、片上偏差与时序修复](chapters/s2-05-corners-ocv-fix.tex)
- **逻辑综合（Part 3）**
  - 第 15 章：[逻辑综合原理](chapters/s3-01-synthesis-principles.tex)
  - 第 16 章：[动手综合：DC、Genus 与 Yosys 流程](chapters/s3-02-synthesis-flow.tex)
  - 第 17 章：[读懂综合报告与案例分析](chapters/s3-03-synthesis-reports.tex)
- **布局规划与电源（Part 4）**
  - 第 18 章：[布局规划 Floorplan](chapters/s4-01-floorplan.tex)
  - 第 19 章：[电源网络与 IR drop](chapters/s4-02-power-grid.tex)
- **布局与时钟树（Part 5）**
  - 第 20 章：[标准单元布局 Placement](chapters/s5-01-placement.tex)
  - 第 21 章：[时钟树综合 CTS](chapters/s5-02-cts.tex)
- **布线（Part 6）**
  - 第 22 章：[布线 Routing 与设计规则](chapters/s6-01-routing.tex)
  - 第 23 章：[寄生参数与信号完整性](chapters/s6-02-si.tex)
- **签核（Part 7）**
  - 第 24 章：[签核时序与 ECO](chapters/s7-01-signoff-sta-eco.tex)
  - 第 25 章：[物理验证：DRC、LVS 与形式验证](chapters/s7-02-physical-verification.tex)
  - 第 26 章：[功耗、IR/EM 与可靠性签核](chapters/s7-03-power-reliability.tex)
- **综合实战（Part 8）**
  - 第 27 章：[搭建开源后端环境 OpenROAD](chapters/s8-01-openroad-setup.tex)
  - 第 28 章：[第一次跑通 RTL 到 GDS](chapters/s8-02-first-flow.tex)
  - 第 29 章：[案例：开源 GPU Vortex 的后端流程与分层实战](chapters/s8-03-vortex-case.tex)
  - 第 30 章：[实战进阶：中等规模 RTL 到 GDS 全流程（AES 与带 SRAM 宏的 Rocket 核）](chapters/s8-04-medium-pnr-cases.tex)
- **附录**
  - 附录 A：[术语表](chapters/appendix-glossary.tex)

</details>

## 配套实验（`examples/`）

[`examples/`](examples/) 目录提供 6 组可一键复现的开源后端实验，脚本通过 [`examples/run_in_orfs.sh`](examples/run_in_orfs.sh) 在容器内统一调用 OpenROAD / OpenSTA / Yosys。

| 实验目录 | 实验内容 | 涉及平台与关键对照 |
| :--- | :--- | :--- |
| [`01_stdcell_delay`](examples/01_stdcell_delay/) | 标准单元门特性与两级级联 RC 延迟实测 | Nangate45 / SkyWater sky130 / ASAP7 负载与驱动对照 |
| [`02_multiclock_sdc`](examples/02_multiclock_sdc/) | 多时钟 `ethmac` SDC 时钟组对比 | 缺少与保留 `set_clock_groups` 前后的跨时钟域违例对比 |
| [`03_aes_pnr`](examples/03_aes_pnr/) | `aes_cipher_top` 全流程 PnR 与拥塞密度对照 | Nangate45 默认密度 vs. 高密度无拥塞调整方案 |
| [`04_tinyrocket_sram_pnr`](examples/04_tinyrocket_sram_pnr/) | 带 SRAM 宏单元的 `tinyRocket` 全流程与 IR Drop 对照 | 稀疏电源网络 vs. 致密电源网络（`pdn_sparse` / `pdn_dense`） |
| [`05_timing_eco`](examples/05_timing_eco/) | OCV 降额暴露违例与 `repair_timing` ECO 闭环 | 施加 $\pm 5\%$ timing derate 后的修复前/后对比 |
| [`06_vortex_gpu`](examples/06_vortex_gpu/) | 开源 RISC-V GPU Vortex 四级渐进实验（`read_slang`） | Nangate45：`VX_pending_size`、`VX_multiplier`、`VX_tcu_fedp_tfr` 全流程 PnR 及 `VX_core_top` 综合/SRAM/双周期 STA |

### 环境依赖与运行方式

1. **核心依赖**：安装 Docker 并拉取官方 OpenROAD Flow Scripts 镜像（详见 [`examples/Dockerfile`](examples/Dockerfile)）：
   ```bash
   docker pull openroad/orfs@sha256:1293f4c35c3035974dbd9cc4ef9e78796e78ccc28eb513ab1e351f24573c7490
   ```
2. **可选依赖**（仅用于在宿主机运行汇总与矢量绘图脚本）：Python `>= 3.10`，安装 [`examples/requirements.txt`](examples/requirements.txt)：
   ```bash
   pip install -r examples/requirements.txt
   ```
3. **运行实验**：
   ```bash
   # 一键复现全部 6 组实验
   bash examples/run_all.sh

   # 或单独运行某一组实验（例如实验 01）
   bash examples/01_stdcell_delay/run.sh
   ```
   各实验的轻量文本报告与指标汇总保存在 [`examples/results/`](examples/results/) 下，大型中间数据库与版图文件（`work/`、`*.odb`、`*.gds`、`*.spef` 等）已在 [`.gitignore`](.gitignore) 中忽略。

## 从源码编译讲义

### 环境要求

- **TeX 发行版**：TeX Live（推荐 2023 及以上），需包含 `xelatex`、`latexmk` 以及 `ctex`、`pgfplots`、`circuitikz`、`tikz-timing`、`tcolorbox`、`listings`、`booktabs` 等宏包。
- **中文字体**：[`preamble.tex`](preamble.tex) 指定使用 Noto CJK 系列字体（`Noto Serif CJK SC`、`Noto Sans CJK SC`、`Noto Sans Mono CJK SC`），Ubuntu / Debian 可通过以下命令安装：
  ```bash
  sudo apt install fonts-noto-cjk
  ```
- **构建工具**：GNU `make`。

### 编译命令

- **首次 / 并行全量编译**（自动多核并行外置编译所有 TikZ 配图并生成 `讲义.pdf`）：
  ```bash
  make            # 默认 JOBS=16，可按 CPU 核数调整，例如 make JOBS=32
  ```
- **日常增量编译**（仅重编改动文字或改动插图，复用已有 `tikz-cache/`）：
  ```bash
  make fast
  ```
- **单章快速编译**（编辑单个章节时仅编译该章，保留全书目录与交叉引用编号）：
  ```bash
  make ch CH=s2-01-sta-basics
  ```
- **清理构建产物**：
  ```bash
  make clean        # 清理 LaTeX 临时辅助文件（保留 tikz-cache/）
  make clean-tikz   # 清空 TikZ 缓存并强制重绘全部配图
  make help         # 查看所有构建目标说明
  ```

## 目录结构

```text
.
├── main.tex              # 讲义主入口，按 9 个阶段 \include 各章
├── preamble.tex          # 公共导言区（字体、宏包、方框环境与 TikZ 外置缓存配置）
├── Makefile              # 并行 TikZ 编译、增量编译与单章编译规则
├── .latexmkrc            # latexmk 默认 XeLaTeX 编译配置
├── chapters/             # 各章 LaTeX 源码（sX-YY-*.tex 与 appendix-glossary.tex）
├── figures/              # 外部生成图表与版图截图
│   └── src/              # 外部图表 Python 绘图脚本
├── examples/             # 6 组可复现 OpenROAD / OpenSTA 配套实验
│   ├── Dockerfile        # 实验容器环境定义（基于固定 digest 的 openroad/orfs）
│   ├── requirements.txt  # 宿主机 Python 绘图与汇总依赖
│   ├── run_all.sh        # 一键运行全部 5 组实验
│   ├── run_in_orfs.sh    # 容器化统一执行封装脚本
│   └── results/          # 各实验轻量级报告与指标汇总
├── LICENSE               # 文档与插图开源协议（CC BY-SA 4.0）
├── LICENSE-CODE          # 代码与脚本开源协议（MIT License）
├── README.md             # 中文说明文档
└── README_EN.md          # 英文说明文档
```

## 参与贡献

欢迎通过 Issue 或 Pull Request 参与改进本讲义（包括勘误修正、图示优化、实验脚本完善或补充案例）：

1. 修改讲义文本或 TikZ 配图后，建议先使用 `make ch CH=<章节名>` 快速校验单章效果，再运行 `make fast` 或 `make` 确认全书无编译错误与引用断裂。
2. 请遵守 [`.gitignore`](.gitignore) 约定，勿将 `tikz-cache/`、LaTeX 临时文件或 `examples/*/work/`、`*.odb`、`*.gds`、`*.spef` 等大型实验中间产物提交至版本库。
3. **保密合规声明**：请勿在 Issue、PR 或讲义内容中提交任何受 NDA 保护的商业 PDK 数据、工艺规则或专有库参数；本仓库仅引用开源公开工艺（ASAP7、SkyWater sky130、FreePDK45/Nangate45、IHP SG13G2 等）。

## 开源协议

本项目采用**文档与代码双协议**模式发布：

| 内容范围 | 适用协议 | 版权声明 | 协议全文 |
| :--- | :--- | :--- | :--- |
| 讲义正文、LaTeX 源码、`讲义.pdf`、说明文档及非脚本插图（`chapters/`、`main.tex`、`preamble.tex`、`figures/` 非脚本资产、`README*.md`） | **CC BY-SA 4.0**（署名-相同方式共享 4.0 国际） | Copyright (c) 2026 curryGPU / zhenwei | [`LICENSE`](LICENSE) |
| 配套实验脚本、构建配置与绘图代码（`examples/`、`figures/src/`、`Makefile`、`.latexmkrc`） | **MIT License** | Copyright (c) 2026 curryGPU / zhenwei | [`LICENSE-CODE`](LICENSE-CODE) |

> **第三方声明**：仓库中提及或调用的第三方开源工具与工艺库（OpenROAD / OpenROAD-flow-scripts、Yosys、OpenSTA、ASAP7、SkyWater sky130、FreePDK45 / Nangate45、IHP SG13G2 等）均遵循其各自上游项目的开源许可协议。

## 致谢

感谢 [The OpenROAD Project](https://github.com/The-OpenROAD-Project)、[YosysHQ](https://github.com/YosysHQ)、[OpenSTA](https://github.com/parallaxsw/OpenSTA) 以及各大开源 PDK 社区，为数字芯片后端学习与教学提供了开放、可复现的工具链与工艺平台。
