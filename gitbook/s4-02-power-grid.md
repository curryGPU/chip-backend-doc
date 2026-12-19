# 电源网络与 IR drop

{% hint style="info" %}
**本课目标**

  - 理解片上电源分配网络（PDN）的物理层次结构及各金属层的电阻/密度分工

  - 掌握静态与动态 IR drop 的计算方法、地弹（ground bounce）机制及其对标准单元延迟与时钟偏斜的影响

  - 理解电迁移（EM）物理机理、Black 方程及金属线宽/通孔阵列约束

  - 掌握去耦电容（decap）、衬底接触单元（tap cell）与行端帽单元（endcap）的物理作用与面积折中

  - 了解多电源域架构与 UPF（IEEE 1801）中的电源开关、隔离单元与电平转换器

{% endhint %}

完成布局规划（die/core 尺寸、IO pad 与宏单元定位）后，在摆放数百万个标准单元之前，必须先行构建覆盖全芯片的<strong>电源分配网络</strong>（power delivery network，PDN，亦称 power grid 或 power mesh），将外部供电低阻、可靠地送达每一个晶体管。

## 电源网络物理架构与等效电路模型

片上 PDN 本质上是一个连接封装电源引脚与底层标准单元的三维多金属层分布式 $$RLC$$ 网络。在静态与中低频压降分析中，可将其等效为如图 19.1(a) 所示的分层电阻网络：电流从封装凸点/焊盘（`Bump/Pad`）进入，依次流经顶层低阻电源环与金属条带（$$R_{\text{stripe}}$$）、跨层通孔阵列（$$R_{\text{via}}$$）以及底层 M1 标准单元电源轨（$$R_{\text{rail}}$$），最终汇入开关单元等效电流源 $$I(t)$$ 与并联的局部去耦电容 $$C_{\text{decap}}$$，并经对称的 VSS 回流路径返回外部地端。

![](assets/s4-02-power-grid-1.svg)

*图 19.1　电源网络分层等效电阻模型与空间压降分布：(a) 从外部凸点/焊盘经顶层条带、通孔堆叠至 M1 电源轨与负载电流/去耦电容的等效回路；(b) 两馈电点之间轨道中点呈现最大空间压降 $$\Delta V_{\max} = I R_{\text{eff}}$$*

由等效电路直接决定 PDN 的四项核心物理效应：

  - <strong>静态 IR drop</strong>：平均直流电流流经分布式电阻 $$R_{\text{eff}}$$ 产生稳态压降 $$\Delta V = I_{\text{avg}} R_{\text{eff}}$$，中点离馈电通孔最远，压降最大；

  - <strong>动态 IR drop</strong>：时钟沿触发大批单元同时翻转形成瞬态大电流 $$I_{\text{peak}}(t)$$，在金属电阻与封装电感上产生远大于静态值的瞬态电压跌落；

  - <strong>电迁移（EM）</strong>：若金属条带或通孔阵列的电流密度超出工艺上限，高能电子动量传递将导致金属原子迁移、产生空洞或小丘失效；

  - <strong>局部去耦（decap）</strong>：紧邻负载单元并联 $$C_{\text{decap}}$$，在高频电流突变期间提供就近瞬态电荷缓冲，抑制局部电压骤降。

## 为什么要专门的电源网络

每一个标准单元都要接 VDD 和 VSS 才能工作。一颗芯片有几百万到几十亿个单元，它们全部的电流都要从外面送进来。

以一颗功耗 10 W、核心电压 0.8 V 的芯片为例，其总供电电流为 

$$
I = \frac{P}{V} = \frac{10\ \text{W}}{0.8\ \text{V}} = 12.5\ \text{A}
$$

 如此庞大的总电流须经由微米乃至数十纳米宽度的片上金属互连分配至全芯片数百万至数十亿个晶体管，导线承受的电流密度极高。要把这么大的电流<strong>均匀、稳定、长期可靠</strong>地送到每一个单元，就需要一张精心设计的网：

1.  <strong>压降要小</strong>：电压掉太多，单元变慢甚至逻辑出错；

2.  <strong>电流密度不能太大</strong>：否则导线会因为电迁移在几年内断掉；

3.  <strong>不能占太多布线资源</strong>：电源线占得越多，留给信号线的地方越少。

这三条互相矛盾：前两条希望电源线又粗又密，第三条希望它越少越好。电源网络设计就是在这三者之间找平衡。

## 电源网络的层次结构

芯片的金属层从下往上编号（M1、M2、……）。<strong>越往上的金属层越厚、越宽，电阻越小</strong>，适合长距离送大电流；越往下越细，适合连接单元。电源网络正是利用这一点，从上往下一层层逐级分配电流（图 19.2）。

![](assets/s4-02-power-grid-2.svg)

*图 19.2　电源网络的层次（示意，只画了三层；红色为 VDD，蓝色为 VSS，只画了 VDD 的通孔）*

从上往下看：

1.  <strong>电源 pad / 凸点（bump）</strong>：电流的入口。传统打线封装的芯片，电源 pad 在四周 IO 环里；倒装（flip-chip）封装的芯片，凸点像棋盘一样铺满整个芯片表面，电流可以从正上方直接进来。

2.  <strong>电源环</strong>（ring）：围着 core 一圈的宽金属，通常用最上面的两层（一层横、一层竖），把 pad 进来的电流先汇集起来，再分给条带。宏单元四周有时也会加一圈自己的环。

3.  <strong>电源条带</strong>（stripe / strap）：横竖交织的金属线，铺满整个 core。通常好几层：上面的层宽而稀，下面的层窄而密。相邻层方向互相垂直（因为每层金属有自己偏好的走线方向）。

4.  <strong>标准单元电源轨</strong>（rail）：上一章讲过，每一行单元的上下边沿各有一条电源轨，一般在 M1（有的工艺在 M1 和 M2 上都铺）。这是电流到达单元的末端供电互连。

5.  <strong>通孔</strong>（via）：把上下两层金属连起来。电源网络里每个交叉点都要打通孔，而且往往打一大堆（via array），因为单个通孔电阻大、能承受的电流也小。从最上层到 M1 要经过每一层的通孔，叫<strong>通孔堆叠</strong>（via stack）。

图 19.3 是从正上方俯视时看到的样子，图 19.4 是一个交叉点的剖面。

![](assets/s4-02-power-grid-3.svg)

*图 19.3　电源网络俯视示意：外面两圈是电源环，横竖条带铺满 core，最细的横线是单元行的电源轨*

![](assets/s4-02-power-grid-4.svg)

*图 19.4　通孔堆叠剖面示意：电流从最上层的条带，一层层经过通孔，到达 M1 电源轨*

{% hint style="info" %}
**案例：OpenROAD 在 sky130 上的电源网络脚本**

OpenROAD 官方流程脚本（ORFS）里，sky130hd 平台的电源网络配置文件 `platforms/sky130hd/pdn.tcl` 是真实可查的，核心几行如下（为了排版略去了宏单元部分）：

``` Tcl
set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}
define_pdn_grid -name {grid} -voltage_domains {CORE} -pins {met5}
add_pdn_stripe -grid {grid} -layer {met1} -width {0.48} -pitch {5.44} -offset {0} -followpins
add_pdn_stripe -grid {grid} -layer {met4} -width {1.600} -pitch {27.140} -offset {13.570}
add_pdn_stripe -grid {grid} -layer {met5} -width {1.600} -pitch {27.200} -offset {13.600}
add_pdn_connect -grid {grid} -layers {met1 met4}
add_pdn_connect -grid {grid} -layers {met4 met5}
```

逐行读一下：

  - 第 1 行：定义一个电压域 CORE，电源网叫 VDD，地网叫 VSS。

  - 第 3 行：在 met1 上沿着单元行铺电源轨（`-followpins`），宽 0.48 µm。间距 5.44 µm 正好是两行的高度（sky130hd 行高 2.72 µm），因为 VDD 和 VSS 轨交替出现，同一种轨每两行出现一次。

  - 第 4、5 行：met4 上铺竖直条带、met5 上铺水平条带，都是 1.6 µm 宽，间距约 27 µm。

  - 第 6、7 行：在 met1 和 met4、met4 和 met5 的交叉点打通孔。注意 met1 直接连到 met4，中间的 met2、met3 由工具自动补上通孔堆叠。

这个配置没有用电源环，而是在第 2 行用 `-pins {met5}` 把 met5 条带当作模块的电源引脚，由上一级把电接进来。这是模块级（block）电源网络的常见做法。 来源：OpenROAD-flow-scripts 仓库，`flow/platforms/sky130hd/pdn.tcl`。

{% endhint %}

## IR drop 机理、模型与时序影响

### 静态 IR drop 与地弹（Ground Bounce）

金属线有电阻 $$R$$，电流 $$I$$ 流过它，两端就会有电压差： 

$$
\Delta V = I \times R
$$

 这就是 <strong>IR drop</strong> 名字的来历：I 乘 R。电源 pad 处的电压是 0.9 V，经过一路金属线和通孔，到达某个单元时可能只剩 0.86 V，那么这个单元看到的 IR drop 就是 40 mV。

注意 <strong>VSS 一侧也一样</strong>：地线也有电阻，电流流回去时，单元的本地参考地电位会高于外部 0 V（称为地弹，ground bounce）。单元真正感受到的电压是 VDD 和 VSS 之差，两边的压降要加起来算。

### 导线电阻怎么算：方块电阻

一段金属线的电阻和它的长度成正比、和宽度成反比： 

$$
R = R_\square \times \frac{L}{W}
$$

 $$R_\square$$ 叫<strong>方块电阻</strong>（sheet resistance，单位 $$\Omega/\square$$），由金属层的材料和厚度决定，在工艺文件里查得到。长宽比 $$L/W$$ 表示该导线等效于串联的正方形电阻方块数目。

<strong>例 1</strong>：一条条带长 500 µm、宽 2 µm，方块电阻按 0.02 $$\Omega/\square$$ 计（示意数字）。 

$$
R = 0.02 \times \frac{500}{2} = 0.02 \times 250 = 5\ \Omega
$$

 如果这条条带要送 10 mA 的电流到远端，压降 $$= 10\ \text{mA} \times 5\ \Omega = 50\ \text{mV}$$。对 0.9 V 的电源，这是 5.6%。

要减小这 50 mV，办法有：条带加宽一倍（$$R$$ 减半，25 mV）；或者在中间再接一次上层电源（长度减半）；或者多铺一条并联（每条电流减半）。

### 一端供电与两端供电

更接近真实情况的例子：一条电源轨上挂了 4 个单元，每个单元耗电 1 mA，相邻两点之间的轨道电阻是 10 Ω（示意）。

![](assets/s4-02-power-grid-5.svg)

*图 19.5　同样 4 个单元，一端供电和两端供电的 IR drop 对比（示意数字）*

<strong>(a) 只从左端供电</strong>。关键是想清楚每一段电阻上流过多少电流：第 1 段要供后面全部 4 个单元，电流 4 mA；第 2 段供 3 个，3 mA；第 3 段 2 mA；第 4 段 1 mA。逐段累加压降： 

$$
\begin{aligned}
\text{单元 1：} & 4\ \text{mA} \times 10\ \Omega = 40\ \text{mV}\\
\text{单元 2：} & 40 + 3 \times 10 = 70\ \text{mV}\\
\text{单元 3：} & 70 + 2 \times 10 = 90\ \text{mV}\\
\text{单元 4：} & 90 + 1 \times 10 = 100\ \text{mV}\end{aligned}
$$

<strong>(b) 两端都接电源</strong>。由于对称，左边供单元 1、2，右边供单元 3、4，每边 2 mA： 

$$
\begin{aligned}
\text{单元 1：} & 2\ \text{mA} \times 10\ \Omega = 20\ \text{mV}\\
\text{单元 2：} & 20 + 1 \times 10 = 30\ \text{mV}\end{aligned}
$$

 单元 3、4 与 2、1 对称。最大压降从 100 mV 降到 30 mV。

{% hint style="warning" %}
**关键点**

压降大小取决于等效电流路径长度与串联电阻之和。这就是电源网络必须采用<strong>二维网格</strong>并实施<strong>多点供电</strong>的物理原因：为每个标准单元提供近端低阻馈电节点，缩短有效电阻路径。条带越密、供电点越多，IR drop 越小，代价是占用更多布线资源。

{% endhint %}

### IR drop 在芯片上的分布

把整颗芯片的压降算出来画成彩色图，就是 <strong>IR drop 分布图</strong>（IR map）。图 19.6 用一个简化模型（均匀耗电的方形网格）对比了两种供电方式。

![](assets/s4-02-irmap.svg)

*图 19.6　IR drop 分布示意（简化模型计算，数值仅为示意）：(a) 只从四周供电时，中心离电源最远，压降最大；(b) 凸点均匀分布时，各处压降都小得多，最坏点约为 (a) 的三分之一*

这也说明了一个事实：大芯片（比如 GPU）几乎都用倒装凸点供电，因为只靠四周的 pad，中心区域的压降根本压不下来。

### 静态 IR drop 与动态 IR drop

  - <strong>静态 IR drop</strong>（static）：用每个单元的<strong>平均电流</strong>来算。它反映电源网络的直流等效电阻裕量是否充足，计算开销小，适合在 floorplan 阶段早期排查。

  - <strong>动态 IR drop</strong>（dynamic）：考虑电流随时间的变化。数字电路的电流不是平稳的，而是集中在<strong>时钟沿之后</strong>的一小段时间里：成千上万个触发器同时翻转，后面的组合逻辑跟着翻转，电流瞬间冲高，然后又回落。这个瞬间的峰值电流远大于平均电流，造成的电压跌落也远大于静态值。

![](assets/s4-02-power-grid-6.svg)

*图 19.7　动态 IR drop 示意（周期 1.25 ns，示意数字）：每个时钟沿后电压猛地跌一下，最低点远低于静态分析给出的值*

工程上常为 IR drop 设定设计裕量预算，例如规定静态压降不超过 VDD 的既定百分比、动态峰值压降不超过更高上限。具体数值因工艺、项目而异，常见的经验范围是 VDD 的百分之几到 10% 左右（这是经验说法，不是标准）。

### IR drop 怎样影响时序

《延迟从哪来，时序违例怎么修》一章讲过：<strong>电压越低，晶体管越弱，门越慢</strong>。单元库是在标称电压（比如 0.9 V）下标定延迟的，如果某个单元实际只拿到 0.85 V，它就比库里写的慢。

用一个常见的近似模型（alpha-power 模型）感受一下这个影响：延迟大致正比于 $$V/(V-V_t)^{\alpha}$$。取 $$V_t = 0.35$$ V、$$\alpha = 1.3$$（都是示意参数），以 0.9 V 时的延迟为 1：

![](assets/s4-02-power-grid-7.svg)

*图 19.8　电压降低、延迟变大（alpha-power 近似模型，示意参数）*

<strong>例 2</strong>：以一个 800 MHz 目标模块（时钟周期 1.25 ns，例如 Vortex 在 `hw/syn/yosys/Makefile` 中的默认 `CLOCK_FREQ ?= 800`）为例。假设某条路径在标称电压 0.9 V 下延迟 1.20 ns，余量（slack）50 ps，看起来没问题。如果这条路径所在区域动态压降达到 50 mV（0.9 V 变 0.85 V），按上面的示意模型延迟增加约 7%： 

$$
1.20\ \text{ns} \times 1.07 \approx 1.284\ \text{ns} > 1.25\ \text{ns}
$$

 slack 从 $$+50$$ ps 变成 $$-34$$ ps，<strong>违例了</strong>。这就是为什么签核阶段必须执行考虑压降效应的静态时序分析（见《功耗、IR/EM 与可靠性签核》一章）。

IR drop 还会以更隐蔽的方式伤害时序：如果时钟树上某些缓冲器所在区域压降大，那么这一支时钟就会晚到，<strong>凭空制造出时钟偏斜</strong>（skew），可能同时引发 setup 和 hold 问题（见《时钟树综合 CTS》一章）。

### IR drop 超标了怎么修

| 办法            | 原理与代价                                     |
| :------------ | :---------------------------------------- |
| 加密 / 加宽条带     | $$R$$ 变小；占更多布线资源，可能引起拥塞                   |
| 多打通孔          | 通孔电阻常常是瓶颈；需要交叉处有足够面积                      |
| 增加电源 pad / 凸点 | 供电点更近；受封装限制                               |
| 把耗电大户分散开      | 局部电流密度下降；可能拉长连线                           |
| 在热点附近加 decap  | 专治动态 IR drop；占面积、有漏电                      |
| 错开翻转时间        | 比如时钟树上用少量 useful skew 把同时翻转的寄存器错开一点；要小心时序 |

{% hint style="info" %}
**案例：Basilisk 的细密电源条带策略**

上一章提到的 Basilisk（ETH Zürich，IHP 130 nm 开源工艺，开源工具实现）在论文里专门讨论了电源网络和布线的冲突：电源条带位于顶层金属，但它要<strong>一层层通过通孔堆叠连到 M1 的电源轨</strong>，这些通孔堆叠会穿过下面每一层金属，挡住信号线的路。

团队的做法是：<strong>把顶层每根电源条带变窄、同时增加条带的数量</strong>，用更多根窄条带补偿总的载流能力。这样每处通孔堆叠在下层金属产生的布线阻挡面积更小、分布更均匀，条带下方的布线拥塞得到缓解。他们还在电源网格的连接处附近有针对性地加了一些小的布线阻挡，引导局部布线。这些改动与其他布局布线调整一起，使 die 面积从 39 mm$$^2$$ 降到 34 mm$$^2$$。

该案例印证了电源网络设计中的三方权衡：电源网络拓扑不仅决定 IR drop，也直接影响信号布线可通性与最终芯片面积。

来源：P. Sauter 等，arXiv:2405.04257 与 arXiv:2505.10060。

{% endhint %}

## 电迁移 EM 入门

### 电迁移物理机理与 Black 方程

金属导线中的电流由高速漂移的导电电子构成。当电流密度超过阈值时，电子与金属晶格原子发生频繁动量碰撞（即电子风力，electron wind force），推动金属原子沿<strong>电子漂移方向</strong>发生净质量迁移。长期累积下：

  - 原子被推走的地方出现<strong>空洞</strong>（void），导线变细、电阻变大，最后可能<strong>断路</strong>；

  - 原子堆积的地方出现<strong>小丘</strong>（hillock），可能顶破绝缘层，和旁边的线<strong>短路</strong>。

这就是<strong>电迁移</strong>（electromigration，EM）。

![](assets/s4-02-power-grid-8.svg)

*图 19.9　电迁移示意：电子把金属原子顺流推走，上游出现空洞，下游出现小丘*

电迁移不会让芯片<strong>一出厂就坏</strong>，而是让它在<strong>用了几年之后</strong>坏。所以它是一个<strong>可靠性</strong>问题。经典的 Black 公式描述了平均失效时间（MTTF）和电流密度 $$J$$、温度 $$T$$ 的关系： 

$$
\text{MTTF} = A \cdot J^{-n} \cdot e^{E_a/(kT)}
$$

 不用记常数，只要记住两点：<strong>电流密度越大，寿命越短</strong>（$$n$$ 常取 2 左右，即电流密度翻倍、寿命约降到四分之一）；<strong>温度越高，寿命越短</strong>（指数关系，非常敏感）。

### 对设计的约束：线要够宽、孔要够多

工艺厂会在设计规则里给出每层金属、每种通孔<strong>允许的最大电流</strong>（通常按单位线宽给出，并和温度、目标寿命挂钩）。设计时要保证每段电源线上的电流不超过这个限制。

<strong>例 3</strong>：某层金属允许的最大直流电流按 1 mA/µm 线宽计（示意数字），一段电源条带要承载 12 mA，那么它至少要 12 µm 宽；如果它只有 2 µm 宽，那就要 6 根并联，或者改到允许电流更大的上层金属上。通孔也一样：假设单个通孔允许 0.1 mA（示意），12 mA 的电流就要至少 120 个通孔并联。

所以电源网络的宽度常常不是由 IR drop 决定，而是由 EM 决定的：哪怕压降已经够小了，线太细也不行。信号线也有 EM 问题（电流方向来回变，机理有所不同），时钟线翻转最频繁，是重点检查对象。

## 去耦电容 decap

### 去耦电容（Decap）的储能与瞬态响应

动态 IR drop 的根源是<strong>瞬间的大电流</strong>。远处的电源要通过长长的金属线（存在寄生电阻与封装电感 $$L$$）才能送过来，响应延迟过高。解决办法是在耗电单元<strong>旁边</strong>并联去耦电容（decoupling capacitor，decap），稳态时充电储能至 $$V_{\text{DD}}$$，当开关瞬间发生电流突增 $$\Delta I$$ 时，由其就近快速放电提供瞬态电荷。

![](assets/s4-02-power-grid-9.svg)

*图 19.10　逻辑单元局部并联去耦电容等效电路*

### 算一算要多少 decap

电容存的电荷 $$Q = C \times \Delta V$$。

<strong>例 4</strong>：某个小区域在时钟沿后的 50 ps 内平均需要额外 20 mA 的电流（示意数字），这段时间里远处的电网来不及补充，希望全部由附近的 decap 提供，而且 decap 上的电压最多只允许下降 50 mV。

需要的电荷： 

$$
Q = I \times t = 20\ \text{mA} \times 50\ \text{ps} = 1\ \text{pC}
$$

 需要的电容： 

$$
C = \frac{Q}{\Delta V} = \frac{1\ \text{pC}}{50\ \text{mV}} = 20\ \text{pF}
$$

 单个 decap 单元的电容在库里能查到（不同工艺差别很大），用 20 pF 除以单个的电容，就知道这一片区域大概要放多少个。

### decap 的代价

  - <strong>占面积</strong>：decap 单元本身没有逻辑功能，占的是标准单元行的位置。

  - <strong>漏电</strong>：在先进工艺里，用晶体管栅极做成的电容会有栅极漏电，放太多会增加静态功耗。

所以 decap 不是越多越好。常见做法是：布局完成后，用 decap 单元填在空位里（和普通的填充单元 filler 一起），在动态 IR drop 热点处重点多放。

## tap cell 与 endcap

### tap cell：防止闩锁

CMOS 工艺里，PMOS 做在 N 阱（N-well）里，NMOS 做在 P 型衬底上。N 阱必须接到 VDD、P 衬底必须接到 VSS，否则阱和衬底电位发生浮空偏置，可能触发一种叫<strong>闩锁</strong>（latch-up）的现象：寄生的 PNPN 结构导通，在 VDD 和 VSS 之间形成一条低阻通路，电流越来越大，轻则功能失常，重则烧坏芯片。

很多现代标准单元库为了省面积，单元内部<strong>不带</strong>阱和衬底的接触点。于是需要专门的 <strong>tap cell</strong>（阱接触单元，也叫 well tap），每隔一段距离放一个，把阱和衬底牢牢接到电源和地上。工艺设计规则（DRC）严格规定了任意有源区晶体管到最近阱接触点的最大允许距离。

ORFS 里 sky130hd 平台的 tapcell 脚本是：

``` Tcl
tapcell -distance 14 -tapcell_master "$::env(TAP_CELL_NAME)"
```

其中 tap 单元是 `sky130_fd_sc_hd__tapvpwrvgnd_1`，`-distance 14` 表示 tap 之间的距离为 14 µm，并按棋盘状（checkerboard）错开排列，见图 19.11。

### endcap：单元行边界终止单元

<strong>endcap</strong>（端帽单元，也叫 boundary cell）放在每一行的<strong>两端</strong>，以及宏单元四周被截断的行的端点。它的作用是：确保行末端单元的左右相邻版图环境连续一致，满足工艺在边界处的特殊规则（如阱边界、多晶硅与扩散区终止规则），保护最靠边的功能标准单元免受光刻邻近效应退化。

tap cell 和 endcap 都在<strong>放标准单元之前</strong>就放好、固定住，所以属于 floorplan 阶段的工作。

![](assets/s4-02-power-grid-10.svg)

*图 19.11　tap cell 按棋盘状交错排列，endcap 放在每一行的两端（示意）*

## 多电源域与 UPF 入门

### 为什么要多个电源域

到目前为止我们假设整颗芯片只有一个 VDD。实际的芯片（尤其是手机、物联网芯片）常常分成好几个<strong>电源域</strong>（power domain），每个域可以有不同的电压，甚至可以单独断电：

  - <strong>电源关断</strong>（power gating / power shut-off）：不用的模块整块断电，连漏电都省掉。比如手机待机时 GPU 完全断电。

  - <strong>多电压</strong>（multi-voltage）：对速度要求高的模块用高电压，要求低的用低电压，省动态功耗（功耗和电压的平方成正比）。

  - <strong>常开域</strong>（always-on）：负责唤醒、计时的那一小块电路永远不断电。

### 跨电源域接口与隔离单元

两个电源域之间的信号不能直接连，需要几种特殊单元（图 19.12）：

  - <strong>电源开关</strong>（power switch）：一大串很宽的晶体管，串在常开的电源和被关断域的虚拟电源（virtual rail）之间，控制这个域的通断。它们通常也像 tap cell 一样均匀撒在被关断的域里。

  - <strong>隔离单元</strong>（isolation cell）：被关断的域断电后，其输出信号进入高阻浮空状态（既非逻辑 0 也非逻辑 1）。如果直接送到还开着的域，会造成逻辑错误和漏电。隔离单元在断电期间把这些输出<strong>钳位</strong>到确定的 0 或 1。

  - <strong>电平转换器</strong>（level shifter）：低电压域（如 0.7 V）输出的高电平信号送至高电压域（如 0.9 V），可能不足以让对面的晶体管完全关断，导致漏电甚至逻辑错误。电平转换器负责将信号摆幅转换至接收域供电电压。

  - <strong>保持寄存器</strong>（retention register）：断电前把关键状态存到一个由常开电源供电的小锁存器里，上电后恢复。

![](assets/s4-02-power-grid-11.svg)

*图 19.12　多电源域示意：可关断域的输出经过隔离单元进入常开域；低电压域的信号经过电平转换器进入高电压域*

### UPF：把电源意图写下来

RTL 代码仅描述数字逻辑功能，不包含模块电源域归属与上下电时序意图。这些信息单独写在一个文件里，格式叫 <strong>UPF</strong>（Unified Power Format，统一功耗格式，标准号 IEEE 1801）。综合、布局布线、仿真、验证工具都读同一份 UPF，各自按它插入或检查隔离单元、电平转换器、电源开关。

一个极简的 UPF 片段长这样（示意，各工具支持的命令和选项有差别，实际要查所用工具的手册）：

``` Tcl
create_power_domain PD_TOP
create_power_domain PD_GPU -elements {u_gpu}
create_supply_net VDD
create_supply_net VDD_GPU
create_power_switch sw_gpu -domain PD_GPU \
    -input_supply_port {in VDD} -output_supply_port {out VDD_GPU} \
    -control_port {en gpu_pwr_en} -on_state {on_s in {en}}
set_isolation iso_gpu -domain PD_GPU -applies_to outputs \
    -clamp_value 0 -isolation_signal gpu_iso_en
```

意思是：`u_gpu` 这个实例属于可关断的 `PD_GPU` 域，它的电源 `VDD_GPU` 通过一个由 `gpu_pwr_en` 控制的开关接到 `VDD`；这个域所有的输出在 `gpu_iso_en` 有效时被钳位到 0。OpenROAD 也支持一部分 UPF 命令，如 `read_upf`、`create_power_domain`、`create_power_switch`、`set_isolation`。

在物理实现上，多电源域意味着：每个域要有<strong>自己的电源网格</strong>，要在 floorplan 里给每个域划好区域（OpenROAD 用 `set_domain_area`），域与域之间留出间隔，电平转换器和隔离单元要放在域的边界附近。

{% hint style="info" %}
**案例：OpenTitan Earl Grey 的两个电源域**

OpenTitan 是 lowRISC 主导的开源安全芯片项目，Earl Grey 是它的参考芯片设计。根据官方文档，Earl Grey 分成<strong>两个电源域</strong>：

  - <strong>Main 域</strong>（默认域）：包含处理器和大部分外设，在<strong>深度睡眠</strong>（deep sleep）时被关断；

  - <strong>AON 域</strong>（always-on，常开域）：深度睡眠时仍然上电，包括电源管理器（pwrmgr）的一部分、低速定时器，以及一块 4 KiB 的常开保持 SRAM。

电源管理器内部有一个状态机跑在常开的低速时钟上（通常是 kHz 量级），负责打开/关闭电源域、配合复位管理器控制复位、配合时钟管理器开关快时钟。进入低功耗模式总是由软件发起，而唤醒总是由事先设置好的硬件事件（比如引脚、定时器）触发。

从后端的角度看，这样的芯片在实现时就必须处理本章讲的所有问题：两个域各自的电源网格、Main 域的电源开关、Main 到 AON 的信号隔离等。 来源：OpenTitan 文档 <em>OpenTitan Earl Grey Chip Specification</em> 与 <em>Power Manager HWIP Technical Specification</em>（opentitan.org/book）。

{% endhint %}

{% hint style="info" %}
**案例：Caravel 给用户区提供的四路电源**

Caravel 是 Efabless 在 SkyWater 130 nm 开放工艺上做的开放流片底座（harness）芯片：它自带管理 SoC、IO 和电源，中间留出约 2.92 mm $$\times$$ 3.52 mm 的用户区供参与者放自己的设计。用户区可以使用<strong>四路电源</strong>：两路 1.8 V 数字电源 `vccd1`、`vccd2`，两路模拟电源 `vdda1`、`vdda2`（标称 3.3 V）。

这意味着参与者如果把设计分成两个数字部分，就可以分别接到 `vccd1` 和 `vccd2` 上，这就是最简单的多电源域：电压相同、但是两张独立的电源网。用 OpenLane 实现用户区时，工具会为用户区生成电源环和条带，并连接到 Caravel 顶层预留的电源上。 来源：Caravel 文档与数据手册（caravel-harness.readthedocs.io）；OpenLane 2 文档 <em>Tutorial: Implementing a Macro for Caravel</em>。

{% endhint %}

## 在 OpenROAD 里建电源网络

OpenROAD 的电源网络生成器叫 `pdn`，使用步骤和前面讲的层次一一对应。官方文档给出了一个带 pad 的 SoC 例子（该例使用 9 层金属的 PDK，层名为 `metal1`–`metal9`，不同于 sky130 的 `met1`–`met5`），这里摘录并加上注释：

``` Tcl
# 1. 把所有单元的电源引脚“逻辑上”连到 VDD/VSS 网络
add_global_connection -net VDD -pin_pattern {^VDD$} -power
add_global_connection -net VSS -pin_pattern {^VSS$} -ground
# 2. 声明电压域
set_voltage_domain -power VDD -ground VSS
# 3. 定义一个电源网格，并在 metal8/metal9 上做电源环，连到 pad
define_pdn_grid -name "Core"
add_pdn_ring -grid "Core" -layers {metal8 metal9} -widths 5.0 \
    -spacings 2.0 -core_offsets 4.5 -connect_to_pads
# 4. 单元行上的电源轨，以及各层条带
add_pdn_stripe -followpins -layer metal1 -extend_to_core_ring
add_pdn_stripe -layer metal4 -width 0.48 -pitch 56.0 -offset 2.0 -extend_to_core_ring
add_pdn_stripe -layer metal7 -width 1.40 -pitch 40.0 -offset 2.0 -extend_to_core_ring
# 5. 规定哪些层之间打通孔
add_pdn_connect -layers {metal1 metal4}
add_pdn_connect -layers {metal4 metal7}
# 6. 真正生成
pdngen
```

生成以后，可以用 `check_power_grid -net VDD` 检查电源网有没有断开的部分（比如某块区域的条带没连上），用 `analyze_power_grid -net VDD` 做 IR drop 分析，加上 `-enable_em` 还能同时检查电迁移。

{% hint style="info" %}
**案例：实测电源条带间距对静态 IR Drop 与布线的影响（`tinyRocket`）**

为了量化电源网络密度在压降控制与布线资源占用之间的权衡，我们在 `examples/04_tinyrocket_sram_pnr/` 中基于 Nangate45 的 `tinyRocket` 处理器核（含 2 个 SRAM 宏、$$V_{DD} = 1.10\,\text{V}$$），保持相同的 floorplan 与宏单元位置，分别采用三组不同 `metal4` / `metal7` 条带间距运行完整布局布线与静态 IR Drop 分析，实测结果如下（详见 `examples/results/04_tinyrocket_sram_pnr/ir_compare.txt`）：

| PDN 方案           |      M4/M7 pitch       |             VDD 最坏压降              | VDD 平均压降 |             VSS 最坏地弹              | 线长 ($$\mu\text{m}$$) | DRC |
| :--------------- | :--------------------: | :-------------------------------: | :------: | :-------------------------------: | :------------------: | :-: |
| `pdn_sparse`（稀疏） | 140/80 $$\mu\text{m}$$ | <strong>60.52 mV</strong> (5.50%) | 33.88 mV | <strong>72.55 mV</strong> (6.60%) |       497 884        |  0  |
| `base`（默认）       | 56/30 $$\mu\text{m}$$  | <strong>9.18 mV</strong> (0.83%)  | 4.00 mV  | <strong>7.78 mV</strong> (0.71%)  |       502 546        |  0  |
| `pdn_dense`（加密）  | 28/15 $$\mu\text{m}$$  | <strong>3.35 mV</strong> (0.30%)  | 0.94 mV  | <strong>2.12 mV</strong> (0.19%)  |       510 792        |  0  |

实测数据给出两点直接规律：(1) <strong>稀疏网格的双向压降失控风险</strong>：当 M4/M7 条带间距放宽至 140/80 $$\mu\text{m}$$ 时，VDD 最坏压降升至 60.52 mV（5.50% $$V_{DD}$$），同时 VSS 最坏地弹高达 72.55 mV（6.60% $$V_{DD}$$）；两者叠加使局部晶体管承受的真实压差 $$V_{DD}-V_{SS}$$ 跌至 $$1.10 - 0.0605 - 0.0725 = 0.967\,\text{V}$$（折损 12.1%），对应全设计 setup TNS 也从 $$-6.57\,\text{ns}$$ 恶化至 $$-11.47\,\text{ns}$$。(2) <strong>加密电网的布线代价</strong>：将间距从平台默认的 56/30 $$\mu\text{m}$$ 减半为 28/15 $$\mu\text{m}$$ 后，VDD 最坏压降进一步压低至 3.35 mV，但信号线因需绕行更密集的电源条带与通孔柱，详细布线总长增加了 $$8246\,\mu\text{m}$$（$$+1.64\%$$），并使次优路径的总负裕量（TNS）回升至 $$-14.51\,\text{ns}$$。工程中需在 1%–3% 静态压降预算与信号布线通道之间取折中点。

{% endhint %}

{% hint style="success" %}
**动手试试**

运行 `bash examples/04_tinyrocket_sram_pnr/run.sh` 复现三组 PDN 对比实验，阅读 `examples/results/04_tinyrocket_sram_pnr/ir_compare.txt`：

1.  核对 `pdn_sparse`、`base`、`pdn_dense` 三组各自对应的 VDD 与 VSS 最坏压降，验证 VSS 地弹在稀疏网格下甚至略高于 VDD 压降；

2.  修改 `pdn_sparse.tcl`，只加密 `metal4` 而不改 `metal7`，观察最坏压降与布线总长分别对哪一层更敏感。

{% endhint %}

{% hint style="danger" %}
**常见误区**

  - <strong>误区：IR drop 属于后期签核阶段任务，floorplan 时无需关注。</strong> 电源网络的骨架是在 floorplan 阶段定的。到签核才发现压降超标，往往要改条带、动宏单元，牵一发动全身。floorplan 阶段就应该做一次静态 IR drop 估算。

  - <strong>误区：电源线越粗越密性能越好。</strong> 电源线占的是信号线的地方。Basilisk 的案例就是反过来：把条带变细变多，才把拥塞降下来。

  - <strong>误区：只需检查 VDD 一侧压降。</strong> VSS 一侧的地弹同样会压缩单元的有效电压，要一起看。

  - <strong>误区：静态 IR drop 合格即可保证供电安全。</strong> 动态压降可能是静态的好几倍，高频、高翻转率的设计（比如 GPU 的计算阵列）尤其要做动态分析。

  - <strong>误区：电迁移仅影响电源网络。</strong> 时钟线、大驱动的信号线同样可能违反 EM 规则。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  电源网络从上到下：电源 pad/凸点 → 电源环 → 多层条带 → M1 电源轨，各层之间用通孔连接；上层厚而宽，下层细而密。

2.  IR drop $$= I \times R$$。电流走得越远压降越大，所以要做成网格、多点供电。线电阻 $$R = R_\square \times L/W$$。

3.  静态 IR drop 看平均电流，动态 IR drop 看时钟沿后的瞬间峰值电流；压降会让单元变慢，也会让时钟树产生额外偏斜。

4.  电迁移让导线在使用几年后断开或短路，限制了每根线、每个通孔的最大电流，电源线宽度常由 EM 决定。

5.  去耦电容（decap）为局部瞬态开关电流提供就近电荷缓冲，抑制动态压降，代价是面积与栅极漏电；$$C = Q/\Delta V$$。

6.  tap cell 把阱和衬底接到电源上防闩锁，endcap 保护行的两端，二者都在 floorplan 阶段放好。

7.  多电源域用 UPF 描述，需要电源开关、隔离单元、电平转换器、保持寄存器等特殊单元。

{% endhint %}

## 练习

1.  一颗芯片功耗 6 W，核心电压 0.75 V，总电流是多少？如果有 300 对电源/地凸点均匀分担，平均每个电源凸点要流过多少电流？

2.  一条电源条带长 400 µm、宽 1.6 µm，方块电阻 0.03 $$\Omega/\square$$（示意）。它的电阻是多少？如果末端负载电流 5 mA、只从一端供电，末端压降是多少？宽度加到 3.2 µm 呢？

3.  一条电源轨上依次挂了 3 个单元，分别耗电 2 mA、1 mA、1 mA，相邻节点间电阻都是 8 Ω。(a) 只从左端供电，各单元处压降是多少？(b) 如果两端都接电源（共 4 段电阻），最大压降是多少？

4.  某区域在时钟沿后 40 ps 内额外需要 30 mA 电流，希望由附近 decap 提供，且电压下降不超过 60 mV。需要多少 decap 电容？

5.  一个模块在标称 0.9 V 下关键路径延迟 1.18 ns，周期 1.25 ns。如果局部动态压降让电压掉到 0.81 V，用图 19.8 的示意模型估算，路径还能满足时序吗？

6.  一个可关断的 GPU 模块输出信号送到常开的电源管理模块。GPU 断电时如果不加隔离单元会发生什么？如果 GPU 模块的电压是 0.7 V，常开模块是 0.9 V，还需要加什么？

## 练习答案与讲解

<strong>第 1 题。</strong> $$I = P / V = 6 / 0.75 = 8$$ A。300 个电源凸点平均每个 $$8\ \text{A} / 300 \approx 26.7$$ mA。 讲解：注意题目说的是 300 <strong>对</strong>电源/地凸点，电流从 300 个 VDD 凸点流进来，再从 300 个 VSS 凸点流出去，所以每个 VDD 凸点分到的是总电流的 1/300。实际上电流分布不均匀，靠近耗电大户的凸点电流会大得多，所以凸点本身也要做 EM 检查。

<strong>第 2 题。</strong> $$L/W = 400 / 1.6 = 250$$ 个方块，$$R = 0.03 \times 250 = 7.5$$ Ω。末端压降 $$= 5\ \text{mA} \times 7.5\ \Omega = 37.5$$ mV。宽度加倍到 3.2 µm，方块数减半为 125，$$R = 3.75$$ Ω，压降 18.75 mV。 讲解：电阻和宽度成反比，因此条带宽度加倍时电阻与压降均减半。但加宽也意味着这条条带多占了一倍的布线面积。

<strong>第 3 题。</strong> (a) 一端供电：第 1 段电流 $$2+1+1 = 4$$ mA，压降 32 mV，单元 1 处 $$-32$$ mV；第 2 段电流 $$1+1 = 2$$ mA，压降 16 mV，单元 2 处 $$-48$$ mV；第 3 段 1 mA，8 mV，单元 3 处 $$-56$$ mV。 (b) 两端供电：设左端流入电流 $$I_L$$，右端流入 $$I_R$$，$$I_L + I_R = 4$$ mA。从左到右沿着电阻走一遍，总压降回到 0（两端都是 0.9 V）：第 1 段电流 $$I_L$$，第 2 段 $$I_L - 2$$，第 3 段 $$I_L - 3$$，第 4 段 $$I_L - 4$$。总压降 $$8 \times [I_L + (I_L-2) + (I_L-3) + (I_L-4)] = 0$$，得 $$4I_L = 9$$，$$I_L = 2.25$$ mA。 单元 1：$$8 \times 2.25 = 18$$ mV；单元 2：$$18 + 8 \times 0.25 = 20$$ mV；单元 3：$$20 + 8 \times (-0.75) = 14$$ mV。最大压降 20 mV（在单元 2），比一端供电的 56 mV 小得多。 讲解：负载不对称时，电流零点（双向电流分界处）不在几何中点，而是偏向功耗更大的一侧。这里第 3 段电流为负，意思是单元 3 的电其实主要从右边来。这种基于基尔霍夫定律（沿闭合回路压降代数为零）列写节点电导方程的方法，正是电源网络分析工具求解数百万节点网络的数学基础。

<strong>第 4 题。</strong> $$Q = I \times t = 30\ \text{mA} \times 40\ \text{ps} = 1.2$$ pC；$$C = Q / \Delta V = 1.2\ \text{pC} / 60\ \text{mV} = 20$$ pF。 讲解：单位换算小技巧：mA $$\times$$ ps $$=$$ $$10^{-3} \times 10^{-12}$$ C $$= 10^{-15}$$ C $$=$$ fC，所以 $$30 \times 40 = 1200$$ fC $$= 1.2$$ pC；pC / mV $$= 10^{-12}/10^{-3}$$ F $$= 10^{-9}$$ F $$=$$ nF，所以 $$1.2/60 = 0.02$$ nF $$= 20$$ pF。

<strong>第 5 题。</strong> 图中 0.81 V 对应相对延迟约 1.14，$$1.18 \times 1.14 \approx 1.345$$ ns $$> 1.25$$ ns，<strong>不能满足</strong>，slack 约 $$-95$$ ps。 讲解：原本 70 ps 的余量看起来很宽裕，但 90 mV 的压降（10% VDD）就把它吃光还倒欠。当然实际的延迟敏感度要用真实的单元库和签核工具算，这里的模型只用来建立直觉：<strong>电压掉 10%，延迟可能涨十几个百分点</strong>。所以修 IR drop 和修时序常常是同一件事。

<strong>第 6 题。</strong> GPU 断电后，它的输出线没有驱动，电压处于不确定的中间值。常开模块的输入门看到的既不是 0 也不是 1：一方面可能被误判，造成错误动作（比如误以为 GPU 发来了请求）；另一方面中间电平会让输入门的 PMOS 和 NMOS 同时部分导通，产生持续的<strong>短路电流</strong>，白白耗电。所以要加<strong>隔离单元</strong>，在断电期间把输出钳位到确定值。 如果 GPU 是 0.7 V、常开模块是 0.9 V，GPU 输出的高电平逻辑 1 仅达 0.7 V，可能不足以让 0.9 V 域输入门的 PMOS 完全关断，同样会漏电和出错，所以还需要<strong>电平转换器</strong>（低到高方向）。实际中常用把隔离和电平转换做在一起的单元。 讲解：从关断域到常开域的方向要隔离；从低电压到高电压的方向要电平转换。这两个问题都在 UPF 里统一描述，工具据此自动插入。

## 延伸阅读

  - OpenROAD 文档：Power Distribution Network Generator（`pdn`）、Tapcell（`tap`）、IR Drop Analysis（`psm`）、UPF Utilities（`upf`），<https://openroad.readthedocs.io>

  - OpenROAD-flow-scripts 的 `flow/platforms/sky130hd/pdn.tcl` 与 `tapcell.tcl`：<https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts>

  - OpenTitan Earl Grey 芯片规格与 Power Manager 文档：<https://opentitan.org/book/>

  - Caravel 文档：<https://caravel-harness.readthedocs.io>

  - IEEE Std 1801（UPF）标准

  - P. Sauter 等，<em>Insights from Basilisk</em>，arXiv:2405.04257
