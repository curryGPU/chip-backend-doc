# 布线 Routing 与设计规则

{% hint style="info" %}
**本课目标**

  - 掌握多层金属互连叠层结构、正交优选方向（H/V）、布线轨道（track）及通孔（via）的物理与电气特性。

  - 理解布线三阶段（全局布线、轨道分配、详细布线）、GCell 容量/需求/overflow 与四类基础 DRC 设计规则（宽度、间距、面积、通孔包围）。

  - 掌握天线效应的等离子体充电机制与修复方法（跳线、天线二极管）、双重图形着色冲突及布线拥塞的逐层收敛策略。

{% endhint %}

标准单元布局与时钟树综合完成后，网表各节点之间仍仅为逻辑拓扑连接。<strong>布线</strong>（routing）在满足晶圆厂全部几何与制造约束（DRC）的前提下，将网表中的所有互连关系转化为多层金属导线与层间通孔的精确物理版图。

## 多层金属互连结构与布线轨道

### BEOL 互连叠层剖面

晶圆制造工艺分为构建晶体管的<strong>前道工序</strong>（FEOL，front end of line）与构建多层金属互连的<strong>后道工序</strong>（BEOL，back end of line）。布线阶段仅操作 BEOL 金属与通孔层（图 22.1）。

![](assets/s6-01-routing-1.svg)

*图 22.1　芯片 BEOL 金属叠层剖面示意（非等比例）：下层细密高阻，上层宽厚低阻*

工艺描述中的 `1P8M` 表示 1 层多晶硅（poly）加 8 层金属（M1 $$\sim$$ M8）。金属层的物理尺寸呈显著分级特征：

  - <strong>下层金属（M1、M2）</strong>：最小线宽与最小间距极小，单位面积轨道密度最高，但方块电阻 $$R_\square$$ 大，适合单元引脚接入（pin access）与短距离局部互连；

  - <strong>中上层金属</strong>：线厚与线宽逐层倍增，电阻成倍下降但轨道总数减少，适合全局信号、时钟树主干及电源网格（PDN）。

{% hint style="warning" %}
**关键点**

下层金属（M1/M2）高密度、高电阻，服务于短距局部互联与引脚接入；上层金属低电阻、低密度，服务于长距全局信号、时钟主干与供电网络。

{% endhint %}

### 正交优选方向与多层布线网格

为防止同层连线交叉短路并提升光刻图形规整度，BEOL 相邻金属层被赋予相互正交的<strong>优选布线方向</strong>（preferred direction）：例如奇数层（M1、M3、M5）沿水平方向（H），偶数层（M2、M4、M6）沿垂直方向（V）。同层导线严格平行排布，任意平面转弯通过交叉处的层间<strong>通孔</strong>（via）完成换层。图 22.2 展示了在单一 GCell 区域内 M1（H）、M2（V）、M3（H）与 V1/V2 通孔构成的多层正交网格及各层轨道容量。

![](assets/s6-01-routing-2.svg)

*图 22.2　多层正交优选方向布线网格：M1(H)/M2(V)/M3(H) 轨道、层间通孔 V1/V2 与 GCell 容量*

优选方向并非绝对禁止反方向走线（wrong-way routing），但非优选方向短线段（jog）会切断多条正交轨道，因此仅限于局部引脚接入或微小绕让。此外，层间正交也大幅削弱了相邻两层导线之间的面积重叠，将层间耦合电容限制在交叉点处。

### 布线轨道（Routing Track）

每层金属沿其优选方向预先定义等距平行参考网格线，称为<strong>布线轨道</strong>（routing track），相邻轨道中心距称为<strong>轨道间距</strong>（pitch，图 22.3）。通常设定 $$\text{pitch} \ge w_{\min} + s_{\min}$$（甚至计入线对通孔包围的半宽余量），使位于相邻轨道的两根最小线宽导线自动满足最小间距规则，无需详细布线器逐对几何求距。

![](assets/s6-01-routing-3.svg)

*图 22.3　布线轨道网格：$$\text{pitch} \ge w_{\min} + s_{\min}$$ 保证邻轨导线自动满足间距规则*

{% hint style="info" %}
**案例：SkyWater 130nm（sky130）的金属层与轨道间距**

sky130 为 Google 与 SkyWater 开放的 130nm 工艺（用于 Efabless Caravel 项目），其 BEOL 包含局部互连层 `li1` 及五层金属 `met1` $$\sim$$ `met5`。ORFS 中 sky130hd 平台的 `make_tracks.tcl` 定义了各层轨道参数（单位 $$\mu$$m）：

``` Tcl
make_tracks li1  -x_offset 0.23 -x_pitch 0.46 -y_offset 0.17 -y_pitch 0.34
make_tracks met1 -x_offset 0.17 -x_pitch 0.34 -y_offset 0.17 -y_pitch 0.34
make_tracks met2 -x_offset 0.23 -x_pitch 0.46 -y_offset 0.23 -y_pitch 0.46
make_tracks met3 -x_offset 0.34 -x_pitch 0.68 -y_offset 0.34 -y_pitch 0.68
make_tracks met4 -x_offset 0.46 -x_pitch 0.92 -y_offset 0.46 -y_pitch 0.92
make_tracks met5 -x_offset 1.70 -x_pitch 3.40 -y_offset 1.70 -y_pitch 3.40
```

`met1` 的 pitch 为 $$0.34\ \mu\text{m}$$（规则 m1.1 最小线宽 $$0.14\ \mu\text{m}$$），对应每毫米约 $$2941$$ 条轨道；而顶层 `met5` 的 pitch 为 $$3.40\ \mu\text{m}$$（规则 m5.1 最小线宽 $$1.6\ \mu\text{m}$$），是 `met1` 的 10 倍，每毫米仅约 $$294$$ 条轨道。 来源：SkyWater SKY130 PDK 文档；ORFS `flow/platforms/sky130hd/make_tracks.tcl`。

{% endhint %}

## 布线的三阶段层次化流程

面对百万至十亿量级连线，布线引擎采用由粗到细的三阶段架构（图 22.4）：

![](assets/s6-01-routing-4.svg)

*图 22.4　布线三阶段层次化流程*

### 第一步：全局布线

全局布线将芯片版图划分为二维 GCell 网格（OpenROAD 默认 GCell 边长为 15 倍 M3 pitch）。每条 GCell 边界的可用轨道总数构成其<strong>容量</strong>（capacity，已扣除宏单元与电源网占用），全局布线器为每根线网构造最小斯坦纳树（Steiner tree）路径穿过各 GCell，并统计穿边界线网数作为<strong>需求</strong>（demand，图 22.5）。

{% hint style="warning" %}
**关键点**

$$
\text{溢出（overflow）} = \max(0,\; \text{需求} - \text{容量})
$$

 $$\text{overflow} > 0$$ 表明该边界布线需求超出物理轨道容量，存在局部布线拥塞。

{% endhint %}

![](assets/s6-01-routing-5.svg)

*图 22.5　全局布线 GCell 网格、边界容量/需求比与拥塞溢出*

全局布线输出每根线网的<strong>布线指引</strong>（route guide），包含所经 GCell 序列与金属层分配。若全局布线残留大面积 overflow，详细布线阶段几乎必然无法收敛 DRC。OpenROAD 中全局布线模块 `grt`（基于 FastRoute）典型配置如下：

``` Tcl
# 设定信号线与时钟线允许使用的金属层范围
set_routing_layers -signal met1-met5 -clock met3-met5
# 将 met1/met2 可用容量折减 30%，为详细布线预留引脚接入与通孔空间
set_global_routing_layer_adjustment met1 0.3
set_global_routing_layer_adjustment met2 0.3
# 执行全局布线并输出 route guide
global_route -guide_file route.guide -congestion_iterations 50 -verbose
```

`set_global_routing_layer_adjustment met1 0.3` 主动扣减 $$30\%$$ 估算容量，因为全局布线仅统计边界轨道数，未精确建模引脚阻挡、通孔占地与线端间距等局部损失；提前保守规划可大幅降低详细布线爆仓风险。调试阶段可附加 `-allow_congestion` 强制生成结果以定位热点。

### 第二步：轨道分配

在全局布线确定的 GCell 走廊内，<strong>轨道分配</strong>（track assignment）为长直走线段指派具体轨道编号，使互连尽量连续对齐以减少 jog 与通孔数，并隔开长并行强耦合线网。部分详细布线器将其直接内嵌执行。

### 第三步：详细布线

<strong>详细布线</strong>（detail routing）在 route guide 约束内生成满足全部 PDK/LEF 设计规则的精确金属多边形与通孔坐标，通过多轮布线—DRC 检测—拆线重布（rip-up and reroute）迭代直至违例归零（图 22.6）。OpenROAD 的 TritonRoute 调用命令为：

``` Tcl
detailed_route -output_drc route_drc.rpt -verbose 1
```

![](assets/s6-01-routing-6.svg)

*图 22.6　全局布线 GCell 指引向详细布线精确多边形图形的映射*

## 通孔（Via）与层间互连

相邻金属层通过垂直填充的金属柱<strong>通孔</strong>（via）电气连通（M1–M2 间称 V1，M2–M3 间称 V2；硅表面有源区/多晶硅至 M1 称接触孔 contact）。通孔设计需关注三项物理与可靠性规则（图 22.7）：

1.  <strong>通孔寄生电阻</strong>：先进工艺中单个通孔电阻可达数欧姆至数十欧姆（相当于数微米导线电阻），频繁换层会显著增大 RC 延迟；

2.  <strong>制造良率与冗余通孔</strong>：单通孔若发生刻蚀未穿（open）或空洞将导致整条线网失效或电迁移退化，签核前通常执行<strong>冗余通孔插入</strong>（redundant/double via），在空间允许处并联双孔以提升良率并电阻减半；

3.  <strong>通孔包围与叠孔规则</strong>：上下金属层必须沿通孔四周外延一定余量（enclosure），垂直连续跨越多层的<strong>叠孔</strong>（stacked via）虽节省平面面积，但串联电阻累加且受部分工艺最大连续叠孔层数限制。

![](assets/s6-01-routing-7.svg)

*图 22.7　通孔结构：单通孔、冗余双通孔与多层垂直叠孔*

## 设计规则（Design Rule）与 DRC

<strong>设计规则</strong>是晶圆厂基于光刻分辨率、刻蚀偏差与套刻对准容差在 PDK 中定义的版图几何约束集合。违反任何规则即产生一条 <strong>DRC 违例</strong>（design rule check violation）。

### 四类基础几何规则

1.  <strong>最小宽度（minimum width）</strong>：防止光刻与刻蚀线宽缩减导致导线断裂开路；

2.  <strong>最小间距（minimum spacing）</strong>：防止相邻图形光学桥连或介质击穿引发短路；

3.  <strong>最小面积（minimum area）</strong>：防止孤立微小金属片在显影/CMP 抛光过程中剥落或无法成像；

4.  <strong>通孔包围（via enclosure）</strong>：补偿上下层光刻掩模套刻对准偏差（overlay error），确保错位后通孔仍完全落于上下金属覆盖区内。

![](assets/s6-01-routing-8.svg)

*图 22.8　四类基础设计规则的合规与违例对照（俯视几何）*

### sky130 工艺规则数值示例

SkyWater sky130 PDK 中 `met1` 的核心规则如下（单位 $$\mu$$m）：

| 规则编号 | 规则名称         | 数值                   | 物理/制造约束说明          |
| :--- | :----------- | :------------------- | :----------------- |
| m1.1 | met1 最小宽度    | 0.140                | 光刻线宽下限，防止断线        |
| m1.2 | met1 最小间距    | 0.140                | 介质间隙下限，防止短路        |
| m1.6 | met1 最小面积    | 0.083 $$\mu$$m$$^2$$ | 孤立图形最小面积，防止剥落      |
| m1.4 | met1 包围 mcon | 0.030                | 接触孔四周最小金属外延，补偿套刻误差 |

计算对比：`met1` 轨道间距 $$\text{pitch} = 0.34\ \mu\text{m}$$，比 $$w_{\min} + s_{\min} = 0.14 + 0.14 = 0.28\ \mu\text{m}$$ 多出 $$0.06\ \mu\text{m}$$，该余量正好容纳接触孔/通孔包围凸台（$$2 \times 0.03\ \mu\text{m}$$）。此外，若一条 `met1` 图形取最小宽度 $$0.14\ \mu\text{m}$$，则由 m1.6 得其最小长度为： 

$$
L_{\min} = \frac{0.083}{0.14} \approx 0.593\ \mu\text{m}
$$

 长度仅 $$0.3\ \mu\text{m}$$ 的窄金属段会触发最小面积违例，详细布线器须将其延伸或局部加宽。

### 进阶规则与规则来源分工

实际 PDK 还包含<strong>宽线间距</strong>（wide metal spacing，大面积金属旁需更大间距抑制刻蚀负载效应与耦合）、<strong>线端间距</strong>（end-of-line，EOL，线端二维衍射退化最严重）、<strong>最小台阶/凹口</strong>（min step / notch）、<strong>同网络/异网络通孔间距</strong>以及<strong>金属密度规则</strong>（见物理验证一章）。工程上，布线工具读取精简版 <strong>LEF</strong> 技术文件进行高速几何合法化，而签核验证工具（如 Calibre/ICV/KLayout）执行晶圆厂完整版 DRC <strong>rule deck</strong> 验收。

## 天线效应（Antenna Effect）

### 等离子体充电物理机制

<strong>天线效应</strong>（又称等离子体诱导栅氧损伤，PID）发生在 BEOL 逐层制造过程中：每层金属刻蚀（plasma etching）与光刻胶剥离均处于等离子体环境中，自由电子与正离子会在裸露未接地金属导体上累积电荷（图 22.9）。

  - 在下层金属（如 M1）刻蚀阶段，上层金属（如 M2）尚未制造，某段长 M1 线可能仅连接接收端晶体管的<strong>栅极</strong>（下方为绝缘薄栅氧 $$\text{SiO}_2$$ / High-$$k$$），而尚未通过 M2 连通至驱动单元的<strong>源/漏扩散区</strong>（具备 p-n 结衬底泄放通路）；

  - 该悬浮 M1 导体的面积越大，收集的等离子体净电荷 $$Q$$ 越多，栅极电位 $$V_{\text{gate}}$$ 迅速升高，在极薄栅氧两侧建立强电场 $$E_{\text{ox}} = V_{\text{gate}} / t_{\text{ox}}$$；

  - 当 $$E_{\text{ox}}$$ 超过 Fowler-Nordheim 隧穿阈值时，电子注入栅氧形成界面陷阱甚至引发软/硬击穿，导致阈值电压漂移或器件失效。

![](assets/s6-01-routing-9.svg)

*图 22.9　天线效应剖面物理机制：M1 刻蚀阶段未连通扩散区的悬浮长金属收集等离子体电荷，在接收端薄栅氧产生高击穿电场*

### 天线比定量判据

晶圆厂以<strong>天线比</strong>（antenna ratio）评估工艺损伤风险： 

$$
\text{天线比} = \frac{\text{悬浮金属总面积（顶面或侧壁有效面积）}}{\text{所连接的栅极总面积}}
$$

 PDK 对每层金属规定单层局部天线比上限（PAR，partial area ratio）及自底向上累加天线比上限（CAR，cumulative area ratio）。OpenROAD 通过 `check_antennas` 报告全芯片 PAR 与 CAR 违例。

<strong>算例（示意）</strong>：设某层允许最大天线比 400。一条长 $$300\ \mu\text{m}$$、宽 $$0.14\ \mu\text{m}$$ 的 M1 悬浮线段仅连接面积 $$0.05\ \mu\text{m}^2$$ 的单个栅极： 

$$
\text{AR} = \frac{0.14 \times 300}{0.05} = \frac{42}{0.05} = 840 > 400 \quad\Longrightarrow\quad \text{触发天线违例}
$$

 （注：部分先进工艺规则还计入导线侧壁周长乘以金属厚度，即侧壁面积模型。）

### 工程修复手段

天线违例可通过以下两种物理结构修复（图 22.10）：

1.  <strong>金属跳线（jumper / layer hopping）</strong>：在靠近接收端栅极处断开下层金属，通过通孔跳线至更高层（如 M2/M3）走长距离后再跳回连接驱动端。制造 M1 时，与栅极相连的悬浮 M1 仅剩极短一截，PAR 远低于上限；待制造上层金属时，该线已同时与驱动端扩散区连通而获得电荷泄放路径。跳线不增加器件面积与额外结电容，为<strong>首选方案</strong>。

2.  <strong>天线二极管（antenna diode）</strong>：在违例栅极旁并联一个反偏小面积 p-n 结二极管接至衬底。芯片正常工作电压下二极管处于反偏截止状态（仅引入微小的结电容）；制造等离子体高压累积时，二极管发生可控反向雪崩/齐纳击穿或正向导通，将电荷安全泄放至衬底。OpenROAD `repair_antennas` 可自动在违例栅极旁插入二极管（亦支持仅跳线模式）。

![](assets/s6-01-routing-10.svg)

*图 22.10　天线效应的两种物理修复结构（剖面示意）*

## 多重图形曝光（Double Patterning）与着色冲突

### 光刻衍射极限与掩模拆分

光刻系统遵循瑞利衍射极限 $$R = k_1 \lambda / \text{NA}$$。采用 $$193\ \text{nm}$$ 浸没式光刻机时，单次曝光可分辨的最小金属间距极限约为 $$\text{pitch} \approx 80\ \text{nm}$$。先进工艺节点 M1/M2 pitch 缩至 $$40\ \text{nm}$$ 以下，单次曝光图形将产生光学混叠桥连。

<strong>双重图形</strong>（double patterning，如光刻—刻蚀—光刻—刻蚀 LELE 工艺）将同一金属层的密集图形分配至两张掩模版分别曝光再叠加成型，使每张掩模上的有效间距加倍。EDA 工具将此掩模分配抽象为图着色问题（<strong>着色</strong> coloring）：间距小于单次曝光最小值的任意两个多边形间连一条冲突边，必须分配不同颜色（掩模 A/B）。若三个图形两两间距均小于曝光极限，则构成<strong>奇数环冲突</strong>（odd-cycle conflict，图 22.11），无法二着色，必须通过详细布线拉大其中一对间距。更密集节点则需采用自对准双重/四重图形（SADP/SAQP）或 $$13.5\ \text{nm}$$ 极紫外（EUV）光刻。

![](assets/s6-01-routing-11.svg)

*图 22.11　双重图形着色规则（虚线表示间距小于单次曝光极限）与奇数环冲突消除*

{% hint style="info" %}
**案例：先进工艺的高密度底层金属**

<strong>ASAP7</strong>（ASU 与 Arm 联合发布的 7nm FinFET 预测性 PDK，本书 `asap7_liberty.py` 脚本亦采用其单元库）定义了 M1 $$\sim$$ M9 共九层严格正交布线金属，pitch 分级递增：M1–M3 为 $$36\ \text{nm}$$，M4–M5 为 $$48\ \text{nm}$$，M6–M7 为 $$64\ \text{nm}$$，M8–M9 为 $$80\ \text{nm}$$。$$36\ \text{nm}$$ pitch 必须依赖 EUV 或多重图形实现。

<strong>Intel 10nm</strong>（IEDM 2017）的 M0 与 M1 pitch 分别低至 $$40\ \text{nm}$$ 和 $$36\ \text{nm}$$，采用 SAQP 工艺制造，并将这两层导体材料由铜切换为钴（Co），以减小极细尺寸下的阻挡层占比、降低电阻并大幅提高抗电迁移寿命。 来源：Clark 等，<em>Microelectronics Journal</em>，2016；WikiChip Fuse（Intel IEDM 2017）。

{% endhint %}

## 布线拥塞与 DRC 违例收敛

### 拥塞的几何与时序后果

当局部线网需求超出 GCell 轨道容量时，轻度拥塞迫使布线器<strong>绕线</strong>（detour，图 22.12），直接拉长导线并增大 RC 延迟与串扰；重度拥塞则导致大量开路、短路和最小间距 DRC 违例无法消除。

![](assets/s6-01-routing-12.svg)

*图 22.12　局部拥塞引发的长距离绕线（detour）*

### 拥塞根因与分层修复策略

常见拥塞根因包括：局部标准单元利用率过高、全连接交叉开关/大 MUX 阵列、宏单元周边阻挡及单边集中引脚瓶颈、以及过密的 PDN 电源条带。工程收敛应遵循由下游低代价到上游高代价的分层迭代原则（图 22.13）：

![](assets/s6-01-routing-13.svg)

*图 22.13　拥塞与 DRC 违例的分层收敛阶梯*

实用诊断判据：若全局布线即存在大面积连续 overflow，须直接回退至布局或 floorplan 层解决；若仅存在零星局部 DRC 违例，应分析分布规律——聚集于宏单元拐角则加布线阻挡/扩通道，聚集于特定标准单元引脚则限制该类单元邻接或加大 padding，分散且数量极少则通过多轮详细布线或 ECO 局部重布收尾。

{% hint style="info" %}
**案例：Basilisk 全开源工具零 DRC 布线收敛**

ETH Zürich 的 RV64GC Linux SoC（Basilisk，IHP 130nm 工艺，Yosys + OpenROAD）包含约 1.1 MGE 逻辑，经参数调优后核心利用率达 $$55\%$$（裸片面积 $$34\ \text{mm}^2$$，典型频率 $$77\ \text{MHz}$$）。为使 TritonRoute 达成零 DRC 违例，团队组合应用了 `set_global_routing_layer_adjustment` 将底层两层金属容量下调 $$30\%$$ 与 OpenROAD 可布线性驱动布局，为引脚接入留出充足余量。 来源：P. Sauter 等，arXiv:2405.04257，2024。

{% endhint %}

{% hint style="info" %}
**案例：实测底层金属容量下调（`layer_adjustment`）对 AES 布线路径分配的影响**

在 `examples/03_aes_pnr/grt_adj_compare.tcl` 中，我们对同一份高密度布局网表（`dense_noadj` 的 `4_cts.odb`，最终利用率 83.3%、13 954 个单元）分别执行两次全局布线对照：一组将所有布线层下调比例设为 0（不对理论轨道打折）；另一组按 Nangate45 规则通过 `set_global_routing_layer_adjustment` 将 `metal2-metal3` 容量下调 $$50\%$$、`metal4-metal10` 下调 $$25\%$$。实测分层资源与拥塞统计如下（详见 `examples/results/03_aes_pnr/grt_adj_compare.txt`）：

| 全局布线配置                   |     M2 资源使用率     | M4 资源使用率 | M5 资源使用率 |  总通孔数   | 总线长 ($$\mu\text{m}$$) |
| :----------------------- | :--------------: | :------: | :------: | :-----: | :-------------------: |
| 无下调（`adj = 0.0 / 0.0`）   |      58.81%      |  24.90%  |  17.13%  | 82 688  |        264 736        |
| 分层下调（`adj = 0.5 / 0.25`） | 72.37%（Ovf 2.39） |  60.35%  |  54.81%  | 116 372 |        272 365        |

对比两组报告可见清晰的机理差异：在无下调配置下，全局布线器将近一半的线网需求直接塞入最贴近引脚的 `metal2`（需求 24 282）和 `metal3`（需求 27 163），高层 `metal5/metal6` 使用率仅 14%–17%，表面上 `Total congestion` 为 0.00，实则底层通孔与引脚周边局部轨道高度拥挤；当对 `metal2-metal3` 施加 $$50\%$$ 折减后，`metal2` 理论可用容量由 41 288 降至 20 644，全局布线器主动通过新增通孔（总通孔数由 82 688 增至 116 372）将大量长中程连线抬升至 `metal4–metal6`（`metal4` 需求由 6 722 增至 12 220，`metal6` 由 4 097 增至 11 491），从而把 `metal2` 的绝对连线需求由 20 229 压低至 10 989（下降 45.7%），代价是总线长略增 2.9%（$$264\,736 \to 272\,365\,\mu\text{m}$$）、局部暴露 7.61 的感知拥塞提示以引导后续避让。合理设置 `layer_adjustment` 的本质，正是用可预期的轻微上层跳线代价换取底层引脚区可布线性。

{% endhint %}

{% hint style="success" %}
**和后端的联系**

布线输出的精确金属版图是下一章《寄生参数与信号完整性》提取分布式 RC 网络（SPEF）的几何输入；版图中的几何与电气规则最终将由《物理验证：DRC、LVS 与形式验证》一章的签核工具依据完整 rule deck 验收。

{% endhint %}

## 动手试试

{% hint style="success" %}
**动手试试**

在 OpenROAD-flow-scripts 中运行示例设计 `gcd` 至布线阶段：

1.  检查 `logs` 目录中全局布线日志，记录各金属层容量、使用量与 overflow 数值；

2.  在 OpenROAD GUI 开启 `Heat Maps -> Routing Congestion`，定位拥塞热点；

3.  将 `CORE_UTILIZATION` 从 40 调高至 70 重新运行，对比全局 overflow 与详细布线残余 DRC 数量变化。

{% endhint %}

{% hint style="danger" %}
**常见误区**

  - <strong>误将布线工具结束视作 DRC 收敛</strong>：详细布线可能在达到最大迭代次数后保留数百个残余违例退出，必须核查 DRC 报告总数归零。

  - <strong>仅追求 DRC 归零而忽视绕线时序恶化</strong>：长距离绕线大幅增大寄生 RC，布线后必须基于真实寄生重跑 STA。

  - <strong>滥用天线二极管</strong>：二极管占用标准单元空间且增大负载电容，应优先采用高层金属跳线修复。

  - <strong>混淆 LEF 简版规则与签核 rule deck</strong>：详细布线通过 LEF 检查并不保证通过晶圆厂完整签核 DRC。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  BEOL 下层金属细密高阻、上层宽厚低阻；相邻层采用正交优选方向（H/V）配以等距轨道（$$\text{pitch} \ge w_{\min}+s_{\min}$$）和层间通孔，有效避免同层短路并降低层间耦合。

2.  布线分全局布线（GCell 容量/需求/overflow）、轨道分配与详细布线三阶段；可用 `set_global_routing_layer_adjustment` 为底层引脚接入预留容量余量。

3.  四类基础 DRC 为最小宽度、最小间距、最小面积与通孔包围；先进节点还需处理双重图形奇数环着色冲突与电迁移/冗余通孔。

4.  天线效应源于制造刻蚀期悬浮金属收集等离子体电荷击伤栅氧，按天线比（PAR/CAR）检查，优先用上层跳线修复，次选用天线二极管。

5.  大片全局 overflow 须回溯布局/floorplan/RTL 层级解决，局部零星违例在布线阶段迭代消除。

{% endhint %}

## 练习

1.  为什么相邻两层金属的优选方向要相反？如果所有层都走横向，会出什么问题？

2.  某 gcell 的一条边容量是 12 条轨道，全局布线规划了 15 根线穿过它。overflow 是多少？如果用 `set_global_routing_layer_adjustment` 把这一层的容量减掉 25%，在规划阶段这条边的容量会变成多少？为什么有人愿意主动减少容量？

3.  按 sky130 的数字：met1 最小宽度 0.14$$\mu$$m、最小面积 0.083$$\mu$$m$$^2$$。一块宽 0.17$$\mu$$m、长 0.45$$\mu$$m 的 met1 小方块是否满足最小面积？如果不满足，宽度不变的话长度至少要多少？

4.  一根 M1 线长 500$$\mu$$m，宽 0.1$$\mu$$m，只连着一个栅面积为 0.08$$\mu$$m$$^2$$ 的输入端，规则允许的最大天线比为 500（示意）。是否违例？请给出两种修复办法，并说出你优先选哪种、为什么。

5.  有四根平行线 A、B、C、D，相邻的两两之间都小于单次曝光极限，A 和 C、B 和 D 之间距离足够。能否用两种颜色着色？如果再加一个图形 E，它离 A 和 B 都很近，会怎样？

6.  详细布线后剩下 2000 个 DRC 违例，全都集中在芯片中间一块放满了 SRAM 的区域附近，全局布线报告显示这一片 overflow 很大。你会先从哪个层面修？说说理由。

## 练习答案与讲解

<strong>第 1 题。</strong> 同层导线禁止相交以免短路，单一优选方向确保同层导线相互平行、天然不交叉；相邻层正交（H/V）使平面内任意两点均可通过水平段 + 通孔 + 垂直段连通。若所有层均沿横向，不仅垂直方向连接受阻（被迫采用高代价非优选方向走线并截断大量轨道），且上下层金属将大面积平行重叠，显著增大层间耦合电容与串扰。

<strong>第 2 题。</strong> $$\text{overflow} = \max(0,\; 15 - 12) = 3$$，表示该边界超出可用轨道容量 3 根线。 容量下调 $$25\%$$ 后变为 $$12 \times (1 - 0.25) = 9$$ 条轨道，全局布线器将提前把超额线网分流至邻近空闲通道。 主动下调容量的原因：全局布线仅计入理论轨道数，未精确扣除通孔占位、标准单元引脚阻挡及 EOL 线端间距造成的有效轨道折损；预先保留余量能显著提升详细布线收敛率（如 Basilisk 将底层下调 $$30\%$$）。

<strong>第 3 题。</strong> 面积 $$= 0.17 \times 0.45 = 0.0765\ \mu\text{m}^2 < 0.083\ \mu\text{m}^2$$，不满足 m1.6 最小面积规则，构成 DRC 违例。 保持宽度 $$0.17\ \mu\text{m}$$ 不变，所需最小长度为： 

$$
L \ge \frac{0.083}{0.17} \approx 0.488\ \mu\text{m}
$$

 实际版图需向上对齐制造网格（如取 $$0.49\ \mu\text{m}$$ 或以上）。注意该图形宽度满足 m1.1（$$0.17 > 0.14$$），但 DRC 对每条几何约束独立判定。

<strong>第 4 题。</strong> 金属面积 $$= 500 \times 0.1 = 50\ \mu\text{m}^2$$，天线比 $$= 50 / 0.08 = 625 > 500$$，触发天线违例。 修复办法：(1) <strong>金属跳线</strong>：在靠近栅极处通过通孔跳转至 M2/M3 走主干线段，使 M1 刻蚀期挂接于栅极的局部 M1 线段大幅缩短（如缩至 $$20\ \mu\text{m}$$，PAR 降至 $$25$$）；(2) <strong>天线二极管</strong>：在栅极旁并联反偏二极管泄放制造电荷。 优先选择跳线，因其不占用标准单元位置且不增加接收端结电容负载（仅当上层轨道极度拥挤或额外通孔电阻影响关键时序时才选用二极管）。

<strong>第 5 题。</strong> A–B–C–D 冲突关系构成链状图，可交替二着色（A 红、B 蓝、C 红、D 蓝），合法通过。加入同时邻近 A 和 B 的图形 E 后，A、B、E 两两冲突形成奇数环（三角形），二着色必产生同色相邻冲突，必须调整版图增大 E 与 A 或 B 的间距。

<strong>第 6 题。</strong> 应回溯至<strong>布局规划（floorplan）层面</strong>修复。违例高度聚集于 SRAM 集群周边且伴随显著全局 overflow，表明该区域可用物理通道与金属层资源存在根本性缺口，单纯增加详细布线迭代无法凭空产生轨道。具体措施包括：加宽 SRAM 宏单元间通道、旋转 SRAM 朝向优化引脚出线空间、局部稀疏化上方 PDN 电源条带、在宏间窄通道设置布局阻挡避免标准单元占用通道布线区域。

## 延伸阅读

  - SkyWater SKY130 PDK 文档：<https://skywater-pdk.readthedocs.io>

  - OpenROAD 文档（grt、drt、ant 模块）：<https://openroad.readthedocs.io>

  - Andrew B. Kahng, Jens Lienig, Igor L. Markov, Jin Hu，<em>VLSI Physical Design: From Graph Partitioning to Timing Closure</em>，Springer，2011（第 5、6 章全局布线与详细布线）

  - L. T. Clark 等，<em>ASAP7: A 7-nm FinFET Predictive Process Design Kit</em>，<em>Microelectronics Journal</em>，vol. 53，2016

  - P. Sauter 等，<em>Insights from Basilisk</em>，arXiv:2405.04257
