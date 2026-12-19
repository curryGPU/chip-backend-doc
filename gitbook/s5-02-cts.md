# 时钟树综合 CTS

{% hint style="info" %}
**本课目标**

  - 理解时钟树分级驱动与拓扑结构（H 树、平衡树、时钟网格）在偏斜、延迟、功耗与布线资源上的权衡。

  - 掌握 CTS 的四大指标（skew、insertion delay、transition、动态功耗）、时钟缓冲器/反相器、NDR 规则与 ICG 位置对时序和功耗的影响。

  - 理解 CTS 后切换传播时钟引发 hold 违例的机理、修复顺序，以及 useful skew 时序借用方法与 OpenROAD 实现命令。

{% endhint %}

布局阶段通常将时钟视作<strong>理想时钟</strong>（ideal clock）：各触发器时钟引脚到达时间相同、无插入延迟与转换时间退化。物理芯片中，时钟源需经毫米级互连驱动 $$10^4 \sim 10^6$$ 个触发器时钟引脚。<strong>时钟树综合</strong>（clock tree synthesis，CTS）负责构建满足偏斜（skew）、插入延迟（insertion delay）、转换时间（transition）与功耗约束的物理时钟分布网络。

## 时钟树的物理需求：扇出驱动与偏斜控制

### 大扇出负载与分级缓冲

假设中等规模模块含 $$50\,000$$ 个触发器，单触发器时钟引脚输入电容约 $$1\ \text{fF}$$（示意），仅引脚总电容已达 

$$
C_{\text{pins}} = 50\,000 \times 1\ \text{fF} = 50\ \text{pF}
$$

 叠加数十毫米时钟布线电容后，总负载可达上百皮法。单个驱动单元在百皮法电容负载下的 RC 转换时间（slew）和单元延迟将严重超标，并引发大短路电流与抗噪能力退化。因此必须采用<strong>分级扇出驱动树</strong>（图 21.1），逐级分担电容负载。

<strong>例 1</strong>：驱动 $$50\,000$$ 个触发器，限定单级时钟缓冲器最大扇出为 20：

  - 第 4 级（末级）：$$50\,000 \div 20 = 2500$$ 个缓冲器；

  - 第 3 级：$$2500 \div 20 = 125$$ 个；

  - 第 2 级：$$\lceil 125 \div 20 \rceil = 7$$ 个；

  - 第 1 级：1 个根缓冲器驱动该 7 个缓冲器。

树深度为 $$\lceil \log_{20} 50\,000 \rceil = 4$$ 级，共需 $$2500 + 125 + 7 + 1 = 2633$$ 个时钟缓冲器。

![](assets/s5-02-cts-1.svg)

*图 21.1　大扇出时钟的分级驱动结构（绿色方块为触发器）*

### 时钟延迟与偏斜对时序余量的影响

时钟沿从源头传至触发器时钟引脚的传播时间称为<strong>时钟延迟</strong>（clock latency，CTS 中常称<strong>插入延迟</strong> insertion delay）；任意两个触发器时钟到达时间之差称为<strong>时钟偏斜</strong>（clock skew）。

![](assets/s5-02-cts-2.svg)

*图 21.2　时钟插入延迟与偏斜定义（示意数值）：四触发器到达时间为 520、545、530、560 ps，全局偏斜 40 ps*

<strong>例 2</strong>：图 21.2 中，四个触发器的时钟延迟分别为 520、545、530、560 ps，时钟域<strong>全局偏斜</strong>（global skew）为 $$560 - 520 = 40\ \text{ps}$$。然而真正直接决定时序余量的是存在数据通路连接的触发器对之间的<strong>局部偏斜</strong>（local skew）：若 FF1 向 FF4 发送数据，捕获沿晚到 $$40\ \text{ps}$$ 会使 setup 余量增加 $$40\ \text{ps}$$，但使 hold 余量收紧 $$40\ \text{ps}$$（第 21.7 节详述）。

## 三种典型时钟拓扑结构

### H 树（H-tree）

<strong>H 树</strong>采用几何完全对称的递归拓扑：从时钟入口出发构成主干 H 形走线，四个端点再递归连接尺度减半的下一级 H 形子网（图 21.3）。在各级负载匹配前提下，中心至任意末端的几何路径长度与 RC 常数严格相等，具有天然零偏斜特性。

![](assets/s5-02-cts-3.svg)

*图 21.3　三级对称 H 树拓扑：逐级尺度减半以保证等长路径*

H 树假设触发器在平面内均匀分布。真实版图中存在触发器密度不均及 SRAM 宏单元阻挡，纯 H 树会在稀疏区域造成布线浪费、在密集区驱动不足。因此工程上常以 H 树作为<strong>顶层主干</strong>将时钟等延时送达各分区，再结合局部平衡树或时钟网格。

### 平衡树（balanced tree）

自动 CTS 工具最常依据触发器实际物理坐标构建<strong>聚类平衡树</strong>（图 21.4）：

1.  <strong>空间聚类（sink clustering）</strong>：按物理位置与电容上限将邻近触发器聚类成簇；

2.  <strong>自底向上建树</strong>：每簇由单个叶级缓冲器驱动，再对缓冲器递归聚类并插入上层驱动级直至根节点；

3.  <strong>延迟平衡</strong>：通过调整缓冲器驱动尺寸、插入蛇形绕线（detour routing）、在短路径插入延迟缓冲器（delay buffer）以及在轻负载分支挂接假负载（dummy load）均衡各末端到达时间。

![](assets/s5-02-cts-4.svg)

*图 21.4　聚类平衡树：避开 SRAM 阻挡，近分支插入延迟缓冲器、轻负载分支添加假负载以平衡各末端延迟*

### 时钟网格（clock mesh）

<strong>时钟网格</strong>在模块上方铺设正交短接的金属网，由多点并行的缓冲器阵列（通常由上层 H 树驱动）同时驱动网格节点，下方触发器通过短分支就近接入网格（图 21.5）。由于网格将所有局部节点阻性/容性短接，工艺偏差（PVT）、局部压降与负载不均引起的到达时间差异会通过网格横向电流迅速平均化，从而获得极低偏斜与极强的 OCV 鲁棒性。其代价为：大面积金属网显著增大总负载电容 $$C$$ 导致高动态功耗、挤占高层布线轨道，且多驱动闭环拓扑必须使用 SPICE 级晶体管仿真（无法直接由常规静态树形 STA 建模）。

![](assets/s5-02-cts-5.svg)

*图 21.5　树驱动时钟网格结构：上层 H 树经多点驱动器注入正交短接金属网格*

### 三种时钟拓扑对比

|         | H 树          | 平衡树（CTS 工具常用） | 时钟网格                |
| :------ | :----------- | :------------ | :------------------ |
| 偏斜      | 负载均匀时极小      | 小，靠工具算法平衡     | 最小，且抗 OCV/IR 波动能力最强 |
| 功耗      | 中            | 最低            | 最高                  |
| 布线资源占用  | 中（空白区存在冗余线长） | 最少            | 最多                  |
| 触发器分布假设 | 要求均匀对称       | 无要求           | 无要求                 |
| 时序建模方法  | 常规 STA       | 常规 STA        | 需电路级（SPICE）仿真       |
| 典型场景    | 全局上层主干       | 绝大多数 ASIC 模块  | 高频 CPU 核            |

高性能处理器常采用<strong>混合拓扑</strong>：顶层以 H 树或匹配树均匀送达各域，底层结合局部网格或平衡树。

{% hint style="info" %}
**案例：IBM 树驱动网格混合时钟架构**

IBM 的 P. J. Restle 等人在 IEEE JSSC 2001（及 ISSCC 2002 POWER4 处理器论文）中提出了大规模微处理器的全局时钟方案：采用多级可调缓冲树驱动覆盖芯片大部分面积的公共金属网格，兼顾树的低延迟与网格的低偏斜。该互连网络包含约 6 米导线与 5 万个建模元件，通过精细调节各树段线宽与线长匹配相位，在大型微处理器上实测全局时钟偏斜低至 <strong>22 ps</strong>。 来源：P. J. Restle 等，IEEE JSSC, 2001；ISSCC 2002。

{% endhint %}

{% hint style="info" %}
**案例：Intel Montecito 为何在第 3 级放弃网格**

Intel 在 ISSCC 2005 报道了双核安腾 Montecito 处理器（die 尺寸 $$21.5\ \text{mm} \times 27.7\ \text{mm}$$，主频 $$100\ \text{MHz} \sim 2.5\ \text{GHz}$$）的四级时钟分布架构：

  - 第 1 级为 PLL 出发的 20 mm 低摆幅差分主干；第 2 级送达二级时钟缓冲器（SLCB）；第 3 级由 SLCB 驱动约 400 个局部时钟缓冲器；第 4 级位于时钟门控之后。

  - 针对第 3 级，作者明确指出尽管网格偏斜极低，但其<strong>金属资源消耗与动态功耗代价过高</strong>，因此改用<strong>RLC 精确匹配的平衡树</strong>（自研工具调节线宽与线距以平衡延迟）。

  - 为补偿 PVT 偏差，芯片集成<strong>区域主动去偏斜系统</strong>（RAD）：通过相位比较器实时调节 SLCB 内分辨率 1 ps 的延迟线；此外每个局部缓冲器支持通过扫描链以 8 ps 步长注入最多 70 ps 偏斜用于硅后调试。

  - 最终全芯片时钟总偏斜控制在 <strong>10 ps 以内</strong>，从 PLL 到锁存器 30 mm 路径总功耗低于 25 W。

IBM 与 Intel 的方案对比揭示了高频时钟架构的核心权衡：在同等的皮秒级偏斜目标下，网格以功耗和布线资源换取被动鲁棒性，而匹配树则通过主动校准控制能耗与面积开销。 来源：P. Mahoney 等，ISSCC 2005，论文 16.1。

{% endhint %}

## CTS 的四大协同目标

CTS 需在相互制约的四项指标间取得全局折中：

1.  <strong>低局部偏斜（local skew）</strong>：保障有时序路径连接的触发器对之间的时钟到达一致性。

2.  <strong>短插入延迟（insertion delay）</strong>：缩短时钟树级深与总延迟，降低片上偏差（OCV）与动态 IR drop 按路径长度按比例累积的不确定性，同时缩短发起支路与捕获支路的非公共路径长度。

3.  <strong>陡峭转换时间（transition / slew）</strong>：满足 `set_max_transition` 约束，避免缓沿增大触发器 clk$$\to$$Q 延迟、降低时钟抗串扰能力及增加内部短路功耗。

4.  <strong>低动态功耗</strong>：时钟网络在每个时钟周期均完成完整充放电循环（活动因子 $$\alpha = 1$$），往往占据芯片动态功耗的最大份额。

<strong>例 3（时钟网络动态功耗）</strong>：动态功耗公式 $$P = \alpha C V^2 f$$ 中，数据路径平均 $$\alpha \approx 0.1 \sim 0.2$$，而无门控时钟 $$\alpha = 1$$。设某模块时钟树总电容（线网 + 缓冲器 + 触发器引脚）为 $$200\ \text{pF}$$，工作电压 $$0.9\ \text{V}$$，频率 $$800\ \text{MHz}$$（示意）： 

$$
P_{\text{clk}} = 1 \times 200\ \text{pF} \times (0.9\ \text{V})^2 \times 800\ \text{MHz} \approx 130\ \text{mW}
$$

 由此可见，降低电容 $$C$$（避免过度缓冲与全网网格）及通过门控降低等效活动因子是时钟节能的核心手段。

## 时钟缓冲器与时钟反相器

### 专用时钟单元

标准单元库专门提供<strong>时钟缓冲器</strong>（如 `CLKBUF`、`CKB`）和<strong>时钟反相器</strong>（clock inverter）。相较于普通逻辑门，它们通过调整 PMOS/NMOS 宽长比使<strong>上升延迟与下降延迟高度对称</strong>（$$t_{r} \approx t_{f}$$），防止占空比恶化。综合与布局阶段通常以 `set_dont_use` 保留此类单元专供 CTS 调用；OpenROAD 通过 `clock_tree_synthesis -buf_list` 指定候选单元列表。

### 反相器树对占空比失真的抑制

一个同相缓冲器内部由两级反相器串联构成。若直接采用单级<strong>时钟反相器</strong>搭建奇数/偶数级平衡树，具有两项物理优势（图 21.6）：

  - 相同总驱动级数下逻辑级数减半，单元面积、插入延迟与总开关电容更小；

  - 反相器每经过一级均翻转信号极性，上升/下降延迟的微小工艺失配 $$\Delta t_{rf}$$ 在相邻两级间正负抵消；而同相缓冲器树每级失配同向累加，易引发明显的<strong>占空比失真</strong>（duty cycle distortion，危害下降沿触发器及半周期路径）。

反相器树需保证从根到所有同沿触发器的反相器级数奇偶性一致。

![](assets/s5-02-cts-6.svg)

*图 21.6　占空比失真对比（示意）：同相缓冲器树累加 $$t_{r}/t_{f}$$ 不对称，反相器树逐级抵消*

## 时钟线的非默认布线规则（NDR）

为保护高翻转率与高时序敏感度的时钟网络，CTS 为时钟主干施加高于常规最小线宽/最小间距的<strong>非默认布线规则</strong>（non-default rule，NDR，图 21.7）：

  - <strong>加宽线宽</strong>（如 $$2\times$$ width）：降低单位长度电阻以减小延迟与 slew，同时提升抗电迁移（EM）寿命；

  - <strong>加大线间距</strong>（如 $$2\times$$ spacing）：增大与邻近信号线距离，削弱耦合电容 $$C_c$$，抑制串扰引起的时钟抖动与延迟偏移；

  - <strong>地/电源屏蔽</strong>（shielding）：在时钟线两侧并行布设接 VDD/VSS 的屏蔽线，将线间耦合电容转化为恒定对地电容，隔离全部横向串扰（轨道开销最大）。

![](assets/s5-02-cts-7.svg)

*图 21.7　时钟线常用非默认布线规则（NDR）截面示意*

因 NDR 占用大量布线轨道，通常仅作用于时钟树上层主干，最底层叶线维持默认规则。OpenROAD `clock_tree_synthesis -apply_ndr` 提供四种策略：`none`、`root_only`（仅根节点）、`half`（默认，上半部分层级）与 `full`（除末级叶线外的全部树级），均自动施加双倍间距规则。

## 时钟门控单元（ICG）在树上的位置

<strong>集成时钟门控单元</strong>（integrated clock gating cell，ICG）内部由锁存器与门控逻辑组成（防止使能跳变在时钟高电平时产生毛刺），在使能无效周期关断下游触发器及门控子树时钟以降低动态功耗。ICG 在时钟树中的插入深度存在功耗与时序的明确权衡（图 21.8）：

![](assets/s5-02-cts-8.svg)

*图 21.8　ICG 插入深度对功耗节省与使能路径时序的影响*

  - <strong>靠近根部</strong>（图 21.8(a)）：门控关闭下游整棵缓冲器子树，节省的开关电容最大；但使能信号通常由叶级寄存器发出，而根部附近 ICG 时钟到达时间早于叶级，产生负时钟偏斜压缩使能端口（EN）的 setup 可用窗口。

  - <strong>靠近叶级</strong>（图 21.8(b)）：ICG 时钟到达时间接近叶级寄存器，使能信号 setup 时序宽松，但上游公共缓冲器仍持续翻转。

CTS 工具必须穿过 ICG 平衡其下游分支与非门控分支的时钟到达时间，OpenROAD 可通过 `clock_tree_synthesis -balance_levels` 保持各分支逻辑级数相近。

## CTS 后触发 hold 违例的机理与修复顺序

### 从理想时钟切换至传播时钟

CTS 完成后时钟网络物理拓扑已确定，必须将 SDC 约束由理想时钟切换为<strong>传播时钟</strong>（通过命令 `set_propagated_clock [all_clocks]` 实现），使 STA 基于真实 RC 树计算每个触发器的捕获与发射时钟延迟。此时，大量在理想时钟下通过检查的短路径会暴露 <strong>hold 违例</strong>。

### 定量分析

计入发射与捕获时钟延迟后，hold slack 公式为： 

$$
\text{hold slack} = \underbrace{\left(t_{\text{clk,launch}} + t_{\text{clk}\to Q,\min} + t_{\text{comb},\min}\right)}_{\text{数据到达时间}} - \underbrace{\left(t_{\text{clk,cap}} + t_{\text{hold}}\right)}_{\text{数据要求时间}}
$$

<strong>例 4</strong>：FF1 驱动 FF2，$$t_{\text{clk}\to Q} = 30\ \text{ps}$$，组合逻辑最小延迟 $$10\ \text{ps}$$，FF2 保持时间 $$t_{\text{hold}} = 15\ \text{ps}$$（示意）：

  - <strong>CTS 前（理想时钟，$$t_{\text{clk,launch}} = t_{\text{clk,cap}} = 0$$）</strong>：到达时间 $$40\ \text{ps}$$，要求时间 $$15\ \text{ps}$$，$$\text{hold slack} = +25\ \text{ps}$$。

  - <strong>CTS 后（传播时钟，$$t_{\text{clk,launch}} = 500\ \text{ps},\; t_{\text{clk,cap}} = 560\ \text{ps}$$）</strong>：到达时间 $$540\ \text{ps}$$，要求时间 $$575\ \text{ps}$$，$$\text{hold slack} = -35\ \text{ps}$$（违例，图 21.9）。

![](assets/s5-02-cts-9.svg)

*图 21.9　例 4 的 hold 违例波形：捕获时钟晚到 60 ps 导致 40 ps 短路径破坏保持窗口*

前一章所述扫描链重排后的邻接触发器移位路径（无组合逻辑延迟）正是 CTS 后 hold 违例的高发位置。

### 为什么在 CTS 之后、setup 之后修 hold

1.  <strong>CTS 前偏斜未知</strong>：理想时钟下无法获知真实局部偏斜与 OCV 时钟路径差值，过早插延迟单元会造成无谓面积与功耗浪费或遗漏真实违例。

2.  <strong>先 setup 后 hold</strong>：修复 hold 需在短路径插入延迟单元以增大最小数据延迟，若该路径与某关键慢路径共享组合逻辑，插延迟会侵蚀 setup 余量。因此必须先完成 setup 修复，再在不引入新 setup 违例的前提下修 hold（OpenROAD `repair_timing` 默认先修 setup 再修 hold，且禁止破坏 setup，除非显式指定 `-allow_setup_violations`）。

3.  <strong>布线后复核</strong>：详细布线引入真实寄生电容电阻与耦合效应后，仍需复查并增量修复残余 hold 违例。

## CTS 后物理合法化与时序优化

CTS 插入大量时钟缓冲器后会产生单元重叠，须立即调用 `detailed_placement` 执行详细布局合法化，并在传播时钟模式下开展基于真实偏斜的 setup/hold 时序与时钟线 DRV 修复（图 21.10）。

ORFS 的 `flow/scripts/cts.tcl` 核心执行序列如下（简化环境变量判断与辅助封装）：

``` Tcl
repair_clock_inverters          ;# 将多扇出时钟反相器复制到各分支负载附近
clock_tree_synthesis -sink_clustering_enable -repair_clock_nets
detailed_placement              ;# 消除时钟缓冲器插入引起的重叠
estimate_parasitics -placement
repair_timing                   ;# 先修复 setup，再修复 hold
detailed_placement
check_placement -placeable -verbose
```

![](assets/s5-02-cts-10.svg)

*图 21.10　CTS 前后的标准物理实现流程*

## useful skew：主动偏斜调度与时间借用

由 setup 与 hold 检查公式可知：<strong>推迟捕获时钟沿会放宽 setup 并收紧 hold，推迟发射时钟沿则效果相反</strong>。当关键路径前级 setup 违例而后级路径存在富余 slack 时，可通过有意延迟中间寄存器的时钟到达时间（clock skew scheduling，简称 <strong>useful skew</strong>），在不修改任何组合逻辑的情况下将后级余量重新分配给前级。

<strong>例 5</strong>：三级流水线 $$\text{FF1} \to \text{FF2} \to \text{FF3}$$，时钟周期 $$T = 1.00\ \text{ns}$$（已将 clk$$\to$$Q 与 setup 计入路径总延迟）：

| 路径                            |        总路径延迟        |           零偏斜 setup slack            |
| :---------------------------- | :-----------------: | :----------------------------------: |
| $$\text{FF1} \to \text{FF2}$$ | $$1.10\ \text{ns}$$ | $$1.00 - 1.10 = -0.10\ \text{ns}$$ ✗ |
| $$\text{FF2} \to \text{FF3}$$ | $$0.80\ \text{ns}$$ |  $$1.00 - 0.80 = +0.20\ \text{ns}$$  |

令 FF2 时钟相对 FF1 与 FF3 延迟 $$\Delta t = +0.15\ \text{ns}$$（图 21.11）：

  - $$\text{FF1} \to \text{FF2}$$：捕获沿由 $$1.00\ \text{ns}$$ 推迟至 $$1.15\ \text{ns}$$，有效时钟窗增至 $$1.15\ \text{ns}$$，$$\text{setup slack} = 1.15 - 1.10 = +0.05\ \text{ns}$$ ✓（同时 hold 余量收紧 $$0.15\ \text{ns}$$）；

  - $$\text{FF2} \to \text{FF3}$$：发射沿由 $$1.00\ \text{ns}$$ 推迟至 $$1.15\ \text{ns}$$（捕获沿仍为 $$2.00\ \text{ns}$$），有效时钟窗缩为 $$0.85\ \text{ns}$$，$$\text{setup slack} = 0.85 - 0.80 = +0.05\ \text{ns}$$ ✓（同时 hold 余量放宽 $$0.15\ \text{ns}$$）。

![](assets/s5-02-cts-11.svg)

*图 21.11　useful skew 时序借用波形（例 5）：FF2 时钟推迟 0.15 ns，将后级多余窗口转移至前级，两段均满足 setup；同时 FF1$$\to$$FF2 hold 余量减小 0.15 ns*

工程中 useful skew 主要用于三类场景：(1) 解决标准单元替换无法收敛的寄存器—SRAM 接口路径违例（SRAM 的 clk$$\to$$Q 较大，可适当提前其时钟）；(2) 平衡相邻流水级逻辑深度失配；(3) 故意错开大规模寄存器组翻转边沿以抑制动态 IR drop 峰值。

由于推迟 FF2 必将收紧所有以 FF2 为捕获端路径的 hold 余量并压缩以 FF2 为发射端路径的 setup 余量，useful skew 必须在多角多模式（MCMM）下协同检查 setup 与 hold。OpenROAD `clock_tree_synthesis -useful_skew` 会在初始等长平衡后基于 Resizer 计算的目标偏斜插入延迟缓冲器实现偏斜调度。前述 Intel Montecito 通过扫描链调节局部时钟延迟线绕过硅后慢路径，本质亦属于可编程 useful skew。

{% hint style="info" %}
**案例：OpenROAD 的 TritonCTS 与 ORFS 配置**

OpenROAD 的 CTS 引擎基于 TritonCTS 2.0，核心命令 `clock_tree_synthesis` 采用顶层 H 树 + 底层聚类平衡混合架构：

  - `-sink_clustering_enable` 按物理位置与电容限制对触发器聚类，各簇缓冲器构成上层 H 树的末端负载（可用 `-sink_clustering_size` 与 `-sink_clustering_max_diameter` 约束簇规模）；

  - 自动生成固定前缀的网表单元：`clkbuf_regs`（隔离普通寄存器与宏单元分支）、`clkload`（假负载）和 `delaybuf`（延迟平衡缓冲器）；

  - `-apply_ndr`（默认 `half`）施加双倍间距规则，`-obstruction_aware` 避开宏单元与阻挡区，`-useful_skew` 启用偏斜调度，`report_cts` 输出根节点、缓冲器与子树统计。

ORFS 的 sky130hd 平台中，ibex 配置 `CTS_CLUSTER_SIZE = 20`，平台定义 `MIN_CLK_ROUTING_LAYER = met3`（高于普通信号线最低层 met1），以利用中高层金属更低的方块电阻与更宽松的拥塞环境。 来源：OpenROAD 文档 Clock Tree Synthesis（`cts`）；ORFS 仓库 `flow/scripts/cts.tcl`、`flow/designs/sky130hd/ibex/config.mk`、`flow/platforms/sky130hd/config.mk`。

{% endhint %}

{% hint style="info" %}
**案例：GPU 流程中的时钟门控映射与 STA 回归检查**

开源 GPU 项目 Vortex 的 `hw/syn/yosys/` 流程在开启时钟门控（`VX_CFG_CLOCK_GATING_ENABLE`）时，会先将 `VX_clockgate_asic` 作为黑盒保留，再通过 `hw/syn/libs/icg/nangate45.v` 映射到标准单元库的集成时钟门控单元 `CLKGATETST_X1`。在模块级或分层 STA 中，若误将 ICG 单元配置为阻断传播的时序边界单元，下游时钟网络传播将中断，导致被门控触发器的数据输入 setup 检查在报告中隐式变为 `INF`（无约束通过），掩盖真实违例。因此回归测试必须显式核对门控后寄存器的 slack 均为有限值，这也印证了 ICG 必须作为完整时钟树节点纳入 CTS 平衡与传播时钟追踪的必要性。

{% endhint %}

{% hint style="danger" %}
**常见误区**

  - <strong>盲目追求全局零偏斜</strong>：过度插入延迟缓冲器强行平衡非相邻域触发器会增大插入延迟、OCV 敏感度与时钟功耗，应重点优化关联数据通路的局部偏斜。

  - <strong>在 CTS 前修复 hold</strong>：理想时钟缺乏真实偏斜分布，过早插入延迟单元会浪费面积并破坏 setup 收敛。

  - <strong>CTS 后遗漏切换传播时钟</strong>：未执行 `set_propagated_clock` 将导致 STA 继续按零偏斜理想时钟报告虚假乐观余量。

  - <strong>忽视时钟线 NDR 与金属层规划</strong>：低层窄间距布线会导致时钟网络面临严重的 RC 延迟、串扰抖动与电迁移风险。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  CTS 通过分级缓冲树驱动高扇出时钟负载，协同优化局部偏斜、插入延迟、转换时间与动态功耗（$$P = \alpha C V^2 f$$，$$\alpha=1$$）。

2.  H 树提供几何等长上层主干，聚类平衡树是 ASIC 主流实现，时钟网格以高功耗和布线开销换取极致抗 OCV 低偏斜；时钟反相器树可抵消占空比失真，NDR（加宽/加间距/屏蔽）保护树干信号完整性。

3.  ICG 靠近根部省电最多但压缩使能端 setup 窗口；CTS 后须切换为传播时钟、执行 `detailed_placement` 并按先 setup 后 hold 顺序修复时序。

4.  useful skew 通过调整局部捕获/发射时钟沿在相邻流水级间借用时序余量，需联合验证 setup 与 hold。

{% endhint %}

## 练习

1.  一个模块有 12 万个触发器，每个时钟缓冲器最多驱动 16 个负载。时钟树至少需要几级？每级大约多少个缓冲器？

2.  某时钟网络总电容 150 pF，电压 0.8 V，频率 1 GHz。时钟树的动态功耗是多少？如果通过时钟门控，平均有 40% 的时间关掉了其中 60% 的电容，功耗变成多少？

3.  FF1 发数据给 FF2，clk$$\to$$Q 40 ps，组合逻辑 25 ps，FF2 保持时间 20 ps。CTS 后 FF1 的时钟延迟 430 ps，FF2 的时钟延迟 470 ps。hold slack 是多少？如果违例，至少要在数据路径上插入多少延迟？

4.  时钟周期 2.0 ns。FF1$$\to$$FF2 路径延迟 2.3 ns，FF2$$\to$$FF3 路径延迟 1.6 ns（已包含 clk$$\to$$Q 和 setup）。FF2 的时钟应该推迟多少，才能让两段都满足 setup？可推迟的范围是多少？推迟后，要额外注意什么？

5.  为什么时钟网格的偏斜比树小，却在大多数 ASIC 模块里不用？至少说出三个原因。

6.  一个 ICG 放在时钟树的第 1 级（根部附近），它的时钟延迟是 150 ps；产生使能信号的寄存器在叶子处，时钟延迟 600 ps，clk$$\to$$Q 50 ps，ICG 使能端的 setup 时间 30 ps，时钟周期 1.0 ns。使能逻辑最多允许多少延迟？如果把 ICG 挪到第 3 级（时钟延迟 450 ps）呢？

## 练习答案与讲解

<strong>第 1 题。</strong> 最后一级 $$120\,000 / 16 = 7500$$ 个；上一级 $$\lceil 7500 / 16 \rceil = 469$$；再上一级 $$\lceil 469 / 16 \rceil = 30$$；再上一级 $$\lceil 30 / 16 \rceil = 2$$；最后 1 个根缓冲器驱动这 2 个。共 5 级缓冲器（$$7500 + 469 + 30 + 2 + 1 = 8002$$ 个），约 $$\lceil \log_{16} 120\,000 \rceil = 5$$ 级。 讲解：扇出上限过小会增加级深与插入延迟（放大 OCV 偏差），过大则恶化单级转换时间，CTS 需在两者间折中并受物理聚类半径约束。

<strong>第 2 题。</strong> $$P = C V^2 f = 150\ \text{pF} \times 0.64\ \text{V}^2 \times 1\ \text{GHz} = 96\ \text{mW}$$。 门控后：40% 的时间仅 40% 电容翻转，60% 的时间全部翻转。平均有效电容 $$= 0.6 \times 150 + 0.4 \times (0.4 \times 150) = 114\ \text{pF}$$，功耗 $$= 114 \times 0.64 \times 1 \approx 73\ \text{mW}$$（降低约 $$24\%$$，未计入 ICG 与使能逻辑本身功耗）。

<strong>第 3 题。</strong> 到达时间 $$= 430 + 40 + 25 = 495\ \text{ps}$$，要求时间 $$= 470 + 20 = 490\ \text{ps}$$，$$\text{hold slack} = 495 - 490 = +5\ \text{ps}$$，暂无违例但处于临界余量。 讲解：若布线后寄生参数增大偏斜或计入 OCV 降额（derating），该路径极易转负。工程上通常设定正 `-hold_margin` 预先留出余量。

<strong>第 4 题。</strong> 设 FF2 时钟推迟 $$s$$。$$\text{FF1}\to\text{FF2}$$ 要求 $$2.0 + s \ge 2.3 \implies s \ge 0.3\ \text{ns}$$；$$\text{FF2}\to\text{FF3}$$ 要求 $$2.0 - s \ge 1.6 \implies s \le 0.4\ \text{ns}$$。有效区间 $$[0.3, 0.4]\ \text{ns}$$，取中值 $$0.35\ \text{ns}$$ 可使两级各获 $$+0.05\ \text{ns}$$ 余量。 额外注意：(1) 进入 FF2 的所有路径 hold 余量减少 $$s$$，须复核最短路径 hold；(2) FF2 扇出至其他寄存器的路径 setup 余量减少 $$s$$；(3) FF2 分支增加的延迟缓冲器会加大非公共时钟路径的 OCV 敏感度。当两级延迟总和超过 $$2T$$ 时，useful skew 无法解决，必须优化逻辑。

<strong>第 5 题。</strong> (1) 网格总电容巨大且每周期充放电，动态功耗极高；(2) 占用大量高层金属布线轨道，挤占信号布线资源；(3) 多驱动闭环网络无法由标准静态时序工具分析，必须依赖昂贵的电路级 SPICE 仿真，迭代周期长；(4) 公共网格难以实施细粒度局部时钟门控；(5) 大多数 ASIC 模块频率下，平衡树偏斜已完全满足时序指标。

<strong>第 6 题。</strong> 使能信号由叶级寄存器发出，到达时间 $$= 600 + 50 + t_{\text{logic}}$$；ICG 捕获沿为下一周期沿，要求时间 $$= 1000 + 150 - 30 = 1120\ \text{ps}$$。故 $$t_{\text{logic}} \le 1120 - 650 = 470\ \text{ps}$$。 若 ICG 移至第 3 级（延迟 450 ps）：要求时间 $$= 1000 + 450 - 30 = 1420\ \text{ps}$$，$$t_{\text{logic}} \le 1420 - 650 = 770\ \text{ps}$$。 讲解：ICG 越靠近树根，使能路径可用的时间预算越窄（本例损失 300 ps，占周期 $$30\%$$），工程上常通过克隆（clone）ICG 并下移层级来平衡功耗与时序。

## 延伸阅读

  - OpenROAD 文档：Clock Tree Synthesis（`cts`）、Gate Resizer（`rsz`，`repair_timing`），<https://openroad.readthedocs.io>

  - OpenROAD-flow-scripts 的 `flow/scripts/cts.tcl`：<https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts>

  - P. J. Restle 等，<em>A Clock Distribution Network for Microprocessors</em>，IEEE JSSC, 2001

  - P. J. Restle 等，<em>The Clock Distribution of the POWER4 Microprocessor</em>，ISSCC 2002

  - P. Mahoney 等，<em>Clock Distribution on a Dual-Core, Multi-Threaded Itanium-Family Processor</em>，ISSCC 2005
