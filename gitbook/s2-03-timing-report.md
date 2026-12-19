# 读懂时序报告

{% hint style="info" %}
**本课目标**

  - 逐行解析 OpenSTA/OpenROAD `report_checks`（及 PrimeTime 风格）时序报告的每一列数值与结构区块；

  - 基于 Fanout、Cap、Slew、Delay（Incr）与 Time（Path）定位高扇出、重负载、弱驱动、长连线、深逻辑及约束异常等违例根因；

  - 区分 setup（`max`）与 hold（`min`）报告的检查基准，并熟练运用 `check_setup` 与汇总命令验证约束完备性。

{% endhint %}

前两章建立了 STA 路径延迟与非理想时钟的数学模型，而工程中工具将路径分解结果以<strong>时序报告</strong>（timing report）形式逐级输出。本章所有报告均基于 OpenROAD 26Q2 内置的 OpenSTA 与 Nangate45 标准单元库（`nangate45_typ.lib`）在演示网表（时钟周期设为 0.35 ns 以暴露各类典型违例）上的实测结果。

## 第一份报告：逐行精读与电路映射

### 怎么得到它

下面这份报告来自这样一组命令（完整的约束含义见《SDC 时序约束》一章）：

``` Tcl
read_liberty nangate45_typ.lib.gz         ;# 读单元库
read_verilog demo.v                       ;# 读门级网表
link_design demo                          ;# 指定顶层
create_clock -name core_clk -period 0.35 [get_ports clk]
set_propagated_clock [all_clocks]         ;# 网表里已经有时钟缓冲器，用传播时钟
set_clock_uncertainty -setup 0.03 [all_clocks]
set_clock_uncertainty -hold  0.01 [all_clocks]
read_spef demo.spef                       ;# 读寄生参数（本例只给一根线写了 RC）
report_checks -to rA2/D -fields {fanout cap slew input_pins} \
              -digits 3 -format full_clock_expanded
```

`-fields` 让报告多打印扇出、电容、转换时间和每个单元的输入引脚；`-digits 3` 保留三位小数；`-format full_clock_expanded` 把时钟路径上的每一个缓冲器都展开。时间单位是 ns，电容单位是 fF（单位由单元库决定，后面会说）。

### 完整报告

    Startpoint: rA0 (rising edge-triggered flip-flop clocked by core_clk)
    Endpoint: rA2 (rising edge-triggered flip-flop clocked by core_clk)
    Path Group: core_clk
    Path Type: max
    
    Fanout      Cap     Slew    Delay     Time   Description
    ---------------------------------------------------------------------------------
                                0.000    0.000   clock core_clk (rise edge)
                                0.000    0.000   clock source latency
         1    1.421    0.000    0.000    0.000 ^ clk (in)
                       0.000    0.000    0.000 ^ ckb0/A (CLKBUF_X3)
         3    3.622    0.008    0.025    0.025 ^ ckb0/Z (CLKBUF_X3)
                       0.008    0.000    0.025 ^ ckb1/A (CLKBUF_X3)
         7    6.648    0.010    0.032    0.057 ^ ckb1/Z (CLKBUF_X3)
                       0.010    0.000    0.057 ^ rA0/CK (DFF_X1)
         2    3.914    0.009    0.087    0.144 v rA0/Q (DFF_X1)
                       0.009    0.000    0.144 v uA1/A2 (NAND2_X1)
         2    3.377    0.013    0.021    0.164 ^ uA1/ZN (NAND2_X1)
                       0.013    0.000    0.164 ^ uA2/A (INV_X1)
         2    3.745    0.007    0.012    0.176 v uA2/ZN (INV_X1)
                       0.007    0.000    0.176 v uA3/A (XOR2_X1)
         1    1.535    0.011    0.049    0.225 v uA3/Z (XOR2_X1)
                       0.011    0.000    0.225 v uA4/A (AOI21_X1)
         1    1.714    0.022    0.040    0.265 ^ uA4/ZN (AOI21_X1)
                       0.022    0.000    0.265 ^ uA5/A1 (NOR2_X1)
         1    1.062    0.006    0.009    0.274 v uA5/ZN (NOR2_X1)
                       0.006    0.000    0.274 v rA2/D (DFF_X1)
                                         0.274   data arrival time
    
                                0.350    0.350   clock core_clk (rise edge)
                                0.000    0.350   clock source latency
         1    1.421    0.000    0.000    0.350 ^ clk (in)
                       0.000    0.000    0.350 ^ ckb0/A (CLKBUF_X3)
         3    3.622    0.008    0.025    0.375 ^ ckb0/Z (CLKBUF_X3)
                       0.008    0.000    0.375 ^ ckb2/A (CLKBUF_X3)
         6    5.698    0.009    0.031    0.406 ^ ckb2/Z (CLKBUF_X3)
                       0.009    0.000    0.406 ^ rA2/CK (DFF_X1)
                               -0.030    0.376   clock uncertainty
                                0.000    0.376   clock reconvergence pessimism
                               -0.036    0.339   library setup time
                                         0.339   data required time
    ---------------------------------------------------------------------------------
                                         0.339   data required time
                                        -0.274   data arrival time
    ---------------------------------------------------------------------------------
                                         0.066   slack (MET)

整份报告由表头、数据到达时间（AT）、数据要求时间（RT）及余量（slack）四部分组成。下图将电路拓扑中的物理单元、连线及引脚直接映射到 OpenSTA 报告的对应行与列：

![](assets/s2-03-timing-report-1.svg)

### 表头（第 1–4 行）

  - <strong>Startpoint: rA0</strong>：起点为实例 `rA0`，括号标注其为由 `core_clk` 驱动的上升沿触发器（rising edge-triggered flip-flop clocked by `core_clk`）；若起点为输入端口，则标注 `input port clocked by core_clk`。

  - <strong>Endpoint: rA2</strong>：终点是触发器 `rA2`（检查的是它的 D 端）。终点是输出端口时写 `(output port ...)`。

  - <strong>Path Group: core\_clk</strong>：路径组。默认按<strong>捕获时钟</strong>分组，每组单独统计、单独报告最差路径。你也可以用 `group_path` 自定义分组（比如把所有输入路径单独分一组）。

  - <strong>Path Type: max</strong>：`max` 表示按最长（最慢）延迟分析，也就是 <strong>setup 检查</strong>；`min` 表示 <strong>hold 检查</strong>。

### 各列的含义（第 6 行）

| 列名          | PrimeTime 里的叫法 | 含义                                                                  |
| :---------- | :------------- | :------------------------------------------------------------------ |
| Fanout      | Fanout         | 这一行引脚所在的<strong>线网</strong>驱动了几个负载引脚。只在单元的<strong>输出</strong>引脚行出现  |
| Cap         | Cap            | 这根线网上的<strong>总负载电容</strong>：所有负载引脚的输入电容 + 导线电容。单位由库决定              |
| Slew        | Trans          | 该引脚上信号的<strong>转换时间</strong>（transition），即边沿从低到高或从高到低的跳变耗时          |
| Delay       | Incr           | 本行相对上一行<strong>增加</strong>的延迟。输出引脚行是单元延迟，输入引脚行是<strong>线延迟</strong> |
| Time        | Path           | 到这一行为止的<strong>累计</strong>时间                                        |
| Description | Point          | 引脚名（`实例/引脚`）和单元类型；前面的 `^` 表示上升沿，`v` 表示下降沿                           |

一个单元在报告里通常占两行：先是它的<strong>输入引脚</strong>（如 `uA1/A2`，第 17 行），再是它的<strong>输出引脚</strong>（如 `uA1/ZN`，第 18 行）。第 17 行的 Delay 是从上一级输出到这一级输入的<strong>导线延迟</strong>（本例中大多数线没有寄生参数，所以是 0）；第 18 行的 Delay 是<strong>单元本身</strong>从 A2 到 ZN 的延迟。不加 `-fields input_pins` 时，输入引脚行会被省略，导线延迟并进下一行的单元延迟里。

![](assets/s2-03-timing-report-2.svg)

### 数据到达时间（第 8–28 行）

逐行看（时间单位 ns）：

  - <strong>第 8 行</strong> `clock core_clk (rise edge)`：发射沿，时刻 0。

  - <strong>第 9 行</strong> `clock source latency`：源延迟。我们没设 `set_clock_latency -source`，所以是 0。

  - <strong>第 10–14 行</strong>：时钟从端口 `clk` 进来，经过两级时钟缓冲器 `ckb0`（0.025）、`ckb1`（0.032），这是因为用了 `full_clock_expanded` 才展开的。默认格式会把这几行合并成一行 `clock network delay (propagated)`。

  - <strong>第 15 行</strong> `rA0/CK`：时钟到达起点触发器，累计 0.057。这就是上一章的 $$L_{launch}$$。

  - <strong>第 16 行</strong> `rA0/Q`：触发器的 clock-to-Q 延迟 0.087，Q 端在 0.144 时下降（`v`）。

  - <strong>第 17–26 行</strong>：五个组合逻辑门，延迟依次是 0.021、0.012、0.049、0.040、0.009。注意转换方向交替变化（`v` $$\to$$ `^` $$\to$$ `v`……），因为这些都是反相类单元。

  - <strong>第 27–28 行</strong>：到达终点 `rA2/D`，<strong>数据到达时间 0.274</strong>。

把它拆开验算一下： 

$$
0.274 = \underbrace{0.057}_{L_{launch}} + \underbrace{0.087}_{T_{cq}} + \underbrace{0.021+0.012+0.049+0.040+0.009}_{T_{comb}=0.131}\quad(\text{末位有舍入})
$$

### 数据要求时间（第 30–41 行）

  - <strong>第 30 行</strong>：捕获沿，周期 0.350。

  - <strong>第 31–37 行</strong>：捕获时钟经过 `ckb0`、`ckb2` 到达 `rA2/CK`，累计 0.406，即 $$L_{capture}=0.056$$。和发射端的 0.057 相比，skew 只有 $$-0.001$$。

  - <strong>第 38 行</strong> `clock uncertainty` $$-0.030$$：我们设的 setup 不确定性，要求时间往前挪。

  - <strong>第 39 行</strong> `clock reconvergence pessimism` 0.000：CRPR。本例没有设置片上偏差（OCV），发射和捕获时钟的共同部分不存在悲观量，所以是 0。

  - <strong>第 40 行</strong> `library setup time` $$-0.036$$：`rA2` 的建立时间，来自单元库，取决于 D 端和 CK 端的转换时间。

  - <strong>第 41 行</strong>：<strong>数据要求时间 0.339</strong>。

### slack（第 42–46 行）

$$
\text{slack} = 0.339 - 0.274 = 0.066\ (\text{MET})
$$

 细心的读者会发现 $$0.376-0.036=0.340$$，报告却写 0.339；$$0.339-0.274=0.065$$，报告却写 0.066。这是因为工具内部用更高精度计算，只是打印时四舍五入到 3 位。看报告时<strong>末位差 1 很正常</strong>，不用纠结。

![](assets/s2-03-timing-report-3.svg)

## 常用命令与选项

### `report_checks`

OpenSTA 里看路径的主命令是 `report_checks`（OpenROAD 中同名）。在 OpenSTA 里输入 `help report_checks` 可以看到完整语法。常用选项：

| 选项                              | 作用                                                                                        |
| :------------------------------ | :---------------------------------------------------------------------------------------- |
| `-path_delay max\|min\|min_max` | 看 setup（max，默认）、hold（min）或两者                                                              |
| `-from / -through / -to`        | 按起点、途经点、终点筛选路径（可以是端口、引脚、实例、时钟）                                                            |
| `-group_path_count N`           | 每个路径组报告 N 条（默认 1 条，即只报最差的）                                                                |
| `-endpoint_path_count N`        | 每个终点最多报 N 条                                                                               |
| `-unique_paths_to_endpoint`     | 同一终点只保留经过不同引脚的路径，剔除仅由上升/下降边沿差异造成的重复路径                                                     |
| `-slack_max / -slack_min`       | 只报 slack 在某个范围内的路径，如 `-slack_max 0` 只看违例                                                  |
| `-sort_by_slack`                | 跨路径组按 slack 排序                                                                            |
| `-path_group`                   | 只看指定路径组                                                                                   |
| `-format`                       | `full`（默认）、`full_clock`、`full_clock_expanded`、`short`、`end`、`slack_only`、`summary`、`json` |
| `-fields`                       | 增加列：`capacitance`、`slew`、`fanout`、`input_pins`、`net`、`src_attr`                           |
| `-digits N`                     | 小数位数                                                                                      |
| `-unconstrained`                | 也报告没有约束的路径                                                                                |
| `> 文件名`                         | 把报告写进文件                                                                                   |

{% hint style="danger" %}
**常见误区**

OpenSTA 版本更新时选项会有小变化。例如较早版本用 `-corner` 指定工艺角，OpenROAD 26Q2 中的 OpenSTA 已改为 `-scenes`。遇到参数报错时，可通过 `help report_checks` 核对当前版本的支持选项。

{% endhint %}

### `-format end`：一页看全局

以精简汇总格式（每终点单行）快速排查全局违例端点：

``` Tcl
report_checks -group_path_count 10 -format end -digits 3
report_checks -path_delay min -group_path_count 5 -format end -digits 3
```

    max_delay/setup group core_clk
    
                                         Required   Actual
    Endpoint                                Delay    Delay    Slack
    ---------------------------------------------------------------
    rD2/D (DFF_X1)                          0.344    0.569   -0.224 (VIOLATED)
    rF2/D (DFF_X1)                          0.340    0.433   -0.092 (VIOLATED)
    rC2/D (DFF_X1)                          0.331    0.375   -0.044 (VIOLATED)
    rB2/D (DFF_X1)                          0.345    0.368   -0.023 (VIOLATED)
    rE2/D (DFF_X1)                          0.341    0.347   -0.006 (VIOLATED)
    out_o (output)                          0.220    0.170    0.050 (MET)
    rA2/D (DFF_X1)                          0.339    0.274    0.066 (MET)
    rA0/D (DFF_X1)                          0.343    0.100    0.243 (MET)
    rA1/D (DFF_X1)                          0.343    0.100    0.243 (MET)
    rB1/D (DFF_X1)                          0.343    0.100    0.243 (MET)
    
    min_delay/hold group core_clk
    
                                         Required   Actual
    Endpoint                                Delay    Delay    Slack
    ---------------------------------------------------------------
    rH2/D (DFF_X1)                          0.163    0.138   -0.025 (VIOLATED)
    rA0/D (DFF_X1)                          0.073    0.100    0.027 (MET)
    rA1/D (DFF_X1)                          0.073    0.100    0.027 (MET)
    rB1/D (DFF_X1)                          0.073    0.100    0.027 (MET)
    rC1/D (DFF_X1)                          0.073    0.100    0.027 (MET)

其中 `Required Delay` 表示要求时间，`Actual Delay` 表示到达时间，第三列为 slack。setup 组共有 5 个违例终点（最差为 `rD2/D`）；hold 组有 1 个违例终点（`rH2/D`）。下文逐例进行根因诊断。

### 汇总命令

依次运行下面几条命令：

``` Tcl
report_wns
report_tns
report_worst_slack -max
report_worst_slack -min
report_clock_skew
report_checks -group_path_count 5 -format summary
```

真实输出如下：

    wns max -0.224
    tns max -0.390
    worst slack max -0.224
    worst slack min -0.025
    Clock core_clk
      0.057 source latency rH1/CK ^
     -0.150 target latency rH2/CK ^
      0.030 clock uncertainty
      0.000 CRPR
    --------------
     -0.063 setup skew
    
    Startpoint                           Endpoint                                Slack
    ---------------------------------------------------------------------------------
    rD1/Q (DFF_X1)                       rD2/D (DFF_X1)                         -0.224
    rF1/Q (DFF_X1)                       rF2/D (DFF_X1)                         -0.092
    rC1/Q (DFF_X1)                       rC2/D (DFF_X1)                         -0.044
    rB1/Q (DFF_X1)                       rB2/D (DFF_X1)                         -0.023
    in_e (input)                         rE2/D (DFF_X1)                         -0.006

  - `tns max -0.390`：五个违例终点的 slack 之和，$$-0.224-0.092-0.044-0.023-0.006=-0.389$$，末位是舍入差。

  - `report_clock_skew`：报告的是这个时钟<strong>最大的偏差</strong>出现在哪一对触发器之间：`rH1`（发射，0.057）到 `rH2`（捕获，0.150）。按 OpenSTA 的打印方式，skew $$=0.057-0.150+0.030=-0.063$$（含 uncertainty）；按本书上一章的定义，$$L_{capture}-L_{launch}=+0.093$$，是一个很大的正偏差——后面会看到，它正是 hold 违例的元凶。

### `check_setup`：先确认约束是完整的

读取 slack 报告前须验证约束完整性。以下为故意删除输出延迟和 `in_e` 输入延迟后，执行 `check_setup -verbose` 的实测输出：

    Warning: There is 1 input port missing set_input_delay.
      in_e
    Warning: There is 1 output port missing set_output_delay.
      out_o
    Warning: There is 1 unconstrained endpoint.
      out_o

再用 `report_checks -unconstrained -to out_o -format end` 查看，该路径的 Required 为 `INF`，slack 为 `INF (MET)`——此处通过仅因缺少目标约束。因此，一份无违例报告必须配合无警告的 `check_setup` 才具备签核有效性。

### 其他常用命令

| 命令                              | 作用                                                    |
| :------------------------------ | :---------------------------------------------------- |
| `report_wns` / `report_tns`     | 最差负 slack / 总负 slack（加 `-min` 看 hold）                 |
| `report_worst_slack -max\|-min` | 真实的最差 slack（可以是正数）                                    |
| `report_check_types -violators` | 列出所有类型的违例：setup/hold、最大转换时间（max slew）、最大电容、最大扇出、最小脉宽等 |
| `report_clock_skew`             | 时钟偏差                                                  |
| `report_clock_properties`       | 每个时钟的周期、波形                                            |
| `check_setup`                   | 检查约束完整性：无时钟寄存器、缺输入/输出延迟、无约束终点、组合环等                    |
| `report_clock_min_period`       | 按当前网表算出每个时钟能跑的最小周期                                    |

## 从报告找根因：方法

拿到一条违例路径，按这个顺序看：

1.  <strong>先看表头和两头</strong>：是 setup 还是 hold？起点终点是什么类型？时钟延迟（launch 与 capture）是否正常？uncertainty、setup time 是否合理？有没有 `input external delay` / `output external delay` 占了大头？

2.  <strong>再看中间</strong>：Delay 列从上往下扫，<strong>哪一级特别大</strong>？

3.  <strong>对那一级看 Fanout、Cap、Slew 和单元名</strong>，判断属于哪种物理瓶颈。

4.  <strong>如果没有哪一级特别大</strong>，而是每级都正常、但级数很多，那是逻辑太深。

![](assets/s2-03-timing-report-4.svg)

该流程为典型诊断决策树，实际违例常由多种因素叠加（如 X1 单元同时驱动长连线与 30 个负载）。判定级延迟是否偏大需以当前工艺库标称值作参照：例如 Nangate45 库中 X1 逻辑门驱动 1–2 个负载的延迟约为 0.01–0.05 ns，若单级延迟超过 0.15 ns 即需重点排查。

### Slew 是重要的线索

一个单元输出端负载太大，不仅自身级延迟显著增大，其输出<strong>边沿转换时间也会恶化</strong>（Slew 增大）；而下一级单元延迟在 NLDM 查表模型中与输入 slew 正相关，从而引发级联延迟恶化。因此，Slew 突增所在行通常是物理瓶颈级的直接标志。

工具也会单独检查 slew 是否超过库或约束规定的上限（max transition），查看命令是

``` Tcl
report_check_types -max_slew -violators
```

{% hint style="danger" %}
**常见误区**

<strong>报告中出现负的单元延迟（Delay）属于正常定义现象</strong>。后文练习中将出现 `-0.004`。STA 中的单元延迟按输入越过 50% 阈值电平至输出越过 50% 阈值电平的时间差度量；当输入边沿极缓（slew 极大）而输出负载较轻（翻转极快）时，输出可能在输入尚未到达 50% 电平之前即已完成 50% 电平翻转，从而产生负值延迟。这表明<strong>前一级输出 slew 严重超标</strong>，优化应聚焦于前一级驱动。

{% endhint %}

![](assets/s2-03-timing-report-5.svg)

## Hold 报告怎么读

``` Tcl
report_checks -to rH2/D -path_delay min -fields {fanout cap slew} \
              -digits 3 -format full_clock_expanded
```

    Startpoint: rH1 (rising edge-triggered flip-flop clocked by core_clk)
    Endpoint: rH2 (rising edge-triggered flip-flop clocked by core_clk)
    Path Group: core_clk
    Path Type: min
    
    Fanout      Cap     Slew    Delay     Time   Description
    ---------------------------------------------------------------------------------
                                0.000    0.000   clock core_clk (rise edge)
                                0.000    0.000   clock source latency
         1    1.421    0.000    0.000    0.000 ^ clk (in)
         3    3.622    0.008    0.025    0.025 ^ ckb0/Z (CLKBUF_X3)
         7    6.648    0.010    0.032    0.057 ^ ckb1/Z (CLKBUF_X3)
                       0.010    0.000    0.057 ^ rH1/CK (DFF_X1)
         1    1.062    0.006    0.082    0.138 v rH1/Q (DFF_X1)
                       0.006    0.000    0.138 v rH2/D (DFF_X1)
                                         0.138   data arrival time
    
                                0.000    0.000   clock core_clk (rise edge)
                                0.000    0.000   clock source latency
         1    1.421    0.000    0.000    0.000 ^ clk (in)
         3    3.622    0.008    0.025    0.025 ^ ckb0/Z (CLKBUF_X3)
         1    0.780    0.006    0.025    0.051 ^ ckd1/Z (CLKBUF_X1)
         1    0.780    0.006    0.025    0.075 ^ ckd2/Z (CLKBUF_X1)
         1    0.780    0.006    0.025    0.100 ^ ckd3/Z (CLKBUF_X1)
         1    0.780    0.006    0.025    0.125 ^ ckd4/Z (CLKBUF_X1)
         1    0.950    0.007    0.025    0.150 ^ ckd5/Z (CLKBUF_X1)
                       0.007    0.000    0.150 ^ rH2/CK (DFF_X1)
                                0.010    0.160   clock uncertainty
                                0.000    0.160   clock reconvergence pessimism
                                0.003    0.163   library hold time
                                         0.163   data required time
    ---------------------------------------------------------------------------------
                                         0.163   data required time
                                        -0.138   data arrival time
    ---------------------------------------------------------------------------------
                                        -0.025   slack (VIOLATED)

和 setup 报告比，有五处不同：

1.  <strong>Path Type: min</strong>。

2.  <strong>捕获沿也在 0</strong>（第 18 行），不是 0.35——同一个沿，和周期无关。

3.  <strong>clock uncertainty 是 $$+0.010$$</strong>（第 28 行），要求时间往<strong>后</strong>推；setup 报告里是减。

4.  <strong>library hold time 是 $$+0.003$$</strong>（第 30 行），同样是往后推。

5.  <strong>slack = 到达 $$-$$ 要求</strong> $$= 0.138 - 0.163 = -0.025$$（第 33–36 行虽然按要求减到达的竖式排印，但 tool 内部遵循 hold 检查符号约定：到达早于要求即为负值）。

<strong>诊断</strong>：数据路径只有 `rH1/Q` 直连 `rH2/D`，到达时间 0.138，无多余逻辑延迟。瓶颈在时钟路径：发射端 `rH1/CK` 只经过两级缓冲器，0.057 到达；捕获端 `rH2/CK` 多走了五个 `CLKBUF_X1`（`ckd1`–`ckd5`，每个 0.025），0.150 才到达。捕获时钟晚了 0.093，过大的正偏差是 hold 违例的直接原因。

![](assets/s2-03-timing-report-6.svg)

<strong>修法</strong>有两类：

  - <strong>减小偏差</strong>：这条时钟支路上的五个缓冲器显然是多余的（演示网表故意加的），在真实流程里应由 CTS 平衡；

  - <strong>加长数据路径</strong>：在 `rH1/Q` 和 `rH2/D` 之间插入延迟。笔者在 OpenSTA 里用 `make_instance`、`connect_pin` 等命令插了两个 `BUF_X1` 后重跑，hold 报告变为：

<!-- end list -->

    Startpoint: rH1 (rising edge-triggered flip-flop clocked by core_clk)
    Endpoint: rH2 (rising edge-triggered flip-flop clocked by core_clk)
    Path Group: core_clk
    Path Type: min
    
       Delay     Time   Description
    -----------------------------------------------------------
       0.000    0.000   clock core_clk (rise edge)
       0.057    0.057   clock network delay (propagated)
       0.000    0.057 ^ rH1/CK (DFF_X1)
       0.088    0.144 ^ rH1/Q (DFF_X1)
       0.019    0.164 ^ uH1/Z (BUF_X1)
       0.019    0.183 ^ uH2/Z (BUF_X1)
       0.000    0.183 ^ rH2/D (DFF_X1)
                0.183   data arrival time
    
       0.000    0.000   clock core_clk (rise edge)
       0.150    0.150   clock network delay (propagated)
       0.010    0.160   clock uncertainty
       0.000    0.160   clock reconvergence pessimism
                0.160 ^ rH2/CK (DFF_X1)
       0.007    0.167   library hold time
                0.167   data required time
    -----------------------------------------------------------
                0.167   data required time
               -0.183   data arrival time
    -----------------------------------------------------------
                0.016   slack (MET)

两个缓冲器各 0.019，到达时间从 0.138 变成 0.183，slack 从 $$-0.025$$ 变成 $$+0.016$$。注意 `library hold time` 从 0.003 变成了 0.007：数据边沿从下降（`v`）变成了上升（`^`），触发器对两种边沿的 hold 要求不同——修 hold 时，要求时间本身也可能跟着变。同一条路径的 setup slack 为 $$+0.249$$，没有受到影响。

## PrimeTime 风格的报告

商用签核工具 Synopsys PrimeTime 的 `report_timing` 输出和 OpenSTA 非常像（OpenSTA 有意保持了相似的风格），主要区别在列名和转换方向的写法。下面把第一份报告按 PrimeTime 常见的版式改写成<strong>示意</strong>（这是笔者按公开资料中常见样式整理的，不是 PrimeTime 的真实输出）：

    Startpoint: rA0 (rising edge-triggered flip-flop clocked by core_clk)
      Endpoint: rA2 (rising edge-triggered flip-flop clocked by core_clk)
      Path Group: core_clk
      Path Type: max
    
      Point                                    Incr       Path
      ------------------------------------------------------------
      clock core_clk (rise edge)              0.000      0.000
      clock network delay (propagated)        0.057      0.057
      rA0/CK (DFF_X1)                         0.000      0.057 r
      rA0/Q (DFF_X1)                          0.087      0.144 f
      uA1/ZN (NAND2_X1)                       0.021      0.164 r
      ...
      rA2/D (DFF_X1)                          0.000      0.274 f
      data arrival time                                  0.274
    
      clock core_clk (rise edge)              0.350      0.350
      clock network delay (propagated)        0.056      0.406
      clock reconvergence pessimism           0.000      0.406
      clock uncertainty                      -0.030      0.376
      rA2/CK (DFF_X1)                                    0.376 r
      library setup time                     -0.036      0.339
      data required time                                 0.339
      ------------------------------------------------------------
      data required time                                 0.339
      data arrival time                                 -0.274
      ------------------------------------------------------------
      slack (MET)                                        0.066

对照关系：Point = Description，Incr = Delay，Path = Time；转换方向写在行尾，`r` 是上升、`f` 是下降。PrimeTime 中对应的常用选项有 `-delay_type max|min`、`-max_paths`、`-nworst`、`-path_type full_clock_expanded`，以及增加列的 `-transition_time`、`-capacitance`、`-nets`、`-input_pins`；汇总违例常用 `report_constraint -all_violators`。读懂了 OpenSTA 的报告，PrimeTime 的报告基本可以直接读。

{% hint style="info" %}
**案例：OpenROAD 的 gcd 设计**

gcd（最大公约数）是 OpenROAD 项目最常用的演示设计，OpenSTA 源码 `examples/` 目录附带了它的 sky130 版本：布线后网表 `gcd_sky130hd.v`、约束 `gcd_sky130hd.sdc`（周期 5 ns，输入输出延迟各为周期的 20%）、寄生参数 `gcd_sky130hd.spef` 和单元库 `sky130hd_tt.lib`。笔者用 `report_checks -fields {fanout cap slew} -digits 3` 得到的最差 setup 路径：

    Startpoint: _414_ (rising edge-triggered flip-flop clocked by clk)
    Endpoint: _418_ (rising edge-triggered flip-flop clocked by clk)
    Path Group: clk
    Path Type: max
    
    Fanout      Cap     Slew    Delay     Time   Description
    ---------------------------------------------------------------------------------
                       0.000    0.000    0.000   clock clk (rise edge)
                                0.000    0.000   clock network delay (ideal)
                       0.000    0.000    0.000 ^ _414_/CLK (sky130_fd_sc_hd__dfxtp_4)
         3    0.011    0.038    0.324    0.324 v _414_/Q (sky130_fd_sc_hd__dfxtp_4)
         2    0.007    0.041    0.123    0.447 v _214_/Y (sky130_fd_sc_hd__nor2b_4)
         2    0.009    0.069    0.323    0.770 v _215_/X (sky130_fd_sc_hd__maj3_2)
         2    0.007    0.064    0.325    1.095 v _216_/X (sky130_fd_sc_hd__maj3_2)
         2    0.018    0.093    0.361    1.456 v _217_/X (sky130_fd_sc_hd__maj3_2)
         2    0.020    0.099    0.377    1.833 v _218_/X (sky130_fd_sc_hd__maj3_2)
         3    0.026    0.115    0.397    2.230 v _219_/X (sky130_fd_sc_hd__maj3_2)
         3    0.020    0.226    0.248    2.478 ^ _222_/Y (sky130_fd_sc_hd__o211ai_4)
         4    0.018    0.140    0.157    2.634 v _225_/Y (sky130_fd_sc_hd__a311oi_4)
         3    0.019    0.328    0.338    2.972 ^ _228_/Y (sky130_fd_sc_hd__o311ai_4)
         2    0.018    0.142    0.172    3.144 v _231_/Y (sky130_fd_sc_hd__a311oi_4)
         3    0.023    0.103    0.432    3.576 v _292_/X (sky130_fd_sc_hd__o311a_2)
        11    0.082    0.877    0.722    4.298 ^ _295_/Y (sky130_fd_sc_hd__o31ai_4)
        10    0.068    0.196    0.365    4.664 ^ split1/X (sky130_fd_sc_hd__buf_4)
         1    0.002    0.132    0.112    4.776 v _316_/Y (sky130_fd_sc_hd__a221oi_1)
                       0.132    0.000    4.776 v _418_/D (sky130_fd_sc_hd__dfxtp_1)
                                         4.776   data arrival time
    
                       0.000    5.000    5.000   clock clk (rise edge)
                                0.000    5.000   clock network delay (ideal)
                                0.000    5.000   clock reconvergence pessimism
                                         5.000 ^ _418_/CLK (sky130_fd_sc_hd__dfxtp_1)
                               -0.159    4.841   library setup time
                                         4.841   data required time
    ---------------------------------------------------------------------------------
                                         4.841   data required time
                                        -4.776   data arrival time
    ---------------------------------------------------------------------------------
                                         0.065   slack (MET)

读这份报告时注意三点：

1.  <strong>单位不同</strong>：sky130 库的电容单位是 pF（库里写着 `capacitive_load_unit(1.0, "pf")`），所以 Cap 列是 0.011、0.082 这样的数；Nangate45 库是 fF。Cap 列的单位永远看库。

2.  <strong>连续 `maj3` 级联</strong>：连续 5 个三输入多数表决单元（`maj3`），每级 0.32–0.40 ns。多数表决即全加器的进位输出函数（三输入至少两位为 1 时输出 1），推测该段落对应 gcd 减法器/比较器的<strong>进位链</strong>，属于典型的深逻辑级数瓶颈。

3.  <strong>一个高扇出点</strong>：`_295_`（`o31ai_4`）扇出 11、负载 0.082 pF，Slew 跳到 0.877 ns，延迟 0.722 ns，是整条路径上最慢的一级；它后面有一个名为 `split1` 的 `buf_4`，从名字看，像是优化工具为拆分扇出而插入的缓冲器（推测）。

这条路径 slack 为 $$+0.065$$，在 5 ns 下勉强满足。如果要提频，第一刀就该砍向 `_295_` 那一级的大扇出和前面的进位链。另外，这份 SDC 用的是理想时钟——上一章已经看到，换成传播时钟以后最差路径会变成一条 reg2out 路径。

<em>来源</em>：OpenSTA 仓库 `examples/`；报告为笔者用 OpenROAD 26Q2 自带的 OpenSTA 实测。

{% endhint %}

{% hint style="info" %}
**案例：Caravel 用户项目的时序签核**

Efabless 的开放流片模板 `caravel_user_project` 在文档里把 STA 列为提交前的固定步骤：

``` bash
make extract-parasitics      # 为 user_project_wrapper 及其中的宏单元提取 SPEF
make create-spef-mapping     # 生成“实例名 -> SPEF 文件”的映射
make caravel-sta             # 运行 OpenSTA
```

文档说明，最后会给出时序结果的汇总。也就是说，用户用 OpenLane 做完自己的设计后，要把它放进整个 Caravel 芯片里，带上真实的寄生参数，用 OpenSTA 跑一遍整芯片的时序。

如《STA 基础：时序路径与 setup/hold》一章所述，早期 MPW 芯片的 GPIO 配置链曾因 hold 违例导致功能失效。将带寄生参数的全芯片 STA 固化为提交前标准流程，正是为了在流片前从报告中彻底拦截此类隐患，避免回片后进行芯片级测试绕过。

<em>来源</em>：GitHub `efabless/caravel_user_project` 仓库 `docs/source/index.md`（Running Timing Analysis on Existing Projects 一节）。

{% endhint %}

{% hint style="success" %}
**和后端的联系**

项目里的 `rtl/impl/asic/nvriscv_core_sta.tcl` 用的正是本章的命令：对 core、core 到 FPU、FPU、FPU 到 core 四组寄存器之间分别调用 `report_checks -from $from -to $to -path_delay max -group_path_count 3 -digits 3 -fields {fanout}`， 把每组最差的 3 条 setup 路径写进 `strict/` 目录下的文件；寄存器之间的 hold、输入路径、输出路径也各自生成一份报告。在终端上打印的汇总表，则是用 `find_timing_paths` 取出路径对象、读它的 `slack` 属性自己格式化的——当报告太多、需要程序化处理时，这是比解析文本更稳的做法。

{% endhint %}

{% hint style="danger" %}
**常见误区**

1.  <strong>仅盯住单条最差路径</strong>：默认 `report_checks` 每组只报一条。逐条修复最差路径会导致次差路径不断浮现，效率极低。应先用 `-format end` 或 `-group_path_count` 获取全局违例分布，提取共性瓶颈（如同一高扇出节点影响数百个终点）后再批量修复。

2.  <strong>只看 slack 不看两头</strong>：slack 差了 0.2，不一定是逻辑慢，也可能是时钟延迟异常（发射晚、捕获早）、外部延迟写错、uncertainty 设大了。先确认要求时间那一半是合理的，再去动数据路径。

3.  <strong>见到大的 Delay 就换大单元</strong>：要先分清是扇出、负载、线长还是驱动弱。长线换大驱动只能解决一半（线延迟本身不变）；重负载换大驱动可能把问题推给前一级。

4.  <strong>忽略单位和舍入</strong>：Cap 列可能是 fF 也可能是 pF；报告末位差 1 是舍入。用 `-digits` 多打几位再验算。

5.  <strong>在错误的阶段相信报告</strong>：CTS 前的报告用的是理想时钟和估计的 uncertainty，布线前的报告没有真实的线寄生参数。越早期的报告，越要留余量；签核只认带寄生参数、传播时钟、多工艺角的报告。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  报告分四块：表头（起点、终点、路径组、max/min）、数据到达时间、数据要求时间、slack。

2.  列：Fanout（扇出）、Cap（线网总电容）、Slew（转换时间）、Delay/Incr（本级增量；输入引脚行是线延迟，输出引脚行是单元延迟）、Time/Path（累计）；`^`/`v` 或 `r`/`f` 表示边沿方向。

3.  先用 `check_setup` 确认约束完整，再用 `-format end` 看全局，最后对单条路径看 `full` 报告。

4.  找根因：先看外部延迟和时钟，再找 Delay 特别大的一级，结合 Fanout、Cap、Slew、单元驱动强度和下一级的线延迟判断；没有大的一级就是级数太多。

5.  Slew 突增通常是主导瓶颈级的标志；负 Delay 反映前一级输入 slew 过大导致输出过早越过 50% 阈值。

6.  hold 报告：捕获沿在 0，uncertainty 和 hold time 往后推，修法是减小偏差或给数据路径加延迟。

7.  末位差 1 是舍入；Cap 的单位由库决定。

{% endhint %}

## 练习

下面四份都是同一个演示网表的真实 setup 报告（同一组约束：周期 0.35 ns，setup uncertainty 0.03 ns）。请为每一份找出最主要的原因，并提出修改方法。第 5 题是综合题。

<strong>第 1 题</strong>

    Startpoint: rB1 (rising edge-triggered flip-flop clocked by core_clk)
    Endpoint: rB2 (rising edge-triggered flip-flop clocked by core_clk)
    Path Group: core_clk
    Path Type: max
    
    Fanout      Cap     Slew    Delay     Time   Description
    ---------------------------------------------------------------------------------
                                0.000    0.000   clock core_clk (rise edge)
                                0.057    0.057   clock network delay (propagated)
                       0.010    0.000    0.057 ^ rB1/CK (DFF_X1)
         1    1.549    0.006    0.083    0.139 v rB1/Q (DFF_X1)
        48   76.753    0.178    0.192    0.331 ^ uB1/ZN (INV_X1)
         1    1.549    0.034    0.018    0.349 v uBf0/ZN (NAND2_X1)
         1    1.140    0.011    0.019    0.368 ^ uB2/ZN (INV_X1)
                       0.011    0.000    0.368 ^ rB2/D (DFF_X1)
                                         0.368   data arrival time
    
                                0.350    0.350   clock core_clk (rise edge)
                                0.056    0.406   clock network delay (propagated)
                               -0.030    0.376   clock uncertainty
                                0.000    0.376   clock reconvergence pessimism
                                         0.376 ^ rB2/CK (DFF_X1)
                               -0.031    0.345   library setup time
                                         0.345   data required time
    ---------------------------------------------------------------------------------
                                         0.345   data required time
                                        -0.368   data arrival time
    ---------------------------------------------------------------------------------
                                        -0.023   slack (VIOLATED)

<strong>第 2 题</strong>

    Startpoint: rC1 (rising edge-triggered flip-flop clocked by core_clk)
    Endpoint: rC2 (rising edge-triggered flip-flop clocked by core_clk)
    Path Group: core_clk
    Path Type: max
    
    Fanout      Cap     Slew    Delay     Time   Description
    ---------------------------------------------------------------------------------
                                0.000    0.000   clock core_clk (rise edge)
                                0.057    0.057   clock network delay (propagated)
                       0.010    0.000    0.057 ^ rC1/CK (DFF_X1)
         2    2.639    0.010    0.091    0.148 ^ rC1/Q (DFF_X1)
                       0.010    0.000    0.148 ^ uC1/A (BUF_X1)
         1   81.700    0.174    0.190    0.338 ^ uC1/Z (BUF_X1)
                       0.181    0.040    0.379 ^ uC2/A (INV_X1)
         1    1.062    0.029   -0.004    0.375 v uC2/ZN (INV_X1)
                       0.029    0.000    0.375 v rC2/D (DFF_X1)
                                         0.375   data arrival time
    
                                0.350    0.350   clock core_clk (rise edge)
                                0.056    0.406   clock network delay (propagated)
                               -0.030    0.376   clock uncertainty
                                0.000    0.376   clock reconvergence pessimism
                                         0.376 ^ rC2/CK (DFF_X1)
                               -0.045    0.331   library setup time
                                         0.331   data required time
    ---------------------------------------------------------------------------------
                                         0.331   data required time
                                        -0.375   data arrival time
    ---------------------------------------------------------------------------------
                                        -0.044   slack (VIOLATED)

<strong>第 3 题</strong>

    Startpoint: rF1 (rising edge-triggered flip-flop clocked by core_clk)
    Endpoint: rF2 (rising edge-triggered flip-flop clocked by core_clk)
    Path Group: core_clk
    Path Type: max
    
    Fanout      Cap     Slew    Delay     Time   Description
    ---------------------------------------------------------------------------------
                                0.000    0.000   clock core_clk (rise edge)
                                0.057    0.057   clock network delay (propagated)
                       0.010    0.000    0.057 ^ rF1/CK (DFF_X1)
         1    1.549    0.006    0.083    0.139 v rF1/Q (DFF_X1)
         4  106.816    0.246    0.264    0.403 ^ uF1/ZN (INV_X1)
         1    1.700    0.012    0.022    0.426 ^ uF2/Z (BUF_X32)
         1    1.062    0.004    0.007    0.433 v uF5/ZN (INV_X1)
                       0.004    0.000    0.433 v rF2/D (DFF_X1)
                                         0.433   data arrival time
    
                                0.350    0.350   clock core_clk (rise edge)
                                0.056    0.406   clock network delay (propagated)
                               -0.030    0.376   clock uncertainty
                                0.000    0.376   clock reconvergence pessimism
                                         0.376 ^ rF2/CK (DFF_X1)
                               -0.035    0.340   library setup time
                                         0.340   data required time
    ---------------------------------------------------------------------------------
                                         0.340   data required time
                                        -0.433   data arrival time
    ---------------------------------------------------------------------------------
                                        -0.092   slack (VIOLATED)

<strong>第 4 题</strong>

    Startpoint: rD1 (rising edge-triggered flip-flop clocked by core_clk)
    Endpoint: rD2 (rising edge-triggered flip-flop clocked by core_clk)
    Path Group: core_clk
    Path Type: max
    
    Fanout      Cap     Slew    Delay     Time   Description
    ---------------------------------------------------------------------------------
                                0.000    0.000   clock core_clk (rise edge)
                                0.057    0.057   clock network delay (propagated)
                       0.010    0.000    0.057 ^ rD1/CK (DFF_X1)
         1    1.599    0.008    0.089    0.146 ^ rD1/Q (DFF_X1)
         1    1.413    0.006    0.011    0.157 v uD1/ZN (NAND2_X1)
         1    1.599    0.015    0.022    0.179 ^ uD2/ZN (NOR2_X1)
         1    1.413    0.008    0.014    0.192 v uD3/ZN (NAND2_X1)
         1    1.599    0.015    0.022    0.214 ^ uD4/ZN (NOR2_X1)
         1    1.413    0.008    0.014    0.228 v uD5/ZN (NAND2_X1)
         1    1.599    0.015    0.022    0.250 ^ uD6/ZN (NOR2_X1)
         1    1.413    0.008    0.014    0.264 v uD7/ZN (NAND2_X1)
         1    1.599    0.015    0.022    0.286 ^ uD8/ZN (NOR2_X1)
         1    1.413    0.008    0.014    0.299 v uD9/ZN (NAND2_X1)
         1    1.599    0.015    0.022    0.321 ^ uD10/ZN (NOR2_X1)
         1    1.413    0.008    0.014    0.335 v uD11/ZN (NAND2_X1)
         1    1.599    0.015    0.022    0.357 ^ uD12/ZN (NOR2_X1)
         1    1.413    0.008    0.014    0.371 v uD13/ZN (NAND2_X1)
         1    1.599    0.015    0.022    0.393 ^ uD14/ZN (NOR2_X1)
         1    1.413    0.008    0.014    0.406 v uD15/ZN (NAND2_X1)
         1    1.599    0.015    0.022    0.428 ^ uD16/ZN (NOR2_X1)
         1    1.413    0.008    0.014    0.442 v uD17/ZN (NAND2_X1)
         1    1.599    0.015    0.022    0.464 ^ uD18/ZN (NOR2_X1)
         1    1.413    0.008    0.014    0.478 v uD19/ZN (NAND2_X1)
         1    1.599    0.015    0.022    0.500 ^ uD20/ZN (NOR2_X1)
         1    1.413    0.008    0.014    0.513 v uD21/ZN (NAND2_X1)
         1    1.599    0.015    0.022    0.535 ^ uD22/ZN (NOR2_X1)
         1    1.413    0.008    0.014    0.549 v uD23/ZN (NAND2_X1)
         1    1.140    0.013    0.020    0.569 ^ uD24/ZN (NOR2_X1)
                       0.013    0.000    0.569 ^ rD2/D (DFF_X1)
                                         0.569   data arrival time
    
                                0.350    0.350   clock core_clk (rise edge)
                                0.056    0.406   clock network delay (propagated)
                               -0.030    0.376   clock uncertainty
                                0.000    0.376   clock reconvergence pessimism
                                         0.376 ^ rD2/CK (DFF_X1)
                               -0.032    0.344   library setup time
                                         0.344   data required time
    ---------------------------------------------------------------------------------
                                         0.344   data required time
                                        -0.569   data arrival time
    ---------------------------------------------------------------------------------
                                        -0.224   slack (VIOLATED)

<strong>第 5 题</strong>下述报告中 slack 仅差 0.006 ns。有工程人员提出将 `uE1` 替换为 X4 单元即可收敛，你是否同意？

    Startpoint: in_e (input port clocked by core_clk)
    Endpoint: rE2 (rising edge-triggered flip-flop clocked by core_clk)
    Path Group: core_clk
    Path Type: max
    
    Fanout      Cap     Slew    Delay     Time   Description
    ---------------------------------------------------------------------------------
                                0.000    0.000   clock core_clk (rise edge)
                                0.000    0.000   clock network delay (propagated)
                                0.330    0.330 v input external delay
         1    1.529    0.000    0.000    0.330 v in_e (in)
         1    1.700    0.009    0.010    0.340 ^ uE1/ZN (NAND2_X1)
         1    1.062    0.004    0.006    0.347 v uE2/ZN (INV_X1)
                       0.004    0.000    0.347 v rE2/D (DFF_X1)
                                         0.347   data arrival time
    
                                0.350    0.350   clock core_clk (rise edge)
                                0.056    0.406   clock network delay (propagated)
                               -0.030    0.376   clock uncertainty
                                0.000    0.376   clock reconvergence pessimism
                                         0.376 ^ rE2/CK (DFF_X1)
                               -0.035    0.341   library setup time
                                         0.341   data required time
    ---------------------------------------------------------------------------------
                                         0.341   data required time
                                        -0.347   data arrival time
    ---------------------------------------------------------------------------------
                                        -0.006   slack (VIOLATED)

<strong>第 6 题</strong>一份报告里 `clock network delay (ideal)` 是 0，而设计已经做完了 CTS。这说明什么？应该怎么做？

## 练习答案与讲解

### 第 1 题：扇出太大

<strong>扫 Delay 列</strong>：`rB1/Q` 0.083（触发器正常），`uB1/ZN` <strong>0.192</strong>，后面两级 0.018、0.019。0.192 比其他门大了 10 倍，瓶颈级在 `uB1`。

<strong>看这一级的其他列</strong>：Fanout <strong>48</strong>，Cap <strong>76.753 fF</strong>，Slew 0.178（前一级只有 0.006）。单元是 `INV_X1`——一个最小的反相器在驱动 48 个负载。下一级 `uBf0` 的输入 slew 也受了影响（它输出的 slew 0.034 比正常值大）。

<strong>结论</strong>：<strong>扇出太大</strong>（同时驱动单元太弱）。

<strong>修法</strong>：

  - 最直接：把 `uB1` 换成大驱动。笔者在 OpenSTA 里用 `replace_cell uB1 INV_X4` 实测，`uB1` 的延迟从 0.192 降到 0.056，slew 从 0.178 降到 0.046，整条路径 slack 从 $$-0.023$$ 变成 $$+0.113$$。

  - 注意代价：`rB1/Q` 的负载从 1.549 变成 5.700 fF，它的延迟从 0.083 增加到 0.089——大单元的输入电容拖慢了前一级，这正是《延迟从哪来，时序违例怎么修》一章讲的现象，只不过这里收益远大于损失。

  - 扇出再大（几百上千）时，换大单元也不够，要插<strong>缓冲器树</strong>：用几个缓冲器把 48 个负载分成几组，每个缓冲器只驱动一组。如果关键路径只经过其中一个负载（本例只关心 `uBf0`），还可以让关键的那个负载单独由一个驱动器驱动，把它和其他非关键负载隔开。

![](assets/s2-03-timing-report-7.svg)

### 第 2 题：线太长

<strong>扫 Delay 列</strong>：`uC1/Z`（`BUF_X1`）<strong>0.190</strong>，最大；紧接着 `uC2/A` 这一个<strong>输入引脚</strong>行也有 <strong>0.040</strong>——输入引脚行的 Delay 是<strong>线延迟</strong>；然后 `uC2/ZN` 是 $$-0.004$$。

<strong>看其他列</strong>：`uC1/Z` 的 Fanout 只有 <strong>1</strong>，Cap 却有 <strong>81.700 fF</strong>。一个负载引脚的输入电容才 1 fF 左右，剩下的 80 fF 是<strong>导线电容</strong>。Slew 0.174，到了 `uC2/A` 变成 0.181（经过导线的电阻后边沿更缓）。`uC2` 的负延迟说明它的输入 slew 太大了。

<strong>结论</strong>：<strong>线太长</strong>（扇出为 1 但 Cap 巨大，且下一级输入引脚有明显的线延迟），同时 `BUF_X1` <strong>太弱</strong>，驱动不了这么长的线。这根线在演示中是用 SPEF 手写的：总电阻 0.8 k$$\Omega$$、总电容 80 fF。

<strong>修法</strong>：

  - 换大驱动：笔者实测把 `uC1` 换成 `BUF_X4`，`uC1/Z` 的延迟从 0.190 降到 0.044，slack 从 $$-0.044$$ 变成 $$+0.094$$。

  - 但注意：<strong>线延迟 0.040 只降到 0.039</strong>，几乎没变。线延迟主要由导线自己的电阻和电容决定（$$\propto R_{wire}C_{wire}$$），换大驱动单元减小的是驱动电阻，管不到线本身。

  - 要减小线延迟本身：在长线中间<strong>插中继缓冲器</strong>（repeater），把一根长线切成几段（线延迟和长度的平方近似成正比，切成两段后每段只有原来的约 1/4）；或者在布局阶段让 `uC1` 和 `uC2` 靠近；或者布到电阻更小的上层金属。

![](assets/s2-03-timing-report-8.svg)

### 第 3 题：负载太重

<strong>扫 Delay 列</strong>：`uF1/ZN`（`INV_X1`）<strong>0.264</strong>，最大。

<strong>看其他列</strong>：Fanout 只有 <strong>4</strong>，Cap 却是 <strong>106.816 fF</strong>——平均每个负载高达 26 fF，为普通标准单元输入电容的二十余倍。网表中这 4 个负载是 `BUF_X32`（大尺寸缓冲器），其输入引脚电容极高。与第 2 题不同，第 2 题电容集中在互连线上（下一级输入引脚行有线延迟），本题电容集中在下游<strong>负载引脚</strong>上。

<strong>结论</strong>：<strong>负载太重</strong>（且驱动太弱）。

<strong>修法</strong>：

  - 核查下游单元尺寸：确认是否确实需要四个 `BUF_X32`；若为优化工具过度放大所致，缩小负载单元尺寸即可直接降低总电容。

  - 逐级加大驱动：实测将 `uF1` 替换为 `INV_X8` 后，其自身延迟从 0.264 降至 0.029，slack 从 $$-0.092$$ 变为 $$+0.114$$。但代价是前一级 `rF1/Q` 的负载电容从 1.5 增至 11.8 fF，导致 `rF1/Q` 延迟从 0.083 增至 0.111（大尺寸驱动器自身输入电容反过来加重了前级负载）。因此大负载驱动通常采用逻辑努力均衡的<strong>逐级放大链</strong>（如 X1 $$\to$$ X4 $$\to$$ X16），而非单级跃升。

### 第 4 题：级数太多

<strong>扫 Delay 列</strong>：除了 `rD1/Q` 的 0.089，每一级都只有 0.011–0.028 ns，<strong>没有任何一级偏大</strong>。Fanout 都是 1，Cap 都是 1.4–1.6 fF，Slew 都在 0.008–0.018 之间，一切正常。

但是一共有 <strong>24 级</strong>门（`uD1`–`uD24`），从 `rD1/Q` 之后累加起来 $$0.569-0.146=0.423$$ ns，比整个周期 0.35 ns 还长。

<strong>结论</strong>：<strong>逻辑级数太多</strong>。

<strong>修法</strong>：这种情况换单元几乎没用——每级就算都快 20%，也只能省约 0.085 ns，而违例是 0.224。要么：

  - <strong>重构逻辑</strong>减少级数：如《延迟从哪来，时序违例怎么修》一章的链式改树形，24 级的链如果能改成树形，级数可以降到 5 级左右（$$\log_2 24\approx 4.6$$）；综合工具在给足约束时通常会自己做；

  - <strong>加流水线</strong>：在中间插一级寄存器，分两拍完成，每拍约 12 级、0.21 ns。算一下：$$0.057$$（时钟）$$+0.089$$（$$T_{cq}$$）$$+0.21\approx0.36$$，要求时间约 0.34，在这个故意设得很紧的 0.35 ns 周期下仍差一点，还要配合重构。流水线改变了电路行为（结果晚一拍），要和前端商量。

gcd 案例里的那串 `maj3` 进位链，就是这类问题在真实设计中的样子。

![](assets/s2-03-timing-report-9.svg)

### 第 5 题：约束问题

<strong>不同意</strong>。由报告可见，`input external delay` 占了 <strong>0.330</strong>，而内部两级逻辑门 `uE1`、`uE2` 延迟合计仅 0.017，且 `uE1` 的 Fanout（1）、Cap（1.7）与 Slew（0.009）均处于正常范围，并非延迟瓶颈；将 `uE1` 换为 X4 最多缩减数皮秒，无法解决预算不足。

周期 0.35 ns 下外部延迟占去 0.33 ns，意味着信号到达芯片引脚时本周期已消耗 94%。剩余 20 ps 甚至不足以满足触发器的 setup 时间（0.035 ns）与 uncertainty（0.030 ns）之和——若不计捕获时钟树延迟，端口直连触发器的 slack 已为负值（$$0.35 - 0.030 - 0.035 - 0.330 = -0.045$$ ns）；即便计入 $$+0.056$$ ns 的捕获时钟树延迟，也仅剩 $$+0.011$$ ns 裕量（11 ps）。

<strong>修法</strong>：这是<strong>时序预算</strong>问题，不是门的问题：

  - 和片外（或上层模块）的负责人核对，0.33 这个外部延迟是否真实，是否过于保守；

  - 如果真实，就在端口后<strong>直接打一拍</strong>（端口进来先进寄存器，再做逻辑），给内部逻辑留出整个周期；

  - 或者和系统讨论接口时序（比如改成源同步接口、多周期路径等，见《SDC 时序约束》一章）。

项目的 `eda.toml` 里写的是 `io_delay_ns = 0.2`，周期 1.25 ns，即外部占 16%，这是一个宽松得多的预算。

### 第 6 题：CTS 后仍是理想时钟

说明<strong>时钟没有被当成传播时钟来分析</strong>：SDC 里缺少 `set_propagated_clock`，或者 CTS 之后没有更新约束。此时工具用的是 `set_clock_latency` 给的估计值（没设就是 0），时钟树的真实延迟和偏差根本没算进去，报告既可能过于乐观（hold 违例被隐藏），也可能过于悲观（uncertainty 里还含着偏差估计）。

做法：CTS 后加上 `set_propagated_clock [all_clocks]`，把 setup/hold uncertainty 调成 CTS 后的值，重新检查 I/O 路径约束（上一章 gcd 案例：换成传播时钟后最差路径从 $$+0.065$$ 的 reg2reg 变成了 $$-0.176$$ 的 reg2out），然后重新读报告，确认报告里出现的是 `clock network delay (propagated)`。

## 延伸阅读

  - OpenSTA 源码与文档（含 `examples/` 中的 gcd、Nangate45 示例）：<https://github.com/parallaxsw/OpenSTA>。

  - OpenROAD 文档：<https://openroad.readthedocs.io>。

  - VLSI-DA 实验室的 STA 报告教程（以 sky130 的 `report_checks` 为例）：<https://vlsida.github.io/chip-tutorials/sta-reports.html>。

  - J. Bhasker, R. Chadha. <em>Static Timing Analysis for Nanometer Designs: A Practical Approach</em>. Springer, 2009. 第 8 章（时序检查）中有大量报告实例。

  - Efabless Caravel 用户项目模板：  
    <https://github.com/efabless/caravel_user_project>。
