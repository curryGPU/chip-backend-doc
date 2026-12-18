# Introductory Lecture Notes on Digital IC Backend Design

Open-source lecture notes and reproducible lab suite taking readers from zero background to a complete RTL-to-GDSII digital IC physical implementation flow.

[中文](README.md) | **English**

[![Docs License: CC BY-SA 4.0](https://img.shields.io/badge/Docs%20License-CC%20BY--SA%204.0-lightgrey.svg)](LICENSE)
[![Code License: MIT](https://img.shields.io/badge/Code%20License-MIT-blue.svg)](LICENSE-CODE)
[![Built with XeLaTeX](https://img.shields.io/badge/Built%20with-XeLaTeX-008080.svg)](main.tex)
[![EDA: OpenROAD / ORFS](https://img.shields.io/badge/EDA-OpenROAD%20%2F%20ORFS-orange.svg)](examples/)

> **Language Note**: The LaTeX source files and compiled PDF ([`chip-backend-notes.pdf`](https://github.com/curryGPU/chip-backend-doc/releases/latest/download/chip-backend-notes.pdf)) are written in **Simplified Chinese**. All lab scripts in [`examples/`](examples/) run out of the box using open-source EDA Docker containers regardless of host locale.

---

## Overview

This repository provides a structured textbook-style introduction to Digital Integrated Circuit Backend Design (Physical Design & Implementation). Built around **Static Timing Analysis (STA)** as the unifying thread, it bridges foundational hardware/EDA concepts with hands-on OpenROAD / OpenSTA / Yosys experiments and a real-world multi-hundred-million-gate GPU ASIC evaluation case study (`curryGPU`).

The book spans **9 stages, 30 chapters, and 1 glossary appendix** (compiled in [`chip-backend-notes.pdf`](https://github.com/curryGPU/chip-backend-doc/releases/latest/download/chip-backend-notes.pdf)). Key highlights include:

- **End-to-End Coverage**: Moves systematically from CMOS switches, cell delay, Verilog, Linux, and Tcl all the way through synthesis, floorplanning, PDN, placement, CTS, routing, and final signoff.
- **STA-First Pedagogy**: Dedicates 5 chapters to timing paths, clock modeling, timing report dissection, SDC constraints, and Corner/OCV timing closure so readers understand *why* every physical design stage behaves the way it does.
- **Reproducible Open-Source Labs**: [`examples/`](examples/) contains 5 Docker-backed experiments (`openroad/orfs`, pinned by digest) spanning ASAP7, SkyWater sky130, and Nangate45.
- **Real GPU Case Study**: Stage 8 analyzes the hierarchical ASIC synthesis/STA evaluation flow, distributed scheduling, and boundary timing modeling of the open-source `curryGPU` project.
- **High-Density Vector Diagrams**: Diagrams and timing waveforms are authored natively in LaTeX using TikZ, PGFPlots, and CircuiTikZ, with parallel externalized caching (`tikz-cache/`) and single-chapter incremental builds.

## Reading the Notes

- **Pre-built PDF**: download [`chip-backend-notes.pdf`](https://github.com/curryGPU/chip-backend-doc/releases/latest/download/chip-backend-notes.pdf) from [Releases](https://github.com/curryGPU/chip-backend-doc/releases/latest) (built automatically by GitHub Actions).
- **Suggested Pace**: Estimated at **~4 months** at 8–10 hours per week (readers with digital logic or Linux/Tcl experience may skim Stage 0).

## Learning Roadmap & Table of Contents

| Stage | Topic | Core Focus | Est. Duration |
| :--- | :--- | :--- | :--- |
| 0. Prerequisites | Circuits & Tooling | Digital logic, delay models, flip-flops, Verilog, Linux, Tcl | 1–2 weeks |
| 1. Big Picture | Fab, Flow & Formats | IC fabrication, RTL $\to$ GDS flow overview, PDKs & EDA files | 1 week |
| 2. Static Timing Analysis ★ | Core Backend Theory | Setup/hold, clock skew/jitter, timing reports, SDC, Corner/OCV | 3 weeks |
| 3. Logic Synthesis | RTL $\to$ Gate Netlist | Synthesis principles, Yosys/DC flow, reading QoR reports | 2 weeks |
| 4. Floorplan & Power | Floorplanning & PDN | Die/core sizing, macro placement, power grid & IR drop | 2 weeks |
| 5. Placement & CTS | Placement & Clocks | Global/detailed placement, congestion, clock tree synthesis | 2 weeks |
| 6. Routing | Routing & SI | Global/detailed routing, DRC rules, parasitic extraction & SI | 1–2 weeks |
| 7. Signoff | Closure & Verification | Signoff STA/ECO, DRC/LVS/LEC, power & EM/IR reliability | 2 weeks |
| 8. Capstone Labs | OpenROAD & Case Study | OpenROAD setup, gcd/AES/tinyRocket RTL $\to$ GDS, `curryGPU` case study | 2–3 weeks |

> ★ **STA is the backbone of backend design**: nearly every optimization performed in synthesis, placement, CTS, routing, and ECO exists to achieve timing closure.

<details>
<summary><strong>Expand Full Table of Contents (30 Chapters + Glossary Appendix)</strong></summary>

- **Stage 0: Prerequisites**
  - Ch. 1: [From Switches to Logic Gates](chapters/s0-01-gates.tex) (`从开关到逻辑门`)
  - Ch. 2: [Where Delay Comes From and How to Fix Timing Violations](chapters/s0-02-delay.tex) (`延迟从哪来，时序违例怎么修`)
  - Ch. 3: [Flip-Flops, Clocks, and Sequential Logic](chapters/s0-03-flipflop.tex) (`触发器、时钟与时序逻辑`)
  - Ch. 4: [Common Digital Building Blocks](chapters/s0-04-building-blocks.tex) (`常用数字电路功能模块`)
  - Ch. 5: [Verilog Basics: Reading RTL](chapters/s0-05-verilog.tex) (`Verilog 入门：读懂 RTL`)
  - Ch. 6: [Linux and Tcl: Daily Tools for Backend Engineers](chapters/s0-06-linux-tcl.tex) (`Linux 与 Tcl：后端工程师的日常工具`)
- **Stage 1: Big Picture**
  - Ch. 7: [How Chips Are Manufactured](chapters/s1-01-how-chips-made.tex) (`芯片是怎么造出来的`)
  - Ch. 8: [Backend Flow Overview](chapters/s1-02-flow-overview.tex) (`后端流程全景`)
  - Ch. 9: [PDKs, Standard Cell Libraries, and Backend File Formats](chapters/s1-03-pdk-files.tex) (`PDK、标准单元库与后端文件`)
- **Stage 2: Static Timing Analysis (STA)**
  - Ch. 10: [STA Fundamentals: Timing Paths and Setup/Hold](chapters/s2-01-sta-basics.tex) (`STA 基础：时序路径与 setup/hold`)
  - Ch. 11: [Clocks: Latency, Skew, Jitter, and Uncertainty](chapters/s2-02-clocks.tex) (`时钟：latency、skew、jitter、uncertainty`)
  - Ch. 12: [Reading Timing Reports](chapters/s2-03-timing-report.tex) (`读懂时序报告`)
  - Ch. 13: [SDC Timing Constraints](chapters/s2-04-sdc.tex) (`SDC 时序约束`)
  - Ch. 14: [Process Corners, OCV, and Timing Fixes](chapters/s2-05-corners-ocv-fix.tex) (`工艺角、片上偏差与时序修复`)
- **Stage 3: Logic Synthesis**
  - Ch. 15: [Logic Synthesis Principles](chapters/s3-01-synthesis-principles.tex) (`逻辑综合原理`)
  - Ch. 16: [Hands-on Synthesis: Yosys and DC Flows](chapters/s3-02-synthesis-flow.tex) (`动手综合：Yosys 与 DC 流程`)
  - Ch. 17: [Reading Synthesis Reports and Case Analysis](chapters/s3-03-synthesis-reports.tex) (`读懂综合报告与案例分析`)
- **Stage 4: Floorplan & Power**
  - Ch. 18: [Floorplanning](chapters/s4-01-floorplan.tex) (`布局规划 Floorplan`)
  - Ch. 19: [Power Distribution Network and IR Drop](chapters/s4-02-power-grid.tex) (`电源网络与 IR drop`)
- **Stage 5: Placement & CTS**
  - Ch. 20: [Standard Cell Placement](chapters/s5-01-placement.tex) (`标准单元布局 Placement`)
  - Ch. 21: [Clock Tree Synthesis (CTS)](chapters/s5-02-cts.tex) (`时钟树综合 CTS`)
- **Stage 6: Routing**
  - Ch. 22: [Routing and Design Rules](chapters/s6-01-routing.tex) (`布线 Routing 与设计规则`)
  - Ch. 23: [Parasitics and Signal Integrity](chapters/s6-02-si.tex) (`寄生参数与信号完整性`)
- **Stage 7: Signoff**
  - Ch. 24: [Signoff STA and ECO](chapters/s7-01-signoff-sta-eco.tex) (`签核时序与 ECO`)
  - Ch. 25: [Physical Verification: DRC, LVS, and Formal Equivalence (LEC)](chapters/s7-02-physical-verification.tex) (`物理验证：DRC、LVS 与形式验证`)
  - Ch. 26: [Power, IR/EM, and Reliability Signoff](chapters/s7-03-power-reliability.tex) (`功耗、IR/EM 与可靠性签核`)
- **Stage 8: Capstone Practice**
  - Ch. 27: [Setting Up OpenROAD](chapters/s8-01-openroad-setup.tex) (`搭建开源后端环境 OpenROAD`)
  - Ch. 28: [Your First RTL-to-GDSII Flow](chapters/s8-02-first-flow.tex) (`第一次跑通 RTL 到 GDS`)
  - Ch. 29: [Case Study: Backend Evaluation Flow in curryGPU](chapters/s8-03-currygpu-case.tex) (`案例：curryGPU 项目的后端流程`)
  - Ch. 30: [Medium-Scale RTL-to-GDSII: AES and SRAM-Macro tinyRocket](chapters/s8-04-medium-pnr-cases.tex) (`实战进阶：中等规模 RTL 到 GDS 全流程`)
- **Appendix**
  - Appendix A: [Glossary](chapters/appendix-glossary.tex) (`术语表`)

</details>

## Companion Labs (`examples/`)

The [`examples/`](examples/) directory includes 5 reproducible experiments executed inside Docker via [`examples/run_in_orfs.sh`](examples/run_in_orfs.sh) using OpenROAD, OpenSTA, and Yosys.

| Lab Directory | Description | Platforms & Comparisons |
| :--- | :--- | :--- |
| [`01_stdcell_delay`](examples/01_stdcell_delay/) | Standard cell characterization & two-stage RC cascade delay | Nangate45 / SkyWater sky130 / ASAP7 load & drive comparison |
| [`02_multiclock_sdc`](examples/02_multiclock_sdc/) | Multi-clock `ethmac` SDC clock-group experiment | Cross-clock violations before vs. after `set_clock_groups` |
| [`03_aes_pnr`](examples/03_aes_pnr/) | `aes_cipher_top` full PnR flow & congestion study | Nangate45 default density vs. dense non-adjusted placement |
| [`04_tinyrocket_sram_pnr`](examples/04_tinyrocket_sram_pnr/) | `tinyRocket` with SRAM macros & IR drop comparison | Sparse vs. dense PDN (`pdn_sparse` vs. `pdn_dense`) |
| [`05_timing_eco`](examples/05_timing_eco/) | OCV derating violation exposure & `repair_timing` ECO loop | Before vs. after ECO repair under $\pm 5\%$ timing derate |

### Prerequisites & Running

1. **Docker Image**: Install Docker and pull the official OpenROAD Flow Scripts image (see [`examples/Dockerfile`](examples/Dockerfile)):
   ```bash
   docker pull openroad/orfs@sha256:1293f4c35c3035974dbd9cc4ef9e78796e78ccc28eb513ab1e351f24573c7490
   ```
2. **Optional Host Python** (only needed for host-side metric plotting scripts): Python `>= 3.10` with [`examples/requirements.txt`](examples/requirements.txt):
   ```bash
   pip install -r examples/requirements.txt
   ```
3. **Run Experiments**:
   ```bash
   # Run all 5 experiments end-to-end
   bash examples/run_all.sh

   # Or run a single lab (e.g. Lab 01)
   bash examples/01_stdcell_delay/run.sh
   ```
   Lightweight text summaries and metrics are stored under [`examples/results/`](examples/results/), while heavy intermediate artifacts (`work/`, `*.odb`, `*.gds`, `*.spef`, etc.) are excluded via [`.gitignore`](.gitignore).

## Building the PDF from Source

### Requirements

- **TeX Distribution**: TeX Live (2023+ recommended) with `xelatex`, `latexmk`, `ctex`, `pgfplots`, `circuitikz`, `tikz-timing`, `tcolorbox`, `listings`, and `booktabs`.
- **CJK Fonts**: [`preamble.tex`](preamble.tex) requires Noto CJK fonts (`Noto Serif CJK SC`, `Noto Sans CJK SC`, `Noto Sans Mono CJK SC`). On Ubuntu / Debian:
  ```bash
  sudo apt install fonts-noto-cjk
  ```
- **Build Tool**: GNU `make`.

### Build Commands

- **Full parallel build** (externalizes and compiles all TikZ figures in parallel, then builds `讲义.pdf`):
  ```bash
  make            # Defaults to JOBS=16; override e.g. make JOBS=32
  ```
- **Fast incremental build** (reuses `tikz-cache/` and recompiles only modified text or changed figures):
  ```bash
  make fast
  ```
- **Single-chapter fast build** (recompiles one chapter while preserving book TOC and cross-references):
  ```bash
  make ch CH=s2-01-sta-basics
  ```
- **Clean targets**:
  ```bash
  make clean        # Remove LaTeX auxiliary files (keeps tikz-cache/)
  make clean-tikz   # Clear TikZ cache to force redrawing all figures
  make help         # Show available targets
  ```

## Repository Structure

```text
.
├── main.tex              # Master LaTeX entry point (\include for all chapters)
├── preamble.tex          # Shared preamble (fonts, packages, boxes, TikZ externalization)
├── Makefile              # Parallel TikZ build, incremental build, and single-chapter rules
├── .latexmkrc            # Default XeLaTeX settings for latexmk
├── chapters/             # Chapter TeX sources (sX-YY-*.tex and appendix-glossary.tex)
├── figures/              # Externally generated figures and layout screenshots
│   └── src/              # Python plotting scripts for external figures
├── examples/             # 5 reproducible OpenROAD / OpenSTA companion labs
│   ├── Dockerfile        # Container definition based on digest-pinned openroad/orfs
│   ├── requirements.txt  # Host Python dependencies for plotting & metrics
│   ├── run_all.sh        # Runner script for all 5 labs
│   ├── run_in_orfs.sh    # Unified Docker execution wrapper
│   └── results/          # Lightweight text reports & metric summaries
├── LICENSE               # Documentation & figures license (CC BY-SA 4.0)
├── LICENSE-CODE          # Code & scripts license (MIT License)
├── README.md             # Chinese README
└── README_EN.md          # English README
```

## Contributing

Issues and Pull Requests are welcome—whether for typo fixes, technical clarifications, improved TikZ figures, or additional reproducible labs:

1. After editing chapters or figures, verify single-chapter output with `make ch CH=<chapter-name>` and run `make fast` or `make` to ensure clean cross-references across the entire document.
2. Respect [`.gitignore`](.gitignore): do not commit `tikz-cache/`, LaTeX build intermediates, or heavy EDA outputs (`examples/*/work/`, `*.odb`, `*.gds`, `*.spef`).
3. **Confidentiality Policy**: Do not submit proprietary PDK parameters, foundry rules, or NDA-restricted vendor library details. This repository exclusively references open-source PDKs (ASAP7, SkyWater sky130, FreePDK45/Nangate45, IHP SG13G2).

## License

This project uses a **dual-license** structure separating educational content from code and build scripts:

| Scope | License | Copyright | File |
| :--- | :--- | :--- | :--- |
| Lecture notes, LaTeX prose, `讲义.pdf`, READMEs, and non-script figures (`chapters/`, `main.tex`, `preamble.tex`, `figures/` non-script assets, `README*.md`) | **CC BY-SA 4.0** (Attribution-ShareAlike 4.0 International) | Copyright (c) 2026 curryGPU / zhenwei | [`LICENSE`](LICENSE) |
| Companion lab scripts, build files, and figure generation code (`examples/`, `figures/src/`, `Makefile`, `.latexmkrc`) | **MIT License** | Copyright (c) 2026 curryGPU / zhenwei | [`LICENSE-CODE`](LICENSE-CODE) |

> **Third-Party Notice**: External open-source tools and PDKs referenced or used in the labs (OpenROAD / OpenROAD-flow-scripts, Yosys, OpenSTA, ASAP7, SkyWater sky130, FreePDK45 / Nangate45, IHP SG13G2) remain governed by their respective upstream licenses.

## Acknowledgements

Special thanks to [The OpenROAD Project](https://github.com/The-OpenROAD-Project), [YosysHQ](https://github.com/YosysHQ), [OpenSTA](https://github.com/parallaxsw/OpenSTA), and the open-source PDK communities for making reproducible digital IC physical design education accessible to everyone.
