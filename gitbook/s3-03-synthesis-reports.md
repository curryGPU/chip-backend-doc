# 读懂综合报告与案例分析

{% hint style="info" %}
**本课目标**

掌握 DC 五类核心报告（`report_qor`、`report_timing`、`report_area`、`report_power`、`check_design`）的指标解读与常见告警（锁存器推断、悬空端口、多驱动、未约束路径）处理原则；能够基于日志进度表与特征告警定位大规模设计综合超时或 QoR 退化的根因。

{% endhint %}

综合完成后会输出大量日志与统计报告。本节建立层次化的 QoR 诊断流程，并通过 curryGPU `tensor_slice` 超时（17400.9 s）的真实日志演示大型设计的性能瓶颈定位方法。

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

    Operating Conditions: tt_v0p9_25c   Library: stdcell_tt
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

  - <strong>Noncombinational area</strong> 是触发器和锁存器的面积。在这个示意例子里它占了将近一半——若 RTL 中存在大规模以触发器阵列实现的存储器，该占比会进一步攀升，这正是后文 `tensor_slice` 案例的关键诊断线索。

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

  - 有意的锁存器：比如时钟门控单元里的锁存器。curryGPU tensor\_slice 的 DC 日志里，整个设计只推断出<strong>一个</strong> 1 位锁存器：`tensor_clk_gate` 模块第 21 行附近的 `GATE_GEN.en_l_reg`，它正是门控单元里的那个锁存器，属于有意为之。更规范的做法是直接例化库里的 ICG 单元，而不是让工具从 RTL 推断。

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

最后一行在 tensor\_slice 的日志里就有：elaborate 时有 289 条 `signed to unsigned conversion occurs. (VER-318)`。它们多数是常见写法（例如用整数做下标）引起的，不一定是 bug，但最好抽查几处确认。

## 综合常见问题

| 现象                  | 先查什么                                         |
| :------------------ | :------------------------------------------- |
| 网表里全是 GTECH 单元      | `target_library` 是否设对、能否找到                   |
| 某个模块综合后消失           | 输出是否被用到；顶层是否例化                               |
| 寄存器比 RTL 少很多        | 日志里的寄存器删除/合并信息（OPT-1206、OPT-1207、OPT-1215）   |
| WNS 很大、逻辑级数很多       | RTL 结构问题，考虑流水线；约束是否过紧或漏写多周期                  |
| max\_transition 违例多 | 高扇出网络（复位、使能）；是否设了 driving cell、ideal network |
| 运行时间极长、内存极大         | 设计规模、打平、触发器存储、大 MUX、约束、effort——见下面的案例        |

## 大案例：curryGPU tensor\_slice 的 DC 综合为什么没有结果

### 任务配置（事实）

curryGPU 项目在 `.eda_staging/tensor_slice/` 下准备了一个综合任务，配置文件 `eda.toml` 的全部内容是：

    top = "tensor_slice"
    clock = { port = "clk_i", period_ns = 1.25 }
    io_delay_ns = 0.2
    corners = ["tt_v0p9_25c"]
    flows = ["dc"]

也就是：顶层 `tensor_slice`，时钟端口 `clk_i`，周期 1.25 ns（800 MHz），输入输出延迟 0.2 ns，一个工艺角 `tt_v0p9_25c`，只跑 DC。同目录下 `rtl/` 里有 44 个 `.v` 文件和一批 `.vh` 头文件。

运行结果 `tensor_slice_out/summary.json` 的关键内容：

    "library": "SMIC 28 nm HDC30P140 RVT standard cells, 1P8M",
    "dc": { "exit_code": null, "timed_out": true, "seconds": 17400.9,
            "ok": false, "errors": [], "area_um2": null, "cells": null,
            "sequential_cells": null, "latches": null, "wns_ns": null,
            "power_mw": null }

DC 运行了 17400.9 秒（约 4 小时 50 分）后<strong>超时</strong>，被终止；没有错误（`errors` 为空），也没有任何面积、单元数、时序、功耗结果。同目录的 `flow.log` 是空文件，唯一的线索是 20429 行的 `dc/dc.log`。

### 日志里实际有什么（事实）

上一章已经从日志还原了脚本：只设了一个标准单元库、读 RTL、elaborate、link、三条约束（时钟、输入延迟、输出延迟），然后是不带选项的 `compile_ultra`。下面按时间顺序看日志记录了什么。

##### (1) elaborate：推断出的寄存器

elaborate 阶段，DC 为每个 `always` 块打印了 Inferred memory devices 表。把日志里所有这样的表加起来，共 407 行、148080 位触发器，只有 1 位锁存器（就是前面说的时钟门控锁存器）。注意：这是<strong>每个不同的设计（模块的一种参数组合）各算一次</strong>的数字，同一个模块被例化多次时并没有乘上例化次数，所以整个芯片里的真实触发器数只会更多。最宽的几个寄存器如下：

![](assets/s3-03-synthesis-reports-7.svg)

最大的一个，`tensor_staging` 里的 `cst_g_set_g_a_row_row_q`，有 24576 位（3 KB）。翻开 `tensor_staging.v` 第 207 行附近可以看到：它是用 generate 循环写出来的一大片寄存器，每 16 位一组，每组配有独立写使能以及在上下文数据、两个旋转端口和捕获数据之间选择的逻辑。它在功能上是一块<strong>存储器</strong>，但写法是一堆独立的触发器。

##### (2) link：111 个设计

link 显示用到了 111 个设计（同一模块不同参数算不同设计）和一个单元库。

##### (3) compile\_ultra 开始：规模的第一组线索

  - DC 自动补上 DesignWare 库（UISN-40 警告），并提示 `There are 394445 potential problems in your design`（LINT-99），建议运行 `check_design`——但脚本未执行该命令。

  - 47 条唯一化信息（OPT-1056，形如 `Uniquified N instances of design ...`）。例如 `tensor_dot_ge_0000000a` 被唯一化了 3840 份，`tensor_dot_add_ks_W10` 2048 份，`tensor_dot_mul` 1024 份，`tensor_dot_lane_0` 64 份。这说明 RTL 里有大量重复的运算单元（2 个 core $$\times$$ 4 个 group $$\times$$ 8 条 lane，每条 lane 里又有很多比较器、加法器、乘法器）。

  - 1375 条 `The register ... will be removed`（OPT-1207），日志未打印具体删除原因。

  - `Ungrouping 11801 of 12066 hierarchies before Pass 1 (OPT-775)`：在第一次映射之前，12066 个层次中的 11801 个被打平了。这是 compile\_ultra 默认的自动打平。

![](assets/s3-03-synthesis-reports-8.svg)

##### (4) 映射完成后的规模

在 `Mapping Optimizations (Ultra High effort)` 阶段，DC 继续把剩下的层次打平，并打印每个层次里的单元数（OPT-777）。114 条这样的消息加起来是 <strong>1864039 个单元</strong>，其中 64 个 `tensor_dot_lane` 每个约 2.8 万个单元。也就是说，打平后的单一网表<strong>至少有 186 万个单元</strong>。日志里还有 32 个并行任务的内存记录，主任务约 11.8 GB（`Memory usage for J1 task 13547 Mbytes – main task 11802 Mbytes`）。

##### (5) 优化过程的时间线

DC 在优化过程中会打印带 ELAPSED TIME（已用时间）、AREA（面积）、WORST NEG SLACK、TOTAL SETUP COST、DESIGN RULE COST、LEAKAGE POWER 的进度表。把日志里的进度表画出来：

![](assets/s3-03-synthesis-reports-9.svg)

关键数据点（全部摘自日志）：

| ELAPSED |      AREA |           WNS |  DRC COST | 所在阶段                                      |
| :------ | --------: | ------------: | --------: | :---------------------------------------- |
| 1:16:26 | 1968050.2 | 1322779392.00 |   5.96e12 | Pass 1 映射之后的第一张进度表                        |
| 2:30:27 | 2322858.6 |          6.69 |   48535.9 | Mapping Optimizations (Ultra High effort) |
| 2:40:53 | 2323957.4 |          0.00 |    1070.8 | Constant Register Removal                 |
| 3:19:44 | 2174847.3 |          0.65 |    6217.5 | Global Optimizations（Phase 1–34 之后）       |
| 3:22:52 | 2250819.5 |          0.00 |    2806.2 | Delay Optimization                        |
| 3:47:26 | 2247992.0 |          1.69 | 2684846.7 | WLM Backend Optimization 开始               |
| 4:21:28 | 2014424.4 |       4067.35 |    3.63e8 | WLM Backend Optimization 末尾               |
| 4:26:15 | 2020076.4 |          0.00 |    1064.5 | Design Rule Fixing 结束                     |
| 4:26:16 | 2020076.4 |          0.00 |    1064.5 | Leakage Power Optimization 开始             |

<span>注：DC 的 `compile_ultra` 进度表里，`WNS`（`WORST NEG SLACK`）以<strong>非负的违例幅度</strong>打印——`0.00` 表示没有违例，`6.69` 和 `4067.35` 分别表示存在 6.69 和 4067.35 单位的负 slack 违例（与 `report_timing` 里带正负号的 slack 写法相反）。</span>

日志的最后两行是 `Global Optimization (Phase 38)` 和 `Global Optimization (Phase 39)`，之后就没有任何输出了。

{% hint style="warning" %}
**关键点**

从日志能确定的事实：

1.  DC <strong>没有报错</strong>，也<strong>没有卡死在某一步</strong>：进度表一直在更新，各阶段依次推进，到最后一行时已经走到漏电功耗优化阶段。

2.  设计在打平后是一个<strong>至少 186 万单元</strong>的单一网表，elaborate 推断的触发器（按不同设计计）超过 14.8 万位。

3.  第一张进度表出现在 ELAPSED 1:16:26，也就是说光是读入、elaborate、唯一化、打平和第一次映射就用了 1 小时以上。

4.  进度表最后一个时间是 4:26:16；任务在 17400.9 秒（4:50:01）时被外部超时终止。如果 ELAPSED 是从 DC 启动开始计时的（<strong>待验证</strong>），那么最后大约 24 分钟日志里没有任何新的进度行。

{% endhint %}

### 诊断综合运行耗时过长的排查流程

下面是一套通用的诊断顺序，每一步都说明在 tensor\_slice 上看到了什么。

![](assets/s3-03-synthesis-reports-10.svg)

#### (1) 先看日志停在哪、还在不在动

最先要区分的是<strong>慢</strong>还是<strong>卡</strong>。

  - 进度表（ELAPSED/AREA/WNS…）一直有新行、各阶段依次出现：是慢；

  - 很长时间没有任何新行：可能卡在某个算法里，也可能只是这个阶段本身不打印进度（tensor\_slice 的 Global Optimization Phase 1–34 就在约 39 分钟内只打印了阶段名）。

好习惯：在脚本里每个大步骤前后打印时间（Tcl 的 `clock format [clock seconds]`），并在 compile 前后打印内存、CPU 时间。这样下次超时，至少知道每一步用了多久。

#### (2) 估设计规模

不必等综合完：elaborate 之后看推断出的寄存器表、`report_reference` 统计各模块例化次数，就能估出数量级。tensor\_slice 的日志直接给出了规模的下限：打平时报告的单元数加起来 186 万。百万单元级别的单一网表在一台机器上做 Ultra effort 优化，跑几个小时是常见现象（下面 Basilisk 的案例里，一个开源流程综合一颗多百万门的 SoC 也要 2–5 小时）。

#### (3) 层次打平

compile\_ultra 默认自动打平小层次。对 tensor\_slice 来说，12066 个层次中 11801 个被打平，几乎整个设计成了一张平面网表。好处是跨边界优化，代价是：所有优化都在一张巨大的网表上做，内存和运行时间随规模迅速增长，而且一旦超时，什么中间结果都拿不到。

<strong>可以试</strong>：`compile_ultra -no_autoungroup`，或者对 lane、sparse gather core 这类大量重复的模块设置不打平；更进一步是<strong>自底向上</strong>：先单独综合一条 lane，再在顶层把它当作已完成的块。

#### (4) 大存储被综合成触发器

用触发器搭存储，代价是巨大的：每一位都是一个触发器单元，再加上写使能和写数据选择逻辑、读出选择逻辑；SRAM 宏单元的一位只是 6 个晶体管的一个存储单元，而且读写电路是共享的。

![](assets/s3-03-synthesis-reports-11.svg)

`tensor_slice` 里，`tensor_staging` 的两块寄存器阵列（24576 位和 8192 位）、`tensor_slice` 的 `meta_table_q`（8192 位）、`tensor_warp_mma` 的 `bundle_q`（15420 位）等，均属于此类大容量寄存器阵列。其中哪些在架构上<strong>确实需要</strong>每拍并行读出所有位（只能使用触发器），哪些仅需按地址单行读取（适合替换为 SRAM），需结合设计意图判断——这是<strong>待验证的推测</strong>，日志本身无法确认。

curryGPU 项目自己的 Yosys 流程已经有对应的机制：`map_modules.py` 会把超过 `macro_bits`（默认 4096 位）的推断存储器换成 SRAM 宏单元模型。但要注意，这只对工具能识别为存储器（Yosys 内部 memory 原语）的 RTL 写法有效；像 `tensor_staging` 这样用 generate 循环逐段写出来的寄存器，工具看到的就是一堆普通触发器（推测，需在项目流程中确认）。

{% hint style="info" %}
**案例：OpenROAD 流程为什么要设 SYNTH\_MEMORY\_MAX\_BITS**

OpenROAD-flow-scripts 有一个变量 `SYNTH_MEMORY_MAX_BITS`，默认值 4096。官方文档的解释是：理想情况下，远大于 1024 位的 RAM 应该使用真实的 RAM 宏单元（或逼真的 fakeram 模型）；设这个上限的目的，是让<strong>本该放进宏单元的读写存储器不会悄悄地变成触发器</strong>——超过上限，综合就会报错停下。只读的 ROM 不算在内，因为它本来就会被当作普通逻辑综合。

ORFS 自带的大处理器设计（例如 `nangate45/ariane133`、`nangate45/black_parrot`）都把缓存等存储做成了 `fakeram45_` 宏单元，而不是触发器。

这个设计选择正好对应本案例的问题：若综合流程缺乏此类容量阈值约束，数万位的读写存储器会静默地综合成数万个独立触发器与庞大译码逻辑，导致面积、功耗和编译时间同步恶化。

来源：OpenROAD-flow-scripts 文档 FlowVariables 页面（`SYNTH_MEMORY_MAX_BITS` 条目）；ORFS 仓库中各设计的 `config.mk`。

{% endhint %}

#### (5) 巨大的 MUX 和变量下标

RTL 里一行看起来很短的代码，可能生成一个巨大的选择器。tensor\_staging.v 第 274 行：

``` verilog
assign rd_b_mux = b_mem[((rd_b_set_i * B_COLS) + rd_b_col_i) * B_BITS +: B_BITS];
```

这是采用变量下标从大向量中执行的局部索引选择（indexed part-select）。`b_mem` 共有 $$2\times$$`B_COLS`$$\times$$`B_BITS` 位，输出的每一比特都需从全部候选行中择一选出，等价于一个位宽 `B_BITS`、深度 $$2\times$$`B_COLS` 的多路选择器；若综合工具将其展开为通用桶形移位器，组合逻辑规模还会进一步膨胀。

![](assets/s3-03-synthesis-reports-12.svg)

类似的还有上下文保存/恢复逻辑。DC 日志里有一个设计叫 `ctx_reg_scan_s0000b400_1`，对应的 Building 信息是参数 `BITS=32’h0000b400`，即 46080 位。翻 `ctx_reg_scan.v` 可以看到，它把这么多位的状态按 256 位一拍读出，按地址选择——也就是一个 256 位宽、$$46080/256=180$$ 选 1 的选择器；它还给每一位提供写回路径。

{% hint style="info" %}
**案例：Basilisk——把变量下标改成块选择器，面积少 22%**

Basilisk 团队在用 Yosys 综合他们的 Linux 级 RISC-V SoC 时发现：Yosys 把<strong>变量下标的部分选择</strong>（indexed part-select）当作移位操作展开，产生了大量没用的逻辑。他们写了一个优化 pass，把这类写法映射成块状的多路选择器，仅这一项就让逻辑面积减少 22%、频率提高 12%。

加上其他优化（改进的 ABC 脚本、专门的运算单元库），整个 SoC 的综合时间从 5.4 小时降到 2.2 小时，峰值内存从 217 GB 降到 75 GB，逻辑面积从 1.8 MGE 降到 1.1 MGE，频率从 33 MHz 提高到 77 MHz。

启示：<strong>综合运行时间不仅取决于算力规模，更直接受制于 RTL 输入网表的电路拓扑结构</strong>。同一份功能，换一种写法或换一种处理方式，运行时间、内存、面积可以差好几倍。

来源：P. Sauter, T. Benz 等，<em>Insights from Basilisk: Are Open-Source EDA Tools Ready for a Multi-Million-Gate, Linux-Booting RV64 SoC Design?</em>，IWLS 2024，arXiv:2405.04257。

{% endhint %}

#### (6) 约束：过紧，还是不完整？

约束过紧会让工具在关键路径上反复尝试，运行时间变长。tensor\_slice 的 1.25 ns 是否过紧，日志给出的信息互相矛盾，不能下结论：在 Delay Optimization 阶段（3:22:52）WNS 已经到 0.00，说明在当时的估计下时序是可以满足的；但 WLM 后端优化末尾 WNS 违例又跳到 4067.35（进度表以正数表示违例幅度；单位按库，通常是 ns，待确认）。

更值得注意的是<strong>约束不完整</strong>。第一张进度表里 WNS 是 1322779392.00，DESIGN RULE COST 是 5.96e12——这样的数值显然无法单纯用组合逻辑级数过深解释。一个合理的<strong>推测</strong>（待验证）是：脚本没有设置 driving cell、load、max\_transition，也没有对复位这类扇出巨大的网络做 `set_ideal_network`，某些扇出成千上万的线在未加缓冲时算出了极大的翻转时间和延迟，于是工具花了大量时间修设计规则（DRC COST 在 WLM 后端阶段一直停在 268 万左右）。验证方法：在 compile 之前跑 `report_net_fanout -threshold 1000`，看高扇出网络有哪些；compile 中途或缩小规模后跑 `report_constraint -all_violators` 看是哪类违例。

#### (7) effort 和优化开关

日志显示了几个默认打开的高开销优化项：映射优化是 <strong>Ultra High effort</strong>；开始时有 `Performing power optimization (PWR-850)`；最后一个阶段是 <strong>Leakage Power Optimization (max\_leakage\_power 0)</strong>。超时时，工具正处在这一步。若首要目标是快速获得基线 PPA 评估结果，可先关闭功耗优化选项或降低编译 effort，跑通后再逐步收紧。

### 综合判断与下一步

| 因素       | 日志中的证据                                            | 结论性质               |
| :------- | :------------------------------------------------ | :----------------- |
| 设计规模巨大   | 打平时报告的单元数合计 186 万；面积约 2.0 百万库单位                   | 事实                 |
| 几乎全部打平   | OPT-775：12066 个层次打平 11801 个                       | 事实                 |
| 大块寄存器存储  | Inferred memory 表：24576、15420、15360、8192 位等       | 事实（是否该换 SRAM 待验证）  |
| 大选择器     | RTL 中的变量下标选择、46080 位的 ctx\_reg\_scan              | RTL 事实；对运行时间的影响是推测 |
| DRC 环境缺失 | 脚本无 driving cell/load/DRC 约束；初始 WNS、DRC COST 数值极大 | 约束是事实；因果是推测        |
| 重度优化开关   | Ultra High effort；超时时处于漏电优化阶段                     | 事实                 |
| 没有卡死     | 进度表持续更新直到 4:26:16                                 | 事实（之后约 24 分钟无输出）   |

<strong>下一步建议</strong>（按代价从小到大）：

1.  只跑到 link，加上 `check_design`、`report_net_fanout`、按模块统计寄存器位数，先排查设计输入与网表结构问题（仅需数分钟）；

2.  补全约束：uncertainty、driving cell、load、max\_transition；对复位等网络设 ideal network；

3.  先综合一个子模块（例如一条 `tensor_dot_lane`、一个 `tensor_staging`），量出单个模块的时间和面积，再推算整体；

4.  改用分层或自底向上综合（`-no_autoungroup`、对重复模块不打平），并在每一步写出中间结果（`.ddc`），超时也不至于一无所获；

5.  与 RTL 作者讨论：哪些大寄存器阵列可以换成 SRAM，哪些变量下标选择可以重写；

6.  最后才是加机器、加时长。

{% hint style="success" %}
**和后端的联系**

curryGPU 自己的 ASIC 流程（`rtl/impl/asic/`）采用分治综合策略：`run.py` 里把 `tensor_slice` 列入 `ELAB_SPLIT`（elaborate 阶段要拆分处理的大模块名单）；`map_modules.py` 每个模块单独调用一次单线程 Yosys；时序分析用 `boundary_model.py` 生成子模块的边界时序模型再逐级向上做。项目文档 `check_hierarchy_fanout.md`、`check_levels.md`、`check_clock_gate.md` 记录了这种分层做法要专门防范的失效方式，例如子模块内部单个输入端口驱动大量负载而父模块仅计入单个端口负载、或时钟门控被误判为时序边界导致下游时钟链路丢失。这说明分层综合并非没有代价：它换来了可控的运行时间，但需要额外的跨边界一致性检查。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  报告诊断顺序：`check_design`/`check_timing` 与告警 $$\to$$ `report_qor` $$\to$$ 分项下钻 `timing`/`area`/`power`。

2.  `report_qor` 核心指标：WNS/TNS、违例路径数、逻辑级数、单元数/面积、DRC 违例与编译耗时；`report_area` 中非组合面积异常偏高常提示存在触发器阵列存储。

3.  `report_power` 在缺失 SAIF 翻转数据时仅作相对对比参考；常见致命告警包括无意锁存器、悬空输入、多驱动与未约束路径。

4.  `tensor_slice` 案例根因：186 万+ 单元的几乎全打平单一网表，叠加超大触发器阵列、变下标宽 MUX、缺失 DRC 约束与 Ultra High effort 优化，导致 17400.9 s 超时未果。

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

4.  根据本章 `tensor_slice` 案例，说明综合超时与综合出错的区别，并解释为何日志中没有 Error 也不代表流程正常。

5.  一个读口的写法是 `assign d = mem[idx*64 +: 64];`，其中 `mem` 是 128 行 $$\times$$ 64 位。估算这个读口需要多少个二选一（2:1 MUX）单元（假设采用二叉树级联），并和一块 128$$\times$$64 的 SRAM 比较。

6.  若综合时间预算仅有 2 小时，需要获取 `tensor_slice` 的近似面积与时序评估结果，应如何规划综合实验步骤？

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

<strong>出错</strong>是工具发现了它处理不了的问题（语法错误、无法解析的引用、库缺失），会打印 Error 并停止。<strong>超时</strong>是工具一直在正常工作，但外部设定的时间到了，任务被强行终止。tensor\_slice 属于后者：`errors` 为空，日志里进度表一直在更新。

没有 Error 不代表没问题：日志里有 394445 个潜在问题的提示（LINT-99）、289 条有符号/无符号转换警告、1375 条 `register ... will be removed` 信息——这些 Warning 或 Information 不会中止编译，但可能掩盖 RTL 逻辑缺陷或约束遗漏。而且超时本身即意味着流程失败：未产出网表则后续物理实现无法推进。

### 第 5 题：变量下标读口的代价

128 行选 1 行，用 2:1 MUX 搭树需要 $$128-1=127$$ 个 2:1 MUX（每一位）。64 位就是 $$127\times 64 = 8128$$ 个 2:1 MUX，还没算 128$$\times$$64 $$=$$ 8192 个存储触发器和写入逻辑。

一块 128$$\times$$64 的 SRAM 宏单元：存储单元是 8192 个 6 管单元，读出靠共享的位线和灵敏放大器，地址译码也是共享的。其版图面积通常远小于 8192 个触发器、8128 个 2:1 MUX 与写入控制逻辑之和（具体倍率取决于工艺与存储器编译器）。更重要的是：SRAM 在综合里是黑盒，不消耗任何综合时间。代价是 SRAM 每拍只能读出有限的几行，并且有自己的时序要求；如果设计要求所有位每拍同时可见，就不能用 SRAM。

### 第 6 题：2 小时的预算

一个可行的安排：

1.  前 10 分钟：只跑到 link，加 check\_design、高扇出报告，确认没有致命问题；

2.  补上 driving cell、load、uncertainty、max\_transition，对复位设 ideal network；

3.  分别综合几个代表性子模块（一条 `tensor_dot_lane`、`tensor_staging`、`tensor_warp_mma`），用 `compile_ultra -no_autoungroup`，必要时先关掉漏电优化，得到每个子模块的面积和时序；

4.  按例化次数相乘，估算总面积（例如 lane 面积 $$\times$$ 64）；

5.  记录每个子模块的运行时间，判断完整综合大概需要多久、是否需要自底向上的方案。

这样 2 小时内即可获得精度满足架构权衡与预算决策的估算数据，避免再次陷入全芯片超时无产出。

## 延伸阅读

  - P. Sauter, T. Benz, P. Scheffler, F. K. Gürkaynak, L. Benini，<em>Insights from Basilisk: Are Open-Source EDA Tools Ready for a Multi-Million-Gate, Linux-Booting RV64 SoC Design?</em>，IWLS 2024：`https://arxiv.org/abs/2405.04257`

  - OpenROAD-flow-scripts 流程变量（`SYNTH_MEMORY_MAX_BITS`、`SYNTH_HIERARCHICAL` 等）：`https://openroad-flow-scripts.readthedocs.io/en/latest/user/FlowVariables.html`

  - Yosys 官方文档：`https://yosyshq.readthedocs.io/projects/yosys/en/latest/`

  - Synopsys Design Compiler 产品页：`https://www.synopsys.com/implementation-and-signoff/rtl-synthesis-test/design-compiler.html`

  - curryGPU 项目文档：`rtl/impl/asic/check_hierarchy_fanout.md`、`check_levels.md`、`check_clock_gate.md`（只读）
