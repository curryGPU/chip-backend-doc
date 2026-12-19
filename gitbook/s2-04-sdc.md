# SDC 时序约束

{% hint style="info" %}
**本课目标**

  - 理解 SDC 作为综合、物理实现与 STA 统一约束规范的作用，以及过松/过紧约束的工程风险；

  - 掌握时钟（`create_clock`/`create_generated_clock`）、边界模型（I/O 延迟、驱动、负载）与设计规则约束（DRV）的写法；

  - 正确运用时序例外（false path、multicycle path 及其 hold 乘数、异步时钟组、max/min delay）并审查完整 SDC。

{% endhint %}

前几章推导了基于时钟周期与延迟参数的 STA 检查方法，而工具执行分析所需的时钟频率、边界外部延迟与非单周期路径规则，均由<strong>SDC 文件</strong>（Synopsys Design Constraints）以 Tcl 命令形式显式规定。

## SDC 的作用与约束完备性原则

### 过松与过紧约束的工程后果

逻辑综合、布局布线与 STA 引擎严格依据 SDC 约束进行优化和验证，不具备对设计意图的自动推断能力。约束失真会直接导致两类系统性工程失效：

  - <strong>过松约束（Under-constraining）</strong>：例如时钟周期设得过大、漏写输入/输出延迟或滥用 `set_false_path`。工具将提前停止优化并输出假性通过（false pass）报告，但芯片流片后在目标频率下无法正常工作，且工具不会发出任何违例告警；

  - <strong>过紧约束（Over-constraining）</strong>：例如将真实的多周期或异步路径按单周期约束。综合与物理实现工具将被迫过度放大单元尺寸并插入大量缓冲器，造成芯片面积、功耗与布线拥塞急剧恶化，甚至导致时序无法收敛。

{% hint style="warning" %}
**关键点**

STA 仅检验 SDC 中显式覆盖的时序关系。错误的约束会引导综合、布局、时钟树与签核全部建立在错误前提之上。

{% endhint %}

### SDC 在流程中的位置

SDC 是 Synopsys Design Constraints 的缩写。它最早是 Synopsys 的格式，后来公开了规范，现在几乎所有的综合、布局布线、STA 工具都能读：商用的 DC、ICC2、Innovus、PrimeTime、Tempus，开源的 Yosys（配合 ABC）、OpenROAD、OpenSTA 都认它。同一份 SDC 会从头用到尾：

![](assets/s2-04-sdc-1.svg)

SDC 采用 <strong>Tcl</strong> 语法（见《Linux 与 Tcl：后端工程师的日常工具》一章）：每一行是一条命令，可用 `set` 定义变量，用 `[expr ...]` 计算表达式，用 `#` 添加注释。约束指向的电路拓扑对象通过以下查询命令获取：

| 命令                           | 检索对象                        |
| :--------------------------- | :-------------------------- |
| `get_ports clk_i`            | 顶层模块或芯片的输入/输出端口（pins/ports） |
| `get_pins u_reg/D`           | 某个单元实例的引脚                   |
| `get_cells u_div`            | 单元实例                        |
| `get_clocks clk`             | 已经定义好的时钟                    |
| `all_inputs` / `all_outputs` | 所有输入 / 输出端口                 |
| `all_registers`              | 所有触发器和锁存器                   |

时间和电容的单位通常跟着单元库（Liberty 文件）走。本章的例子用 ns 和 pF 或 fF，具体以你读进来的库为准。

## create\_clock：一切约束的起点

### 语法

若未定义时钟，STA 将缺乏时间参考基准，因此 SDC 首条指令通常为时钟定义。OpenSTA 文档给出的语法为：

``` SDC
create_clock [-name name] [-period period] [-waveform {rise fall}] [-add] [pins]
```

  - `-period`：周期。工作区里 `tensor_slice` 的周期是 1.25ns，也就是 800MHz

  - `-name`：给时钟起个名字，后面的命令用名字引用它

  - `-waveform {上升沿 下降沿}`：一个周期内上升沿和下降沿的时刻。<strong>不写时默认 {0, 周期/2}</strong>，也就是占空比 50%

  - 末尾的 `pins`：时钟绑定的物理端口或引脚。<strong>省略该参数即定义为虚拟时钟</strong>（virtual clock），用于 I/O 边界约束。

对 `tensor_slice` 来说，最自然的写法是：

``` SDC
create_clock -name clk -period 1.25 [get_ports clk_i]
# 等价于 -waveform {0 0.625}
```

![](assets/s2-04-sdc-2.svg)

### 理想时钟与传播时钟

`create_clock` 初始将时钟视为<strong>理想时钟</strong>（ideal clock）：时钟沿以零偏斜同步到达所有触发器，latency 和 skew 均为 0（或等于 `set_clock_latency` 指定的估算值），适用于时钟树综合（CTS）之前的阶段。

时钟树构建完成后，须使用

``` SDC
set_propagated_clock [all_clocks]
```

指令切换为<strong>传播时钟</strong>（propagated clock）模式，使工具沿真实时钟树缓冲器与互连网络逐级计算实际延迟。

## create\_generated\_clock：分频出来的时钟

### 为什么需要它

芯片里常常要一个比主时钟慢的时钟，比如外设跑在主时钟的一半频率。最简单的二分频电路是一个触发器，把自己的反相输出接回 D 端：每来一个时钟上升沿，Q 翻转一次，于是 Q 的频率是 CLK 的一半。

![](assets/s2-04-sdc-3.svg)

此时 STA 仅将 `clk_i` 识别为时钟，`u_div/Q` 仅被视作普通组合/时序输出线网，其驱动的下游触发器因缺乏时钟定义而处于无时钟（unclocked/unconstrained）状态，导致下游路径完全脱离时序检查。因此必须显式声明由 `clk` 派生的生成时钟：

``` SDC
create_generated_clock -name clk_div2 \
    -source [get_ports clk_i] -divide_by 2 [get_pins u_div/Q]
```

  - `-source`：主时钟从哪里来（参考点）

  - `-divide_by 2`：二分频；对应的还有 `-multiply_by`（倍频，比如 PLL）和 `-edges`（挑主时钟的第几个沿来拼出新波形）

  - 最后的对象：生成时钟出现在哪个引脚上

![](assets/s2-04-sdc-4.svg)

按 OpenSTA 文档的规则，分频系数是 2 的幂时，生成时钟的周期是主时钟的 `divisor` 倍，上升沿和主时钟对齐，下降沿在半个新周期之后。上图里 `clk_div2` 的周期就是 2.5ns。

{% hint style="success" %}
**和后端的联系**

声明生成时钟后，工具将 `clk` 与 `clk_div2` 识别为<strong>同步时钟</strong>（相位关系确定），自动检查跨域同步路径，并将主时钟源至分频触发器 Q 端的延迟计入生成时钟 latency。切忌在 `u_div/Q` 上使用 `create_clock` 独立建钟，否则工具会丢失主从相位及公共时钟链路关系。

{% endhint %}

## 输入输出延迟：芯片边界虚拟触发器模型

### 边界外部电路的等效建模

STA 仅分析当前读入的模块或芯片内部网表，无法直接获取上游驱动电路与下游接收电路的延迟。对于跨模块/芯片边界的 `in2reg` 与 `reg2out` 路径，SDC 通过在边界外构建<strong>虚拟发射/捕获触发器</strong>（virtual launch/capture FF）对外部时间预算进行等效建模：

![](assets/s2-04-sdc-5.svg)

  - <strong>输入延迟</strong>（input delay）：信号在外部虚拟发射触发器时钟沿后，经过外部触发器 $$T_{cq,\text{ext}}$$ 与外部互连/组合延迟 $$T_{\text{ext,in}}$$ 到达本模块输入端口的累计时间（直接计入 `in2reg` 的到达时间 AT）；

  - <strong>输出延迟</strong>（output delay）：信号离开本模块输出端口后，到达外部虚拟捕获触发器所需的外部传输延迟与 $$T_{su,\text{ext}}$$（setup）或 $$-T_{h,\text{ext}}$$（hold）之和（直接从 `reg2out` 的要求时间 RT 中扣除）。

### 语法

``` SDC
set_input_delay  [-clock clk] [-max|-min] [-add_delay] delay  port_list
set_output_delay [-clock clk] [-max|-min] [-add_delay] delay  port_list
```

  - `-clock`：这个延迟是相对于哪个时钟的哪个沿算的。外部的发送/接收触发器用的是什么时钟，就写什么时钟

  - `-max`：用于 setup 检查（外面最慢要多久）；`-min`：用于 hold 检查（外面最快多久）。<strong>两个都不写，就同时用于 max 和 min</strong>

  - `-add_delay`：同一个端口再加一组（比如相对另一个时钟）。不加的话，新命令会<strong>覆盖</strong>旧的

OpenSTA 文档特别提醒了一句：<strong>没有用 `set_input_delay` 定义到达时间的输入端口，从它出发的路径不会被报告</strong>。也就是说，漏写一个端口的 input delay，工具不报错，只是悄悄地不检查。

### 算一算：`tensor_slice` 内部还剩多少时间

工作区的 `eda.toml` 里写着：周期 `period_ns = 1.25`，`io_delay_ns = 0.2`。我们在项目里没有找到读取 `io_delay_ns` 的脚本，<strong>推测</strong>它的含义是：所有输入端口 `set_input_delay 0.2`，所有输出端口 `set_output_delay 0.2`，都相对 `clk_i` 上的时钟。按这个理解，可以给三类经过边界的路径算预算。为了算具体数字，再假设（示意数字）：时钟不确定性 uncertainty = 0.05ns，触发器 setup 时间 = 0.04ns，触发器 clk$$\to$$Q 延迟 = 0.08ns。

![](assets/s2-04-sdc-6.svg)

1.  <strong>输入端口 $$\to$$ 内部触发器</strong>：外部已经用掉 0.2ns，捕获端还要扣掉 uncertainty 和 setup： 
    
    $$
    1.25 - 0.2 - 0.05 - 0.04 = 0.96\ \text{ns}
    $$
    

     模块内部从端口到触发器 D 端的组合逻辑，最多只能用 0.96ns。

2.  <strong>内部触发器 $$\to$$ 输出端口</strong>：发射触发器自己的 clk$$\to$$Q 先用掉 0.08ns，外面还要留 0.2ns（output delay 里已经包含了外部触发器的 setup），再扣 uncertainty： 
    
    $$
    1.25 - 0.08 - 0.2 - 0.05 = 0.92\ \text{ns}
    $$
    

3.  <strong>输入端口直接穿过组合逻辑到输出端口</strong>（穿通路径，feedthrough）：两头各被吃掉 0.2ns： 
    
    $$
    1.25 - 0.2 - 0.2 - 0.05 = 0.80\ \text{ns}
    $$
    

可以看到，0.2ns 的 IO 延迟占了 1.25ns 周期的 16%，穿通路径更是被吃掉了 32%。这就是为什么好的设计习惯是<strong>模块输出直接从触发器出来、输入一进来就打一拍</strong>（寄存器化的边界），让跨边界的组合逻辑尽量短。

{% hint style="danger" %}
**常见误区**

将 input/output delay 设为 0 并非保守约束，而是<strong>最乐观</strong>的假设：它假定外部电路延迟为零，模块内部可使用完整周期。项目内部测试脚本（`rtl/impl/asic/nvriscv_core_sta.tcl`、`sta_modules.py`）设为 `set_input_delay 0` 与 `set_output_delay 0`，仅适用于快速评估内部 reg2reg 路径，不能用于模块边界签核；`eda.toml` 给出的 0.2 ns 更符合实际系统预算。

{% endhint %}

### 虚拟时钟与按周期比例分配边界预算

外部的触发器不在网表里，它的时钟也不一定从本模块的某个端口进来。这时常用一个<strong>虚拟时钟</strong>：只有名字和周期、不挂在任何引脚上的时钟，专门给 IO 约束当参考。

``` SDC
create_clock -name vclk -period 1.25          ;# 不写端口 = 虚拟时钟
set_input_delay  [expr 1.25 * 0.2] -clock vclk [all_inputs -no_clocks]
set_output_delay [expr 1.25 * 0.2] -clock vclk [all_outputs]
```

外部占用周期的 20% 是一种常用经验预算：在上下游模块时序未知的早期阶段，按固定比例分配边界时间，待顶层集成时再替换为实测数值。下文的 OpenROAD 示例设计即采用该做法。

## 外部环境：set\_load 与 set\_driving\_cell

input/output delay 说的是<strong>时间</strong>，但边界上还有另一件事：<strong>电</strong>。回忆《延迟从哪来，时序违例怎么修》一章：延迟 $$\approx R \times C$$。

  - 输入端口外面是谁在驱动？驱动能力强（$$R$$ 小）还是弱（$$R$$ 大）？这决定了信号进来时的<strong>转换时间</strong>（transition / slew，信号从 0 变到 1 要多久），进而影响里面第一级门的延迟

  - 输出端口外部挂接的容性负载大小，直接决定了模块输出级单元需要驱动的总电容 $$C_{\text{load}}$$ 及输出边沿充放电时间常数 $$R_{\text{drv}} C_{\text{load}}$$。

如果不说，工具默认输入端口是<strong>理想驱动</strong>（转换时间为 0，无限强），输出端口<strong>没有负载</strong>。两者都太乐观。

![](assets/s2-04-sdc-7.svg)

``` SDC
# 假设输入端口由库里的一个 BUFX2 驱动（单元名按你的库填写）
set_driving_cell -lib_cell BUFX2 [all_inputs -no_clocks]
# 或者直接给一个转换时间
set_input_transition 0.05 [all_inputs -no_clocks]
# 每个输出端口外面挂 0.01pF（示意数字）
set_load 0.01 [all_outputs]
```

`set_driving_cell` 更真实一些：工具会用那个单元的驱动能力，结合端口实际负载去算转换时间和延迟。在不清楚外部情况时，常见做法是假设一个中等强度的缓冲器来驱动，负载取几个标准单元输入电容之和。下文的 Caravel 案例里，真实芯片的 SDC 就给出了按数据手册取的转换时间和负载范围。

## 设计规则约束：max\_transition、max\_capacitance、max\_fanout

前述约束均用于检验时序速度是否满足要求；另一类约束用于检验电路的<strong>电气与信号完整性健康度</strong>，称为<strong>设计规则约束</strong>（Design Rule Constraint，简称 DRC；为区别于版图几何检查 DRC，后端工程通常称其违例为 <strong>DRV</strong>，Design Rule Violation）。

| 约束                    | 限制什么           | 为什么要限制                                    |
| :-------------------- | :------------- | :---------------------------------------- |
| `set_max_transition`  | 任一引脚上信号的转换时间上限 | 边沿太缓：延迟查表超出单元库表格范围、结果不准；短路电流大、费电；更容易被噪声干扰 |
| `set_max_capacitance` | 一个驱动引脚能带的总电容上限 | 负载太大：边沿变缓、延迟变大；电流大，长期可能有电迁移等可靠性问题         |
| `set_max_fanout`      | 一个驱动引脚最多接几个输入  | 扇出大往往意味着线长、负载大，是前两种问题的早期预警指标              |

![](assets/s2-04-sdc-8.svg)

``` SDC
set_max_transition  0.15 [current_design]   ;# 示意数字，单位跟库
set_max_capacitance 0.05 [current_design]
set_max_fanout      20   [current_design]
```

几点说明：

  - 单元库（Liberty）里本身就带着这类限制，比如库级的 `default_max_transition` 和每个输出引脚的 `max_capacitance`。SDC 里写的值和库里的值，工具通常取<strong>更严</strong>的那个

  - 时钟网络往往要求更严的转换时间（时钟边沿要陡），可以用 `set_max_transition -clock_path` 单独给时钟设

  - 在 OpenSTA 中可使用 `report_check_types -max_slew -max_capacitance -max_fanout -violators` 检视这三类违例。OpenSTA 文档明确指出：`set_max_capacitance` 与 `set_max_fanout` 在时序计算中被忽略，仅在写出 SDC 时保留，因此开源流程须以单元库固有上限及实际 DRV 报告为准。

DRV 怎么修，放到下一章《工艺角、片上偏差与时序修复》里讲。

## set\_false\_path：这些路径不用查

### 什么是伪路径

STA 基于静态拓扑遍历电路：只要两触发器间存在连通路径，默认即按单周期要求检查。但部分路径在功能模式下永远不会在单周期内被敏化使用，或本就无需按同步周期约束，这类路径称为<strong>伪路径</strong>（false path）。

``` SDC
set_false_path [-setup|-hold] [-from list] [-through list] [-to list]
```

`-from` 可以是时钟、端口、引脚、单元；`-through` 是路径经过的引脚或线；`-to` 是终点。

### 典型例子

1.  <strong>准静态的配置信号</strong>。比如上电时由软件写一次的模式寄存器，之后几乎不变；它的输出即使慢上好几个周期也无所谓（前提是设计上保证改配置时电路不在工作）。

2.  <strong>异步输入</strong>。比如按键、和本芯片时钟毫无关系的外部信号。它们进来之后必须先经过同步器（两级触发器）才能使用，从端口到第一级同步触发器这一段按周期检查没有意义。

3.  <strong>测试相关的路径</strong>。比如只在扫描测试模式下才通的路径，在功能模式的 SDC 里可以设为伪路径（另有一份测试模式的 SDC 去检查它们）。

![](assets/s2-04-sdc-9.svg)

``` SDC
set_false_path -from [get_cells cfg_q_reg*]
```

{% hint style="danger" %}
**常见误区**

伪路径是 SDC 中风险最高的指令：一旦某路径被设为 false path，工具对其将完全放弃优化与检查，任何真实时序失效均不会出现在报告中。每条 false path 都必须具备明确的功能不可达或异步隔离依据，并经前端设计确认。

常见错误模式：

  - `set_false_path -from [all_inputs]`：屏蔽全部输入边界路径，使输入延迟约束失效；

  - 滥用通配符（如 `set_false_path -to [get_cells *]`）：误屏蔽有效同步路径；

  - 复位信号处理不当：异步复位的撤离（deassert）需满足恢复/移除（recovery/removal）检查。工程规范是经异步置位、同步释放的复位同步器处理后，仅将端口至第一级同步器段设为伪路径。脚本 `set_false_path -from [get_ports rst_ni]` 是否安全，取决于 RTL 中 `rst_ni` 是否已接入复位同步器。

{% endhint %}

## set\_multicycle\_path：允许多走几个周期

### 为什么需要

有些计算本来就设计成<strong>隔几个周期才取一次结果</strong>。比如一个很慢的乘法器，前端设计师用一个计数器控制：数据在第 0 拍送进去，第 3 拍才去读结果，中间这 3 个周期结果没人看。

![](assets/s2-04-sdc-10.svg)

如果什么都不说，STA 会按<strong>一个周期</strong>（1.25ns）来查这条 3.2ns 的路径，报出约 $$-2$$ns 的 setup 违例，然后工具会拼命把乘法器做快——完全没必要。正确做法是告诉工具这条路径有 3 个周期：

``` SDC
set_multicycle_path 3 -setup -from [get_cells src_reg*] -to [get_cells dst_reg*]
set_multicycle_path 2 -hold  -from [get_cells src_reg*] -to [get_cells dst_reg*]
```

第一行明确将 setup 允许周期数设为 3；第二行的参数 2 则是多周期约束中最易误解的设置。

### hold 乘数：一步一步看波形

先回忆单周期时的规矩（时钟周期 $$T$$，发射沿在 0 时刻）：

  - setup 检查：数据要在<strong>下一个</strong>沿（$$T$$）之前到，即在 $$T$$ 时刻被捕获

  - hold 检查：在<strong>setup 捕获沿的前一个沿</strong>（也就是 0 时刻）上，新数据不能来得太快，不能把旧数据冲掉

关键在于第二条：<strong>hold 检查沿的位置跟随 setup 捕获沿自动平移</strong>——默认位于 setup 捕获沿的前一个沿。因此仅将 setup 推迟至 $$3T$$ 时，hold 检查会被连带拖至 $$2T$$。

![](assets/s2-04-sdc-11.svg)

  - 图 (b)：仅声明 `-setup 3` 时，hold 检查移至 $$2T$$，即要求 $$t=0$$ 发射的新数据在 $$2T + T_h$$ 之后才能到达 `dst`。然而最短路径仅约 0.3 ns，导致超过 2 ns 的虚假 hold 违例，工具将插入大量冗余延迟单元，恶化面积并破坏 setup。

  - 图 (c)：补充 `-hold 2` 后，hold 检查沿从默认关联位置（$$2T$$）回退 2 个周期，重新对齐至 0 时刻，恢复与单周期一致的同沿检查基准。

{% hint style="warning" %}
**关键点**

<strong>setup 乘数设为 $$N$$ 时，hold 乘数通常设为 $$N-1$$。</strong>hold 乘数并非指允许的保持周期数，而是将 hold 检查沿相对于默认位置回退的周期数。单周期路径默认等价于 `-setup 1 -hold 0`。

{% endhint %}

用数字验算一下（$$T = 1.25$$ns，hold 时间 0.02ns，不考虑时钟偏差，示意数字）。最短路径 0.3ns：

| 写法                     |   hold 检查位置    |             hold slack             |
| :--------------------- | :------------: | :--------------------------------: |
| 只写 `-setup 3`          | $$2T = 2.5$$ns | $$0.3 - (2.5 + 0.02) = -2.22$$ns ✗ |
| `-setup 3` + `-hold 2` |       0        |  $$0.3 - (0 + 0.02) = +0.28$$ns ✓  |

而 setup：最长路径 3.2ns，要求 $$3T - \text{setup} = 3.75 - 0.04 = 3.71$$ns，slack $$= +0.51$$ns ✓。

### \-start 和 -end

当发射时钟与捕获时钟频率不同时，需通过 `-start`（发射时钟周期）或 `-end`（捕获时钟周期）指定乘数基准。按 Synopsys 及主流实现工具规范，<strong>setup 乘数默认以捕获时钟（`-end`）为基准，hold 乘数默认以发射时钟（`-start`）为基准</strong>。在同时钟域内部路径中，两者完全等价，按 setup $$N$$、hold $$N-1$$ 配置即可。

{% hint style="danger" %}
**常见误区**

多周期路径约束必须严格对应真实硬件控制机制（如存在跨 $$N$$ 拍采样的使能信号），严禁为掩盖难以收敛的普通单周期违例而滥用 multicycle，否则芯片在实际运行中必然发生采样错误。

{% endhint %}

## set\_clock\_groups：异步时钟之间不要查

### 异步时钟域的伪最紧沿现象

设想芯片里有两个独立的时钟：`clk_a` 100MHz（周期 10ns）来自一个晶振，`clk_b` 125MHz（周期 8ns）来自另一个晶振。它们之间没有固定相位关系，这叫<strong>异步时钟</strong>（asynchronous clocks）。

如果不告诉 STA，它会假设两个时钟都从 0 时刻出发、相位固定，然后在它们的上升沿里找<strong>最近的一对</strong>来检查：

![](assets/s2-04-sdc-12.svg)

从 `clk_a` 发射到 `clk_b` 捕获时，STA 会在 30 ns 发射沿与 32 ns 捕获沿之间执行 setup 检查，仅分配 <strong>2 ns</strong> 周期预算。由于异步时钟实际相位随机漂移，任意小的沿间距均可出现，2 ns 检查既无物理意义也无法保证硬件可靠工作。

异步时钟间的信号传输必须在RTL设计上采用两级同步器或异步 FIFO 进行跨时钟域（CDC）处理，并在 SDC 中屏蔽周期性时序检查：

``` SDC
set_clock_groups -asynchronous -group [get_clocks clk_a] -group [get_clocks clk_b]
```

![](assets/s2-04-sdc-13.svg)

三个选项的区别（OpenSTA 文档的描述）：

  - `-asynchronous`：两组时钟同时存在、但相互异步。串扰（噪声）分析仍会考虑它们之间的相互影响

  - `-logically_exclusive`：两组时钟在逻辑上不会同时起作用（比如通过 MUX 二选一的两个时钟），但物理上可能同时存在于芯片上

  - `-physically_exclusive`：两组时钟根本不会同时出现在芯片上（比如同一个引脚上，测试模式用一个时钟，功能模式用另一个）；噪声分析也不再考虑它们之间的影响

`set_clock_groups` 的效果相当于在每两组时钟之间双向各写一条 `set_false_path -from [get_clocks ...] -to [get_clocks ...]`，但写法更简洁，意图也更清楚。

## set\_max\_delay 与 set\_min\_delay：直接规定路径延迟

有时我们不想按时钟周期来要求某条路径，而是直接给它一个<strong>延迟上下限</strong>：

``` SDC
set_max_delay 2.0 -from [get_ports cfg_in*] -to [get_ports cfg_out*]
set_min_delay 0.1 -from [get_ports cfg_in*] -to [get_ports cfg_out*]
```

常见用途：

  - <strong>纯组合的穿通路径</strong>：输入端口不经过任何触发器直接到输出端口，又不方便用时钟描述时，直接限定它的最大延迟

  - <strong>跨时钟域的数据总线</strong>：用 `set_clock_groups` 设成异步后，工具完全不管这些线，可能把同一组总线的各个比特布得长短差很多（异步 FIFO 里的格雷码指针就怕这个）。很多团队会对这类路径再加一个 `set_max_delay`，让它们至少不要太长。注意：例外命令有优先级——按 Intel、AMD 等工具文档的说法，false path 的优先级最高，其次是 max/min delay，再次是 multicycle。如果已经用 `set_clock_groups` 或 false path 抹掉了这些路径，再写 max delay 不会生效。商用工具里常配合 `set_max_delay -datapath_only` 等专门选项来处理，具体以所用工具文档为准

## set\_clock\_uncertainty 与 set\_clock\_latency

这两条命令描述的概念在《时钟：latency、skew、jitter、uncertainty》一章里已经讲过，这里只讲<strong>在 SDC 里怎么写、什么阶段写多少</strong>。

### uncertainty：时钟安全裕量

``` SDC
set_clock_uncertainty -setup 0.08 [get_clocks clk]
set_clock_uncertainty -hold  0.03 [get_clocks clk]
```

uncertainty 会从 setup 的可用时间里扣掉，也会加到 hold 的要求里，等于把检查变严。它里面通常包含：

![](assets/s2-04-sdc-14.svg)

  - <strong>CTS 之前</strong>：时钟树还不存在，skew 只能估一个数放进 uncertainty，所以值要大一些

  - <strong>CTS 之后</strong>：时钟改成传播模式，skew 已经由工具按真实时钟树算出来了，uncertainty 里就只剩 jitter 和余量，值应该<strong>调小</strong>。如果忘了调，就等于把 skew 算了两遍，白白增加修时序的难度

### latency：时钟树还没建时先估一个

``` SDC
set_clock_latency 0.30 [get_clocks clk]          ;# 网络延迟（片内时钟树），示意
set_clock_latency -source 0.10 [get_clocks clk]  ;# 源延迟（芯片外到时钟定义点）
```

  - <strong>源延迟</strong>（source latency）：从真正的时钟源（比如板上晶振、PLL）到 SDC 里时钟定义点的延迟

  - <strong>网络延迟</strong>（network latency）：从时钟定义点经过时钟树到达各个触发器的延迟

在理想时钟模式下，网络延迟用 `set_clock_latency` 的值；切到传播时钟（`set_propagated_clock`）以后，网络延迟就改用真实时钟树算出来的值，SDC 里的估计值不再起作用，而源延迟仍然保留。

为什么 CTS 前要估网络延迟？对寄存器到寄存器的路径，发射和捕获两边加的是同一个数，抵消了，影响不大。但对<strong>输入输出路径</strong>影响很大：真实芯片里，内部触发器的时钟要经过时钟树才到，比端口晚了一截。下面 OpenROAD 的案例里，它对真实时钟和虚拟时钟设了<strong>同样</strong>的 latency，就是为了让 IO 路径在 CTS 前后看起来一致。

## 一份完整的小设计 SDC

假设一个小模块 `mini_core`：主时钟 `clk_i` 1.25ns；内部有一个二分频时钟给慢速外设；有一个和主时钟异步的 `jtag_tck`（周期 50ns）；复位 `rst_ni` 进来后先经过复位同步器；有一条受使能控制的 3 周期乘法路径。逐行注释如下：

``` SDC
# ---------- 0. 变量：数字集中放，方便改 ----------
set period    1.25             ;# 主时钟周期 ns（800MHz）
set io_pct    0.16             ;# IO 外部预算占周期的比例 => 0.2ns

# ---------- 1. 时钟 ----------
create_clock -name clk  -period $period [get_ports clk_i]
create_clock -name vclk -period $period            ;# 虚拟时钟，给 IO 用
create_generated_clock -name clk_div2 -source [get_ports clk_i] \
    -divide_by 2 [get_pins u_clkdiv/div_q_reg/Q]   ;# 二分频
create_clock -name tck -period 50 [get_ports jtag_tck]  ;# JTAG 时钟

# ---------- 2. 时钟的非理想因素（CTS 前的值） ----------
set_clock_uncertainty -setup 0.08 [get_clocks {clk clk_div2 vclk}]
set_clock_uncertainty -hold  0.03 [get_clocks {clk clk_div2 vclk}]
set_clock_latency 0.30 [get_clocks {clk vclk}]     ;# 估计的时钟树延迟
set_clock_transition 0.05 [get_clocks clk]          ;# 理想时钟的边沿，示意

# ---------- 3. 异步时钟 ----------
set_clock_groups -asynchronous \
    -group [get_clocks {clk clk_div2 vclk}] -group [get_clocks tck]

# ---------- 4. 输入输出延迟 ----------
set data_in [delete_from_list [all_inputs] [get_ports {clk_i jtag_tck rst_ni}]]
set_input_delay  [expr $period * $io_pct] -clock vclk $data_in
set_output_delay [expr $period * $io_pct] -clock vclk [all_outputs]

# ---------- 5. 外部电气环境 ----------
set_driving_cell -lib_cell BUFX2 $data_in          ;# 单元名按库填写
set_load 0.01 [all_outputs]                         ;# 0.01pF，示意

# ---------- 6. 设计规则 ----------
set_max_transition 0.15 [current_design]
set_max_fanout     20   [current_design]

# ---------- 7. 时序例外 ----------
# 复位端口 -> 复位同步器第一级：异步，不按周期查（RTL 已确认有同步器）
set_false_path -from [get_ports rst_ni] -to [get_cells u_rst_sync/s1_reg]
# 使能控制的 3 周期乘法：setup 3，hold 一定要配 2
set_multicycle_path 3 -setup -from [get_cells u_mul/a_q_reg*] -to [get_cells u_mul/p_q_reg*]
set_multicycle_path 2 -hold  -from [get_cells u_mul/a_q_reg*] -to [get_cells u_mul/p_q_reg*]
```

几点补充：

  - 第 4 节里 `0.16 \times 1.25 = 0.2`ns，和 `tensor_slice` 的 `io_delay_ns` 一致

  - `delete_from_list` 是 OpenSTA 的写法（工作区脚本里也这么用）；商用工具里常用 `remove_from_collection`。时钟端口不应该被加上 input delay，所以要先剔除

  - `jtag_tck` 相关的 JTAG 端口应该相对 `tck` 另写 IO 约束，这里省略了

  - CTS 之后，要把第 2 节换成：`set_propagated_clock [all_clocks]`，并把 setup uncertainty 调小（比如 0.05）

编写完成后应先执行约束完整性与无约束路径检查。在 OpenSTA 中：

``` Tcl
check_setup -verbose          ;# 没有时钟的寄存器、没约束的端口、组合环等
report_clock_properties       ;# 看看每个时钟的周期、波形对不对
report_checks -unconstrained  ;# 连没约束的路径也报出来
```

`check_setup` 的检查项包括 `-no_input_delay`、`-no_output_delay`、`-no_clock`、`-unconstrained_endpoints`、`-loops`、`-generated_clocks` 等，它没有警告时返回 1，可以写进脚本做自动检查。

## 案例

{% hint style="info" %}
**案例：OpenROAD 示例设计 gcd 的 SDC**

OpenROAD-flow-scripts（ORFS）仓库里每个示例设计都带一份 `constraint.sdc`。sky130hd 工艺下的 `gcd`（最大公约数）设计，SDC 全文只有十来行，核心内容是：

``` SDC
set clk_period 1.1
set clk_io_pct 0.2
create_clock -name core_clock -period $clk_period [get_ports clk]
create_clock -name vclk_core_clock -period $clk_period
set_clock_latency 0.290 [get_clocks core_clock]
set_clock_latency 0.290 [get_clocks vclk_core_clock]
set non_clock_inputs [all_inputs -no_clocks]
set_input_delay  [expr { $clk_period * $clk_io_pct }] -clock vclk_core_clock $non_clock_inputs
set_output_delay [expr { $clk_period * $clk_io_pct }] -clock vclk_core_clock [all_outputs]
```

可以看到本章的几个要点：

  - 真实时钟 `core_clock` 挂在 `clk` 端口上，另建一个<strong>虚拟时钟</strong>给 IO 用

  - IO 延迟按周期的 20% 给（$$1.1 \times 0.2 = 0.22$$ns）

  - 两个时钟设了<strong>相同</strong>的 latency，保证 CTS 前后 IO 路径与内部寄存器之间的参考时钟基准一致

  - 用 `all_inputs -no_clocks` 剔除时钟端口

同一仓库里，gcd 在 nangate45 下周期为 0.25 ns，在 asap7 下为 310 ps（asap7 库的时间单位为 ps），约束结构基本相同；ibex 处理器（sky130hd，周期 8.0 ns）也遵循同一模板。对于模块级设计，最小完备 SDC 即由上述基础约束构成，时序例外与异步时钟组仅在设计实际存在对应结构时追加。

来源：  
<https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts>，`flow/designs/sky130hd/gcd/constraint.sdc` 等文件。

{% endhint %}

{% hint style="info" %}
**案例：Caravel 开放流片芯片的签核 SDC**

Caravel 是 Efabless 与 Google 开放 MPW 流片计划使用的 SoC 载体芯片（SkyWater 130 nm），用户设计集成于其内部用户区。其签核 SDC（`signoff/caravel/caravel.sdc`，2023 年版本）体现了完整芯片级 SDC 的规范写法：

  - 主时钟：`create_clock -name clk -period 25 [get_ports {clock}]`（40 MHz）；另两个内部时钟 `hk_serial_clk`（100 ns）和 `hk_serial_load`（1000 ns）直接定义在 housekeeping 模块引脚上

  - `set_clock_uncertainty 0.1000`，并对上述时钟启用 `set_propagated_clock`（签核阶段使用真实时钟树）

  - `set_clock_groups -logically_exclusive`，将 `clk`、`hk_serial_clk`、`hk_serial_load`（及 SPI 模式下的 `hkspi_clk`）划分为互斥时钟组（注释注明 `clock <-> hk_serial_clk/load no paths`）

  - IO 约束：`set_input_delay 4`、`set_output_delay 4`（相对 `clk`，占周期 16%）；同时给出 `set_input_transition`（1–4 ns）与 `set_load`（4–7 单位，用 `-min`/`-max` 指定范围），其中 Flash 接口转换时间来源于器件数据手册

  - 用户 IO 默认视作异步信号：当变量 `IO_SYNC` 为 0 时，对 `mprj_io` 端口批量设置 `set_false_path`；文件末尾另设 `set_false_path -from [get_ports resetb]` 与 `-from [get_ports gpio]`（对应异步 I/O 伪路径段）

  - `set_max_fanout 18 [current_design]`（注释标记为软约束 soft constraint）

  - 文末配置了 `set_timing_derate`（详见下一章片上偏差部分）

工程借鉴意义：所有约束数值均标明出处（数据手册或工作模式），不同工作模式的差异通过 Tcl 变量与条件分支管理，避免维护多份冗余 SDC。

来源：  
<https://github.com/efabless/caravel>，`signoff/caravel/caravel.sdc`。

{% endhint %}

{% hint style="info" %}
**案例：工作区的 `tensor_slice`**

工作区里能读到的事实：`.eda_staging/tensor_slice/eda.toml` 规定顶层 `tensor_slice`、时钟端口 `clk_i`、周期 1.25 ns、`io_delay_ns = 0.2`、工艺角 `tt_v0p9_25c`、流程 `dc`。综合结果 `summary.json` 显示 DC 运行 17400.9 秒后超时，未生成时序报告。

据此能写出的最小 SDC 大致是（IO 延迟的用法是<strong>推测</strong>，项目里没找到读取 `io_delay_ns` 的脚本）：

``` SDC
create_clock -name clk -period 1.25 [get_ports clk_i]
set_input_delay  0.2 -clock clk [delete_from_list [all_inputs] [get_ports clk_i]]
set_output_delay 0.2 -clock clk [all_outputs]
```

该最小约束仍缺少 uncertainty、驱动/负载模型、设计规则约束及复位例外处理。若 SDC 误将真实多周期或伪路径按单周期要求，综合工具会消耗大量算力优化不可达目标——这也是排查综合超时时首先应当核查的约束项。

{% endhint %}

{% hint style="info" %}
**案例：实测多时钟 SDC——`ethmac` 漏写时钟组的前后对比**

ORFS 内置的以太网 MAC 控制器 `asap7/ethmac` 包含三个真实物理时钟：`wb_clk_i`（Wishbone 总线时钟，周期 1000 ps）、`mtx_clk_pad_i`（发送 MII 时钟，周期 300 ps）和 `mrx_clk_pad_i`（接收 MII 时钟，周期 300 ps），以及各自对应的虚拟 IO 时钟。设计中存在大量经异步双稳态同步器或寄存器配置桥接的跨时钟域信号，合法 SDC 通过 `set_clock_groups -logically_exclusive` 声明三组时钟相互独立。

在 `examples/02_multiclock_sdc/` 中，我们先用 Yosys 综合生成门级网表，再用 OpenSTA 对比去掉该句声明前（BEFORE）与保留完整约束（AFTER）下的时序报告（单位 ps，完整日志见 `examples/results/02_multiclock_sdc/before_after.txt`）：

| 统计指标（ASAP7 RVT TT 角）                 |            BEFORE（漏写时钟组）            |           AFTER（完整 SDC）            | 变化说明              |
| :----------------------------------- | :---------------------------------: | :--------------------------------: | :---------------- |
| 跨时钟 `wb_clk_i -> mtx_clk_pad_i`      | <strong>$$-746.82$$ ps</strong>（违例） |          `No paths found`          | 虚假 100 ps 边沿差违例消除 |
| 跨时钟 `wb_clk_i -> mrx_clk_pad_i`      | <strong>$$-599.21$$ ps</strong>（违例） |          `No paths found`          | 虚假跨域检查消除          |
| 跨时钟 `mtx_clk_pad_i -> mrx_clk_pad_i` | <strong>$$-62.59$$ ps</strong>（违例）  |          `No paths found`          | 虚假同频异步检查消除        |
| 全设计 `TNS (setup)`                    |       $$-4\,738\,902.00$$ ps        |       $$-1\,074\,887.25$$ ps       | 虚假负裕量总和缩减 77.3%   |
| 全设计 `WNS (hold)`                     | <strong>$$-125.29$$ ps</strong>（违例） | <strong>$$+42.40$$ ps</strong>（通过） | 虚假跨域 hold 违例彻底消失  |
| 真实同域 `mtx_clk_pad_i` 内最差 setup       |           $$-149.35$$ ps            |           $$-149.35$$ ps           | 真实瓶颈未被掩盖          |

摘录 BEFORE 模式下 OpenSTA 报出的最差跨时钟路径（1000 ps 与 300 ps 在 2000 ps 和 2100 ps 处算出仅 100 ps 的虚假时间窗口）：

    Startpoint: ethreg1.PACKETLEN_2.DataOut[3]$_DFFE_PP0P_ (clocked by wb_clk_i)
    Endpoint:   txethmac1.txcounters1.NibCnt[0]$_DFFE_PP0P_ (clocked by mtx_clk_pad_i)
    ---------------------------------------------------------------------------
    2000.00  2000.00   clock wb_clk_i (rise edge)
     229.20  2229.20   clock network delay (ideal)
     ...               (data path 647.55 ps)
             2876.75   data arrival time
    2100.00  2100.00   clock mtx_clk_pad_i (rise edge)
      55.66  2155.66   clock network delay (ideal)
     -25.73  2129.93   library setup time
             2129.93   data required time
    ---------------------------------------------------------------------------
             -746.82   slack (VIOLATED)

在完整约束中加入 `set_clock_groups` 后，上述跨时钟路径被工具安全剪枝，OpenSTA 与后续布局布线工具得以集中算力优化 `mtx_clk_pad_i` 内部真实的 $$-149.35$$ ps 路径，同时全设计 hold 违例由 $$-125.29$$ ps 恢复为 $$+42.40$$ ps。

{% endhint %}

{% hint style="success" %}
**动手试试**

执行 `bash examples/02_multiclock_sdc/run.sh` 复现上述多时钟 SDC 对比实验，查看 `examples/results/02_multiclock_sdc/before_after.txt`：

1.  在 BEFORE 部分找出 `mtx_clk_pad_i -> wb_clk_i` 的发射沿（900 ps）与捕获沿（1000 ps）时刻，验证工具是如何基于最小公倍数搜出最紧沿差的；

2.  核对为何 AFTER 模式下 `wb_clk_i` 域内最差路径的 slack 保持 467.21 ps 完全不变，证明 `set_clock_groups` 不影响同步域内部检查。

{% endhint %}

## 常见错误

{% hint style="danger" %}
**常见误区**

<strong>1. 漏约束</strong>

  - 遗漏生成时钟：分频触发器下游寄存器均处于无时钟状态，相关路径脱离时序检查

  - 遗漏端口 input/output delay：以该端口为起点或终点的边界路径不会被报告

  - 时钟绑定对象拼写错误导致 `get_ports` 返回空集，部分工具仅报警告后继续执行

对策：每次修改 SDC 后执行 `check_setup` 与 `report_checks -unconstrained`，确保无约束路径数为 0 或逐条确认其合理性。

<strong>2. 滥用 false path</strong>

  - 通配符误匹配功能路径

  - 为消除违例而将真实违例路径设为 false path

  - 对异步时钟同时混用 `set_clock_groups` 与大量冗余 false path，降低可维护性

对策：每条例外均附带注释说明物理或架构依据，并定期统计各条例外实际匹配的路径数量。

<strong>3. 多周期漏配 hold 乘数</strong>

仅配置 `-setup N` 而遗漏 `-hold N-1` 时，hold 检查沿移至 $$(N-1)T$$，产生量级接近整数个周期的虚假 hold 违例并迫使工具插入大量冗余延迟单元。当报告出现量级接近整周期的 hold 违例时，应优先排查 multicycle 约束。

<strong>4. CTS 前后没换约束</strong>

CTS 之后忘了 `set_propagated_clock`，或者没把 uncertainty 里的 skew 预估去掉。前者让时序报告仍然用理想时钟，后者让 skew 被算两遍。

<strong>5. 单位搞错</strong>

asap7 库的时间单位是 ps，sky130、nangate45 等常见库是 ns。把 1.25 写进 ps 单位的流程里，就是要求 1.25ps 的周期。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  SDC 是综合、物理实现与 STA 共享的正式时序约束规范；过松约束造成假性通过，过紧约束导致面积功耗失控。

2.  `create_clock` 定义基准时钟（无端口绑定即为虚拟时钟）；分频、倍频时钟必须用 `create_generated_clock` 以保留相位与公共延迟链路。

3.  `set_input_delay`/`set_output_delay` 以虚拟触发器模型量化边界外时间预算；`set_driving_cell`/`set_load` 刻画边界外电气环境。

4.  设计规则约束（`max_transition`、`max_capacitance`、`max_fanout`）保障信号边沿质量与查找表精度。

5.  时序例外包括 `set_false_path`、`set_multicycle_path`（setup 设为 $$N$$ 时 hold 通常配 $$N-1$$）、`set_clock_groups` 及 `set_max_delay`/`set_min_delay`。

6.  CTS 后须启用 `set_propagated_clock` 并从 uncertainty 中剔除偏斜估算值；约束更改后必须用 `check_setup` 核验完整性。

{% endhint %}

## 练习

1.  周期 1.25ns，所有输入 `set_input_delay 0.2`，所有输出 `set_output_delay 0.2`。触发器 setup 时间 0.04ns，clk$$\to$$Q 0.08ns，setup uncertainty 0.06ns（均为示意）。分别算：(a) 输入端口到内部触发器的组合逻辑最多可用多少时间；(b) 内部触发器到输出端口；(c) 输入端口直通输出端口。如果把周期改成 1.0ns 而 IO 延迟仍是 0.2ns，(c) 变成多少？

2.  某设计主时钟 `clk` 从端口 `clk_i` 进来，周期 2ns。触发器 `u_d4/q_reg` 的输出 Q 是一个四分频时钟。写出两个时钟的 SDC，并说出生成时钟的周期和上升、下降沿时刻。

3.  一条路径设计上每 4 个周期采样一次，周期 1.25ns，最长路径延迟 4.3ns，最短路径延迟 0.25ns，setup 时间 0.04ns，hold 时间 0.02ns（不考虑时钟偏差和 uncertainty）。(a) 写出正确的约束；(b) 分别算正确约束下的 setup slack 和 hold slack；(c) 如果忘了写 hold 那一行，hold slack 是多少？

4.  `clk_a` 周期 10ns，`clk_b` 周期 8ns，两者是来自不同晶振的异步时钟。如果 SDC 里没有对它们做任何说明，STA 对 `clk_a` 发射、`clk_b` 捕获的路径会给多少 setup 时间？为什么这个结果没有意义？应该怎么写？

5.  下面这份 SDC 有几处错误？逐条指出并改正。
    
    ``` SDC
    create_clock -name clk -period 1.25 [get_ports clk_i]
    create_clock -name clk2 -period 2.5 [get_pins u_div/q_reg/Q]
    set_input_delay 0.2 -clock clk [all_inputs]
    set_false_path -from [all_inputs]
    set_multicycle_path 2 -setup -to [get_cells acc_reg*]
    ```

6.  为什么说 input/output delay 写成 0 属于乐观约束而非保守约束？项目内部脚本为何仍采用该设置？

## 练习答案与讲解

<strong>第 1 题。</strong>

  - (a) 输入路径：外部用掉 0.2 ns，捕获触发器需要 setup 0.04 ns，再扣 uncertainty 0.06 ns： $$1.25 - 0.2 - 0.04 - 0.06 = 0.95$$ ns。

  - (b) 输出路径：发射触发器 clk$$\to$$Q 用掉 0.08 ns，外面要留 0.2 ns（output delay 已含外部 setup），再扣 uncertainty： $$1.25 - 0.08 - 0.2 - 0.06 = 0.91$$ ns。

  - (c) 穿通路径：两头各 0.2 ns，再扣 uncertainty（中间没有本模块的触发器，所以没有本模块的 setup 和 clk$$\to$$Q）： $$1.25 - 0.2 - 0.2 - 0.06 = 0.79$$ ns。

  - 周期改 1.0 ns：$$1.0 - 0.4 - 0.06 = 0.54$$ ns。周期缩短了 20%，穿通路径的可用时间却缩短了约 32%（$$0.79 \to 0.54$$）。原因是 IO 延迟是固定的绝对值，频率越高，它占的比例越大。这也是高速设计坚持输入输出边界寄存化的原因。

<strong>第 2 题。</strong>

``` SDC
create_clock -name clk -period 2 [get_ports clk_i]
create_generated_clock -name clk_d4 -source [get_ports clk_i] \
    -divide_by 4 [get_pins u_d4/q_reg/Q]
```

主时钟默认波形 `{0 1}`。四分频是 2 的幂，按 OpenSTA 文档的规则：周期 $$= 2 \times 4 = 8$$ ns，上升沿与主时钟对齐在 0 ns，下降沿在半个新周期后，即 4 ns。注意 `-source` 指向主时钟的定义点（端口 `clk_i`），生成时钟定义在分频触发器的 Q 引脚上。如果错误地用 `create_clock` 定义 Q 上的时钟，工具会认为它和 `clk` 无关，两者间的路径要么被当成异步，要么用错误的相位检查。

<strong>第 3 题。</strong>

  - (a)
    
    ``` SDC
    set_multicycle_path 4 -setup -from <起点> -to <终点>
    set_multicycle_path 3 -hold  -from <起点> -to <终点>
    ```

  - (b) setup：捕获沿在 $$4T = 5.0$$ ns，要求到达时间 $$\le 5.0 - 0.04 = 4.96$$ ns。最长路径 4.3 ns，slack $$= 4.96 - 4.3 = +0.66$$ ns。hold：配了 `-hold 3`，hold 检查回到 0 时刻，要求最短路径 $$\ge 0 + 0.02$$ ns，slack $$= 0.25 - 0.02 = +0.23$$ ns。都满足。

  - (c) 不写 hold 行：hold 检查位于 setup 捕获沿前一个沿，即 $$3T = 3.75$$ ns。要求最短路径 $$\ge 3.75 + 0.02 = 3.77$$ ns，slack $$= 0.25 - 3.77 = -3.52$$ ns。这种量级接近整数个周期的异常 hold 违例，正是漏写 hold 乘数的典型特征。若放任工具自动修复，它将在该路径插入约 3.5 ns 延迟单元，若长短路径存在共享段，还将连带破坏 setup 收敛。

<strong>第 4 题。</strong> 在 STA 中，两个时钟默认均从 0 时刻起振。`clk_a` 的上升沿在 0、10、20、30、40 ns，`clk_b` 的在 0、8、16、24、32、40 ns。工具搜寻发射沿之后最近捕获沿中最小的时间间隔：10$$\to$$16 为 6 ns，20$$\to$$24 为 4 ns，30$$\to$$32 为 2 ns，40 ns 处重新重合（最小公倍数 40 ns 周期循环）。因此 setup 仅分配 <strong>2 ns</strong>。

这个结果没有意义，因为异步时钟之间的相位关系是随机的，真实间隔可以是 0 到 8 ns 之间的任何值，按 2 ns 修也保证不了什么。正确的做法：设计上用同步器或异步 FIFO，STA 上写

``` SDC
set_clock_groups -asynchronous -group [get_clocks clk_a] -group [get_clocks clk_b]
```

必要时再对跨域的数据总线限制最大延迟（注意例外的优先级，见正文）。

<strong>第 5 题。</strong>一共四处问题：

1.  第 2 行用 `create_clock` 定义分频时钟，工具会把它当作和 `clk` 无关的独立时钟。应改为 `create_generated_clock -name clk2 -source [get_ports clk_i] -divide_by 2 [get_pins u_div/q_reg/Q]`。

2.  第 3 行 `[all_inputs]` 包含了时钟端口 `clk_i`，不应该给时钟端口加 input delay。应先剔除：OpenSTA 里用 `delete_from_list`，或 `all_inputs -no_clocks`。另外这份 SDC 遗漏了全部 `set_output_delay`，导致输出路径脱离时序检查。

3.  第 4 行 `set_false_path -from [all_inputs]` 把所有输入路径都扔掉了，第 3 行白写。真正异步的输入（比如复位）应单独列出来，而且最好只针对到同步器第一级的那一段。

4.  第 5 行只写了 `-setup 2`，没有 `set_multicycle_path 1 -hold ...`，hold 检查会被推到 $$1T$$，产生约一个周期的假 hold 违例。另外 `-to [get_cells acc_reg*]` 只给了终点，所有到达 `acc_reg` 的路径都被放宽了，需要确认这些路径是否<strong>全部</strong>都是两拍才采样一次；最好同时写上 `-from`。

<strong>第 6 题。</strong>input delay 表示外部已消耗的时间，output delay 表示外部所需的余量。设为 0 等效于假设外部逻辑零延迟，使模块内部获得完整周期，约束最为宽松，故属于乐观约束；保守约束则应分配较大的外部预算（如周期的 20%–40%）。

项目脚本（如 `nvriscv_core_sta.tcl`）之所以写 0，是因为它们的目的是分析<strong>模块内部</strong>寄存器之间的路径（脚本后面会按寄存器分组找最差路径），并不关心边界。这类快速分析可以这么做；但如果这个模块要作为硬核独立签核，就必须按顶层的真实预算（例如 `eda.toml` 里的 0.2ns）写 IO 约束。

## 延伸阅读

  - OpenSTA 命令手册（本章命令语法的主要依据）：<https://github.com/The-OpenROAD-Project/OpenSTA/blob/master/doc/Commands.md>

  - OpenROAD-flow-scripts 示例设计的 SDC：<https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts/tree/master/flow/designs>

  - Caravel 签核 SDC：<https://github.com/efabless/caravel/blob/main/signoff/caravel/caravel.sdc>

  - AMD Vivado UG903《Using Constraints》中多周期路径的波形示例（FPGA 工具，但 SDC 语义相同）：<https://docs.amd.com/r/en-US/ug903-vivado-using-constraints>

  - Sridhar Gangadharan, Sanjay Churiwala,<em>Constraining Designs for Synthesis and Timing Analysis: A Practical Guide to Synopsys Design Constraints (SDC)</em>, Springer, 2013

  - J. Bhasker, Rakesh Chadha, <em>Static Timing Analysis for Nanometer Designs: A Practical Approach</em>, Springer, 2009
