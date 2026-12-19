# 读懂综合报告与案例分析

{% hint style="info" %}
**本课目标**

掌握综合报告（DC 的 `report_qor`、`report_timing`、`report_area`、`report_power`、`check_design` 及 Yosys 的 `stat`、`sram_cost.py`）的指标解读与常见告警处理原则；能够基于日志与规模特征定位大规模 GPU 设计综合超时或 QoR 退化的根因。

{% endhint %}

综合完成后会输出大量日志与统计报告。本节建立层次化的 QoR 诊断流程，并以开源 RISC-V GPU 项目 Vortex 的实测数据与工程日志记录演示大规模设计的性能瓶颈定位方法。

## 综合 QoR 层次化诊断分流流程

判读综合结果应严格遵循前置连通性与约束完备性校验 $$\to$$ 全局 QoR 门限判定 $$\to$$ 分项根因分流的顺序（图 17.1）。若前置检查阶段即存在多驱动、缺失库映射或未约束路径，后续报告中的时序与面积数据均不具备工程参考价值。

![](assets/s3-03-synthesis-reports-1.svg)

*图 17.1　综合 QoR 诊断分流流程图：从前置检查与全局报告分流至四类根因排查*

{% hint style="warning" %}
**关键点**

报告判读顺序：<strong>`check_design`/`check_timing` 与日志告警（验证输入与约束有效）$$\to$$ `report_qor`（评估全局指标）$$\to$$ 按违例类型下钻 `timing`/`area`/`power`/`constraint` 定位根因</strong>。

{% endhint %}

本章所有报告样例均为<strong>教学示意</strong>：格式参照 DC 常见输出排版，数值不对应特定工艺节点，不同版本工具字段略有差异。

## report\_qor：一页纸看全局

QoR 是 Quality of Results（结果质量）的缩写。`report_qor` 把时序、规模、面积、设计规则、运行时间汇总在一页里：

``` 
  Timing Path Group 'clk'
  -----------------------------------
  Levels of Logic:              18.00
  Critical Path Length:          1.08
  Critical Path Slack:           0.03
  Critical Path Clk Period:      1.25
  Total Negative Slack:          0.00
  No. of Violating Paths:        0.00
  Worst Hold Violation:          0.00
  Total Hold Violation:          0.00
  No. of Hold Violations:        0.00
  -----------------------------------

  Cell Count
  -----------------------------------
  Hierarchical Cell Count:          6
  Leaf Cell Count:              52340
  Buf/Inv Cell Count:            8120
  Combinational Cell Count:     44210
  Sequential Cell Count:         8130
  Macro Count:                      0
  -----------------------------------

  Area
  -----------------------------------
  Combinational Area:    31502.40
  Noncombinational Area: 28455.00
  Buf/Inv Area:           3920.10
  Macro/Black Box Area:      0.00
  Cell Area:             59957.40
  Design Area:           59957.40

  Design Rules
  -----------------------------------
  Total Number of Nets:         61210
  Nets With Violations:             3
  Max Trans Violations:             3
  Max Cap Violations:               0
  -----------------------------------

  Overall Compile Time:          1520.33
  Overall Compile Wall Clock Time: 612.84
```

逐块读：

  - <strong>Timing Path Group</strong>：每个路径组（通常一个时钟一个组，另外还有输入输出相关的组）一块。最要紧的三行：<strong>Critical Path Slack</strong>（最差 slack，也就是 WNS）、<strong>Total Negative Slack</strong>（TNS，所有违例 slack 之和）、<strong>No. of Violating Paths</strong>（违例端点数）。这里 slack $$=1.25$$ 周期 $$-$$ 1.08 路径长度 $$-$$ 其余开销 $$= +0.03$$ ns，勉强满足。

  - <strong>Levels of Logic</strong>：最差路径上经过多少级逻辑。级数太多（比如 1.25 ns 周期下几十级），说明 RTL 结构需要改（插流水线、拆逻辑），光靠综合工具很难救。

  - <strong>Hold 三行</strong>：综合阶段时钟是理想的，hold 一般不在这里修，看看即可，真正的 hold 修复在时钟树之后。

  - <strong>Cell Count</strong>：叶子单元总数、缓冲/反相器个数、时序单元个数。Buf/Inv 占比很高，往往说明有高扇出网络或者工具在拼命修时序。

  - <strong>Area</strong>：组合面积 + 非组合（时序单元）面积 = 单元总面积。单位跟单元库走（大多数库是 µm$$^2$$，以库文件的说明为准）。

  - <strong>Design Rules</strong>：max\_transition、max\_capacitance 违例数，不为 0 要跟进。

  - <strong>Compile Time</strong>：CPU 时间和墙钟时间。多核运行时 CPU 时间会大于墙钟时间。

## report\_timing：钻进最差路径

`report_timing` 的格式和《读懂时序报告》一章学过的 STA 报告基本一样，多了几处综合特有的信息：

    Operating Conditions: tt_0p9v_25c   Library: stdcell_tt
    Wire Load Model Mode: top
    
      Startpoint: u_alu/a_q_reg[3]
                  (rising edge-triggered flip-flop clocked by clk)
      Endpoint: u_alu/sum_q_reg[31]
                (rising edge-triggered flip-flop clocked by clk)
      Path Group: clk
      Path Type: max
    
      Des/Clust/Port     Wire Load Model       Library
      ------------------------------------------------
      my_top             wl_50k                stdcell_tt
    
      Point                                    Incr       Path
      -----------------------------------------------------------
      clock clk (rise edge)                    0.00       0.00
      clock network delay (ideal)              0.00       0.00
      u_alu/a_q_reg[3]/CK (DFFRX1)             0.00       0.00 r
      u_alu/a_q_reg[3]/Q (DFFRX1)              0.11       0.11 r
      u_alu/add_52/U12/Y (XOR2X1)              0.07       0.18 f
      ...（中间省略 15 级）
      u_alu/sum_q_reg[31]/D (DFFRX1)           0.02       1.08 r
      data arrival time                                   1.08
    
      clock clk (rise edge)                    1.25       1.25
      clock network delay (ideal)              0.00       1.25
      clock uncertainty                       -0.10       1.15
      u_alu/sum_q_reg[31]/CK (DFFRX1)          0.00       1.15 r
      library setup time                      -0.04       1.11
      data required time                                  1.11
      -----------------------------------------------------------
      data required time                                  1.11
      data arrival time                                  -1.08
      -----------------------------------------------------------
      slack (MET)                                         0.03

  - <strong>Wire Load Model</strong>：这条路径的连线是用哪个线负载模型估的（topographical 模式下没有这一栏）。

  - <strong>clock network delay (ideal)</strong>：综合时时钟是理想的，延迟为 0——这正是上一章指出的综合阶段 slack 仅为早期估算的根源。

  - <strong>单元名里的线索</strong>：`add_52` 这样的名字说明它来自 RTL 第 52 行附近的一个加法运算符，可以据此回到 RTL 找对应的代码。

绘制该路径的时序预算分解图：

![](assets/s3-03-synthesis-reports-2.svg)

## report\_area：面积花在哪

    Number of ports:                         1530
    Number of nets:                         61210
    Number of cells:                        52340
    Number of combinational cells:          44210
    Number of sequential cells:              8130
    Number of macros/black boxes:               0
    Number of buf/inv:                       8120
    Number of references:                     182
    
    Combinational area:              31502.40
    Buf/Inv area:                     3920.10
    Noncombinational area:           28455.00
    Macro/Black Box area:                0.00
    Net Interconnect area:      undefined  (Wire load has zero net area)
    
    Total cell area:                 59957.40
    Total area:                 undefined

几个要点：

  - <strong>Noncombinational area</strong> 是触发器和锁存器的面积。在这个示意例子里它占了将近一半——若 RTL 中存在大规模以触发器阵列实现的存储器，该占比会进一步攀升，这正是排查“触发器爆炸”的关键诊断线索。

  - <strong>Net Interconnect area undefined</strong>：线负载模型没有给连线面积，所以总面积显示 undefined，看 <strong>Total cell area</strong> 就行。

  - 加 `-hierarchy` 选项可按模块层次列出面积，定位面积占比最高的子模块。

![](assets/s3-03-synthesis-reports-3.svg)

设计 B 的面积主要被时序单元占了——这样的设计要先确认：这些触发器里，有多少属于按地址寻址的存储器，本该采用 SRAM 宏单元实现。

## report\_power：功耗估计

``` 
  Global Operating Voltage = 0.9
  Power-specific unit information :
    Voltage Units = 1V
    Capacitance Units = 1.000000ff
    Time Units = 1ns
    Dynamic Power Units = 1mW    (derived from V,C,T units)
    Leakage Power Units = 1nW

  Cell Internal Power  =  18.4210 mW   (63%)
  Net Switching Power  =  10.8125 mW   (37%)
                         ---------
Total Dynamic Power    =  29.2335 mW  (100%)

Cell Leakage Power     = 512.3400 uW
```

  - <strong>Cell Internal Power</strong>：单元内部的功耗（内部节点充放电、短路电流）；

  - <strong>Net Switching Power</strong>：给连线和下一级输入电容充放电的功耗，就是《延迟从哪来，时序违例怎么修》一章说的 $$C V^2 f$$ 那一类；

  - <strong>Leakage</strong>：漏电，和翻转无关，只要通电就有。

{% hint style="danger" %}
**常见误区**

综合报告给出的功耗（如 29 mW）不能直接等同于流片后的实测芯片功耗。动态功耗强依赖于信号翻转率（toggle rate）：在未导入门级/RTL 仿真生成的 SAIF 翻转活动文件时，DC 按默认值（`power_default_toggle_rate`）估算开关活动度，误差显著。综合阶段的功耗数值仅适用于相同假设下的架构/脚本横向对比，不可直接作为绝对签核值。

{% endhint %}

## check\_design：综合前的设计连通性检查

`check_design` 输出一份按类别汇总的问题清单，然后是逐条警告。下面是示意（消息编号 `LINT-xx` 以你所用的版本为准）：

``` 
 Information: Checking design 'my_top'
 ...
 Inputs/Outputs                                                      25
     Unconnected ports (LINT-xx)                                     21
     Feedthrough (LINT-xx)                                            4
 Cells                                                               12
     Cells do not drive (LINT-xx)                                    12
 Nets                                                                 2
     Multiply driven net (LINT-xx)                                    2

Warning: In design 'u_dbg', port 'dbg_o[7]' is not connected to any nets.
Warning: In design 'my_top', cell 'U123' does not drive any nets.
```

处理原则：<strong>每一类告警均须追溯根因，明确判定修复或签核豁免（waive）</strong>。未连接的调试端口可豁免，而多驱动冲突必须修复。

## 常见警告及处理

### 推断出锁存器（latch）

组合逻辑的 `always` 块中，若某条件分支未对输出变量赋值，电路必须保持上一状态值，综合工具因而推断出<strong>锁存器</strong>：

``` verilog
always @(*) begin
  if (sel) y = a;      // sel=0 时 y 没赋值 -> 推断出锁存器
end
```

![](assets/s3-03-synthesis-reports-4.svg)

<strong>怎么发现</strong>：DC 在 `elaborate` 阶段打印的 Inferred memory devices 表中，Type 一栏会标注 `Latch`；Yosys 的 `proc` 同样会报告推断出的锁存器（可通过 `synth -latches` 控制提示、告警或报错等级）。

<strong>怎么处理</strong>：

  - 无意的锁存器：给所有分支赋值，或在 `always` 块开头先给默认值；`case` 语句补 `default`。

  - 有意的锁存器：比如时钟门控单元里的锁存器。例如开源 GPU Vortex 的 `hw/syn/libs/no_mem/VX_clockgate_asic.v` 仅包含 1 位低电平透明锁存器 `en_latched`，用以消除门控毛刺，且在 ASIC 流程中通过 `techmap` 直接替换为库内集成时钟门控单元 `CLKGATETST_X1`。

### 未连接的端口、不驱动任何东西的单元

模块的输出没人用，或者输入悬空。悬空的<strong>输入</strong>最危险：它在仿真里是 X，在芯片里是一个不确定的电平。处理：

  - 输入悬空：确认是不是漏连了；确实不用的接常数。

  - 输出没人用：通常可以接受，综合工具会把只驱动它的逻辑删掉（这也是上一章死逻辑删除优化的触发条件）。

### 多驱动（multiple drivers）

同一根线被两个地方驱动，比如两个 `assign` 写了同一个信号，或者两个 `always` 块给同一个寄存器赋值。

![](assets/s3-03-synthesis-reports-5.svg)

除了三态总线（现在芯片内部基本不用），多驱动<strong>一定是 bug</strong>，必须修 RTL。DC 和 Yosys 都会报警告或错误；Yosys 的 `check` 会报告 `multiple conflicting drivers`。

### 未约束的路径

一条路径如果起点或终点没有被任何时钟约束覆盖（比如输入端口没有 `set_input_delay`、某个寄存器的时钟没定义），综合工具就<strong>不会去优化它</strong>，STA 也不会检查它。它不会产生报错，但既不会被时序驱动优化，也不会计入违例统计。

![](assets/s3-03-synthesis-reports-6.svg)

<strong>怎么发现</strong>：`check_timing` 会列出 `not constrained for maximum delay` 之类的端点；`report_timing` 里会出现 `Path is unconstrained`。<strong>处理</strong>：补上漏掉的时钟和 IO 约束；确实不需要检查的（如异步复位、跨时钟域的同步器入口）显式写 `set_false_path`，并写注释说明原因。

### 警告清单

| 警告       | 典型原因                            | 处理                 |
| :------- | :------------------------------ | :----------------- |
| 推断出锁存器   | 组合 always 块分支没赋全；case 缺 default | 补默认值；有意的锁存器改为例化库单元 |
| 端口未连接    | 漏连；调试端口不用                       | 输入必须处理；输出确认后可接受    |
| 单元不驱动任何线 | 输出没被用到                          | 通常可接受，综合会删掉        |
| 多驱动      | 两处给同一信号赋值                       | 必须修 RTL            |
| 未约束路径    | 漏写时钟/IO 约束                      | 补约束或显式 false path  |
| 位宽/符号转换  | 有符号和无符号混用、截断                    | 逐条确认是否有意           |

最后一行在大型 SystemVerilog/Verilog 模块综合日志里非常常见，例如 elaborate 时会出现成百上千条 `signed to unsigned conversion occurs. (VER-318)`。它们多数是常见写法（例如用整数做下标）引起的，不一定是 bug，但最好抽查几处确认。

## 综合常见问题

| 现象                  | 先查什么                                         |
| :------------------ | :------------------------------------------- |
| 网表里全是 GTECH 单元      | `target_library` 是否设对、能否找到                   |
| 某个模块综合后消失           | 输出是否被用到；顶层是否例化                               |
| 寄存器比 RTL 少很多        | 日志里的寄存器删除/合并信息（OPT-1206、OPT-1207、OPT-1215）   |
| WNS 很大、逻辑级数很多       | RTL 结构问题，考虑流水线；约束是否过紧或漏写多周期                  |
| max\_transition 违例多 | 高扇出网络（复位、使能）；是否设了 driving cell、ideal network |
| 运行时间极长、内存极大         | 设计规模、打平、触发器存储、大 MUX、约束、effort——见下面的案例        |

## 大案例：开源 GPU Vortex 综合中的两类典型瓶颈

本节结合本书 `examples/06_vortex_gpu/` 的实测输出与 Vortex 上游 `hw/syn/yosys/run_synth.sh` 的真实工程注释，剖析大型 GPU 综合最常遇到的两类性能与质量瓶颈：<strong>未隔离的大容量存储</strong>与<strong>无运行时间上界的顺序优化</strong>。

### 瓶颈一：存储阵列若不隔离为黑盒，触发器数量会爆炸

在 Vortex 的 `hw/syn/yosys/Makefile` 注释中明确指出：<strong>若未定义 `-D ASIC`，所有 RAM 宏会直接推断为触发器阵列</strong>，一个缓存模块就可能膨胀到上百万个单元且 SRAM 面积为零。开启 `-D ASIC` 后，`VX_core_top`（RV32IM、1 核 / 4 warp / 4 thread）的 9 块大容量同步存储全部路由到 `VX_dp_ram_asic` / `VX_sp_ram_asic` 黑盒（由 `examples/results/06_vortex_gpu/core_sram_area.rpt` 实测统计）：

| 黑盒类型             | 实例数 |   深度 $$\times$$ 位宽 |      总容量 | 对应功能模块              |
| :--------------- | --: | -----------------: | -------: | :------------------ |
| `VX_sp_ram_asic` |   4 | $$1024 \times 32$$ | 16.0 KiB | `lmem_unit`（本地共享存储） |
| `VX_dp_ram_asic` |   1 |  $$256 \times 64$$ |  2.0 KiB | `icache_l0`（指令缓存）   |
| `VX_dp_ram_asic` |   4 |  $$32 \times 128$$ |  2.0 KiB | `gpr_ram`（通用寄存器堆）   |

即便隔离了这 20 KiB（163 840 位）的 SRAM，最小单核 `VX_core_top` 仍包含 159 667 个标准单元（其中 33 472 个触发器，占总面积 44.0%）。从子模块面积排行（图 17.2）可见，许多未达宏阈值的内部 FIFO 与上下文表（如 `dispatcher` 的 `VX_dp_ram` 队列与 `cta_ctx_ram`）仍占据了面积榜前列。

![](assets/s3-03-synthesis-reports-7.svg)

*图 17.2　`VX_core_top` 实测面积排名前列的代表性子模块（数据取自 `examples/results/06_vortex_gpu/core_stat_summary.txt`）*

{% hint style="info" %}
**案例：OpenROAD 流程为什么要设 SYNTH\_MEMORY\_MAX\_BITS**

OpenROAD-flow-scripts 有一个变量 `SYNTH_MEMORY_MAX_BITS`，默认值 4096。官方文档的解释是：理想情况下，远大于 1024 位的 RAM 应该使用真实的 RAM 宏单元（或逼真的 fakeram 模型）；设这个上限的目的，是让<strong>本该放进宏单元的读写存储器不会悄悄地变成触发器</strong>——超过上限，综合就会报错停下。只读的 ROM 不算在内，因为它本来就会被当作普通逻辑综合。

ORFS 自带的大处理器设计（例如 `nangate45/ariane133`、`nangate45/black_parrot`）都把缓存等存储做成了 `fakeram45_` 宏单元，而不是触发器。

来源：OpenROAD-flow-scripts 文档 FlowVariables 页面（`SYNTH_MEMORY_MAX_BITS` 条目）；ORFS 仓库中各设计的 `config.mk`。

{% endhint %}

### 瓶颈二：无时间上界的 ABC 顺序优化导致 16 小时以上超时

Vortex 仓库 `hw/syn/yosys/run_synth.sh` 记录了一起极具代表性的综合超时事故：Yosys 默认的 `abc -liberty` 映射脚本包含 `&fraig; scorr; dc2; dretime; retime; &dch` 等顺序优化遍，其中 `scorr` 与 `&dch` <strong>没有运行时间上界</strong>，在触发器数量大时计算量骤增。某含 517 914 个触发器的图形模块 `gfx` 在该默认脚本下运行超过 <strong>16 小时</strong>仍未结束；改用去掉这些顺序遍的限界脚本（仅保留 `strash; &get -n; &nf {D}; &put; buffer; upsize; dnsize; stime -p`）后，同一网表在 <strong>4 分钟内</strong>完成映射，并同样满足 2500 ps 目标。

### 瓶颈三：层次化保留下的跨模块未缓冲高扇出路径

在本书 `examples/06_vortex_gpu/` 第 4 级实测中，`VX_core_top` 保留了层次边界（未做全局打平），因此 Yosys `abc` 仅在子模块内部插入缓冲，未能对跨模块控制线做缓冲优化。OpenSTA 报告（`core_sta.rpt`）直观暴露了这一现象：在 5.0 ns 周期下，最差路径出现 $$-1.425$$ ns 违例（1.25 ns 下为 $$-5.175$$ ns），其中仅 `muldiv_unit/_203_` 一个 `NAND2_X1` 单元延迟就高达 <strong>4.479 ns</strong>，占整条路径 6.384 ns 的 70%。一旦后续进入物理布局布线阶段由 OpenROAD Resizer 完成缓冲插入，或改用打平/层次化缓冲流程，这类假性瓶颈即会大幅收敛。

{% hint style="info" %}
**案例：Basilisk——把变量下标改成块选择器，面积少 22%**

Basilisk 团队在用 Yosys 综合他们的 Linux 级 RISC-V SoC 时发现：Yosys 把<strong>变量下标的部分选择</strong>（indexed part-select）当作移位操作展开，产生了大量没用的逻辑。他们写了一个优化 pass，把这类写法映射成块状的多路选择器，仅这一项就让逻辑面积减少 22%、频率提高 12%。

加上其他优化（改进的 ABC 脚本、专门的运算单元库），整个 SoC 的综合时间从 5.4 小时降到 2.2 小时，峰值内存从 217 GB 降到 75 GB，逻辑面积从 1.8 MGE 降到 1.1 MGE，频率从 33 MHz 提高到 77 MHz。

启示：<strong>综合运行时间不仅取决于算力规模，更直接受制于 RTL 输入网表的电路拓扑结构与映射脚本配置</strong>。同一份功能，换一种写法或映射脚本，运行时间、内存、面积可以差好几倍。

来源：P. Sauter, T. Benz 等，<em>Insights from Basilisk: Are Open-Source EDA Tools Ready for a Multi-Million-Gate, Linux-Booting RV64 SoC Design?</em>，IWLS 2024，arXiv:2405.04257。

{% endhint %}

### 诊断综合耗时过长的七步排查流程

![](assets/s3-03-synthesis-reports-8.svg)

{% hint style="info" %}
**本章小结**

1.  报告诊断顺序：`check_design`/`check_timing` 与告警 $$\to$$ `report_qor` $$\to$$ 分项下钻 `timing`/`area`/`power`。

2.  `report_qor` 核心指标：WNS/TNS、违例路径数、逻辑级数、单元数/面积、DRC 违例与编译耗时；`report_area` 中非组合面积异常偏高常提示存在触发器阵列存储。

3.  `report_power` 在缺失 SAIF 翻转数据时仅作相对对比参考；常见致命告警包括无意锁存器、悬空输入、多驱动与未约束路径。

4.  大型 GPU 综合的核心风险：漏黑盒化 SRAM 导致触发器膨胀、默认 ABC 顺序遍耗时失控，以及未缓冲的跨层次高扇出线网。

5.  慢综合诊断七步：阶段定位 $$\to$$ 规模估算 $$\to$$ 打平度 $$\to$$ 触发器存储 $$\to$$ 大 MUX $$\to$$ 约束完备性 $$\to$$ 优化 effort。

{% endhint %}

## 练习

1.  某 report\_qor 显示：Critical Path Slack $$=-0.12$$，Total Negative Slack $$=-35.6$$，No. of Violating Paths $$=812$$，Levels of Logic $$=42$$，时钟周期 1.25 ns。你会先怀疑什么？下一步看哪个报告？

2.  下面的代码会推断出什么？怎么改？
    
    ``` verilog
    always @(*) begin
      case (op)
        2'b00: y = a + b;
        2'b01: y = a - b;
        2'b10: y = a & b;
      endcase
    end
    ```

3.  report\_area 显示 Noncombinational area 占总面积的 70%。列出两种可能的原因，以及如何进一步确认。

4.  结合本章 Vortex 案例，说明“综合超时”与“综合出错”的区别，以及为何日志中没有 Error 也不代表流程正常。

5.  一个读口的写法是 `assign d = mem[idx*64 +: 64];`，其中 `mem` 是 128 行 $$\times$$ 64 位。估算这个读口需要多少个二选一（2:1 MUX）单元（假设采用二叉树级联），并和一块 128$$\times$$64 的 SRAM 比较。

6.  若综合时间预算仅有 2 小时，需要为一个全新大型 GPU 模块获取近似面积与时序评估结果，应如何规划综合实验步骤？

## 练习答案与讲解

### 第 1 题：先看逻辑级数

最醒目的是 <strong>Levels of Logic = 42</strong>。1.25 ns 里放 42 级逻辑，平均每级不到 30 ps，在大多数工艺里都很难做到。这通常说明 <strong>RTL 结构太深</strong>，需要插流水线或重写，而不是靠综合工具。WNS 只差 0.12 ns，但违例路径有 812 条、TNS 为 $$-35.6$$，说明问题不是一条路径，而是一大类路径。

下一步：`report_timing -max_paths 20`（或按端点分组）看这 812 条路径的起点和终点集中在哪些模块、经过哪些运算符；再看是不是有漏写的多周期路径。

### 第 2 题：case 缺 default

`op = 2’b11` 时 `y` 没有被赋值，所以 `y` 必须保持原值，工具会推断出<strong>锁存器</strong>。修改方法：

``` verilog
always @(*) begin
  y = '0;                 // 先给默认值
  case (op)
    2'b00: y = a + b;
    2'b01: y = a - b;
    2'b10: y = a & b;
    default: y = '0;      // 或者补 default
  endcase
end
```

两种方法用一种即可。确认方法：重新 elaborate，看 Inferred memory devices 表里不再有 `Latch`。

### 第 3 题：时序面积占 70%

可能原因：

1.  <strong>用触发器搭了大块存储</strong>（寄存器堆、缓冲区、查找表）；

2.  <strong>流水线级数很多、位宽很宽</strong>，大量数据寄存器；

3.  组合逻辑被大量优化掉了（比如常量传播），显得时序面积比例高。

确认方法：看 elaborate 的 Inferred memory devices 表，找出位宽最大的寄存器；用 `report_area -hierarchy` 看哪个模块的时序面积最大；回到 RTL 判断这些寄存器是否属于按地址访问的存储器结构。

### 第 4 题：超时 vs 出错

<strong>出错</strong>是工具发现了它处理不了的问题（语法错误、无法解析的引用、库缺失），会打印 Error 并停止。<strong>超时</strong>是工具一直在正常工作（或陷在无时间上界的组合/顺序优化算法里，如 ABC 默认的 `scorr`/`&dch`），直到外部时间上限到达被强行终止。

没有 Error 不代表没问题：大量 lint 告警、有符号/无符号转换提示、异常寄存器移除信息不会中止编译，但可能掩盖 RTL 逻辑缺陷或约束遗漏。而且超时本身即意味着流程失败：未产出网表则后续物理实现无法推进。

### 第 5 题：变量下标读口的代价

128 行选 1 行，用 2:1 MUX 搭树需要 $$128-1=127$$ 个 2:1 MUX（每一位）。64 位就是 $$127\times 64 = 8128$$ 个 2:1 MUX，还没算 128$$\times$$64 $$=$$ 8192 个存储触发器和写入逻辑。

一块 128$$\times$$64 的 SRAM 宏单元：存储单元是 8192 个 6 管单元，读出靠共享的位线和灵敏放大器，地址译码也是共享的。其版图面积通常远小于 8192 个触发器、8128 个 2:1 MUX 与写入控制逻辑之和（具体倍率取决于工艺与存储器编译器）。更重要的是：SRAM 在综合里是黑盒，不消耗任何综合时间。代价是 SRAM 每拍只能读出有限的几行，并且有自己的时序要求；如果设计要求所有位每拍同时可见，就不能用 SRAM。

### 第 6 题：2 小时的预算

一个可行的安排：

1.  前 10 分钟：只跑到 link，加 check\_design、高扇出报告，确认没有致命问题；

2.  补上 driving cell、load、uncertainty、max\_transition，对复位设 ideal network；

3.  分别综合几个代表性最小计算基元（如 Vortex 中的 `VX_multiplier`、`VX_tcu_fedp_tfr`），确保开启 `-D ASIC` 隔离 SRAM 黑盒并选用限界映射脚本，得到单模块面积、耗时与时序；

4.  按例化次数相乘，估算总面积（例如 lane 面积 $$\times$$ 64）；

5.  记录每个子模块的运行时间，判断完整综合大概需要多久、是否需要自底向上的方案。

这样 2 小时内即可获得精度满足架构权衡与预算决策的估算数据，避免再次陷入全芯片超时无产出。

## 延伸阅读

  - P. Sauter, T. Benz, P. Scheffler, F. K. Gürkaynak, L. Benini，<em>Insights from Basilisk: Are Open-Source EDA Tools Ready for a Multi-Million-Gate, Linux-Booting RV64 SoC Design?</em>，IWLS 2024：`https://arxiv.org/abs/2405.04257`

  - OpenROAD-flow-scripts 流程变量（`SYNTH_MEMORY_MAX_BITS`、`SYNTH_HIERARCHICAL` 等）：`https://openroad-flow-scripts.readthedocs.io/en/latest/user/FlowVariables.html`

  - Yosys 官方文档：`https://yosyshq.readthedocs.io/projects/yosys/en/latest/`

  - Synopsys Design Compiler 产品页：`https://www.synopsys.com/implementation-and-signoff/rtl-synthesis-test/design-compiler.html`

  - Vortex 开源 GPU Yosys 综合流程与 `run_synth.sh`：`https://github.com/vortexgpgpu/vortex`
