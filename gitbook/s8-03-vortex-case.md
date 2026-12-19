# 案例：开源 GPU Vortex 的后端流程与分层实战

{% hint style="info" %}
**本课目标**

  - 了解开源 RISC-V GPGPU 项目 Vortex（Apache 2.0）的硬件架构与三条实现路线（FPGA、开源 ASIC `hw/syn/yosys/`、商业 `hw/syn/synopsys/`）；

  - 掌握 `read_slang` 解析现代 SystemVerilog、SRAM 黑盒防折叠与面积估算、ICG 映射、限界 ABC 映射脚本以及面向 OpenSTA 的网表清洗流程；

  - 通过配套实验 `examples/06_vortex_gpu/` 亲手复现四级渐进路线：`VX_pending_size` $$\to$$ `VX_multiplier` $$\to$$ `VX_tcu_fedp_tfr`（完整 RTL$$\to$$GDS）$$\to$$ `VX_core_top`（分层综合与双周期 OpenSTA）。

{% endhint %}

前两章基于小规模 `gcd` 演示了标准 ORFS 流程。本章转向真实的开源 RISC-V GPU 项目 <strong>Vortex</strong>（<https://github.com/vortexgpgpu/vortex>，Apache License 2.0，本书实验固定提交 `15a81813`），剖析其开源 ASIC 综合与 STA 流程，并在本仓库的 `openroad/orfs` 容器中提供一套无需任何私有代码或商业 PDK 即可一键复现的四级 GPU 后端实验。

{% hint style="warning" %}
**关键点**

本章所有数据、报告摘录与版图截图均由 `bash examples/06_vortex_gpu/run.sh` 在 Nangate45 开源工艺平台上实测生成，轻量级结果保存在 `examples/results/06_vortex_gpu/` 中供逐行核查。

{% endhint %}

## 全景：Vortex 项目的三条硬件实现路线

Vortex 是一套全栈开源 RISC-V SIMT/GPGPU 架构，RTL 位于 `hw/rtl/`（含核流水线 `core/`、缓存 `cache/`、存储 `mem/`、张量核心 `tcu/`、公共基础库 `libs/` 与接口 `interfaces/`）。其硬件后端流程目录 `hw/syn/` 可归纳为三条路线（图 29.1）：

![](assets/s8-03-vortex-case-1.svg)

*图 29.1　Vortex 仓库 `hw/syn/` 中的三条硬件实现路线（根据上游目录结构归纳）*

  - <strong>路线 A（开源 ASIC 综合与 STA）</strong>：位于 `hw/syn/yosys/`，支持 `PDK=asap7`（默认 800 MHz）与 `PDK=nangate45`，自带黑盒 SRAM 估算脚本 `sram_cost.py`、ICG 映射规则与逐端点时序提取脚本 `sta_endpoints.tcl`。

  - <strong>路线 B（通用商业流程）</strong>：位于 `hw/syn/synopsys/`，其中的 `project.tcl` 与 `run_icc2.tcl` 将工艺库与设计完全解耦，通过环境变量注入 `LIB_TGT`/`MEM_LIBS` 与 `SDC_FILE`。

  - <strong>路线 C（FPGA 流程）</strong>：面向 Xilinx Vivado/Vitis 与 Altera Quartus，与开源 ASIC 路线共享 `hw/syn/dut/catalog.mk` 风格的 DUT 分层定义。

{% hint style="success" %}
**和后端的联系**

对照前两章：ORFS 直接面向单模块 RTL$$\to$$GDS 全流程，而大型 GPU 在高频迭代期通常会并行维护“快速综合 + STA 回归门禁”（路线 A）与“代表性计算单元全流程 PnR 验证”（本章 `VX_tcu_fedp_tfr` 实验），在研发速度与物理可信度之间取得平衡。

{% endhint %}

## 配置生成与分模块 DUT 入口

Vortex 使用 TOML 集中管理架构参数：根目录下的 `VX_config.toml`（核数、warp 数、thread 数、指令扩展、缓存容量、TCU 类型等）与 `VX_types.toml`（地址映射与类型宽度）经 `ci/gen_config.py` 编译生成 Verilog 头文件 `VX_config.vh` 与 `VX_types.vh`：

``` bash
XLEN=32 python3 ci/gen_config.py \
  --config VX_config.toml --output gen_inc_core/VX_config.vh \
  --format verilog --resolved \
  -DVX_CFG_XLEN=32 -DVX_CFG_XLEN_32 \
  -DVX_CFG_NUM_CLUSTERS=1 -DVX_CFG_NUM_CORES=1 \
  -DVX_CFG_NUM_WARPS=4 -DVX_CFG_NUM_THREADS=4 \
  -DVX_CFG_EXT_F_DISABLE -DSYNTHESIS -DASIC -DYOSYS -DNDEBUG
```

与全芯片一次性综合相比，Vortex 的 `hw/syn/yosys/dut/catalog.mk` 将整颗 GPU 拆成独立的 DUT 目录（表 29.1），通过 `hw/syn/yosys/Makefile` 统一调度。

<div id="s8-03:tab-duts">

| DUT 名称   | 顶层模块               | 用途与典型配置                           |
| :------- | :----------------- | :-------------------------------- |
| `cache`  | `VX_cache_top`     | 单独评估缓存控制与 SRAM 黑盒                 |
| `lmem`   | `VX_lmem_unit_top` | 本地共享存储（scratchpad）与多 bank 仲裁      |
| `tcu`    | `VX_tcu_unit_top`  | 张量计算单元（关标量 FPU，开 TFR 型 TCU）       |
| `core`   | `VX_core_top`      | 独立 GPU 计算核（含取指、译码、发射、执行、LSU、lmem） |
| `top`    | `Vortex_gpu`       | 多核系统顶层（含原子操作与虚存）                  |
| `vortex` | `Vortex`           | 全芯片集成（耗时数小时，仅夜间回归运行）              |

Vortex `hw/syn/yosys/dut/catalog.mk` 中的部分代表性 DUT 与默认目标

</div>

## 剖析 `hw/syn/yosys/run_synth.sh`

`hw/syn/yosys/run_synth.sh` 是 Vortex 开源 ASIC 流程的核心驱动脚本，图 29.2 概括了其主要阶段与五个关键工程防护设计。

![](assets/s8-03-vortex-case-2.svg)

*图 29.2　Vortex 开源 ASIC 综合与 STA 流水线（根据 `hw/syn/yosys/run_synth.sh` 整理）*

1.  <strong>用 `read_slang` 直接解析现代 SystemVerilog</strong>。本仓库锁定的 `openroad/orfs` 镜像内置 Yosys 0.68+post，已原生编入 `read_slang`（支持 IEEE 1800-2017/2023）。只需在 ORFS 配置中设置 `SYNTH_HDL_FRONTEND = slang` 并补齐 `VERILOG_DEFINES`（注意 ORFS 已自动追加 `-D SYNTHESIS –keep-hierarchy –compat=vcs –ignore-assertions`），即可零修改解析 Vortex 的 `package`、`interface` 与 `struct`。

2.  <strong>SRAM 黑盒隔离与参数位宽防折叠</strong>。在 `-D ASIC` 宏下，`VX_dp_ram` 与 `VX_sp_ram` 会将大容量同步存储例化为 `VX_dp_ram_asic` / `VX_sp_ram_asic` 黑盒。由于 `read_slang` 会把同名不同参数黑盒的端口位宽折叠到第一个实例的宽度，脚本在展开后专门执行 `setparam -unset WSELW` 与 `read_verilog -sv -lib` 重新声明参数化黑盒存根。随后 `sram_cost.py` 从综合 JSON 网表扫描各实例读写端口位宽并估算宏面积。

3.  <strong>时钟门控精确映射（ICG）</strong>。RTL 的 `VX_clockgate_asic`（行为级锁存器 + 与门）先保留黑盒，再经 `hw/syn/libs/icg/nangate45.v` 执行 `techmap` 映射为 `CLKGATETST_X1`（ASAP7 则映射到对应工艺库 ICG 单元），避免工具用分立锁存器与与门拼接产生额外偏斜。

4.  <strong>限界 ABC 映射脚本</strong>。Yosys 默认的 `abc -liberty` 流程包含 `scorr`、`&dch` 与 `retime` 等无运行时间上界的顺序优化遍。Vortex 源码注释记录：一个含 517 914 个触发器的图形模块在默认脚本下运行超过 16 小时仍未结束；改用精简脚本（`strash; &get -n; &nf {D}; &put; buffer; upsize; dnsize; stime -p`）后不到 4 分钟即完成映射且满足同样时序目标。

5.  <strong>面向 OpenSTA 的网表清洗与端点提取</strong>。Yosys 新版本在写出网表时会保留线网上的 `signed` 关键字，且黑盒实例上可能带有 `#(...)` 参数列表，这两者均会导致 OpenSTA 解析报错（如 `STA-0171`）。因此进入 OpenSTA 前需先剥离这两类语法，再调用 `sta_endpoints.tcl` 遍历全层次触发器 `D` 端导出 CSV 格式的 slack 汇总。

## 实测解读：最小单核 `VX_core_top` 综合与双周期 STA

在 `examples/06_vortex_gpu/run.sh` 的第 4 级中，我们在 Nangate45 上综合了一个最小 RV32IM 单核 `VX_core_top`（`NUM_CORES=1`、`NUM_WARPS=4`、`NUM_THREADS=4`、关闭 F/D/C/A/TCU 扩展，保留层次结构）。Yosys 全流程仅耗时 <strong>49.3 秒</strong>、峰值内存 <strong>477.3 MB</strong>。

### 面积分解与 SRAM 宏清单

综合报告 `examples/results/06_vortex_gpu/ladder_summary.txt` 显示：`VX_core_top` 共包含 <strong>159 667 个标准单元</strong>（其中触发器 <strong>33 472 个</strong>），纯逻辑面积为 <strong>343 713.5 $$\mu$$m$$^2$$</strong>（时序单元占 <strong>44.0%</strong>）。图 29.3 列出了含子模块面积最大的代表性模块，可见内部未达 SRAM 宏阈值的小容量队列（`dispatcher` FIFO、`cta_ctx_ram`、`lsu req_queue`）以及四个 32$$\times$$32 乘法器占据了主要面积。

![](assets/s8-03-vortex-case-3.svg)

*图 29.3　`VX_core_top` 实测面积前列的子模块（数据取自 `examples/results/06_vortex_gpu/core_stat_summary.txt`）*

表 29.2 汇总了 `sram_cost.py` 从 JSON 网表中识别出的全部 9 个 SRAM 黑盒宏（共 163 840 位 = <strong>20.00 KiB</strong>）。

<div id="s8-03:tab-sram">

| 黑盒类型                |   深度 $$\times$$ 位宽 |                实例数 |                       单宏容量 |  `est` ($$\mu$$m$$^2$$/宏) | `tiled` ($$\mu$$m$$^2$$/宏) |
| :------------------ | -----------------: | -----------------: | -------------------------: | ------------------------: | :------------------------: |
| `VX_sp_ram_asic`    | $$1024 \times 32$$ |                  4 |                   4.00 KiB |                   3 376.8 |          1 311.0           |
| `VX_dp_ram_asic`    |  $$256 \times 64$$ |                  1 |                   2.00 KiB |                   1 738.4 |           747.4            |
| `VX_dp_ram_asic`    |  $$32 \times 128$$ |                  4 |                   0.50 KiB |                     509.6 |          1 494.8           |
| <strong>合计</strong> |                  — | <strong>9</strong> | <strong>20.00 KiB</strong> | <strong>17 284.0</strong> | <strong>11 970.6</strong>  |

`VX_core_top` SRAM 黑盒清单与面积估算（取自 `examples/results/06_vortex_gpu/core_sram_area.rpt`）

</div>

{% hint style="danger" %}
**常见误区**

`core_sram_area.rpt` 中 `est` 为按位面积常数（0.1 $$\mu$$m$$^2$$/bit + 100 $$\mu$$m$$^2$$ 开销）的粗估，`tiled` 为脚本内置 ASAP7 存储器拼块参考模型；二者均仅用于架构对比，真实流片与 Floorplan 必须以目标工艺存储器编译器生成的 `.lef`/`.lib` 为准。

{% endhint %}

### 双周期 OpenSTA 与跨模块未缓冲瓶颈

剥离黑盒参数并生成匹配的占位 `dummy_sram.lef` 后，我们在 OpenROAD 内嵌 OpenSTA 上分别以 <strong>5.0 ns</strong>（200 MHz）与 <strong>1.25 ns</strong>（800 MHz）运行分析（见 `examples/results/06_vortex_gpu/core_sta.rpt`），实测结果如下：

| 时钟周期             | setup WNS (ns) |  setup TNS (ns) | hold WNS (ns) |
| :--------------- | -------------: | --------------: | ------------: |
| 5.0 ns（200 MHz）  |     $$-1.425$$ |  $$-1\,420.09$$ |     $$+0.08$$ |
| 1.25 ns（800 MHz） |     $$-5.175$$ | $$-39\,687.93$$ |     $$+0.08$$ |

展开最差路径可以看到一个极具教学价值的真实工程现象（节选自 `core_sta.rpt`）：

    Startpoint: .../alu_block/muldiv_unit/rsp_buf/.../_1766_/CK (DFF_X1)
    Endpoint:   .../issue_slice/dispatcher/g_buffers[0]/.../_3672_/D (DFF_X1)
       0.944    0.944 ^ .../rsp_buf/.../_1766_/Q (DFF_X1)
       0.082    1.026 ^ .../rsp_buf/_000_/ZN (AND2_X1)
       0.009    1.035 v .../muldiv_unit/_202_/ZN (INV_X1)
       4.479    5.514 ^ .../muldiv_unit/_203_/ZN (NAND2_X1)
       ...
                6.384   data arrival time

仅 `muldiv_unit/_203_` 一个 `NAND2_X1` 就产生了高达 <strong>4.479 ns</strong> 的单元延迟（占整条路径 6.384 ns 的 70%）！原因在于我们在本级实验保留了层次边界，Yosys/ABC 只在单个子模块内部执行缓冲插入，未能对跨模块的高扇出握手控制线插缓冲器；而在先前打平的综合测试中，消除这一高扇出瓶颈后，`VX_core_top` 的纯逻辑关键路径位于 `VX_multiplier` 内部（到达时间仅约 1.75 ns）。

此外，`core_sta.rpt` 开头还打印了若干条 `STA-0200` 警告（例如 `port raddr size 1 does not match net size 5`）：这是因为 OpenROAD 直接读取未附带模块定义的 `VX_core_top_sta.v` 时，把同名不同参数黑盒的位宽按占位 LEF 与首个实例进行了校验对齐。若需对整核跑通带真实宏的物理布局布线，工程上应为 3 种 SRAM 规格分别例化独立命名的 `fakeram45_` 宏（与上一章 `tinyRocket` 的做法一致）。

## 实测全流程：`VX_tcu_fedp_tfr` 的 RTL$$\to$$GDS 实现

为了在教学实验预算内跑通真实的 GPU 计算核心全流程物理实现，我们在 `examples/06_vortex_gpu/tcu_config.mk` 中选取 Vortex 自包含的张量点积引擎 `VX_tcu_fedp_tfr`（TFR 型 FP16 点积流水线，无需任何第三方子模块），在 Nangate45 上以 <strong>2.0 ns</strong>（500 MHz）、IO 延迟 10%（0.2 ns）、`CORE_UTILIZATION=50` 完成从 RTL 到 GDS 的全部六个阶段。

32 核容器实测总耗时仅 <strong>1 分 38 秒</strong>、峰值内存 <strong>754.7 MB</strong>，各阶段指标如表 29.3（详见 `examples/results/06_vortex_gpu/tcu_stage_summary.txt`）。

<div id="s8-03:tab-tcu-stages">

| 阶段              | 逻辑单元数 | 逻辑面积 ($$\mu$$m$$^2$$) |  利用率  |   WNS / TNS    |                      关键指标                       |  |
| :-------------- | :---: | :-------------------: | :---: | :------------: | :---------------------------------------------: | :- |
| `1_synth`       | 6 886 |       12 205.4        |   —   |       —        |                  633 DFFs，0 黑盒                  |  |
| `2_1_floorplan` | 6 886 |       12 207.5        | 50.4% |    TNS = 0     |          Core 24 240.8 $$\mu$$m$$^2$$           |  |
| `3_3_place_gp`  | 7 458 |       12 539.5        | 51.7% |    TNS = 0     |             估算 HPWL 61 972 $$\mu$$m             |  |
| `3_5_place_dp`  | 7 460 |       12 542.4        | 51.7% |    TNS = 0     |            合法化 HPWL 67 262 $$\mu$$m             |  |
| `4_1_cts`       | 7 645 |       12 741.9        | 52.6% |    TNS = 0     |                  skew 10.4 ps                   |  |
| `5_1_grt`       | 7 645 |       12 741.9        | 52.6% |    TNS = 0     |             GRT 线长 121 980 $$\mu$$m             |  |
| `5_2_route`     | 7 645 |       12 741.9        | 52.6% |       —        | DRT 线长 77 074 $$\mu$$m，DRC = <strong>0</strong> |  |
| `6_report`      | 7 645 |       12 741.9        | 52.6% | $$+0.249$$ / 0 |          hold $$+0.081$$ ns，功耗 6.06 mW          |  |

Nangate45 `VX_tcu_fedp_tfr` 全流程六阶段实测指标

</div>

其中详细布线在第 0 轮产生 1394 个初始 DRC，仅经 4 轮迭代即清零（1394 $$\to$$ 396 $$\to$$ 349 $$\to$$ 4 $$\to$$ <strong>0</strong>），天线违例为 0；最终时钟偏斜仅 <strong>9.75 ps</strong>。最差 setup 路径（`tcu_timing_path.rpt`）起自对齐流水寄存器 `pipe_aln`，经多级进位保留加法器与 `AOI21`/`OAI21` 链到达累加寄存器 `pipe_acc`，数据到达时间 1.880 ns、要求时间 2.129 ns，裕量 <strong>+0.249 ns</strong>（MET）。计入 7 823 个填充单元后版图总实例数为 15 468 个。图 29.4 展示了 OpenROAD GUI 导出的真实布线版图。

![](assets/s8-03-vortex-tcu-layout.jpg)

*图 29.4　Nangate45 `VX_tcu_fedp_tfr` 完成详细布线后的真实 OpenROAD 版图视图（隐藏电源网络，可见标准单元行与多层信号互连）*

## 真实案例

{% hint style="info" %}
**案例：Vortex 开源 GPU——先综合一个小配置**

Vortex 在 MICRO 2021 发表（<em>Vortex: Extending the RISC-V ISA for GPGPU and 3D-Graphics</em>）。它主要在 FPGA 上开展原型验证，但论文提到：开发早期团队选用一个 15 nm 教学单元库综合了“单核、8 个 wavefront、每波前 4 个线程”的小配置，得到 300 MHz、46.8 mW 的参考设计。

对后端工程师的启示：GPU 高度依赖同构计算单元的大规模复制。评估后端可行性时，<strong>应优先选取最小可复制基元</strong>（如本章的 `VX_multiplier` 或 `VX_tcu_fedp_tfr`）摸清耗时、面积与时序特征，再向整核或集群外推，避免一上来就对整芯跑扁平流程而长时间阻塞。

来源：B. Tine 等，<em>Vortex: Extending the RISC-V ISA for GPGPU and 3D-Graphics</em>，MICRO 2021（arXiv:2110.10857）。

{% endhint %}

{% hint style="info" %}
**案例：香山（XiangShan）——频繁迭代中的自动化 PPA 回归**

香山是中国科学院计算技术研究所等单位开发的开源高性能 RISC-V 处理器。第一代雁栖湖面向 28 nm 工艺（2021 年流片，单核 1.3 GHz），第二代南湖面向 14 nm 工艺（双核，目标 2 GHz）。团队保持约六个月一轮（含流片）的敏捷迭代节奏，将综合、时序与面积门禁全自动化接入持续集成，第一时间拦截 RTL 改动引入的时序退化。这正是 Vortex 在 `hw/syn/yosys/` 中为各个子模块维护回归基准与自动化脚本的工程动机。

来源：香山官方文档 <https://xiangshan-doc.readthedocs.io>；Hot Chips 2024 香山报告。

{% endhint %}

## 四级渐进练习路线：从 `VX_pending_size` 到 `VX_core_top`

图 29.5 与表 29.4 汇总了 `examples/06_vortex_gpu/run.sh` 的四级实测梯度。运行一条命令即可复现全部结果：

``` bash
bash examples/06_vortex_gpu/run.sh
```

![](assets/s8-03-vortex-case-4.svg)

*图 29.5　基于开源 GPU Vortex 的渐进练习路线*

<div id="s8-03:tab-ladder">

| 设计（Nangate45）          |         单元数 |    触发器 | 面积 ($$\mu$$m$$^2$$) |  时序占比 |       耗时 |     峰值内存 |
| :--------------------- | ----------: | -----: | ------------------: | ----: | -------: | -------: |
| `VX_pending_size`（综合）  |          56 |      8 |                87.8 | 41.2% |    1.0 s |  48.6 MB |
| `VX_multiplier`（综合）    |       6 495 |     64 |             7 336.3 |  3.9% |    2.4 s |  56.7 MB |
| `VX_tcu_fedp_tfr`（全流程） | 6 886$$^*$$ |    633 |      12 205.4$$^*$$ | 23.5% | 1 m 38 s | 754.7 MB |
| `VX_core_top`（综合）      |     159 667 | 33 472 |           343 713.5 | 44.0% |   49.3 s | 477.3 MB |

`examples/06_vortex_gpu/` 四级实测规模、耗时与内存（取自 `ladder_summary.txt`）

</div>

<span>$$^*$$ 注：`VX_tcu_fedp_tfr` 单元数与面积取自综合阶段（`synth_stat.txt`），耗时与峰值内存为完整 RTL$$\to$$GDS（`finish`）实测值；布线后单元数为 7 645。</span>

{% hint style="danger" %}
**常见误区**

  - <strong>误区 1：未加 `-D ASIC` 就综合 GPU 核</strong>。缓存与寄存器堆会被展开为触发器，规模与内存暴涨数倍乃至数十倍。

  - <strong>误区 2：将综合阶段未缓冲高扇出路径的负 slack 当作 RTL 极限</strong>。如 `VX_core_top` 中 `muldiv_unit/_203_` 的 4.479 ns 延迟，本质上是保留层次边界导致跨模块未缓冲；须与物理阶段或缓冲后结果对照判读。

  - <strong>误区 3：混用 `nangate45` 与 `asap7` 的绝对数值</strong>。两者分别为 45 nm 平面工艺（ns 单位）与 7 nm 预测 FinFET 工艺（ps 单位），仅可用于各自平台内部的相对趋势比较。

  - <strong>误区 4：忽视 `read_slang` 黑盒参数折叠与 OpenSTA 语法差异</strong>。进入 OpenSTA 前务必确认黑盒端口位宽未折叠并已剥离 `signed` 与 `#(...)` 参数。

{% endhint %}

{% hint style="info" %}
**本章小结**

  - Vortex 是可 100% 复现的开源 RISC-V GPGPU 后端案例（Apache 2.0），其 `hw/syn/yosys/` 支持 `read_slang`、ICG 映射、SRAM 黑盒估算与 OpenSTA 端点分析。

  - `VX_tcu_fedp_tfr` 在 ORFS Nangate45 上耗时 1 分 38 秒完成全流程 RTL$$\to$$GDS，0 DRC，setup WNS $$+0.249$$ ns，功耗 6.06 mW。

  - 最小单核 `VX_core_top` 含 159 667 个单元、33 472 个触发器及 9 个 SRAM 黑盒（20.0 KiB）；综合耗时 49.3 秒，OpenSTA 清晰暴露了跨模块未缓冲高扇出网（4.479 ns）带来的虚假长延迟。

  - 通过“计数器 $$\to$$ 乘法器 $$\to$$ TCU 全流程 $$\to$$ 整核综合 + STA”四级梯度，可在数分钟内完成从基础门级统计到 GPU 核级瓶颈定位的完整训练。

{% endhint %}

## 练习

1.  为什么在 `VX_core_top` 的综合脚本中，`read_slang` 之后还要额外执行 `setparam -unset WSELW` 与 `read_verilog -sv -lib`？

2.  对比表 29.4 中 `VX_multiplier` 与 `VX_core_top` 的规模与运行时间：单元数增加了约多少倍？Yosys 综合时间增加了约多少倍？为什么不是严格线性？

3.  在 `VX_tcu_fedp_tfr` 的 `tcu_timing_path.rpt` 中，最差 setup 路径的数据到达时间为 1.880 ns、时钟周期 2.0 ns，为何 slack 为 $$+0.249$$ ns 而非 $$+0.120$$ ns？

4.  结合 `core_sta.rpt` 的实测报告，说明 `muldiv_unit/_203_`（4.479 ns）为何属于“未缓冲高扇出”而非“逻辑级数过深”，并给出两种消除思路。

5.  如果你想把 `examples/06_vortex_gpu/` 中的 `VX_tcu_fedp_tfr` 迁移到 `asap7` 平台并保持相同的 500 MHz 目标频率，`tcu_constraint.sdc` 中的 `clk_period` 应改写为多少？

6.  若将 `VX_core_top` 真正推向完整 RTL$$\to$$GDS，对于表 29.2 中的 3 种 SRAM 规格，需要补充哪些物理与时序视图？

## 练习答案与讲解

1.  <strong>答</strong>：因为 `VX_dp_ram_asic` 在 `icache_l0`（$$256\times 64$$）与 `gpr_ram`（$$32\times 128$$）处使用了不同参数。若仅用 `read_slang –blackboxed-module`，工具会把所有实例的端口位宽折叠成首个实例的宽度；用 `read_verilog -sv -lib` 重新加载参数化存根（并剔除 `localparam WSELW`），才能保证每个实例保留正确位宽。

2.  <strong>答</strong>：单元数倍率 $$159\,667 / 6\,495 \approx 24.6$$ 倍；综合时间倍率 $$49.3 / 2.4 \approx 20.5$$ 倍（且两者均含约 1 s 左右的启动开销，扣除后倍率接近线性）。由于 `VX_core_top` 采用了限界 ABC 映射脚本（无 `scorr`/`&dch`）且保留了层次结构、隔离了 SRAM 黑盒，综合时间得以近似线性扩展；若改用默认无界顺序遍，耗时将呈超线性剧增。

3.  <strong>答</strong>：因为 CTS 后启用了真实传播时钟：发射时钟路径延迟 0.163 ns（计入到达时间 1.880 ns），捕获时钟路径延迟 0.165 ns（计入要求时间 $$2.0 + 0.165 - 0.036 = 2.129$$ ns，其中 0.036 ns 为 setup 时间），因此 $$\text{slack} = 2.129 - 1.880 = +0.249$$ ns。其中 +2 ps 正偏斜也略微放宽了 setup 预算。

4.  <strong>答</strong>：整条 6.384 ns 路径仅约十余级逻辑，却有 4.479 ns（70%）消耗在单个最小驱动单元 `NAND2_X1` 上，这是典型的重载高扇出特征（受层次边界阻断，ABC 未对该跨模块线网插缓冲树）。消除思路：(1) 进入 OpenROAD 布局阶段由 Resizer 的 `repair_design` 自动插缓冲并放大驱动；(2) 在综合阶段对控制网执行打平优化或编写层次化扇出缓冲插入脚本。

5.  <strong>答</strong>：ASAP7 的 Liberty 时间单位为 <strong>ps</strong>，而 Nangate45 为 <strong>ns</strong>。500 MHz 对应 2.0 ns = <strong>2000 ps</strong>，因此应改写为 `set clk_period 2000`（绝不可误写为 `2.0`）。

6.  <strong>答</strong>：需为 $$1024\times 32$$（SP）、$$256\times 64$$（DP）和 $$32\times 128$$（DP）3 种规格分别创建独立命名的硬宏（例如用 OpenRAM/FakeRAM45 生成），提供各自的 `.lef`（物理尺寸、引脚坐标与金属阻塞层）、`.lib`（多角时序与功耗模型）以及 PDN 绕宏策略与宏周边 halo 约束。

## 延伸阅读

  - Vortex 开源 RISC-V GPGPU 仓库：<https://github.com/vortexgpgpu/vortex>（重点阅读 `hw/syn/yosys/run_synth.sh`、`dut/catalog.mk` 与 `sta_endpoints.tcl`）。

  - B. Tine 等，<em>Vortex: Extending the RISC-V ISA for GPGPU and 3D-Graphics</em>，MICRO 2021，arXiv:2110.10857。

  - ORFS 大规模设计与层次化流程文档：<https://openroad-flow-scripts.readthedocs.io/>。

  - 香山处理器文档：<https://xiangshan-doc.readthedocs.io>。

  - OpenSTA 命令参考：<https://openroad.readthedocs.io/>。
