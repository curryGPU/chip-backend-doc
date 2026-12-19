# 案例：curryGPU 项目的后端流程

{% hint style="info" %}
**本课目标**

  - 掌握 curryGPU 项目中的三条 ASIC 评估路线：Free45 分模块综合+STA、ASAP7 对照流程及 `tensor_slice` 在 SMIC 28 nm 上的 DC 综合作业；

  - 理解 `impl/asic/` 核心脚本分工、`flow.py` 依赖与内存受限并发调度机制，以及 `sta.txt`、`area.txt` 和 GATE 判据；

  - 掌握从 `gcd` 到 `tensor_dot_lane` 再逐级放大的层次化评估实验路线与运行时间/资源外推方法。

{% endhint %}

前两章基于单模块 `gcd` 演示了标准 ORFS 流程。本章转入真实规模的开源 GPU 仓库 curryGPU，剖析其多亿门级设计如何通过层次化拆分、分布式任务调度与分模块边界时序建模开展综合与 STA 评估。

{% hint style="warning" %}
**关键点**

本章内容基于对 curryGPU 仓库的<strong>只读</strong>核查（2026 年 12 月 18 日）。凡直接出自仓库的事实均标明对应文件路径；工程推断均明确标注为推测。随仓库持续演进，实际脚本与数值请<strong>以仓库最新文件为准</strong>。

{% endhint %}

## 全景：项目里的三条 ASIC 路线

curryGPU 是一个 GPU 项目，硬件部分在 `rtl/` 仓库里。按 的说法，这个仓库包含 RTL（`rtl/`）、SoC 模型的测试台和存储模型（`soc/`）、固件（`firmware/`）、实现流程（`impl/`）和工具（`tools/`）。`impl/` 下有三个子目录：`asic/`、`emu/`、`fpga/`。本章只看 `asic/`。

读完相关文件后，可以把项目里和 ASIC 有关的工作归纳成三条路线（图 29.1）：

![](assets/s8-03-currygpu-case-1.svg)

*图 29.1　curryGPU 项目里和 ASIC 相关的三条路线（根据 `rtl/Makefile`、`ci/stage.sh`、`impl/asic/` 和 `.eda_staging/` 归纳）*

  - <strong>路线 A</strong>：项目自研的分模块综合与分模块 STA 流程，使用 Yosys 综合与 OpenSTA 时序分析，默认单元库为 Free45（FreePDK45 开放单元库）。CI 的 synth 阶段每次均执行该流程，并以 GATE 判据决定该阶段通过与否。

  - <strong>路线 B</strong>：沿用同一套调度脚本切换至 ASAP7 单元库。`make asap7-synth` 帮助文档明确其仅作趋势观测，GATE 未通过不判定流程失败。

  - <strong>路线 C</strong>：`.eda_staging/` 目录记录的一次外部 EDA 作业：采用 Synopsys Design Compiler 将 `tensor_slice` 综合至 SMIC 28 nm 单元库，该作业运行超时未完成。

{% hint style="success" %}
**和后端的联系**

对照前两章：ORFS 贯穿 RTL 至 GDS 全流程，而 curryGPU 当前仅实施后端流程最前端的逻辑综合与初步时序/面积评估（即《后端流程全景》中前端向后端交接的里程碑）。对于 RTL 仍处于高频迭代期的 GPU 设计，通常先验证目标频率下的逻辑级数与面积量级可行性，再启动物理实现。

{% endhint %}

## 入口：Makefile 目标和 CI 阶段

路线 A、B 的入口在 ，CI 的调用在 。表 29.1 汇总了读到的默认值。

<div id="s8-03:tab-entry">

|         | `make sm-synth`        | CI 的 synth 阶段                           | `make asap7-synth`                |
| :------ | :--------------------- | :-------------------------------------- | :-------------------------------- |
| 顶层      | `sm_top`（`SYNTH_TOP`）  | `gpu_top`                               | `gpu_top`（`ASAP7_TOP`）            |
| 配置      | 无额外 define             | curry8：8 个 SM、8 个 L2 slice 等 4 个 define | 同 CI（`slot_synth.py` 里的 `CURRY8`） |
| 库       | Free45                 | Free45                                  | ASAP7 RVT，TT 或 FF 角               |
| 时钟周期    | 2.0 ns（`SYNTH_PERIOD`） | 1.25 ns                                 | 0.5 ns（`ASAP7_PERIOD`）            |
| 逻辑级数上限  | 20（`SYNTH_MAX_LEVELS`） | 未传，取脚本默认 40                             | 未传，取脚本默认 40                       |
| 并发与内存   | 32 个任务、100 GB          | 按 CI 槽位的 CPU 和内存                        | 按槽位（`slot_synth.py`）              |
| GATE 不过 | 退出码非 0                 | 本阶段失败                                   | 不算失败                              |

三个入口的默认配置（取自 `rtl/Makefile`、`rtl/ci/stage.sh`、`impl/asic/slot_synth.py`）

</div>

两个细节值得注意：

1.  <strong>逻辑级数上限的两个默认值</strong>。Makefile 中 `SYNTH_MAX_LEVELS ?= 20`，而 `sta_modules.py` 参数默认值读取环境变量 `SYNTH_MAX_LEVELS`（未设置时默认为 40）。CI 直接调用 `run.py` 且未传入该参数，故实际采用 40。项目待办页面（）亦注明 1.25 ns 与 40 级门限尚缺推导记录，待补充文档。

2.  <strong>CI 的 1.25 ns（即 800 MHz）</strong>与路线 C 中 `tensor_slice` 的 DC 约束周期一致，但两者工艺库不同（Free45 对比 SMIC 28 nm），绝对时序数值不可直接横向比较。待办页面同样记录了 Free45 周期与级数门限向目标工艺换算关系的推导缺失问题。

## 路线 A 的总调度：run.py

`impl/asic/run.py` 是路线 A、B 的总入口。它的主要参数和默认值是：

<div id="s8-03:tab-runpy">

| 参数                | 默认值                                | 含义                                        |
| :---------------- | :--------------------------------- | :---------------------------------------- |
| `–top`            | `sm_top`                           | 顶层模块                                      |
| `–define`         | 无                                  | Verilog 宏，可重复，例如 `CURRYGPU_SM_COUNT=8`    |
| `–liberty`        | Free45 的 `stdcells.lib`            | 单元库                                       |
| `–period`         | 2.0                                | STA 用的时钟周期（ns）                            |
| `–jobs` / `–cpus` | 32 / `0-31`                        | 并发任务数；每个任务绑定到一个 CPU                       |
| `–mem-gb`         | 100                                | 调度时允许的内存总估计                               |
| `–abc-script`     | `+strash;map;topo;buffer,-N,16,-p` | 交给 ABC 的映射脚本（逗号代表空格）                      |
| `–elab-split`     | 11 个模块名                            | 单独开进程展开（elaborate）的模块，其中包括 `tensor_slice` |
| `–levels`         | 1                                  | 统计每个端点的逻辑级数，并按上限把关                        |

`run.py` 的主要参数（取自源码中的 `argparse` 定义）

</div>

它做的事可以画成图 29.2。

![](assets/s8-03-currygpu-case-2.svg)

*图 29.2　`run.py`（目标为 asic 时）的阶段与主要产物（根据 `run.py`、`flow.py` 源码整理）*

`run.py` 实现了增量缓存与资源清理机制：若输出目录已存在缓冲后的网表则跳过重复映射；仅修改 SRAM 模型或时钟周期时仅重跑 STA；任务完成后清理体积较大的中间文件（`drop_intermediates`）。此外它还包含 `–target xcup` 分支，用于将同一份 RTL 映射至 Xilinx UltraScale+ FPGA 以统计 LUT/FF/DSP/BRAM 资源，此处不展开。

## 逐个看脚本

### 展开：elab\_split.py

展开（elaboration）指 Yosys 读入 RTL、确定模块层次、展开参数与 generate 循环并生成内部网表格式 RTLIL。对 `gpu_top` 这类超大规模设计，单进程串行展开耗时过长，因此 `elab_split.py` 将 `–elab-split` 指定的子模块标记为黑盒（源码中注入 `(* blackbox *)` 属性），主层次与黑盒模块分配至多个进程<strong>并行</strong>展开后再进行拼接。

在本机 （2026-12-18 的一次 CI synth 阶段运行）里能看到：主层次展开花了 214 s、5.1 GB；四个不同 `SLICE_INDEX` 参数的 `tensor_slice` 各花 103–110 s、1.6 GB；到第 365 s 所有进程展开完毕；主层次随后被拆成 2715 个模块。

### 分模块映射：map\_modules.py

每个模块单独启动一个 Yosys 进程，把它映射到标准单元。读源码可以看到 ASIC 目标的 Yosys 脚本主体是：

    read_rtlil <模块>.il; opt_expr; opt_clean; wreduce; peepopt; opt_clean; memory_map;
    techmap -map +/techmap.v -map +/choices/kogge-stone.v;
    dfflibmap -liberty <库>; abc -liberty <库> -script <abc 脚本>; opt_clean;
    hilomap -singleton -hicell <TIEHI 单元> -locell <TIELO 单元>;
    tee -q -o <模块>.stat stat -liberty <库>;
    write_verilog -noattr <模块>.v

对照《逻辑综合原理》和《动手综合：Yosys 与 DC 流程》两章：`opt_`、`wreduce`、`peepopt` 是逻辑优化和位宽缩减；`techmap` 用 Kogge–Stone 结构实现加法器（一种并行前缀加法器，级数少、面积大）；`dfflibmap` 把触发器映射到库里的触发器；`abc` 把组合逻辑映射到库单元；`hilomap` 把常量 0/1 接到 tie 单元。

存储器另有处理：带存储器的模块先用 `memory -nomap` 把存储器识别出来，足够大的（默认 `macro_bits=4096` 位）会被替换成 SRAM 宏单元的占位（`macroize`），不再映射成触发器阵列。SRAM 的时序由 `sram_model.py` 根据 `tech/` 下的工艺 JSON 建模：库名含 `asap7` 时自动选用 ，否则走 legacy 模式。`tech/` 下还有 `smic28_sram_tech.json`、`tsmc12_sram_tech.json`，可通过 `–sram-tech` 指定。

### 层次化缓冲：fanout\_buffer.py

分模块综合存在负载视野盲区：父模块视角下子模块的单一输入端口仅计为一个引脚负载，而子模块内部该端口实际可能驱动十余个下游单元。`fanout_buffer.py` 自下而上按层次统计各端口真实物理扇出负载，为高扇出线网插入缓冲树。其内置了 Free45 与 ASAP7 两套缓冲器单元名（如 `BUF_X4` 与 `BUFx4_ASAP7_75t_R`）。

`check_hierarchy_fanout.md` 记录了该步骤修复前的历史失效模式，例如：四个子模块输入各自驱动 12 个物理引脚，父模块却仅统计到 4 个端口负载；按未缓冲子模块而非最终缓冲后子模块计数；时钟网络误插数据缓冲器；SRAM 引脚电容未知时错误赋默认值。配套脚本 `check_hierarchy_fanout.py` 会生成小型层次化电路、执行实际缓冲流程、用 Yosys 展平网表、独立核对引脚负载、通过形式检查证明时序等价性，并在 1.25 ns 下运行 OpenSTA 验证。

{% hint style="success" %}
**和后端的联系**

该机制对应《延迟从哪来，时序违例怎么修》一章中大扇出导致大负载电容与延迟退化的工程治理。ORFS 由 Resizer 的 `repair_design` 在物理布局后完成缓冲插入；curryGPU 尚未进入布局阶段，故在综合门级网表上按层次统计并估算。

{% endhint %}

### 分模块 STA：sta\_modules.py、boundary\_model 与 sta\_endpoints.tcl

几亿个单元的网表，OpenSTA 一次读不进来（至少很慢、很耗内存）。项目的办法是<strong>分模块做 STA，用边界时序模型代替子模块</strong>，见图 29.3。

![](assets/s8-03-currygpu-case-3.svg)

*图 29.3　分模块 STA 的思路：子模块用边界时序模型代替（根据 `sta_modules.py`、`boundary_model.py` 与 `sta.txt` 的列含义整理）*

`sta_modules.py` 给每次运行生成一段 OpenSTA 的 Tcl。读源码可以看到约束是这样写的：

  - 时钟：在端口 `clk_i` 上执行 `create_clock -name clk -period <period>`（无 `clk_i` 时创建虚拟时钟）；

  - 输入输出：除 `clk_i`、`rst_ni` 外的所有输入设 `set_input_delay 0`，所有输出设 `set_output_delay 0`；

  - 复位：`set_false_path -from [get_ports rst_ni]`；

  - 报告：打印实例数、WNS、TNS，`report_checks -path_delay max`，再 `source sta_endpoints.tcl`。

`sta_endpoints.tcl` 定义了 `sta_endpoints` 过程：用 `find_timing_paths` 提取每个端点的最差路径，将端点、起点及 slack 写入 gzip 压缩文本；起点或终点涉及 SRAM 宏单元的路径与纯逻辑路径分别统计（SRAM paths 与 pure-logic paths 各自计算 WNS/TNS）。脚本亦尽量将端点名称映射为寄存器输出线网名（替代 Yosys 自动生成的 `_123_` 临时名），以提升可读性。

{% hint style="danger" %}
**常见误区**

注意此处 IO 约束与 `tensor_slice` DC 作业的差异：分模块 STA 将端口延迟设为 0，而 DC 作业设为 0.2 ns。端口延迟为 0 等效于假设模块外路径延迟为零，因此跨模块路径须依赖父模块层级的时序分析予以覆盖——这正是构建边界时序模型的必要性所在。

{% endhint %}

### 时钟门控的特殊处理

`check_clock_gate.md` 记录了另一类隐蔽故障：项目的时钟门控模块 `tensor_clk_gate`（`asap7_liberty.py` 说明其内部为 latch 加 AND 结构）若按普通子模块提取边界模型，会沦为阻断时钟传播的时序边界单元，导致下游寄存器丢失时钟定义，后续数据路径的 setup 检查会<strong>静默退化为 INF</strong>（不受约束）。因此 `sta_modules.py` 将 `tensor_clk_gate` 列入 `CLOCK_GATE_MODULES`，在父模块中内联展开而不建边界模型。配套回归测试基于真实映射后的 `tensor_dot_core` 验证：移除内联规则时 `a_i`、`b_i`、`d_i` 的 setup 路径必须全报 INF；恢复规则后必须全部恢复为有限数值。

{% hint style="success" %}
**和后端的联系**

这直接印证了《读懂时序报告》一章的核心原则：零违例报告不代表时序收敛，必须先排查未约束端点。工程级 STA 流程需编写专项回归检查以防止路径静默失约。

{% endhint %}

### 逻辑级数：levels.py

除 slack 外，项目还将<strong>逻辑级数</strong>作为门控指标，统计每个端点前向最深路径经过的组合逻辑单元数。`SYNTH_LEVEL_COUNT` 默认模式为 `genus`（Makefile 帮助文档定义为发射触发器加组合单元），备选 `comb` 模式仅统计组合单元。`check_levels.md` 列举了需防范的统计缺陷：遗漏缓冲器、反相器或子模块边界模型下游单元；将延迟最差路径误作拓扑级数最深路径；以及 SRAM 宏单元透传级数而非将其截断等。

统计逻辑级数的工程动因在于：Free45 并非最终目标工艺，其绝对 slack 仅反映相对时序紧迫度；而逻辑级数是与工艺库无关的拓扑结构指标，可用于粗略预判迁移至目标工艺后的时序风险（根据待办页面关于 Free45 周期与级数门限向目标工艺换算待推导的说明推断）。

### 并发调度：flow.py

`flow.py` 中的 `Flow` 类负责路线 A 的有向无环图（DAG）任务调度与资源受限并发控制：

  - 把每个模块的展开、映射、缓冲、STA、级数统计都当成一个任务，按依赖关系排队（子模块缓冲完，父模块才能缓冲；子模块有了模型，父模块才能做 STA）；

  - 每个任务绑定到一个 CPU（Linux 上用 `taskset`），任务数不超过 `–jobs`；

  - 每个任务有一个内存估计，正在跑的任务内存估计之和不超过 `–mem-gb`；估计来自上一次运行的实测（`–est-from`、`–sta-est-from`），没有历史数据时按源码行数估算；

  - 记录每个任务的开始、结束、CPU、内存估计，写进 `tasks.json`。

![](assets/s8-03-currygpu-case-4.svg)

*图 29.4　`flow.py` 调度示意（任务和时间都是示意；真实记录见运行目录下的 `tasks.json`）*

`host.py` 处理平台差异：Linux 上用 `taskset` 绑核、用 `/usr/bin/time` 测内存峰值；macOS 上没有这些，就用 `time_kb.py` 和 `libproc` 代替，并且可以用 `–cap-gb` 模拟 Linux 内存 cgroup 的行为（超过上限就杀掉最大的映射任务再单独重跑）。

### 其他脚本一览

<div id="s8-03:tab-others">

| 文件                                      | 用途                                                            |
| :-------------------------------------- | :------------------------------------------------------------ |
| `area_report.py`                        | 汇总各模块面积、单元数、触发器数、SRAM，生成 `area.txt`                           |
| `asap7_liberty.py`                      | 把 ASAP7 一个角的五个 RVT 库合成一个（见后文）                                 |
| `slot_synth.py`                         | 按 CI 槽位的 CPU、内存和 curry8 配置调用 `run.py`，供 `make asap7-synth` 使用 |
| `semi_local.py`                         | 基于子模块边界模型对选定模块执行半局部时序分析                                       |
| `seq_equiv.py`                          | 时序等价检查：同一模块两个版本在端口上是否每个周期都一致（Yosys 构造 miter，ABC 证明）           |
| `nvriscv_core_sta.tcl`、`sram_paths.tcl` | 专门的 STA 脚本：某个核、SRAM 路径                                        |
| `boundary_model.py/.tcl`                | 从子模块的 STA 结果提取边界时序模型                                          |
| `check_.py` 与 `check_.md`               | 针对已知失败方式的回归检查及其说明（时钟门控、层次扇出、逻辑级数）                             |

`impl/asic/` 下其他脚本（用途取自各脚本的说明文字或源码）

</div>

## 读一份真实的结果

本机 下保存着一次 CI synth 阶段的产物（文件时间 2026-12-18 05:18）。`steps.tsv` 记录各步耗时（秒）：`levels` 3、`hierarchy-fanout` 1、`xcup-map` 7、`synth gpu_top (mem 1503 GB)` 1194。两个检查的日志都是 `PASS`。

### area.txt

第一行是总结（原文）：

    top gpu_top: logic area (no SRAM, no tie cells) 848.667 mm2, SRAM macro area 0.000000 mm2,
    total (logic + SRAM) area 848.667403 mm2, leaf cells 693,587,569, flops 31,877,512
    (155.571 mm2), tie cells 214,959 (0.114 mm2), unmapped module instances 0
    SRAM macros: 179,268,352 bits = 21,883.3 KiB
    Legacy SRAM area unavailable. Totals include only logic.

怎么读：curry8 配置的 `gpu_top` 映射到 Free45 后，纯逻辑面积约 849 mm$$^2$$，约 6.9 亿个单元、3188 万个触发器；SRAM 共约 21.4 MiB，但因为 Free45 走的是 legacy 模式，<strong>SRAM 面积没有计入</strong>（表里每个 SRAM 的面积都是 0，来源标为 `legacy-unmodeled`）。

{% hint style="danger" %}
**常见误区**

849 mm$$^2$$ 为 <strong>45 nm 开放单元库</strong>上的纯逻辑面积，并非该 GPU 在先进目标工艺下的最终芯片面积。工艺微缩后标准单元面积大致按特征尺寸平方比例缩放（仅为粗略量级估算），再叠加 SRAM 宏单元、布线通道余量与 IO 开销方为实际 die 面积，切勿直接与商用量产 GPU die 面积对比。

{% endhint %}

后文按模块类型统计自身逻辑面积（不含子模块）的列表中，与 `tensor_slice` 相关的关键行摘录如下：

<div id="s8-03:tab-area">

| 模块类型                  |   实例数 | 自身逻辑（mm$$^2$$） |    占比 | 每实例（$$\mu$$m$$^2$$，计算值） |
| :-------------------- | ----: | -------------: | ----: | ----------------------: |
| `tensor_dot_lane`     |  2048 |        100.393 | 11.8% |     $$\approx 49\,020$$ |
| `tensor_dot_mul`      | 32768 |         44.218 |  5.2% |      $$\approx 1\,349$$ |
| `tensor_dot_sum_tree` |  2048 |         18.648 |  2.2% |      $$\approx 9\,105$$ |
| `tensor_staging`      |    32 |         17.588 |  2.1% |    $$\approx 549\,600$$ |
| `tensor_dot_fp4_tree` | 12288 |         17.078 |  2.0% |      $$\approx 1\,390$$ |
| `tensor_dot_core`     |    32 |         13.348 |  1.6% |    $$\approx 417\,100$$ |
| `tensor_warp_mma`     |    32 |         12.435 |  1.5% |    $$\approx 388\,600$$ |
| `tensor_slice`        |    32 |         10.328 |  1.2% |    $$\approx 322\,700$$ |

`area.txt` 中与张量单元相关的几行（Free45，自身逻辑 = 不含子模块；原数据）

</div>

32 个 `tensor_slice`（8 个 SM，每个 4 个）一共带着 2048 个 `tensor_dot_lane`，即每个 slice 64 条 lane；每条 lane 里有 16 个 `tensor_dot_mul`。图 29.5 是从源码和这张表推出来的层次。

![](assets/s8-03-currygpu-case-5.svg)

*图 29.5　`tensor_slice` 内部点积阵列的层次（由源码与 `area.txt` 实例数相互印证）*

### sta.txt 与 GATE

`sta.txt` 开头是 `summary.json` 的内容，摘录关键字段（原数据）：周期 1.25 ns；共 1037 次运行（1014 次展平子树、23 次用模型），1032 次有时序；纯逻辑 WNS $$-0.1311$$ ns，负端点 3303 个；SRAM 路径 WNS $$-0.4148$$ ns；逻辑级数上限 40（genus 计数），最大 43（单元数）/44（genus 计数），超限端点 297 个。最后一行是：

    GATE timed ok  logic FAIL  sram FAIL  levels FAIL  => FAIL

GATE 的四项判据（读 `sta_modules.py`）：`timed`（每个该跑的模块都跑出了时序）、`logic`（纯逻辑 WNS $$\ge 0$$）、`sram`（SRAM 路径 WNS $$\ge 0$$）、`levels`（没有端点超出级数上限）。这一次只有第一项通过。

![](assets/s8-03-currygpu-case-6.svg)

*图 29.6　2026-12-18 运行中纯逻辑 WNS 为负的模块统计（取自 `sta.txt` 的 without macro paths 小节原始数据；同名不同参数模块仅列一项）*

和张量单元直接相关的是 `tensor_dot_group`：纯逻辑 WNS $$-0.033$$ ns、TNS $$-2.668$$ ns；它也是<strong>逻辑级数超限的主角</strong>：16226 个端点里有 296 个超过 40 级，最深 43 级，超限路径都从一条 lane 内部到同一条 lane 内部，报告举的例子是 `LANE_GEN[0].u_tensor_dot_lane/r2_dual` $$\to$$ `p4_c[8]/D`。图 29.7 是 `sta.txt` 给出的该模块端点级数分布。

![](assets/s8-03-currygpu-case-7.svg)

*图 29.7　`tensor_dot_group` 各端点的逻辑级数分布（`sta.txt` 原数据；红色为超过 40 级上限的 296 个端点）*

{% hint style="warning" %}
**关键点**

项目待办页面记载，11 月 8 日的整片综合（curry8，1.25 ns）虽已通过，但关键模块已紧贴预算边界且后续增量逻辑极易引发违例——例如 `tma_top` 时序裕量为 $$+0.000$$ ns、最深逻辑级数达 40/40。至 12 月 18 日运行则出现三项不通过。两次运行间的具体 RTL 变更未作溯源核查，该现象直接印证了《签核时序与 ECO》一章中关于零裕量设计在迭代中极易失稳、必须预留时序余量的结论。

{% endhint %}

## 路线 B：换成 ASAP7

`make asap7-synth` 先用 `asap7_liberty.py` 准备一个合并后的单元库，再调用 `slot_synth.py`。

ASAP7 的标准单元库按单元类别分成好几个 `.lib` 文件。`asap7_liberty.py` 的说明写得很清楚：把一个角（TT 或 FF）的五个 RVT 库——AO、INVBUF、OA、SIMPLE、SEQ——按这个顺序合并成一个，因为 `run.py` 只接受一个 `–liberty`。合并时：

  - 各库的库级属性（单位等）必须一致，`comment`、`date`、`revision` 除外（丢弃）；

  - 某个库的 `default_max_transition` 和别的库不同时，把它写进该库每个没有 `max_transition` 的引脚；

  - 同名的表格模板如果内容不同，后面那个改名为 `<table_name>_<lib_name>`；

  - <strong>去掉 ORFS 的 `platforms/asap7/config.mk` 不使用的单元</strong>：`*x1p*_ASAP7*`、`*xp*_ASAP7*`、`SDF*`、`ICG*`。脚本说明指出：该流程不采用标准单元库自带的 ICG 单元，时钟门控由 `tensor_clk_gate` 的锁存器与与门实现。

![](assets/s8-03-currygpu-case-8.svg)

*图 29.8　`asap7_liberty.py` 的工作：五个分类库合成一个（输出文件名取自 `rtl/Makefile`）*

这里有一个和 ORFS 的直接联系：项目刻意让 dont-use 列表和 ORFS 的 asap7 平台保持一致。上一章我们看到 ORFS 的 asap7 平台配置里写着 `DONT_USE_CELLS = *x1p*_ASAP7* *xp*_ASAP7*`，再追加 `SDF*` 和 `ICG*`。这意味着使用 ORFS + ASAP7 验证 curryGPU 模块时，可用标准单元集合与项目自身的 ASAP7 路线完全对齐，结果具备可比性。

{% hint style="danger" %}
**常见误区**

注意 ASAP7 的时间单位是 ps，而项目脚本里的 `–period` 以 ns 为单位（`ASAP7_PERIOD=0.5` 就是 500 ps）。用 ORFS 写 SDC 时，记得写成 `500`，不是 `0.5`。还要注意 ORFS 的 asap7 平台默认 `CORNER ?= BC`，而项目的 `ASAP7_CORNER` 默认是 `TT`；要比较时把角对齐。

{% endhint %}

## 路线 C：tensor\_slice 的 DC 作业

### 作业的输入

`.eda_staging/tensor_slice/` 下有两样东西：一个 `eda.toml` 和一个 `rtl/` 目录。`eda.toml` 的全部内容是：

    top = "tensor_slice"
    clock = { port = "clk_i", period_ns = 1.25 }
    io_delay_ns = 0.2
    corners = ["tt_v0p9_25c"]
    flows = ["dc"]

`rtl/` 里是 86 个文件，`.v` 和 `.vh` 平铺在一个目录里，是 `tensor_slice` 及其子模块、头文件的一份快照（抽查 `tensor_dot_lane.v`，与 下的同名文件内容相同）。仓库里没有找到生成这些文件或提交作业的脚本；`tensor_slice_dc_resp.json` 的内容是一个作业服务的回应（`"state": "queued"`，带一个作业号和 `/v1/jobs/...` 形式的状态地址）。所以<strong>推测</strong>这是提交给某个外部 EDA 作业服务的综合任务。

![](assets/s8-03-currygpu-case-9.svg)

*图 29.9　`.eda_staging/` 里各文件的关系（文件内容为读到的事实；外部作业服务属于推测）*

### DC 日志里读到的事实

`dc/dc.log` 的开头和关键命令（原文节选）说明了 DC 是怎么被调用的：

``` Tcl
set_app_var target_library /opt/pdk/smic28/scc28nhkcp_hdc30p140_rvt_tt_v0p9_25c_basic.db
set_app_var link_library [list * /opt/pdk/smic28/scc28nhkcp_hdc30p140_rvt_tt_v0p9_25c_basic.db]
set_app_var hdlin_ff_always_sync_set_reset true
set_app_var compile_seqmap_honor_sync_set_reset true
analyze -format sverilog [list ... 44 个 .v 文件 ...]
...
create_clock -name clk -period 1.25 [get_ports clk_i]
set_input_delay 0.2 -clock clk [remove_from_collection [all_inputs] [get_ports clk_i]]
set_output_delay 0.2 -clock clk [all_outputs]
compile_ultra
```

再加上其他几处：DC 版本是 R-2020.09-SP4；链接时报告 `tensor_slice` 由 111 个设计组成；`compile_ultra` 打开了功耗优化（`PWR-850`）；优化过程中有大量 `OPT-1215` 信息，说的是某些寄存器因为与另一个寄存器等价而被合并删除（例如 `d2_mant_b_q_reg[139]` 合并到 `[95]`）。

`summary.json` 记录的结果是：

    "library": "SMIC 28 nm HDC30P140 RVT standard cells, 1P8M",
    "corners": ["tt_v0p9_25c"],
    "clock": {"port": "clk_i", "period_ns": 1.25},
    "dc": {"exit_code": null, "timed_out": true, "seconds": 17400.9, "ok": false,
           "errors": [], "area_um2": null, "cells": null, "sequential_cells": null,
           "latches": null, "wns_ns": null, "power_mw": null}

也就是说：作业跑了 17400.9 s（约 4 小时 50 分）后被判定超时，DC 没有正常退出（`exit_code` 为 null），<strong>没有产生任何面积、单元数、时序、功耗结果</strong>。

### 超时前 DC 在做什么

`compile_ultra` 运行时会周期性打印进度表，列出已用时间（ELAPSED TIME）、面积（AREA）、最差负裕量（WORST NEG SLACK）等。提取 `dc.log` 中全部进度行的时间与面积两列绘制曲线，即得图 29.10。

![](assets/s8-03-currygpu-case-10.svg)

*图 29.10　`tensor_slice` DC 作业的面积进度（数据取自 `dc.log` 进度表，按约 4 分钟间隔抽样；单位按库的面积单位，<strong>推测</strong>为 $$\mu$$m$$^2$$）*

从日志能读出的事实：

  - 第一行进度出现在 ELAPSED 1:16:26，之前一个多小时在读入、展开（log 中有 `Elaborated 1 design`、`Building the design ...`）和第一轮映射准备；

  - 日志里依次出现 `Beginning Pass 1 Mapping`、`Mapping Optimizations (Ultra High effort)`、`Constant Register Removal`、`Global Optimizations`、`Isolate Ports`、`Delay Optimization`、`WLM Backend Optimization`、`Design Rule Fixing`、`Leakage Power Optimization`；

  - 最后一行进度是 4:26:16，正处于漏电功耗优化阶段，此时 AREA 列为 2020076.4；

  - 从 4:26:16 到作业被判超时的 17400.9 s（约 4:50:01）之间，日志再没有新的输出。

{% hint style="danger" %}
**常见误区**

别把进度表里的数字当结果。进度表是 `compile_ultra` 优化过程中的<strong>中间状态</strong>，面积和 WORST NEG SLACK 都在来回变化（WNS 列有时为 0、有时为上千，单位取决于库的时间单位，本书没有读到库的单位定义，不作解读）。只有 DC 正常结束、执行了 `report_area`、`report_timing` 之后的数字才算数。

{% endhint %}

### 为什么会这么慢？（推测）

下面是作者的推测，供读者自己去验证：

1.  <strong>设计大</strong>：一个 `tensor_slice` 里有 64 条点积 lane、1024 个乘法器（按上节的层次推算）。路线 A 在 Free45 上测得每条 lane 自身逻辑约 $$49\,000\,\mu$$m$$^2$$。

2.  <strong>扁平的 `compile_ultra`</strong>：脚本没有分层次综合，也没有 `set_dont_touch`、分块编译之类的设置，`compile_ultra` 默认会做跨层次的优化（日志里的寄存器合并就跨越了 lane 的边界：`LANE_GEN[6]` 的寄存器被合并到 `GROUP_GEN[1]` 下 `LANE_GEN[0]` 的寄存器）。

3.  <strong>功耗优化</strong>：日志显示开启了功耗优化，最后停在漏电优化阶段。

<strong>一个粗略的交叉检查（推测）</strong>：Free45 上和张量相关的几个模块类型（表 29.4）的自身逻辑加起来，除以 32 个 slice，约为 7.9 mm$$^2$$（这是下限，因为表只列了前 30 种模块类型）。45 nm 到 28 nm，按线宽平方粗估面积缩小约 $$(45/28)^2 \approx 2.6$$ 倍，得到约 3 mm$$^2$$。DC 进度表最后的 AREA 约 $$2.0 \times 10^6$$，若单位是 $$\mu$$m$$^2$$ 就是 2.0 mm$$^2$$。两者处于同一数量级，表明 DC 优化中途的面积数据量级合理，但仍不可替代正常收敛后的最终面积报告。

这次超时给出的经验是：对大模块，<strong>先在小模块上把流程调通、量出时间，再逐级放大</strong>。这正是下一节练习路线的思路。

## 真实案例

{% hint style="info" %}
**案例：Vortex 开源 GPU——先综合一个小配置**

Vortex 是佐治亚理工学院等团队开发的开源 RISC-V GPGPU，在 MICRO 2021 发表（<em>Vortex: Extending the RISC-V ISA for GPGPU and 3D-Graphics</em>）。它主要实现在 FPGA 上，但论文提到：在开发早期，他们用一个 15 nm 的教学单元库综合了一个单核、8 个 wavefront、每波前 4 个线程的小配置，得到一个 300 MHz、46.8 mW 的设计。

对 curryGPU 的启示：GPU 架构高度依赖同构计算单元的大规模复制。评估后端可行性时，<strong>应优先选取最小可复制基元</strong>（如 Vortex 的单核小配置或 curryGPU 的单条 `tensor_dot_lane`）摸清综合耗时、时序与面积特征，再向全模块外推；若直接对整个 `tensor_slice` 或整芯执行扁平综合，极易如路线 C 般长时间阻塞并超时。

来源：B. Tine 等，<em>Vortex: Extending the RISC-V ISA for GPGPU and 3D-Graphics</em>，MICRO 2021（arXiv:2110.10857；论文 PDF 亦见 <https://vortex.cc.gatech.edu/>）。

{% endhint %}

{% hint style="info" %}
**案例：香山（XiangShan）——频繁迭代中的 PPA 评估**

香山是中国科学院计算技术研究所等单位开发的开源高性能 RISC-V 处理器。第一代雁栖湖面向 28 nm 工艺，2021 年 7 月流片，单核 1.3 GHz；第二代南湖面向 14 nm 工艺，双核，目标频率 2 GHz。团队在 MICRO 2022 发表了《Towards Developing High Performance RISC-V Processors Using Agile Methodology》，介绍他们的敏捷开发方法，并保持大约六个月一轮（含流片）的微架构迭代节奏。

对 curryGPU 的启示：RTL 处于高频演进阶段时，后端评估必须<strong>全自动化、高频执行并设置明确的回归门禁</strong>。curryGPU 将 Free45 综合与分模块 STA 接入 CI 的 synth 阶段，并以 GATE 判据严格卡控 WNS 与逻辑级数，正是这一工程实践的体现——如前文 11 月通过而 12 月触发失败的回归检测，能够第一时间暴露 RTL 改动引起的时序退化。

来源：香山官方文档 <https://xiangshan-doc.readthedocs.io>；The Register 2021 年 7 月、12 月的相关报道；Hot Chips 2024 香山报告。

{% endhint %}

## 练习路线：从 gcd 到 tensor\_slice

下面是一条可以亲手走的路线（图 29.11）。每一级只比上一级大一点；每一级都记下运行时间、内存、面积、时序，用来预估下一级。

![](assets/s8-03-currygpu-case-11.svg)

*图 29.11　从小到大的练习路线*

### 第 0 级：gcd

按《第一次跑通 RTL 到 GDS》一章做完，并且在 asap7 平台上也跑一次 gcd（`make DESIGN_CONFIG=./designs/asap7/gcd/config.mk`），熟悉 ps 单位的报告。

### 第 1 级：tensor\_dot\_mul

`tensor_dot_mul` 只有 5 个端口（两个 11 位输入、两个控制位、一个 22 位输出），没有时钟。纯组合电路在 ORFS 里没法做 setup 检查，所以先套一层寄存器：

``` verilog
module mul_wrap (
    input             clk_i,
    input      [10:0] a_i, b_i,
    input             dual_i, msb_i,
    output reg [21:0] p_o
);
    reg  [10:0] a_q, b_q;
    reg         dual_q, msb_q;
    wire [21:0] p_d;
    always @(posedge clk_i) begin
        a_q <= a_i;  b_q <= b_i;  dual_q <= dual_i;  msb_q <= msb_i;
        p_o <= p_d;
    end
    tensor_dot_mul u_mul (.a_i(a_q), .b_i(b_q), .dual_i(dual_q), .msb_i(msb_q), .p_o(p_d));
endmodule
```

这样寄存器到寄存器的路径正好穿过乘法器，周期扫一遍就知道它最快能跑多快。

### 第 2 级：tensor\_dot\_lane

这是最具价值的一级实验：它是 `tensor_slice` 中被大量复用的核心计算基元（全芯片共 2048 个），也是路线 A 中逻辑级数超限路径的所在地。

`tensor_dot_lane.v` 带 `clk_i`、`rst_ni`，只依赖 8 个子模块文件，都不需要头文件：`tensor_dot_add_ks.v`、`tensor_dot_fp4_tree.v`、`tensor_dot_ge.v`、`tensor_dot_lzc.v`、`tensor_dot_max4.v`、`tensor_dot_mul.v`、`tensor_dot_pop40.v`、`tensor_dot_sum_tree.v`。在 ORFS 里新建一个设计：

``` bash
cd OpenROAD-flow-scripts/flow
mkdir -p designs/src/tensor_dot_lane designs/asap7/tensor_dot_lane
for f in lane add_ks fp4_tree ge lzc max4 mul pop40 sum_tree; do
  cp /path/to/currygpu/rtl/rtl/src/tensor_dot_$f.v designs/src/tensor_dot_lane/
done
```

`designs/asap7/tensor_dot_lane/config.mk`（模仿 gcd 写，数字是起步值，需要自己调）：

    export PLATFORM         = asap7
    export DESIGN_NAME      = tensor_dot_lane
    export VERILOG_FILES    = $(sort $(wildcard $(DESIGN_HOME)/src/$(DESIGN_NAME)/*.v))
    export SDC_FILE         = $(DESIGN_HOME)/$(PLATFORM)/$(DESIGN_NAME)/constraint.sdc
    export CORE_UTILIZATION = 40
    export PLACE_DENSITY    = 0.50

`constraint.sdc`（asap7 用 ps；先从 1250 ps 起步，和项目的 1.25 ns 对齐；IO 延迟取 0，和项目的分模块 STA 一致）：

``` SDC
current_design tensor_dot_lane
set clk_period 1250
create_clock -name clk -period $clk_period [get_ports clk_i]
set ins [all_inputs -no_clocks]
set_input_delay  0 -clock clk $ins
set_output_delay 0 -clock clk [all_outputs]
set_false_path -from [get_ports rst_ni]
```

然后：

``` bash
make DESIGN_CONFIG=./designs/asap7/tensor_dot_lane/config.mk synth
# 先看 reports/asap7/tensor_dot_lane/base/synth_stat.txt，再继续：
make DESIGN_CONFIG=./designs/asap7/tensor_dot_lane/config.mk
```

几个预先要想到的问题：

  - <strong>IO 太多</strong>：数一下端口宽度，输入 3622 位、输出 35 位，一共 3657 个 IO 位。单元面积不大、IO 很多的模块，die 周长可能放不下这么多引脚（引脚受限）。如果引脚摆放（`3_2_place_iop`）报错，可以降低 `CORE_UTILIZATION`，或者用 `DIE_AREA`/`CORE_AREA` 直接指定一个更大的 die。真实芯片里 lane 不会单独有引脚，这只是单独练习时的人为问题。

  - <strong>和项目结果对照</strong>：先只跑到 `synth`，看 `synth_stat.txt` 的面积和单元数，再和项目路线 B（`make asap7-synth`，如果你能跑的话）的结果比。两者都用 Yosys、都去掉了相同的 dont-use 单元，但综合脚本不同，数字不会完全一样。

  - <strong>时序</strong>：项目在 Free45、1.25 ns 下发现 lane 内部有 40 级以上的路径。asap7 快得多，1250 ps 下可能轻松满足；那就把周期逐步收紧到项目 ASAP7 路线的默认值 500 ps，看看哪里先违例、违例路径是不是同一条（`r2_dual` $$\to$$ `p4_c`）。

### 第 3 级：tensor\_dot\_group

8 条 lane 加一些控制，文件里多一个 `tensor_dot_group.v`。这一级主要看：单元数增加 8 倍，运行时间增加多少倍？是线性的还是更快？这个比例就是你预估更大模块的依据。

### 第 4 级：tensor\_dot\_core

`tensor_dot_core.v` 开始 `‘include` 头文件（`currygpu_params_constants.vh`、`currygpu_if_constants.vh`、`tensor_constants.vh` 等），要用 ORFS 的 `VERILOG_INCLUDE_DIRS` 指向头文件目录。最省事的办法是直接用 ——那里 `.v` 和 `.vh` 平铺在一起。它还例化了时钟门控 `tensor_clk_gate`（latch + AND），这会产生门控时钟，CTS 和 STA 都要格外注意（回想前面 `check_clock_gate.md` 讲的路径静默退化为 INF 的问题）。

### 第 5 级：tensor\_slice

到这一级，先<strong>只做综合</strong>，记录 Yosys 的时间和内存；如果综合本身就要很久，考虑 ORFS 的层次化选项（`SYNTH_HIERARCHICAL`）或者把 `tensor_dot_core` 先做成一个硬宏（hard macro）再在上层摆放——这是大芯片常用的层次化物理设计方法。无论用哪个工具，都应该给每一级设一个超时，并在超时前保存中间结果。

{% hint style="warning" %}
**关键点**

该分级练习路线的核心目标并非单纯跑通 `tensor_slice`，而是<strong>逐级采集关键基准数据</strong>（单元数、运行时间、峰值内存与 WNS），从而在启动大规模模块前精准外推耗时与瓶颈。若路线 C 的 DC 作业预先具备 lane 与 group 的规模标定数据，即可提前预判 1.25 ns 约束下扁平 `compile_ultra` 的计算复杂度风险。

{% endhint %}

{% hint style="danger" %}
**常见误区**

  - <strong>误区 1：Free45 上 WNS 为负，说明 800 MHz 在 28 nm 上也做不到。</strong> Free45 为 45 nm 开放单元库，速度慢于 28 nm 商用库；且项目自身亦尚未标定 Free45 门限与目标工艺的换算关系。

  - <strong>误区 2：849 mm$$^2$$ 即最终芯片面积。</strong> 该数值仅为 Free45 下不含 SRAM 的纯逻辑单元面积。

  - <strong>误区 3：DC 超时等同于 RTL 功能错误。</strong> 超时仅反映当前规模、扁平综合选项与算力配置超出时间上限，日志中并无语法或综合报错（`errors` 为空）。

  - <strong>误区 4：进度表中的面积数值即最终结果。</strong> 进度表仅记录优化过程中的中间瞬态值。

  - <strong>误区 5：项目流程与 ORFS 相互孤立，无法交叉验证。</strong> 两者同源基于 Yosys 与 OpenSTA，且 ASAP7 的 dont-use 单元清单完全一致，可在小模块上直接交叉比对。

{% endhint %}

{% hint style="info" %}
**本章小结**

  - curryGPU 的 ASIC 工作当前聚焦于综合与时序/面积评估，含路线 A（Free45，CI 门禁）、路线 B（ASAP7，对照观测）与路线 C（SMIC 28 nm DC 作业）。

  - 路线 A/B 由 `run.py` 编排（展开 $$\to$$ 分模块映射 $$\to$$ 层次缓冲 $$\to$$ 基于边界模型的分模块 STA $$\to$$ 汇总与 GATE 判定），并由 `flow.py` 实施依赖与内存受限并发调度。

  - GATE 四项判据为 timed、logic WNS $$\ge 0$$、SRAM WNS $$\ge 0$$ 及逻辑级数不超限；2026-12-18 运行仅 timed 通过。

  - `tensor_slice` 的 DC 作业（1.25 ns、IO 延迟 0.2 ns、`tt_v0p9_25c`、`compile_ultra`）在 17400.9 s 后超时，未产出结果。

  - 渐进实验路线依次为 `gcd` $$\to$$ `tensor_dot_mul` $$\to$$ `tensor_dot_lane` $$\to$$ `tensor_dot_group` $$\to$$ `tensor_dot_core` $$\to$$ `tensor_slice`，应逐级记录资源与时序外推曲线。

{% endhint %}

## 练习

1.  项目的分模块 STA 里，输入输出延迟都设为 0。请说明这样做的好处和风险，以及项目是怎么弥补风险的。

2.  `sta.txt` 里一行写着 `wns -0.131 need 1.381 ns ... local \subcore_top`。其中的 `need 1.381 ns` 是如何计算得出的？它代表什么物理意义？

3.  根据表 29.4，估算一个 `tensor_slice` 里所有 `tensor_dot_mul` 的自身逻辑面积（Free45），以及它占同一 slice 里 lane 自身逻辑面积的比例。

4.  `tensor_slice` 的 DC 作业中，`set_input_delay 0.2` 加在了除 `clk_i` 外的所有输入上，包括复位 `rst_ni`。和项目分模块 STA 的写法相比有什么不同？可能带来什么影响？

5.  你按练习路线跑 `tensor_dot_lane`，在 `3_2_place_iop` 报错了。请给出两种解决办法，并说明它们分别改变了什么。

6.  假设你测得：lane（约 $$N$$ 个单元）用 Yosys 综合 3 分钟，group（约 $$8N$$ 个单元）用 30 分钟。请估计 `tensor_dot_core`（约 $$64N$$ 个单元，假设规模按 lane 数算）的综合时间，并说明这种估计的局限。

## 练习答案与讲解

1.  <strong>答</strong>：
    
      - <strong>好处</strong>：每个模块单独分析时，不需要知道它在上层的环境，约束简单统一，可以全自动地对几千个模块批量跑。端口延迟为 0 相当于把整个周期都给模块内部，模块内部的寄存器到寄存器路径检查不受影响。
    
      - <strong>风险</strong>：跨模块的路径（从一个模块的寄存器出发，经过本模块的输出端口，到另一个模块的寄存器）在单个模块里只算了一部分，单看任何一个模块都可能显得没问题，合起来却超时。
    
      - <strong>弥补</strong>：父模块那一级的运行把子模块替换成边界时序模型，模型包含端口到内部寄存器与内部寄存器到端口的时序弧，跨模块路径即在父模块层级被完整计算。`sta.txt` 中 `sm_top` 的违例路径 `u_smem_bank_top/... -> u_lsu_top/...` 即由此检出。此外，层次化缓冲步骤专门消除了子模块内部负载对父模块不可见的盲区。

2.  <strong>答</strong>：need $$=$$ 周期 $$-$$ WNS $$= 1.25 - (-0.131) = 1.381$$ ns。含义是：仅针对本次运行的最差路径，时钟周期至少须放宽至 1.381 ns 方可消除违例，对应最高频率约 $$1/1.381 \approx 724$$ MHz。表中 WNS 为正的行，其所需最小周期小于 1.25 ns，表明尚有正裕量。按所需周期排序可直接量化各模块距离目标频率的差距。

3.  <strong>答</strong>：每个 slice 的乘法器数：$$32768 / 32 = 1024$$ 个；每个的自身逻辑约 $$44.218\,\text{mm}^2 / 32768 \approx 1349\,\mu\text{m}^2$$。所以一个 slice 里乘法器自身逻辑约 
    
    $$
    1024 \times 1349\,\mu\text{m}^2 \approx 1.38\,\text{mm}^2
    $$
    

     （等价算法：$$44.218 / 32 \approx 1.38\,\text{mm}^2$$。）
    
    同一 slice 里 lane 的<strong>自身</strong>逻辑：$$100.393 / 32 \approx 3.14\,\text{mm}^2$$。比例约 $$1.38 / 3.14 \approx 44\%$$。
    
    注意自身逻辑面积口径不含子模块，故 lane 的 3.14 mm$$^2$$ 未计入乘法器；若需统计 lane 含乘法器与加法树在内的总面积，须累加各子模块面积。阅读面积报告时务必区分自身面积（self）与含层次总面积（inclusive）两种口径。

4.  <strong>答</strong>：分模块 STA 对 `rst_ni` 设了 `set_false_path -from [get_ports rst_ni]`，复位端口出发的路径不检查；DC 脚本里没有这句，`rst_ni` 被当成普通数据输入，带 0.2 ns 的输入延迟，到所有寄存器复位端的路径都要在 1.25 ns 内满足。
    
    可能的影响（推测）：复位通常扇出极大，在设计里连到成千上万个触发器。DC 会把它当成时序关键路径，插大量缓冲器去满足时序，增加面积和运行时间。复位的时序一般由专门的复位同步和复位树来处理（《签核时序与 ECO》一章提到的复位相关检查），不应该在普通数据路径约束里顺带检查。这是否是这次超时的原因之一，需要对比实验才能确认，本书不下结论。

5.  <strong>答</strong>：
    
    1.  <strong>降低 `CORE_UTILIZATION`</strong>，比如从 40 降到 15。core 面积按 $$1/\text{利用率}$$ 变大，周长按 $$1/\sqrt{\text{利用率}}$$ 变长，能放的引脚就多了。代价是 die 变大、单元摊得更开（可配合调 `PLACE_DENSITY`）。
    
    2.  <strong>直接指定 `DIE_AREA` 和 `CORE_AREA`</strong>（左下角和右上角坐标，单位 $$\mu$$m），例如做一个又宽又扁的 die，让周长足够放下 3657 个引脚。这样 die 的大小由引脚决定，而不是由单元面积决定。
    
    两种方法都只是为了单独练习这个模块；在真实芯片里，lane 埋在 group 里面，没有自己的引脚，不存在这个问题。

6.  <strong>答</strong>：从 lane 到 group，单元数 $$\times 8$$，时间 $$\times 10$$，说明运行时间增长比单元数略快。设时间 $$\propto (\text{单元数})^k$$，则 $$8^k = 10$$，$$k = \ln 10 / \ln 8 \approx 1.11$$。core 是 group 的 8 倍，估计时间 $$\approx 30 \times 8^{1.11} \approx 30 \times 10 = 300$$ 分钟，约 5 小时。
    
    局限：(1) 只有两个数据点，拟合的指数很不可靠；(2) core 里不只是 lane 的复制，还有解码器、时钟门控、控制逻辑，单元构成不同；(3) 内存可能先成为瓶颈，一旦用到交换分区时间会陡增；(4) 不同工具（Yosys、DC）、不同选项（扁平还是层次化）的增长规律完全不同。因此该外推值仅用于战略决策——5 小时量级已表明应切换为层次化综合，而不应用于精确工期排期。

## 延伸阅读

  - curryGPU 仓库内： 下的 `check_clock_gate.md`、`check_hierarchy_fanout.md`、`check_levels.md`（每份均先列出失效模式再给出回归检查方法，展示了面向失效模式的验证规范写法）； 的 `make help` 文字。

  - ORFS 的层次化流程和大设计技巧：ORFS 文档中的 Tips on Building Large Designs 页面（<https://openroad-flow-scripts.readthedocs.io/>）。

  - B. Tine 等，<em>Vortex: Extending the RISC-V ISA for GPGPU and 3D-Graphics</em>，MICRO 2021，arXiv:2110.10857。

  - 香山处理器文档：<https://xiangshan-doc.readthedocs.io>。

  - OpenSTA 命令参考（`find_timing_paths`、`report_checks` 等）：OpenROAD 文档中的 sta 模块页面 <https://openroad.readthedocs.io/>。
