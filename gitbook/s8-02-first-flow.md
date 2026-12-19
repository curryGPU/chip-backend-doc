# 第一次跑通 RTL 到 GDS

{% hint style="info" %}
**本课目标**

  - 使用 ORFS 基准设计 `gcd` 执行完整 RTL-to-GDS 六阶段流程（`synth` $$\to$$ `floorplan` $$\to$$ `place` $$\to$$ `cts` $$\to$$ `route` $$\to$$ `finish`）；

  - 掌握各阶段输入/输出文件（`.odb`、`.sdc`、`.v`、`.spef`、`.gds`）与质量报告（时序、面积、拥塞、DRC/天线）判读方法；

  - 掌握 OpenROAD GUI 与 KLayout 版图检视，并通过控制变量实验量化时钟周期与核心利用率对 PPA 及布线拥塞的影响。

{% endhint %}

本章以 ORFS 内置的 `gcd` 为对象，完整执行从 RTL 到 GDS 的六个自动化阶段，对照各阶段的执行命令、中间数据库快照与质量报告，并通过两组控制变量实验量化时钟周期与核心利用率对面积、时序及布线拥塞的影响。

{% hint style="danger" %}
**常见误区**

本章出现的日志和报告片段，格式参照 ORFS/OpenROAD 官方文档和脚本，<strong>其中的数字都是示意</strong>，不是某次真实运行的结果。你自己跑出来的数字会不同，这很正常：工具版本、平台、机器都会影响结果。文件名以 2026 年 12 月 ORFS master 分支的 `flow/Makefile` 为准，老版本的文件名可能略有不同。

{% endhint %}

## 一条命令背后发生了什么

在 `flow/` 目录下执行：

``` bash
make DESIGN_CONFIG=./designs/nangate45/gcd/config.mk
```

就会从 RTL 一路跑到 GDS。我们选 <strong>nangate45</strong> 平台做主线，原因有三：它是 ORFS 的默认平台；它的 gcd 用标准的 Yosys 综合流程（asap7 的 gcd 配置改用了 OpenROAD 内置的实验性 `syn`，见上一章）；它的时间单位是 ns，读报告不用换算。

这条命令背后，ORFS 按图 28.1 的顺序依次执行六个阶段。每个阶段也可以单独运行，对应的 make 目标就写在图里。

![](assets/s8-02-first-flow-1.svg)

*图 28.1　ORFS 的六个阶段、对应的 make 目标，以及和本书各章的对应关系*

### 阶段编号：读文件名的钥匙

ORFS 给每个阶段编了号：1 综合、2 布局规划、3 布局、4 时钟树、5 布线、6 收尾。阶段里的小步骤再编第二个号，例如 `2_1_floorplan`、`2_2_floorplan_macro`。日志、结果、报告的文件名都以这个编号开头，所以<strong>看文件名就知道它属于哪一步</strong>。

### Makefile 阶段依赖与断点续跑机制

ORFS 基于 Makefile 文件时间戳依赖驱动构建：目标 `3_place.odb` 依赖前一步产物 `2_floorplan.odb`，依此类推回溯至起始产物 `1_synth.odb`（图 28.2）。

![](assets/s8-02-first-flow-2.svg)

*图 28.2　各阶段的主要产物（`results/` 目录下）和它们的依赖关系*

这带来两个好处：

1.  <strong>可以分步跑</strong>。`make synth` 只跑到综合，`make floorplan` 跑到布局规划，依此类推。初次调试建议分步执行并检视每步中间报告。

2.  <strong>可以断点续跑</strong>。中途失败，修好以后再敲一次 `make`，前面的成果不会浪费。如果想重做某一步，有对应的清理目标：`clean_synth`、`clean_floorplan`、`clean_place`、`clean_cts`、`clean_route`、`clean_finish`，全部清掉用 `clean_all`。

<!-- end list -->

``` bash
cd flow
export DESIGN_CONFIG=./designs/nangate45/gcd/config.mk   # 省得每次都写
make synth
make floorplan
make place
make cts
make route
make finish
make elapsed          # 打印每一步花了多长时间
```

## 认识主角：gcd

`gcd` 为最大公约数（greatest common divisor）计算器。其 RTL 源码位于 ，文件头注释表明其最初由 PyMTL 生成，后经少量适配修改以对接 OpenROAD。顶层端口如下：

``` verilog
module gcd
(
  input  wire clk,
  input  wire [  31:0] req_msg,    // 两个 16 位操作数拼在一起
  output wire req_rdy,
  input  wire req_val,
  input  wire reset,
  output wire [  15:0] resp_msg,   // 16 位结果
  input  wire resp_rdy,
  output wire resp_val
);
```

它用的是辗转相减法：两个寄存器 A、B 存操作数；每个周期比较 A 和 B，如果 $$A < B$$ 就交换，否则 $$A \leftarrow A - B$$；B 变成 0 时，A 就是答案。结构分成控制（ctrl，一个小状态机）和数据通路（dpath，寄存器 + 减法器 + 比较器 + 多路选择器），见图 28.3。

![](assets/s8-02-first-flow-3.svg)

*图 28.3　gcd 的结构示意（按 PyMTL 版 GcdUnit 的常见结构简化画出，细节以源码为准）*

### 它的约束

nangate45 的 gcd 约束文件 内容如下（master 分支）：

``` SDC
current_design gcd

set clk_name core_clock
set clk_port_name clk
set clk_period 0.25
set clk_io_pct 0.2

set clk_port [get_ports $clk_port_name]

create_clock -name $clk_name -period $clk_period $clk_port
set clk_io_name vclk_$clk_name
create_clock -name $clk_io_name -period $clk_period
set_clock_latency 0.070 [get_clocks $clk_name]
set_clock_latency 0.070 [get_clocks $clk_io_name]

set non_clock_inputs [all_inputs -no_clocks]

set_input_delay [expr { $clk_period * $clk_io_pct }] -clock $clk_io_name $non_clock_inputs
set_output_delay [expr { $clk_period * $clk_io_pct }] -clock $clk_io_name [all_outputs]
```

时钟周期 0.25 ns，也就是 4 GHz，对 45 nm 的开放单元库来说是很紧的目标。输入输出延迟各占 20%，即 0.05 ns。时钟延迟 0.07 ns。这些概念在《SDC 时序约束》和《时钟：latency、skew、jitter、uncertainty》两章都讲过。

它的 `config.mk`：

    export DESIGN_NAME = gcd
    export PLATFORM    = nangate45
    
    export VERILOG_FILES = $(DESIGN_HOME)/src/$(DESIGN_NAME)/gcd.v
    export SDC_FILE      = $(DESIGN_HOME)/$(PLATFORM)/$(DESIGN_NAME)/constraint.sdc
    export ABC_AREA      = 1
    
    # Adders degrade GCD
    export ADDER_MAP_FILE :=
    
    export CORE_UTILIZATION ?= 55
    export PLACE_DENSITY_LB_ADDON = 0.20
    export TNS_END_PERCENT        = 100
    export GPL_PLACE_IOS          = 1
    export SYNTH_REPEATABLE_BUILD ?= 1
    
    # This needs a smaller pitch to accomodate a small block
    export PDN_TCL ?= $(DESIGN_HOME)/$(PLATFORM)/$(DESIGN_NAME)/grid_strategy-M1-M4-M7.tcl

和上一章逐行讲过的 asap7 版本相比，这里多了几个变量：`ABC_AREA = 1` 让综合偏重面积；`ADDER_MAP_FILE :=` 置空，按注释的说法是加法器映射会让 gcd 变差；`TNS_END_PERCENT = 100` 表示时序修复时尝试修所有违例端点；`PDN_TCL` 指定了一个更小间距的电源网格脚本，因为 gcd 太小了。

## 第 1 步：综合（synth）

### 做了什么

Yosys 读入 `gcd.v`，执行《逻辑综合原理》一章所述的翻译、逻辑优化与工艺映射，将 RTL 转化为由 nangate45 标准单元构成的门级网表。随后 OpenROAD 读入网表与 SDC 约束并写入数据库 `1_synth.odb`。

``` bash
make synth
```

### 生成的文件

<div id="s8-02:tab-synth">

| 目录         | 文件                           | 内容                           |
| :--------- | :--------------------------- | :--------------------------- |
| `logs/`    | `1_1_yosys_canonicalize.log` | 读入和规整 RTL 的日志                |
| `logs/`    | `1_2_yosys.log`              | 综合主日志                        |
| `results/` | `1_2_yosys.v`                | 门级网表（Verilog）                |
| `results/` | `1_synth.odb`、`1_synth.sdc`  | 读进 OpenROAD 后的数据库和约束         |
| `reports/` | `synth_stat.txt`             | 单元统计：每种单元用了几个、总面积            |
| `reports/` | `synth_check.txt`            | Yosys `check` 命令的检查结果（警告、错误） |

综合阶段的主要文件（`<platform>/<design>/base/` 前缀省略）

</div>

### 该看哪些报告

先检查 `synth_check.txt`：排查多驱动冲突、悬空未驱动线网等结构警告（见《读懂综合报告与案例分析》一章），此类 RTL 编码缺陷须在进入物理实现前清除。

再看 `synth_stat.txt`。它是 Yosys `stat` 命令的输出，格式大致如下（数字为示意）：

    === gcd ===
    
       Number of wires:                 ...
       Number of cells:                 ...
         AND2_X1                        ...
         DFF_X1                         ...
         INV_X1                         ...
         NAND2_X1                       ...
         ...
    
       Chip area for module '\gcd': ...

要看三样东西：<strong>总面积</strong>（下一步算 core 大小要用）、<strong>触发器数量</strong>（gcd 的 A、B 寄存器各 16 位，再加状态机的几位，大约三十几个触发器是合理的；如果是 0 或远多于此，就要怀疑 RTL 或综合出了问题）、<strong>单元种类分布</strong>。

{% hint style="success" %}
**和后端的联系**

<strong>对应前面的知识</strong>：综合将 RTL 行为级描述转化为门级结构。该阶段报告的面积仅为纯标准单元面积（不含布线开销），且时序仅基于理想或统计线负载模型估计，因此<strong>综合后时序通常偏乐观</strong>，后续布局与布线阶段会引入真实互连 RC 延迟（见《读懂综合报告与案例分析》一章）。

{% endhint %}

## 第 2 步：布局规划（floorplan）

### 做了什么

这一步确定芯片的物理版图边界与电源分配基础结构，对应《布局规划 Floorplan》和《电源网络与 IR drop》两章。ORFS 把它分成四个小步骤：

  - `2_1_floorplan`：按 `CORE_UTILIZATION` 算出 die 和 core 大小（`initialize_floorplan`），画出标准单元行，生成布线轨道（tracks），设置布线层范围。

  - `2_2_floorplan_macro`：摆放宏单元（如 SRAM）。gcd 没有宏单元，这一步几乎什么也不做。

  - `2_3_floorplan_tapcell`：插入阱接触单元（tap cell）和行末端的端帽单元（endcap）。

  - `2_4_floorplan_pdn`：生成电源网络（PDN）：电源环、电源条、单元行上的电源轨。

最终产物是 `2_floorplan.odb`，报告是 。

![](assets/s8-02-first-flow-4.svg)

*图 28.4　布局规划完成后的样子（示意）：core 里画好了单元行、电源轨、电源条，插好了 tap cell*

### 该看什么

  - 日志 `2_1_floorplan.log` 里有 core 和 die 的尺寸。用上一章的公式验算一下：core 面积 $$\approx$$ 综合面积 $$\div$$ 0.55。

  - 报告 里有这一刻的时序指标（tns、wns、worst slack 等）。此时单元还没摆，线长靠估计，数字只做参考。

  - 用 `make gui_floorplan` 打开 GUI，看电源网络是不是均匀覆盖了整个 core。

## 第 3 步：布局（place）

### 做了什么

把所有标准单元放进单元行里，对应《标准单元布局 Placement》一章。ORFS 分五个小步骤：

<div id="s8-02:tab-place">

| 步骤                     | 做什么                                                      |
| :--------------------- | :------------------------------------------------------- |
| `3_1_place_gp_skip_io` | 先不管 IO 引脚，粗略做一次全局布局，给引脚摆放提供参考                            |
| `3_2_place_iop`        | 摆放 IO 引脚（`place_pins`），尽量靠近和它相连的单元                       |
| `3_3_place_gp`         | 正式的全局布局（`global_placement`），可以时序驱动、可布线性驱动                |
| `3_4_place_resized`    | 用 Resizer 修设计规则（`repair_design`：最大转换时间、最大电容、最大扇出），必要时修时序 |
| `3_5_place_dp`         | 详细布局（`detailed_placement`）：把单元对齐到行和格点，消除重叠               |

布局阶段的小步骤

</div>

gcd 的配置里 `GPL_PLACE_IOS = 1`，意思是让全局布局把 IO 和单元一起摆。

![](assets/s8-02-first-flow-5.svg)

*图 28.5　全局布局与详细布局（示意）*

### 该看什么

  - 报告有三份，文件名由 `report_metrics` 按阶段编号与检查时机命名：
    
      - ：全局布局后；
    
      - ：Resizer 修完后；
    
      - ：详细布局后。
    
    重点看 <strong>worst slack 和 tns 在这几步之间怎么变</strong>。布局后线长有了更真实的估计，时序通常会比综合后差一些；Resizer 修完又会好一些。

  - 日志 `3_3_place_gp.log` 里，全局布局每迭代一次会打印一行 overflow（单元重叠度），它应该一路下降到目标值以下。

  - 日志 `3_4_place_resized.log` 里看 Resizer 插了多少缓冲器、改了多少单元尺寸。插得太多，说明线太长或扇出太大。

  - `make gui_place` 看单元分布，用 GUI 的热力图（heat map）看布局密度和预估拥塞。

{% hint style="success" %}
**和后端的联系**

<strong>对应前面的知识</strong>：《延迟从哪来，时序违例怎么修》一章所述的单元放大与缓冲器插入，即由 Resizer 在此自动执行。`repair_design` 先修复设计规则违例（转换时间、电容、扇出），再由 `repair_timing` 修复建立/保持时间违例。

{% endhint %}

## 第 4 步：时钟树综合（cts）

### 做了什么

在此之前，时钟树尚未物理综合，工具按理想时钟处理：假设时钟零偏斜同时到达所有触发器（SDC 中的 0.07 ns latency 为预估延迟）。CTS 阶段从时钟源端出发插入缓冲器树，平衡时钟到达 gcd 约三十余个触发器的插入延迟。对应《时钟树综合 CTS》一章。

ORFS 里这一步只有一个小步骤 `4_1_cts`，里面依次做：`clock_tree_synthesis` 建树 $$\to$$ 详细布局把新插入的缓冲器摆合法 $$\to$$ 用<strong>实际传播的时钟</strong>重新算时序 $$\to$$ `repair_timing` 修违例（包括 hold 违例）。

![](assets/s8-02-first-flow-6.svg)

*图 28.6　时钟树示意：一个时钟端口，经过几级缓冲器扇出到所有触发器*

### 该看什么

  - 报告 `4_cts_final.rpt`：其中有 `report_clock_skew`（时钟偏斜）的结果，还有 setup 和 hold 两个方向的时序。

  - <strong>特别注意 hold</strong>。理想时钟下几乎不会有 hold 问题，时钟树建好后有了真实的 skew，hold 违例才会冒出来。这正是《STA 基础：时序路径与 setup/hold》一章所述的 hold 检查与时钟频率无关、直接受时钟偏斜（skew）影响的特性。

  - 日志 `4_1_cts.log` 里能看到插了多少个时钟缓冲器、树有几级。

  - GUI 支持高亮追踪时钟树拓扑（参见官方文档 Tracing The Clock Tree 章节）。

## 第 5 步：布线（route）

### 做了什么

把所有连线真正画到金属层上，对应《布线 Routing 与设计规则》和《寄生参数与信号完整性》两章。ORFS 分三个小步骤：

  - `5_1_grt`：<strong>全局布线</strong>（global route）：把芯片切成小方格（GCell），只决定每根线经过哪些格子、用哪些层，不画具体几何形状。之后根据全局布线的结果估算寄生参数，再修一轮设计规则和时序，最后做天线检查。

  - `5_2_route`：<strong>详细布线</strong>（detailed route，TritonRoute）：在每个格子里画出符合设计规则的真实走线和通孔。

  - `5_3_fillcell`：在单元行的空隙里插填充单元（filler），让每一行连续。

![](assets/s8-02-first-flow-7.svg)

*图 28.7　全局布线与详细布线（示意）*

### 该看什么

  - 日志 `5_1_grt.log`：有没有 <strong>overflow</strong>（某些格子需要的线比能放的多）。gcd 这么小一般不会有；如果有，说明拥塞了，详细布线可能布不通。

  - 报告 `congestion_post_.rpt`：全局布线阶段在修复设计规则、修复时序之后各写一份拥塞报告。

  - 报告 `5_global_route.rpt`：全局布线后的时序。这是首次基于全局拓扑布线提取的近似真实走线 RC 计算出的时序，可信度显著高于布局阶段的估算。

  - 报告 `5_route_drc.rpt`：详细布线后剩下的 DRC 违例。<strong>理想情况是 0 个</strong>。不为 0 的话，GUI 有 DRC Viewer 可以逐个定位。

  - 日志 `grt_antennas.log`、`drt_antennas.log`：天线检查结果。

## 第 6 步：收尾（finish）

### 做了什么

  - `6_1_fill`：金属密度填充（如果平台配置了填充规则）。

  - `6_report`：提取寄生参数、写出最终的网表、DEF、SPEF、SDC，生成最终报告。

  - <strong>合并 GDS</strong>：用 KLayout 把版图和标准单元的 GDS 合并成 `6_final.gds`。

### 最终产物

<div id="s8-02:tab-final">

| 文件             | 内容和用途                         |
| :------------- | :---------------------------- |
| `6_final.gds`  | 最终版图，交给代工厂的就是它（或 OASIS 格式）    |
| `6_final.odb`  | 最终的 OpenDB 数据库，GUI 打开的就是它     |
| `6_final.def`  | DEF 格式的版图（单元位置和连线）            |
| `6_final.v`    | 最终的门级网表（含时钟缓冲器、Resizer 插的缓冲器） |
| `6_final.spef` | 提取出的寄生参数，签核 STA 用             |
| `6_final.sdc`  | 最终约束                          |

收尾阶段的最终产物（均位于 `results/<platform>/<design>/base/` 下）

</div>

最终报告是 `reports/.../6_finish.rpt`，日志是 `logs/.../6_report.log`。`6_finish.rpt` 里的时序用的是提取出的寄生参数，是整个流程里<strong>最接近签核</strong>的数字。

{% hint style="success" %}
**和后端的联系**

<strong>对应前面的知识</strong>：《签核时序与 ECO》一章已指出，真正的流片签核必须在全量 MCMM 工艺角下由签核级提取与 STA 工具完成。ORFS 的 `6_finish.rpt` 仅针对平台配置的默认角进行分析，属于实现后准签核评估而非完整签核。ORFS 亦提供基于 KLayout 规则的 DRC/LVS Makefile 目标，但并非所有开源平台均配备完整规则文件。

{% endhint %}

## 看版图：GUI 与 KLayout

### OpenROAD GUI

ORFS 为每个阶段都准备了打开 GUI 的目标：

``` bash
make gui_floorplan     # 打开 2_floorplan.odb
make gui_place         # 打开 3_place.odb
make gui_cts           # 打开 4_cts.odb
make gui_route         # 打开 5_route.odb
make gui_final         # 打开 6_final.odb
make open_final        # 不开窗口，只进 openroad 的 Tcl 命令行
```

某一步失败时，ORFS 会保存一个失败时刻的数据库，可以用 `make gui_<step>-failed` 打开，例如 `make gui_3_3_place_gp-failed`，这对排查问题很有用。

GUI 打开后，界面大致如图 28.8 所示。最下面的 Tcl 命令框可以直接敲命令，官方教程推荐的几个：

``` Tcl
report_design_area     ;# 面积和利用率
report_worst_slack     ;# 最差裕量
report_tns             ;# 总负裕量
report_wns             ;# 最差负裕量
report_power           ;# 功耗
report_clock_skew      ;# 时钟偏斜
```

![](assets/s8-02-first-flow-8.svg)

*图 28.8　OpenROAD GUI 的大致布局（示意，具体以你看到的版本为准）*

### KLayout

GUI 看的是数据库（`.odb`），KLayout 看的是最终的 GDS。ORFS 提供了快捷目标，会自动加载为该平台生成的层定义：

``` bash
make klayout_6_final.gds
# 等价于：klayout -nn objects/<平台>/gcd/base/klayout.lyt results/<平台>/gcd/base/6_final.gds
```

在 KLayout 里可以逐层打开、关闭金属层，看到每个标准单元内部的多边形。这就是代工厂最终用于制作光刻掩模的物理版图（详见《芯片是怎么造出来的》一章）。

## 读一份时序报告

在 GUI 的 Timing Report 里，或在 `6_finish.rpt` 中，你会看到 OpenSTA 格式的路径报告。格式如下（<strong>数字为示意</strong>）：

    Startpoint: _345_ (rising edge-triggered flip-flop clocked by core_clock)
    Endpoint: _350_ (rising edge-triggered flip-flop clocked by core_clock)
    Path Group: core_clock
    Path Type: max
    
      Delay    Time   Description
    ---------------------------------------------------------
       0.00    0.00   clock core_clock (rise edge)
       0.07    0.07   clock network delay (propagated)
       0.00    0.07 ^ _345_/CK (DFF_X1)
       0.09    0.16 ^ _345_/Q (DFF_X1)
       ...
               0.36   data arrival time
    
       0.25    0.25   clock core_clock (rise edge)
       0.07    0.32   clock network delay (propagated)
      -0.04    0.28   library setup time
               0.28   data required time
    ---------------------------------------------------------
               0.28   data required time
              -0.36   data arrival time
    ---------------------------------------------------------
              -0.08   slack (VIOLATED)

这和《读懂时序报告》一章的格式完全一样：上半段是数据到达时间（arrival），下半段是要求时间（required），两者相减得到 slack。图 28.9 把它画成了时间轴。

![](assets/s8-02-first-flow-9.svg)

*图 28.9　把上面的路径报告画成时间轴（数字为示意）：到达得比要求晚 0.08 ns，所以违例*

## 动手实验：改时钟周期、改利用率

在跑通基准流程后，本节通过控制变量实验量化物理实现参数对最终 PPA 的影响，每次仅改变一个变量。

### 实验隔离方法

有两个技巧：

1.  <strong>用 `FLOW_VARIANT` 分开存放结果</strong>。它默认是 `base`，改成别的名字，结果就会放到 下，互不覆盖。

2.  <strong>在命令行覆盖变量</strong>。Make 的规则是命令行上给的变量优先于 Makefile 里的普通赋值。所以不用改官方的 `config.mk`。

<strong>实验一：改时钟周期</strong>。周期写在 SDC 文件里，不是 make 变量。做法是复制一份 SDC，改掉 `clk_period`，再用 `SDC_FILE` 指过去：

``` bash
cd flow
mkdir -p ~/gcd_exp
for p in 0.20 0.25 0.35 0.50 0.80; do
  sed "s/set clk_period 0.25/set clk_period $p/" \
      designs/nangate45/gcd/constraint.sdc > ~/gcd_exp/clk_$p.sdc
  make DESIGN_CONFIG=./designs/nangate45/gcd/config.mk \
       SDC_FILE=$HOME/gcd_exp/clk_$p.sdc FLOW_VARIANT=clk_$p
done
```

（用 Docker 的 `docker_shell` 时，容器只看得到当前目录，SDC 要放在 `flow/` 下面，比如 `flow/gcd_exp/`。）

<strong>实验二：改利用率</strong>。gcd 的 `CORE_UTILIZATION` 用的是 `?=`，直接在命令行给就行：

``` bash
for u in 20 35 55 70 85; do
  make DESIGN_CONFIG=./designs/nangate45/gcd/config.mk \
       CORE_UTILIZATION=$u FLOW_VARIANT=util_$u
done
```

利用率很高时，可能在布局或全局布线阶段报错退出（放不下或布不通），这本身就是实验结果，记下来即可。

每跑完一个，记录这几个数字，填进表 28.4：

<div id="s8-02:tab-record">

| 变体         | worst slack | tns | 设计面积 / 利用率 | 全局布线 overflow | 详细布线 DRC 数 |
| :--------- | :---------- | :-- | :--------- | :------------ | :--------- |
| `clk_0.20` |             |     |            |               |            |
| `clk_0.25` |             |     |            |               |            |
| `…`        |             |     |            |               |            |
| `util_20`  |             |     |            |               |            |
| `…`        |             |     |            |               |            |

实验记录表（自己填）。前两列取自 `6_finish.rpt`，面积用 GUI 里的 `report_design_area`，overflow 看 `5_1_grt.log`，DRC 数看 `5_route_drc.rpt`

</div>

### 实验一应该看到的趋势

![](assets/s8-02-first-flow-10.svg)

*图 28.10　改时钟周期的典型趋势（<strong>曲线形状是示意</strong>，用来说明方向，不是实测数据）*

  - <strong>周期放宽，slack 变好</strong>。这是最直接的：要求时间 $$=$$ 周期 $$+$$ 时钟延迟 $$-$$ 建立时间，周期每加 0.1 ns，要求时间就晚 0.1 ns。但 slack 的增加<strong>往往不是一比一</strong>，见下一条。

  - <strong>周期收紧，面积变大</strong>。周期紧时，综合和 Resizer 会拼命换大单元、插缓冲器、减少逻辑级数（《延迟从哪来，时序违例怎么修》一章的四种方法），这些都要面积。周期松时，工具会用小单元省面积，路径反而可能变慢一点，所以 slack 的增长比周期的增长少。

  - <strong>周期紧到一定程度，再怎么优化也修不好</strong>。曲线左端 slack 一直为负，说明物理可优化空间已耗尽。这时剩下的办法只有改 RTL（加流水线）或者换更快的工艺。

  - 功耗也会随频率变化：动态功耗和频率成正比（《功耗、IR/EM 与可靠性签核》一章），周期紧的版本单元更大，功耗更高。可以用 `report_power` 验证。

### 实验二应该看到的趋势

![](assets/s8-02-first-flow-11.svg)

*图 28.11　改利用率的典型趋势。die 面积按 $$1/\text{利用率}$$ 计算（以 100% 为 1），拥塞和线长曲线是<strong>示意</strong>*

  - <strong>die 面积</strong>：最确定的趋势。core 面积 $$=$$ 单元面积 $$\div$$ 利用率，利用率从 20% 提到 55%，core 面积缩小到原来的 $$20/55 \approx 36\%$$。单元面积本身变化不大。

  - <strong>线长和时序</strong>：利用率太低，单元摊得太开，线变长，时序反而略差；利用率适中时线长最短。

  - <strong>拥塞</strong>：利用率越高，单位面积里的线越多，全局布线的 overflow 会上升，到某个点后急剧恶化，详细布线出现 DRC 违例甚至失败。

  - <strong>gcd 太小，趋势可能不明显</strong>。它只有几百个单元，边界效应、IO 引脚、电源网格占的比例都很大。想看清趋势，可以换 ORFS 里更大的设计，比如 `ibex` 或 `aes`。

{% hint style="warning" %}
**关键点**

实验的原则：<strong>一次只改一个变量</strong>，其余保持不变；每次都用新的 `FLOW_VARIANT`；结果从同一个报告的同一个位置读。否则你看到的变化可能是别的因素造成的。

{% endhint %}

## 真实案例

{% hint style="info" %}
**案例：官方教程里的 ibex（sky130hd）**

ORFS 官方教程用 sky130hd 上的 `ibex`（一个开源 32 位 RISC-V 核）做示范。教程给出的设计目标是：die 尺寸 $$798 \times 800\,\mu\text{m}$$（core 为 `2 2 796 798`），满足时序需要的时钟周期是 17.4 ns。教程称在 8 核、16 GB 内存的机器上大约 8 分钟跑完。

教程中展示的结果片段：`report_design_area` 输出 `Design area 191262 u^2 30% utilization.`；时序是 worst slack $$-0.99$$、tns $$-1.29$$、wns $$-0.99$$。

值得注意的是：<strong>官方教程的示例本身就有负 slack</strong>。这说明流程跑通（生成了 GDS）与时序/物理收敛（WNS $$\ge 0$$、DRC 为 0）是两个不同层级的要求。得到 `6_final.gds` 后必须立即核查 `6_finish.rpt` 中的 slack 与 `5_route_drc.rpt` 中的违例数。

来源：ORFS 官方文档 <em>OpenROAD Flow Scripts Tutorial</em>（<https://openroad-flow-scripts.readthedocs.io/en/latest/tutorials/FlowTutorial.html>）。

{% endhint %}

{% hint style="info" %}
**案例：Basilisk 的物理设计改进——利用率不是越低越安全**

上一章提到的 Basilisk（ETH Zürich 用 Yosys + OpenROAD 在 IHP 130 nm 上做的 Linux 级 RISC-V SoC），其论文报告：通过改进 OpenROAD 的布局布线流程（包括电源网格和布局的配合），他们让设计收敛到<strong>零 DRC 违例</strong>，同时把核心区利用率提高了约 10%，die 面积减小了约 12%。

这和本章实验二是同一个主题：利用率越高，面积越省，但越难布通。盲目降低利用率虽能缓解拥塞，但在实际流片项目中会直接推高硅片成本。Basilisk 的经验说明，<strong>优化物理实现流程可以在不牺牲可布线性的前提下提高利用率</strong>。

来源：P. Sauter 等，<em>Basilisk: Achieving Competitive Performance with Open EDA Tools on an Open-Source Linux-Capable RISC-V SoC</em>，arXiv:2405.03523。

{% endhint %}

{% hint style="danger" %}
**常见误区**

  - <strong>误区 1：生成 GDS 即代表实现成功。</strong> 还必须核查时序（`6_finish.rpt`）、DRC（`5_route_drc.rpt`）与天线检查（`*_antennas.log`）。

  - <strong>误区 2：综合后时序为正即无风险。</strong> 综合阶段缺乏真实互连 RC 延迟而偏乐观，须持续跟踪布局后、CTS 后与布线后的时序收敛趋势。

  - <strong>误区 3：CTS 前未现 hold 违例即不存在 hold 风险。</strong> 理想时钟模式下偏斜为零；CTS 插入真实时钟树引入 skew 后，hold 违例才会充分暴露。

  - <strong>误区 4：修改 `config.mk` 后直接重跑即可生效。</strong> 若旧阶段产物时间戳仍新于依赖文件，Make 可能跳过部分阶段；规范做法是切换新 `FLOW_VARIANT` 或先执行 `make clean_all`。

  - <strong>误区 5：跨平台直接对比报告原始数值。</strong> asap7 时间单位为 ps，nangate45 与 sky130 为 ns，面积单位亦须先归一化再比较。

{% endhint %}

{% hint style="info" %}
**本章小结**

  - ORFS 六个阶段为 1 synth、2 floorplan、3 place、4 cts、5 route、6 finish，各阶段产物（`.odb`、`.sdc`）位于 `results/`，报告与日志分别位于 `reports/` 和 `logs/`。

  - 核心质量报告依次为 `synth_stat.txt`、`2_floorplan_final.rpt`、`3_.rpt`、`4_cts_final.rpt`、`5_global_route.rpt`、`5_route_drc.rpt` 与 `6_finish.rpt`。

  - `make gui_<stage>` 启动交互式 GUI，`make klayout_6_final.gds` 调用 KLayout 检视最终 GDS。

  - 时钟周期收紧推高单元面积与动态功耗，过紧则无法收敛；利用率提升减小 die 面积但加剧布线拥塞，过高将导致详细布线失败。

{% endhint %}

## 练习

1.  你执行完 `make floorplan` 后，发现想改 `CORE_UTILIZATION` 重新做布局规划。应该怎么做，才能既不重跑综合，又能让布局规划用上新值？

2.  在 `3_global_place.rpt` 里 worst slack 是 $$-0.02$$ ns，在 `3_resizer.rpt` 里变成了 $$+0.01$$ ns，到 `4_cts_final.rpt` 又变成了 $$-0.01$$ ns。请解释每一次变化可能的原因。

3.  用 nangate45 的 gcd 约束（周期 0.25 ns、IO 延迟 20%、时钟延迟 0.07 ns）计算：一条从输入端口到触发器的路径，如果触发器建立时间是 0.04 ns，CTS 后时钟到该触发器的实际延迟是 0.07 ns，那么端口之后的组合逻辑最多能有多长延迟？（忽略 uncertainty）

4.  某同学做实验二，利用率 85% 那一次在 `5_1_grt` 报错退出了。该现象是否由工具缺陷引起？他该看哪个文件定位原因？

5.  为什么本章实验一建议用 `FLOW_VARIANT`，而不是直接改 `constraint.sdc` 重跑？

6.  打开 `6_final.v` 和 `1_2_yosys.v` 比较，前者多了哪些单元？分别是哪一步加进去的？

## 练习答案与讲解

1.  <strong>答</strong>：先清掉布局规划及之后的结果，再带新值重跑布局规划：
    
    ``` bash
    make clean_floorplan
    make floorplan CORE_UTILIZATION=40
    ```
    
    `clean_floorplan` 只删 `2_` 的结果，`1_synth.odb` 还在，所以不会重跑综合。注意如果已经跑了 place、cts 等后续步骤，它们也要清掉（`clean_place` 等），否则后续步骤用的还是旧的布局规划。更省心的做法是换一个 `FLOW_VARIANT`，但那样综合也会在新变体里重跑一次（gcd 很小，无所谓）。

2.  <strong>答</strong>：
    
      - 全局布局后 $$-0.02$$：单元有了位置，线长有了估计（`estimate_parasitics`），比综合时更真实，暴露出违例。
    
      - Resizer 后 $$+0.01$$：`repair_design` 和 `repair_timing` 换大了关键路径上的单元、插了缓冲器，修好了违例。
    
      - CTS 后 $$-0.01$$：时钟从理想零偏斜模式转为实际传播模式。如果关键路径的捕获触发器时钟到得早、或发射触发器时钟到得晚（不利的 skew），setup 裕量就会减小。另外 CTS 后的详细布局会挪动一些单元，线长也可能变化。CTS 阶段的 `repair_timing` 会再修一次，最后能否修好要看最终报告。
    
    这个过程说明：<strong>时序在每一步都在变</strong>，要一路跟踪，不能只看某一步。

3.  <strong>答</strong>：输入延迟 $$= 0.25 \times 0.2 = 0.05$$ ns，它是相对虚拟时钟 `vclk_core_clock` 的，而虚拟时钟也设了 0.07 ns 的延迟，所以数据到达端口的时刻是 $$0.07 + 0.05 = 0.12$$ ns。
    
    要求时间：下一个时钟沿 0.25 ns，加上到触发器的时钟延迟 0.07 ns，减去建立时间 0.04 ns： 
    
    $$
    T_\text{required} = 0.25 + 0.07 - 0.04 = 0.28\,\text{ns}
    $$
    

     组合逻辑最大延迟： 
    
    $$
    T_\text{logic} \le 0.28 - 0.12 = 0.16\,\text{ns}
    $$
    

     也就是说 0.25 ns 的周期里，只有 0.16 ns 留给端口后面的逻辑和连线。这个算例说明 IO 约束会实实在在吃掉内部逻辑的时间。

4.  <strong>答</strong>：多半不是工具缺陷，而是利用率太高，<strong>全局布线需要的布线资源超过了可用资源</strong>（overflow 太大），ORFS 默认在这种情况下报错停止。要看：
    
      - `logs/.../5_1_grt.log`：最后几行的错误信息和 overflow 统计；
    
      - `reports/.../congestion_post_.rpt`：哪里拥塞；
    
      - `make gui_grt` 打开全局布线结果，用拥塞热力图看拥塞的位置。
    
    这正是实验想观察的现象：利用率过高会导致布线拥塞失效（本例 85% 即超出可布线极限）。真实项目里则要降低利用率、降低 `PLACE_DENSITY`、或调整布局规划。

5.  <strong>答</strong>：两个原因。第一，直接改 `constraint.sdc` 会<strong>覆盖原来的结果</strong>，你无法同时比较 0.25 ns 和 0.50 ns 两个版本。第二，ORFS 依据文件时间戳触发增量重跑，直接修改 SDC 难以精确控制重跑边界，容易出现前半段沿用旧约束产物、后半段应用新约束的混合状态。用不同的 `FLOW_VARIANT`，每个实验从头到尾独立一套目录，干净可比。另外，不改官方文件，以后 `git pull` 更新 ORFS 时也不会冲突。

6.  <strong>答</strong>：`6_final.v` 比综合网表多出来的主要有：
    
      - <strong>缓冲器和改了尺寸的单元</strong>：Resizer 在布局（`3_4_place_resized`）、CTS 后、全局布线后修设计规则和时序时插入/替换；
    
      - <strong>时钟缓冲器</strong>：CTS（`4_1_cts`）插入；
    
      - <strong>tie cell</strong>：把常量 0/1 接到专门的 tie 单元上（布局规划脚本里的 `repair_tie_fanout`）。
    
    还有一类单元，版图里有，最终网表里却<strong>看不到</strong>：tap cell、endcap（`2_3_floorplan_tapcell` 插入）和填充单元（`5_3_fillcell` 插入）。它们没有逻辑功能，属于仅具物理属性的辅助单元，ORFS 写网表时用下面这条命令把它们去掉了：
    
    ``` Tcl
    write_verilog $::env(RESULTS_DIR)/6_final.v -remove_cells [find_physical_only_masters]
    ```
    
    要看它们，得打开 `6_final.def` 或 GDS。
    
    这说明从综合网表到最终网表，后端会加入大量非功能物理单元与缓冲器。它们不改变逻辑功能，但影响面积、时序和功耗。所以签核时要用最终网表，并且要做形式验证确认功能没变（《物理验证：DRC、LVS 与形式验证》一章）。

## 延伸阅读

  - ORFS 官方教程 <em>OpenROAD Flow Scripts Tutorial</em>（含 GUI 使用、各阶段命令详解、拥塞调试），在 <https://openroad-flow-scripts.readthedocs.io/> 的 Tutorials 部分

  - ORFS 变量说明：<https://openroad-flow-scripts.readthedocs.io/en/latest/user/FlowVariables.html>

  - OpenROAD 各模块手册：<https://openroad.readthedocs.io/>

  - ORFS 的 与 ：读它们是理解每一步到底执行了什么的最好办法。
