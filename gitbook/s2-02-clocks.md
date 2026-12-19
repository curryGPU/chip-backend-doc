# 时钟：latency、skew、jitter、uncertainty

{% hint style="info" %}
**本课目标**

  - 区分理想时钟与传播时钟、源延迟（$$L_{\text{src}}$$）与网络延迟（$$L_{\text{net}}$$），理解 CTS 前后的模式切换；

  - 掌握时钟偏差（skew）对 setup/hold 裕量的相反作用，以及抖动（jitter）与不确定性（uncertainty）的建模方式；

  - 理解有用偏差（useful skew）、跨时钟域（CDC）同步器及集成时钟门控（ICG）的时序检查原理。

{% endhint %}

在真实集成电路中，时钟信号从锁相环（PLL）或输入端口出发，经过多层时钟树缓冲器与互连线到达数以万计的触发器。由于物理拓扑不对称、片上工艺电压温度（PVT）差异及电源噪声，时钟到达时间存在空间偏差与时间抖动。本章将这些非理想因素纳入 STA 数学模型。

## 时钟路径分解：源延迟与网络延迟

一条完整 reg2reg 时序路径的时钟分发网络可分解为以下环节：

![](assets/s2-02-clocks-1.svg)

  - <strong>源延迟</strong>（source latency，$$L_{\text{src}}$$）：从实际时钟源到达 SDC 定义点（如芯片输入引脚或 PLL 输出引脚）的传输延迟。该部分位于当前分析网表之外，必须由设计者显式指定；

  - <strong>网络延迟</strong>（network latency，$$L_{\text{net}}$$）：从时钟定义点穿过芯片内部时钟缓冲树到达目标触发器时钟端（CK）的延迟。

$$
L_{\text{total}} = L_{\text{src}} + L_{\text{net}}
$$

{% hint style="success" %}
**动手试试**

在 SDC 里，两种延迟都用 `set_clock_latency` 描述，加 `-source` 就是源延迟，不加就是网络延迟（数值为示意）：

``` SDC
create_clock -name clk -period 1.25 [get_ports clk_i]
set_clock_latency -source 0.30 [get_clocks clk]  ;# 片外到端口：工具看不到，只能告诉它
set_clock_latency 0.50 [get_clocks clk]          ;# 时钟树的估计值：CTS 之前用
```

{% endhint %}

## 理想时钟与传播时钟

### CTS 之前：理想时钟

在综合与布局阶段，时钟树综合（Clock Tree Synthesis，CTS）尚未执行，时钟输入端口直接驱动数十万个触发器，未缓冲的高扇出网络会产生严重失真的 RC 延迟。

所以这一阶段用<strong>理想时钟</strong>（ideal clock）：工具认为时钟的网络延迟就是你给的估计值（用命令 `set_clock_latency` 设置）（不给就是 0），并且所有触发器<strong>同时</strong>收到时钟。时序报告里会写：

``` 
   0.00    0.00   clock network delay (ideal)
```

### CTS 之后：传播时钟

时钟树建好后，每个触发器的时钟到底经过了哪几个缓冲器、哪几段线，都是确定的。这时要切换到<strong>传播时钟</strong>（propagated clock）：工具沿着时钟树一级一级<strong>真实计算</strong>延迟。

``` SDC
set_propagated_clock [all_clocks]   ;# CTS 之后打开
```

切换后报告里变成 `clock network delay (propagated)`，而 `set_clock_latency` 给的<strong>网络延迟估计值会被忽略</strong>（真实值已经算出来了），但<strong>源延迟仍然有效</strong>（片外那段工具还是看不见）。

![](assets/s2-02-clocks-2.svg)

{% hint style="warning" %}
**关键点**

CTS 前采用理想时钟，网络延迟用固定估计值，偏差由 uncertainty 预留；CTS 后必须切换为传播时钟（`set_propagated_clock`），使工具沿真实时钟树计算各级延迟与偏差。若 CTS 后漏开传播时钟，报告将掩盖时钟树偏差引入的时序违例。

{% endhint %}

{% hint style="info" %}
**案例：OpenROAD 的 gcd 例子，换成传播时钟以后**

OpenSTA 源码自带了 sky130 工艺的标准示例设计 `gcd`（求最大公约数），包含已插好时钟树的布线后网表与寄生参数文件 SPEF；其默认 SDC 仅设定了周期 5 ns 与输入输出延迟各 1 ns（周期的 20%），而<strong>未</strong>添加 `set_propagated_clock`。

笔者用 OpenSTA（OpenROAD 26Q2 自带的版本）实际跑了两遍：

|                         | 理想时钟（按原 SDC）  | 加上 `set_propagated_clock` |
| :---------------------- | :-----------: | :-----------------------: |
| `report_wns`            |     0.00      |         $$-0.18$$         |
| `report_tns`            |     0.00      |         $$-0.27$$         |
| 最差路径类型                  |    reg2reg    | reg2out（到 `resp_msg[15]`） |
| 最差路径 slack              |  $$+0.065$$   |        $$-0.176$$         |
| 发射端 clock network delay | 0.000 (ideal) |    0.428 (propagated)     |

为什么换成传播时钟以后，reg2out 路径反而违例了？看发射端：触发器 `_414_` 的时钟经过时钟树，晚到了 0.428 ns，数据也就晚出发了 0.428 ns；而捕获端是输出端口，`set_output_delay` 的参考时钟没有经过任何时钟树，延迟是 0。发射晚了、捕获没晚，等于凭空少了 0.428 ns。

这在真实项目里非常常见：<strong>CTS 之后，I/O 路径的约束要重新考虑</strong>——片外的器件看到的时钟同样有延迟，通常要给 I/O 约束补上相应的时钟延迟（或者使用虚拟时钟加 latency），否则 I/O 路径会被过度悲观地报违例。具体写法见《SDC 时序约束》一章。

<em>来源</em>：OpenSTA 仓库 `examples/` 目录中的 `gcd_sky130hd.v`、`gcd_sky130hd.sdc`、`gcd_sky130hd.spef`；结果为笔者实测。

{% endhint %}

## 时钟偏差 skew

### 定义与正负

对一条从 FF1（发射）到 FF2（捕获）的路径，记两个触发器的时钟延迟分别为 $$L_{launch}$$ 和 $$L_{capture}$$。本书采用下面的定义：

{% hint style="warning" %}
**关键点**

$$
\text{skew} = L_{capture} - L_{launch}
$$

 <strong>正偏差</strong>：捕获时钟比发射时钟<strong>晚</strong>到；<strong>负偏差</strong>：捕获时钟比发射时钟<strong>早</strong>到。

{% endhint %}

{% hint style="danger" %}
**常见误区**

skew 的正负号在不同教材和 EDA 工具中约定并不统一。例如 OpenSTA 的 `report_clock_skew` 按发射时钟延迟减去捕获时钟延迟（再计入 uncertainty）计算，与本书定义相反。读取报告中的 skew 数值前须先核对其符号定义，或直接以 slack 作为最终判据。

{% endhint %}

![](assets/s2-02-clocks-3.svg)

### 把延迟加进公式

上一章的公式里，发射沿在 0、捕获沿在 $$T$$（setup）或 0（hold）。现在两者都要加上各自的时钟延迟：

{% hint style="warning" %}
**关键点**

$$
\begin{aligned}
\text{slack}_{setup} &= \underbrace{(T + L_{capture} - T_{su})}_{\text{要求时间}} - \underbrace{(L_{launch} + T_{cq} + T_{comb,max})}_{\text{到达时间}}\\[4pt]
\text{slack}_{hold} &= \underbrace{(L_{launch} + T_{cq} + T_{comb,min})}_{\text{到达时间}} - \underbrace{(L_{capture} + T_h)}_{\text{要求时间}}
\end{aligned}
$$

{% endhint %}

把 $$\text{skew}=L_{capture}-L_{launch}$$ 代进去，可以整理成： 

$$
\text{slack}_{setup} = (\text{理想时钟时的 setup slack}) + \text{skew}
\qquad
\text{slack}_{hold} = (\text{理想时钟时的 hold slack}) - \text{skew}
$$

<strong>正偏差改善 setup、恶化 hold；负偏差改善 hold、恶化 setup</strong>——同一时钟偏差对两类约束的作用方向完全相反。

物理机制上，正 skew（$$L_{capture} > L_{launch}$$）使捕获沿相对于发射沿向后推迟 $$\text{skew}$$：一方面延长了单周期内数据到达的可用窗口（$$RT_{setup}$$ 增加 $$\text{skew}$$），另一方面却把 FF2 保持旧数据所需的窗口结束时刻后移 $$\text{skew}$$（$$RT_{hold}$$ 增加 $$\text{skew}$$），从而压窄了同一沿新旧数据的间隔。

### 算例 1：同一条路径，三种偏差

周期 $$T=1.25$$ ns，$$T_{cq}=0.10$$，$$T_{comb,max}=1.10$$，$$T_{su}=0.05$$；同一对触发器之间还有一条短分支 $$T_{comb,min}=0.02$$，$$T_h=0.03$$。发射时钟延迟 $$L_{launch}=0.40$$ ns（都是示意数字）。

| $$L_{capture}$$ |   skew    | setup 要求 | setup 到达 |    setup slack     | hold 要求 | hold 到达 |     hold slack     |
| :-------------: | :-------: | :------: | :------: | :----------------: | :-----: | :-----: | :----------------: |
|      0.30       | $$-0.10$$ |   1.50   |   1.60   | $$\mathbf{-0.10}$$ |  0.33   |  0.52   |     $$+0.19$$      |
|      0.40       |   $$0$$   |   1.60   |   1.60   |      $$0.00$$      |  0.43   |  0.52   |     $$+0.09$$      |
|      0.50       | $$+0.10$$ |   1.70   |   1.60   |     $$+0.10$$      |  0.53   |  0.52   | $$\mathbf{-0.01}$$ |

其中 setup 要求 $$=1.25+L_{capture}-0.05$$，setup 到达 $$=0.40+0.10+1.10=1.60$$；hold 要求 $$=L_{capture}+0.03$$，hold 到达 $$=0.40+0.10+0.02=0.52$$。

看表格：skew 从 $$-0.10$$ 变到 $$+0.10$$，setup slack 从 $$-0.10$$ 升到 $$+0.10$$，hold slack 从 $$+0.19$$ 降到 $$-0.01$$。两者<strong>一个涨一个跌，幅度完全相同</strong>。

![](assets/s2-02-clocks-4.svg)

上图描绘了该算例的约束空间：仅当 skew 落在 $$[0,\,0.09]$$ ns 区间内，setup 与 hold 才能同时满足。该可行窗口宽度由最长路径与最短路径的延迟差决定。

### 偏差从哪来

  - 时钟树的分支长短不同、缓冲器个数不同、负载不同；

  - 同样的缓冲器在芯片不同位置，因为工艺、电压、温度的局部差异，速度也不一样（这叫<strong>片上偏差</strong>，OCV，见《工艺角、片上偏差与时序修复》一章）；

  - 设计者<strong>故意</strong>做出来的偏差（有用偏差，后面讲）。

CTS 的主要目标之一就是让偏差尽量小。但偏差不可能为 0，而且小偏差需要付出功耗和面积（更多缓冲器、更粗的线）。

### 共同路径与 CRPR（简介）

FF1 和 FF2 的时钟通常由同一时钟根出发，经过一段<strong>共用</strong>的时钟树主干，至分叉点后才各自独立到达触发器。在片上偏差（OCV）分析中，工具分别对发射路径取最慢（late）与捕获路径取最快（early）延迟；但共用段在同一时钟沿下无法同时既慢又快，因此必须扣除这部分重复计入的悲观量，即<strong>时钟重汇聚悲观去除</strong>（Clock Reconvergence Pessimism Removal，CRPR，也称 CPPR），对应时序报告中的 `clock reconvergence pessimism` 行（详见《工艺角、片上偏差与时序修复》一章）。

## 抖动 jitter

### 什么是抖动

偏差是<strong>空间上</strong>的到达时间差（同一时钟沿到达不同触发器）；抖动（jitter）是<strong>时间上</strong>的周期稳定性误差（同一触发器相邻时钟沿间隔围绕标称周期 $$T$$ 的随机偏移）。

![](assets/s2-02-clocks-5.svg)

图里第二个沿晚了 0.12，第三个沿早了 0.10，导致相邻两个沿之间的有效周期缩短为 $$T-0.22$$（示意数值），直接压缩 setup 检查的可用时间窗。

几种常见的说法：

  - <strong>周期抖动</strong>（period jitter）：每个实际周期和理想周期 $$T$$ 的差；

  - <strong>周期间抖动</strong>（cycle-to-cycle jitter）：相邻两个周期之间的差；

  - 抖动的来源主要是 PLL 本身的噪声、电源噪声、串扰等。PLL 的抖动指标通常在其数据手册里给出。

### 抖动对 setup 和 hold

  - <strong>setup</strong>：发射沿和捕获沿是相邻两个沿，它们之间的距离会被抖动缩短，所以 setup 必须考虑抖动。

  - <strong>hold</strong>：检查的是同一个沿，这个沿早也好晚也好，发射和捕获一起早、一起晚，抖动基本抵消。所以很多流程给 hold 的不确定性里<strong>不含</strong>周期抖动（这是常见做法，具体以项目规范为准）。

这再次印证了 hold 检查针对同一时钟沿的特性：与周期长度及周期抖动相关的参数均不影响同一沿上的相对竞争。

## 不确定性 uncertainty

### 不确定性的构成与公式修正

<strong>时钟不确定性</strong>（clock uncertainty）用于将尚未被时序图显式建模的时钟误差（未建树前的预估偏斜、PLL 抖动及设计裕量）合并为一条全局保守余量：

``` SDC
set_clock_uncertainty -setup 0.10 [get_clocks clk]
set_clock_uncertainty -hold  0.03 [get_clocks clk]
```

它进入公式的方式是：<strong>让要求时间变得更严格</strong>。 

$$
\text{slack}_{setup} = (T + L_{capture} - T_{su} - U_{setup}) - (L_{launch} + T_{cq} + T_{comb,max})
$$

 

$$
\text{slack}_{hold} = (L_{launch} + T_{cq} + T_{comb,min}) - (L_{capture} + T_h + U_{hold})
$$

 setup 的要求时间提前 $$U_{setup}$$，hold 的要求时间推迟 $$U_{hold}$$，两侧同时收紧约束边界。

### CTS 前后代表的东西不一样

![](assets/s2-02-clocks-6.svg)

  - <strong>CTS 前</strong>（理想时钟）：时钟树还不存在，偏差算不出来，只能<strong>预估</strong>一个值放进 uncertainty。所以此时 uncertainty $$\approx$$ 预估偏差 + 抖动 + 余量。

  - <strong>CTS 后</strong>（传播时钟）：偏差已经由工具真实算出，再放进 uncertainty 就重复计算了。所以 uncertainty 要<strong>调小</strong>，$$\approx$$ 抖动 + 余量。

### 算例 2：uncertainty 怎么定

目标 800 MHz（1.25 ns）。假设 PLL 抖动 30 ps，经验上 CTS 后偏差约 50 ps，项目要求额外留 20 ps 余量（都是示意数字）：

| 阶段           | setup uncertainty     | hold uncertainty              |
| :----------- | :-------------------- | :---------------------------- |
| 综合、布局（CTS 前） | $$50+30+20 = 100$$ ps | 偏差估计 + 余量，如 $$50+20 = 70$$ ps |
| CTS 之后       | $$30+20 = 50$$ ps     | 余量，如 20 ps                    |

CTS 前 setup uncertainty 为 100 ps，占周期的 8%，目的是在综合阶段采用比签核更严格的约束目标，为后续物理实现留出时序收敛裕量。

{% hint style="success" %}
**和后端的联系**

项目的模块级 STA 脚本 `rtl/impl/asic/sta_modules.py` 提供了 `–near-slack` 参数，默认取 `0.1 * a.period`（即周期的 10%），传入 `sta_endpoints.tcl` 统计 slack 低于该阈值的<strong>临界终点</strong>（near-critical endpoints）数。尽管这些终点当前 slack 为正，但后续 CTS、布线与签核工艺角仍会消耗裕量，因此需重点监控。注意 near-slack 仅作为报告筛选阈值，不改变 slack 本身的数值计算。

{% endhint %}

{% hint style="danger" %}
**常见误区**

1.  CTS 后忘了把 uncertainty 调小：偏差被算了两遍，报告过度悲观，白白多修很多路径。

2.  以为 uncertainty 越大越安全：setup uncertainty 过大，工具会为了虚构的违例去疯狂换大单元，面积、功耗上涨；hold uncertainty 过大，会插入大量没必要的延迟单元。

3.  把 hold uncertainty 设成和 setup 一样：hold 通常不包含周期抖动，照搬 setup 的值会过度悲观。

{% endhint %}

## 有用偏差 useful skew

基于正偏差改善 setup、恶化 hold 的特性，当某条路径 setup 裕量不足而相邻级联路径裕量充裕时，可以<strong>主动引入</strong>局部时钟偏差来平衡两级时序，这一技术称为<strong>有用偏差</strong>（useful skew）。

![](assets/s2-02-clocks-7.svg)

### 算例 3

周期 $$T=1.25$$ ns。为简化表述，将 $$T_{cq}+T_{comb,max}+T_{su}$$ 合并记为路径所需时间：第一级（FF1$$\to$$FF2）需 1.35 ns，第二级（FF2$$\to$$FF3）需 1.00 ns（示意）。

<strong>不加偏差</strong>： 

$$
\text{第一级 slack} = 1.25 - 1.35 = -0.10\ \text{✗}\qquad \text{第二级 slack} = 1.25 - 1.00 = +0.25
$$

<strong>FF2 的时钟晚到 0.15</strong> ns：对第一级，FF2 是捕获端，skew $$=+0.15$$，setup 多了 0.15；对第二级，FF2 是发射端，skew $$=-0.15$$，setup 少了 0.15： 

$$
\text{第一级 slack} = -0.10 + 0.15 = +0.05\ \text{✓}\qquad \text{第二级 slack} = +0.25 - 0.15 = +0.10\ \text{✓}
$$

两级约束均满足，本质上是将第二级的正时序裕量通过局部时钟延迟调节转移至第一级。

### 代价

  - 第一级的 hold 变紧了（FF2 作为捕获端，正偏差害 hold），要重新检查；

  - 时钟树结构变复杂，不同工艺角下偏差的变化可能不一致；

  - 仅能在相邻寄存器级之间局部转移时间裕量，环路总周期约束不变；若整个反馈环路每一级均无正裕量，则有用偏差无法奏效。

现代的布局布线工具（包括 OpenROAD 的 CTS 后优化）都支持在 CTS 时自动利用有用偏差，入门阶段知道原理即可。

## 多时钟与跨时钟域 CDC

### 一颗芯片里往往有好几个时钟

处理器核跑在高频，外设总线跑在低频，USB、以太网接口有协议规定的频率，低功耗电路用一个很慢的常开时钟……<strong>由同一个时钟源分频或倍频得来</strong>的几个时钟叫<strong>同步时钟</strong>（synchronous clocks），它们之间的相位关系是确定的，STA 可以照常检查（找最紧的那对沿）。<strong>来自不同时钟源</strong>的时钟叫<strong>异步时钟</strong>（asynchronous clocks），它们之间的相位关系随时在变。

### 异步时钟之间，STA 无能为力

数据从时钟 A 的触发器跑到时钟 B 的触发器，叫<strong>跨时钟域</strong>（Clock Domain Crossing，CDC）。如果 A、B 异步，发射沿和捕获沿之间的距离可以是<strong>任意</strong>值，包括几乎为 0。那么无论数据路径多短，总有某些时刻会违反 setup 或 hold。STA 检查它没有意义，所以在 SDC 里通常把异步时钟之间的路径声明为不检查：

``` SDC
set_clock_groups -asynchronous -group {clk_core} -group {clk_usb}
```

但<strong>不检查不等于没问题</strong>。电路设计上必须保证跨域信号被正确<strong>同步</strong>，这部分由前端设计和专门的 CDC 检查工具负责。

### 亚稳态

触发器在 setup/hold 窗口内采样到正在跳变的输入信号时，内部主从锁存器的正反馈交叉耦合反相器对可能停留在亚稳平衡点附近，经过一段服从指数分布的不确定恢复时间后才倒向稳定的 0 或 1 电平，这一物理现象称为<strong>亚稳态</strong>（metastability）。

![](assets/s2-02-clocks-8.svg)

### 两级同步器

最常用的解决办法是<strong>两级触发器同步器</strong>（2-flop synchronizer）：单比特信号进入目标时钟域后，连续经过两级由目标时钟驱动的触发器再输出至后续组合逻辑。第一级即便进入亚稳态，也有整整一个目标时钟周期用于恢复至合法逻辑电平，使第二级采样到稳定值的概率极高。

![](assets/s2-02-clocks-9.svg)

衡量同步器好坏的指标是<strong>平均无故障时间</strong>（MTBF）。常用的模型是 

$$
\text{MTBF} = \frac{e^{\,t_r/\tau}}{T_0 \cdot f_{clk} \cdot f_{data}}
$$

 其中 $$t_r$$ 是留给亚稳态恢复的时间，$$\tau$$ 和 $$T_0$$ 是触发器的工艺参数，$$f_{clk}$$、$$f_{data}$$ 是采样时钟频率和数据变化频率。关键在<strong>指数</strong>：$$t_r$$ 每多一个周期，MTBF 就乘上 $$e^{T/\tau}$$。比如 $$\tau=20$$ ps、多出 1 ns，就乘上 $$e^{50}\approx 5\times10^{21}$$（示意参数）。所以对很高频率或要求极高可靠性的场合，会用三级同步器。

{% hint style="warning" %}
**关键点**

  - 两级同步器只适用于<strong>单比特</strong>信号（或格雷码这类每次只变一位的信号）。

  - 多比特数据（如 32 位总线）不可对每位独立使用两级同步器：各比特亚稳态恢复周期数互相独立，目标域可能采样到新旧混合的非法状态。多比特跨越异步域必须使用握手协议或<strong>异步 FIFO</strong>。

  - 同步器的第一、二级之间要<strong>尽量近、中间没有逻辑</strong>，给亚稳态最多的恢复时间。后端工具通常会把同步器单元识别出来并特殊处理。

{% endhint %}

![](assets/s2-02-clocks-10.svg)

异步 FIFO 的核心原则是：数据本身不经过同步器，仅将<strong>读写指针</strong>同步到对侧时钟域；指针采用<strong>格雷码</strong>（Gray code）编码，每次递增仅翻转 1 位，即使采样瞬间发生亚稳态跳变，结果也只会落在新值或相邻旧值上，不会出现多比特混合的虚假指针值。

{% hint style="info" %}
**案例：OpenTitan 的时钟管理与同步器**

OpenTitan 是 lowRISC 主导的开源安全芯片项目，其 Earl Grey 芯片的时钟管理模块（clkmgr）文档写得很清楚：

  - 有四个来自模拟模块 AST 的<strong>源时钟</strong>：`main` 100 MHz、`io` 96 MHz、`usb` 48 MHz、常开的 `aon` 200 kHz。文档明确写道：这些源时钟<strong>彼此异步</strong>（asynchronous to each other）。

  - 另有一个<strong>派生时钟</strong> `io_div4`，由 `io` 四分频产生。文档要求将其约束为由源时钟生成的派生时钟——对应 SDC 的 `create_generated_clock`（见《SDC 时序约束》一章）。派生时钟与源时钟保持同步，STA 可直接检验两者间路径。

  - clkmgr 还集成了时钟门控管理：包含软件可控门控时钟与带提示（hint）信号的门控时钟，用于在模块空闲时关断时钟以降低功耗。

OpenTitan 基础元件库中的两级同步器 `prim_flop_2sync` 由两个采用目标时钟的 `prim_flop` 串联而成。在仿真中，该模块还会插入 `prim_cdc_rand_delay` 随机提前或推迟一拍信号到达，用以暴露设计中隐含假设同步延迟为固定拍数的 CDC 缺陷——因为真实硅片中亚稳态恢复并穿过同步器的实际周期数存在随机性。

<em>来源</em>：lowRISC/opentitan 仓库 `hw/top_earlgrey/ip_autogen/clkmgr/README.md`、`hw/ip/prim_generic/rtl/prim_flop_2sync.sv`。

{% endhint %}

{% hint style="info" %}
**案例：Rocket Chip 的异步 FIFO**

Berkeley 的 Rocket Chip（Chipyard 中 Rocket、BOOM 等处理器所用的 SoC 生成框架）用 `AsyncQueue` 在不同时钟域之间传数据。看它的源码 `AsyncQueue.scala`：

  - 参数 `AsyncQueueParams` 的默认值是 `depth = 8`、`sync = 3`，即 8 项深、<strong>默认三级同步</strong>；代码里还要求 `sync >= 2`、深度是 2 的幂；

  - 读写指针用 `GrayCounter` 生成格雷码，再经过 `AsyncResetSynchronizerShiftReg` 同步到对方时钟域（信号名里能看到 `widx_gray`、`ridx_gray`）；

  - 数据存储 `mem` 本身<strong>不复位</strong>、不过同步器，正是上面讲的异步 FIFO 结构。

选择 3 级而不是 2 级，就是用一点延迟换更高的 MTBF。

<em>来源</em>：chipsalliance/rocket-chip 仓库 `src/main/scala/util/AsyncQueue.scala`。

{% endhint %}

## 时钟门控检查简介

### 为什么要门控时钟

时钟网络每周期均发生翻转，是芯片动态功耗的主要来源。在模块处于空闲状态时关断其时钟以降低动态功耗的技术称为<strong>时钟门控</strong>（clock gating）。

最基础的组合门控结构为与门 `GCLK = CLK & EN`。若使能信号 EN 在 CLK 高电平期间发生跳变，GCLK 输出端将被截断并产生窄脉冲毛刺（glitch），导致下游触发器误采样。

![](assets/s2-02-clocks-11.svg)

所以 STA 要做<strong>时钟门控检查</strong>（clock gating check）：对于与门型的门控，EN 必须在 CLK 上升沿<strong>之前</strong>稳定（门控 setup），并且要等 CLK 下降沿<strong>之后</strong>才能变（门控 hold），也就是 EN 只能在 CLK 为低的时候变化。工具会自动识别门控结构并做这项检查；OpenSTA 中可以用 `report_check_types -clock_gating_setup -clock_gating_hold` 查看。

### 集成门控单元 ICG

实际电路采用标准单元库提供的<strong>集成时钟门控单元</strong>（Integrated Clock Gating cell，ICG），其内部由低电平透明的 D 锁存器与与门构成。锁存器在 CLK 高电平期间锁存 EN 值，从电路结构上杜绝 EN 在 CLK 为高时传播至与门输入端，从而将门控毛刺约束转化为锁存器输入端的标准 setup/hold 检查。

![](assets/s2-02-clocks-12.svg)

{% hint style="success" %}
**和后端的联系**

项目的 `rtl/impl/asic/check_clock_gate.md` 记录了一个与时钟门控有关的 STA 流程回归测试。文档列出的失效模式之一是：在按模块建时序模型的流程里，如果时钟门控单元被当成一个时序边界单元，<strong>门控之后的时钟就丢了</strong>，下游 `tensor_dot_core` 的操作数 setup 路径会<strong>悄无声息地变成 `INF`</strong>（无约束）。测试的做法是：先在临时副本里去掉相关规则，确认 `a_i`、`b_i`、`d_i` 的 setup 路径全是 `INF`；再用原始工具重跑，确认这些路径都变成有限值。

这个例子提醒我们：报告里<strong>没有违例</strong>不代表时序好，也可能是<strong>时钟没传到</strong>，路径根本没被检查。OpenSTA 的 `check_setup` 命令可以帮你找出没有时钟的寄存器和无约束的终点。

{% endhint %}

## 含非理想时钟参数的完整 STA 公式

综合源延迟、网络延迟与不确定性，同源时钟 reg2reg 路径的完整 setup 与 hold 计算式为：

{% hint style="warning" %}
**关键点**

$$
\begin{aligned}
\text{slack}_{setup} &= \big(T + L_{src} + L_{net,capture} - U_{setup} - T_{su}\big)\\
 &\quad - \big(L_{src} + L_{net,launch} + T_{cq} + T_{comb,max}\big)\\[3pt]
\text{slack}_{hold} &= \big(L_{src} + L_{net,launch} + T_{cq} + T_{comb,min}\big)\\
 &\quad - \big(L_{src} + L_{net,capture} + U_{hold} + T_h\big)
\end{aligned}
$$

{% endhint %}

同一个时钟的源延迟 $$L_{src}$$ 在两边都出现，对 reg2reg 路径相互抵消；但对 I/O 路径不抵消（前面 gcd 的案例）。CTS 前，$$L_{net}$$ 都等于估计值，相减为 0，偏差由 $$U$$ 代替；CTS 后，$$L_{net}$$ 由工具真实算出。

### 算例 4：完整计算

$$T=1.25$$，$$L_{src}=0.30$$，$$L_{net,launch}=0.55$$，$$L_{net,capture}=0.48$$，$$U_{setup}=0.05$$，$$U_{hold}=0.02$$，$$T_{cq}=0.10$$，$$T_{comb,max}=0.95$$，$$T_{comb,min}=0.03$$，$$T_{su}=0.05$$，$$T_h=0.02$$（单位 ns，示意）。

setup： 

$$
\begin{aligned}
RT &= 1.25 + 0.30 + 0.48 - 0.05 - 0.05 = 1.93\\
AT &= 0.30 + 0.55 + 0.10 + 0.95 = 1.90\\
\text{slack} &= 1.93 - 1.90 = +0.03\ \text{✓}
\end{aligned}
$$

 hold： 

$$
\begin{aligned}
AT &= 0.30 + 0.55 + 0.10 + 0.03 = 0.98\\
RT &= 0.30 + 0.48 + 0.02 + 0.02 = 0.82\\
\text{slack} &= 0.98 - 0.82 = +0.16\ \text{✓}
\end{aligned}
$$

 这里 skew $$=0.48-0.55=-0.07$$（负偏差）：它让 setup 少了 0.07（如果没有它，setup slack 是 $$+0.10$$），让 hold 多了 0.07。下一章读报告时，你会看到这些数字一行一行地出现。

{% hint style="info" %}
**本章小结**

1.  总时钟延迟 $$= L_{\text{src}} + L_{\text{net}}$$；CTS 前采用理想时钟与估算 $$L_{\text{net}}$$，CTS 后须启用 `set_propagated_clock` 计算真实时钟树延迟。

2.  $$\text{skew} = L_{\text{capture}} - L_{\text{launch}}$$ 对 setup 与 hold 产生等幅反向影响：正 skew 放宽 setup、收紧 hold。

3.  jitter 表征时钟沿时间随机抖动，主要恶化 setup；uncertainty 在 CTS 前含估算 skew+jitter+margin，CTS 后应剔除 skew 估算以避免重复计入。

4.  有用偏差通过局部延迟调节向邻级转移裕量；异步时钟域需经 `set_clock_groups` 隔离并由同步器或格雷码异步 FIFO 保证可靠性。

5.  时钟门控采用基于锁存器的 ICG 单元消除毛刺，需核查门控后时钟是否完整传播以免路径无约束。

{% endhint %}

## 练习

1.  某路径：$$T=1.0$$，$$T_{cq}=0.08$$，$$T_{comb,max}=0.80$$，$$T_{comb,min}=0.05$$，$$T_{su}=0.04$$，$$T_h=0.03$$，$$L_{launch}=0.50$$，$$L_{capture}=0.62$$，不考虑 uncertainty（ns）。求 skew、setup slack 和 hold slack。

2.  接上题，若 CTS 工程师计划将 FF2 的时钟延迟调整为目标可调值，为使 setup 与 hold 均至少保留 0.02 ns 裕量，$$L_{capture}$$ 的允许范围是多少？

3.  综合阶段 setup uncertainty 设为 0.12 ns，CTS 之后同事没改，直接带着 0.12 和传播时钟做分析，发现几百条路径违例。你认为问题出在哪？应该怎样改？

4.  两个时钟：`clk_a` 是 PLL 输出的 500 MHz，`clk_b` 是 `clk_a` 二分频得到的 250 MHz，`clk_c` 来自另一个独立晶振的 48 MHz。哪些时钟之间的路径 STA 能正常检查？哪些需要同步器？

5.  同事把一个 16 位计数器的值从 A 时钟域传到 B 时钟域，每一位都各接了一个两级同步器。这样做有什么问题？给出两种正确的做法。

6.  判断对错并说明：只要时序报告中 setup 的 WNS 与 TNS 均为 0，且 hold 无违例，芯片时序即完全满足签核要求。

## 练习答案与讲解

### 第 1 题：带偏差的 slack

skew $$=L_{capture}-L_{launch}=0.62-0.50=+0.12$$ ns（正偏差，捕获时钟晚到）。

setup： 

$$
RT = 1.0 + 0.62 - 0.04 = 1.58,\quad AT = 0.50 + 0.08 + 0.80 = 1.38,\quad \text{slack} = +0.20
$$

 hold： 

$$
AT = 0.50 + 0.08 + 0.05 = 0.63,\quad RT = 0.62 + 0.03 = 0.65,\quad \text{slack} = -0.02\ \text{✗}
$$

验证相反作用：若无偏差（$$L_{capture}=0.50$$），setup slack 为 $$1.0-0.04-0.88=+0.08$$，hold slack 为 $$0.13-0.03=+0.10$$。引入 $$+0.12$$ 偏差后，setup 变为 $$+0.08+0.12=+0.20$$，hold 变为 $$+0.10-0.12=-0.02$$，正偏差等幅增加了 setup 裕量并恶化了 hold 裕量。

### 第 2 题：偏差窗口

setup slack $$\ge 0.02$$： 

$$
(1.0 + L_{capture} - 0.04) - 1.38 \ge 0.02 \;\Rightarrow\; L_{capture} \ge 0.44
$$

 hold slack $$\ge 0.02$$： 

$$
0.63 - (L_{capture} + 0.03) \ge 0.02 \;\Rightarrow\; L_{capture} \le 0.58
$$

 所以 $$0.44 \le L_{capture} \le 0.58$$ ns，即 skew 在 $$[-0.06,\,+0.08]$$ 之间。

窗口宽 0.14 ns，等于最长路径与最短路径之差扣除 setup、hold 要求与余量后的可用偏差区间。若长短路径差距过大导致窗口为负，则任何时钟延迟调整均无法同时满足 setup 与 hold，必须修改数据路径（如在短路径插入延迟单元）。

### 第 3 题：uncertainty 没改

问题是<strong>偏差被算了两次</strong>。综合阶段的 0.12 ns 里包含了对时钟偏差的预估；CTS 之后打开了传播时钟，工具已经把每个触发器真实的时钟延迟（也就是真实偏差）算进去了。uncertainty 还保留着那部分预估，就重复计算了。

正确做法：CTS 后把 setup uncertainty 降到只包含抖动和项目规定的余量（例如 0.05 ns 左右，具体按项目规范），hold uncertainty 也相应调整。改完以后再看违例数量，多半会大幅减少。当然，如果改完仍有违例，那就是真问题了，要正常修。

### 第 4 题：哪些时钟能查

  - `clk_a` 和 `clk_b`：`clk_b` 由 `clk_a` 分频得到，相位关系确定，是<strong>同步时钟</strong>。在 SDC 里用 `create_generated_clock` 定义 `clk_b` 后，STA 会自动找出两者之间最紧的沿进行检查（`clk_a` 周期 2 ns、`clk_b` 周期 4 ns，最紧的情况是 2 ns）。

  - `clk_c` 与另外两个：来自独立晶振，<strong>异步</strong>。相位关系随时间漂移，STA 无法给出有意义的结论，应该用 `set_clock_groups -asynchronous` 把它们分开，跨域信号必须经过同步器或异步 FIFO。

注意：`clk_c` 的 48 MHz 与 `clk_a` 的 500 MHz 频率即使接近整数比也仍属异步，判定依据是<strong>是否同源</strong>。

### 第 5 题：多比特同步

问题：16 位独立经过同步器时，每一位在目标域稳定下来的采样拍数相互独立且具有随机性。当计数器从 `0x00FF` 跳变为 `0x0100`（9 位同时翻转）时，B 域可能在某周期采样到 `0x01FF` 或 `0x0000` 等从未出现的错误中间状态。

正确做法有：

1.  <strong>格雷码</strong>：计数器在 A 域转成格雷码，每次只变一位，再逐位同步，B 域收到后转回二进制。同步时最坏也只是看到相邻的旧值或新值。这正是异步 FIFO 指针的做法（Rocket Chip 的 `GrayCounter`）。

2.  <strong>握手</strong>：A 域先将数据写入稳定保持的寄存器，再发送单比特有效指示（valid）信号；该单比特信号经同步器进入 B 域后，B 域再采样数据寄存器并回传应答（ack）。

如果数据量大、连续流动，用异步 FIFO。

### 第 6 题：判断对错

<strong>错</strong>。至少存在三类使报告表面无违例但实际隐藏失效风险的情形：

1.  <strong>路径未被约束覆盖</strong>：时钟未定义、时钟未穿透门控单元（如项目 `check_clock_gate.md` 记录情形）、输入输出未设延迟或误设 false path。此类路径 slack 为 `INF`，不会进入违例统计，需先执行 `check_setup` 排查无时钟寄存器与无约束终点。

2.  <strong>约束模型不准确</strong>：例如 CTS 后遗漏 `set_propagated_clock`，或 uncertainty 设定过小。

3.  <strong>跨异步时钟域</strong>：STA 不检查异步 CDC 路径，必须借助专门的 CDC 结构审查工具验证。

此外，单一工艺角通过亦不足以签核（见《工艺角、片上偏差与时序修复》一章），必须确保约束完备且覆盖所有签核工艺角。

## 延伸阅读

  - J. Bhasker, R. Chadha. <em>Static Timing Analysis for Nanometer Designs: A Practical Approach</em>. Springer, 2009. 第 7 章（时钟、偏差、不确定性）、第 8 章（多时钟、时钟门控检查）。

  - C. E. Cummings. <em>Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog</em>. SNUG Boston, 2008；以及同作者的 <em>Simulation and Synthesis Techniques for Asynchronous FIFO Design</em>. SNUG San Jose, 2002。

  - OpenTitan 时钟管理文档：  
    <https://opentitan.org/book/hw/top_earlgrey/ip_autogen/clkmgr/index.html>。

  - Rocket Chip `AsyncQueue` 源码：<https://github.com/chipsalliance/rocket-chip>。

  - OpenSTA：<https://github.com/parallaxsw/OpenSTA>。
