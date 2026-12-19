# 标准单元布局 Placement

{% hint style="info" %}
**本课目标**

  - 掌握布局三阶段（全局布局、合法化、详细布局）的数学目标与约束条件，会计算半周长线长（HPWL）与箱子溢出率。

  - 理解解析法全局布局中线长吸引与密度排斥的力平衡、时序驱动布局、拥塞缓解方法及布局阶段物理优化（插缓冲器、尺寸调整、DRV 修复、高扇出网络、扫描链重排）。

  - 熟悉区域约束（guide/region/fence）及 OpenROAD 布局流程与关键命令。

{% endhint %}

floorplan 完成后，芯片宏单元位置、电源网络（PDN）、标准单元行（row）与井接触单元（tap cell）均已确定。core 区域剩余的标准单元行需容纳 $$10^4 \sim 10^7$$ 个标准单元。<strong>标准单元布局</strong>（placement）在满足面积密度、电源轨对齐及可布线性约束的前提下，为每个标准单元分配精确的物理坐标与朝向，同时优化线长、时序、拥塞与功耗。

## 标准单元布局的三阶段流程

大规模布局问题无法通过单步离散搜索求解，主流 EDA 工具将其拆分为连续近似、离散约束投影与局部组合优化三个阶段：

1.  <strong>全局布局（global placement）</strong>：将标准单元视作连续平面上的矩形块，坐标 $$(x_i, y_i) \in \mathbb{R}^2$$ 连续可调，允许单元之间暂时重叠且不必对齐单元行，通过数值优化最小化总线长并控制局部面积密度。

2.  <strong>合法化（legalization）</strong>：将全局布局结果投影至离散合法位置，强制每个单元与标准单元行对齐、满足电源轨方向匹配、对齐制造网格 site，并消除所有单元与宏单元/阻挡区之间的重叠，同时最小化总位移 $$\sum_i (|x_i - x_i'| + |y_i - y_i'|)$$。

3.  <strong>详细布局（detailed placement）</strong>：在合法化基础上保持零重叠，通过局部窗口内相邻单元互换、行内平移和镜像翻转进一步压缩线长并改善引脚接入条件（pin access）。

![](assets/s5-01-placement-1.svg)

*图 20.1　标准单元布局三阶段：(a) 全局布局给出连续位置并允许重叠；(b) 合法化消除重叠并投影至行与 site；(c) 详细布局在合法位置内局部优化线长*

## 目标函数：半周长线长（HPWL）

### 线长作为基础目标的物理依据

在时序、拥塞与功耗的多目标协同优化中，<strong>最小化总互连线长</strong>是布局阶段最基础的代理目标，原因有三：

  - <strong>RC 延迟</strong>：导线电阻 $$R$$ 与对地/耦合电容 $$C$$ 均随线长增长，短线直接降低互连延迟与信号转换时间（slew）；

  - <strong>布线资源</strong>：单根线网占用轨道更少，降低全局布线需求与拥塞风险；

  - <strong>动态功耗</strong>：导线电容越小，信号翻转时的充放电功耗 $$P = \alpha C V^2 f$$ 越低。

### 半周长线长 HPWL

布局阶段尚无真实布线几何形状，工具采用<strong>半周长线长</strong>（half-perimeter wirelength，HPWL）估算线网 $$e$$ 的长度：取包含该线网所有引脚的最小轴对齐外接矩形，其宽与高之和即为 HPWL： 

$$
\text{HPWL}(e) = \left(\max_{p \in e} x_p - \min_{p \in e} x_p\right) + \left(\max_{p \in e} y_p - \min_{p \in e} y_p\right)
$$

![](assets/s5-01-placement-2.svg)

*图 20.2　4 引脚线网的 HPWL（红色虚线框半周长 $$=9$$）与实际直角 Steiner 树长度（$$=11$$）对比*

图 20.2 中，4 个引脚的 $$x \in [2, 7]$$、$$y \in [1, 5]$$，故 $$\text{HPWL} = (7-2) + (5-1) = 9$$。对于两引脚线网，HPWL 严格等于曼哈顿距离及最短正交布线长度；对于三引脚及以上线网，真实直角 Steiner 树长度通常高于 HPWL（部分工具对高扇出线网乘以经验修正因子）。由于 $$\max/\min$$ 函数不可微，解析布局器在梯度优化中常采用 Log-Sum-Exp（LSE）或 Weighted-Average（WA）光滑近似函数替代 HPWL。

### 算例：不同布局方案的 HPWL 对比

三个单元 A、B、C 由三根线网连接：net1 连 (A, B)，net2 连 (B, C)，net3 连 (A, B, C)，单元视作质点：

|      |   A   |   B   |   C   |
| :--- | :---: | :---: | :---: |
| 方案 1 | (0,0) | (8,0) | (4,3) |
| 方案 2 | (0,0) | (4,0) | (8,0) |

  - <strong>方案 1</strong>：$$\text{HPWL}(\text{net1}) = 8$$，$$\text{HPWL}(\text{net2}) = |8-4| + |0-3| = 7$$，$$\text{HPWL}(\text{net3}) = 8 + 3 = 11$$，总 $$\text{HPWL} = 26$$。

  - <strong>方案 2</strong>：$$\text{HPWL}(\text{net1}) = 4$$，$$\text{HPWL}(\text{net2}) = 4$$，$$\text{HPWL}(\text{net3}) = 8$$，总 $$\text{HPWL} = 16$$。

将连接度最高的中间节点 B 置于 A、C 之间，总 HPWL 下降了 $$38.5\%$$。

## 解析法全局布局：线长与密度的力平衡

### 线长吸引与密度排斥的数学模型

若仅最小化 $$\sum_e w_e \text{HPWL}(e)$$，最优解为所有单元坍缩至同一点（线长为 0），违反物理非重叠约束。因此全局布局求解如下带约束优化问题，并将其转化为无约束拉格朗日罚函数形式： 

$$
\min_{\mathbf{x}, \mathbf{y}} \; \sum_{e \in E} w_e \, W_{\text{WA}}(e; \mathbf{x}, \mathbf{y}) \;+\; \lambda \sum_{i} q_i \, \phi(x_i, y_i)
$$

 其中第一项是加权光滑线长，其负梯度 $$\mathbf{F}_{\text{wire}} = -\nabla W_{\text{WA}}$$ 产生将互连引脚拉近的<strong>线长吸引力</strong>；第二项来自 OpenROAD `gpl` 所采用的 <strong>ePlace / RePlAce 静电学模型</strong>：将每个单元的面积视作带电量 $$q_i$$，根据局部面积密度分布 $$\rho(x,y)$$ 求解二维泊松方程 $$\nabla^2 \phi(x,y) = -\rho(x,y)$$（通过快速傅里叶变换 FFT 高效求解），电势梯度产生的<strong>密度排斥力</strong> $$\mathbf{F}_{\text{dens}} = -q_i \nabla \phi$$ 将单元从高密度区域推向低密度空白区。通过 Nesterov 加速梯度法逐步增大密度惩罚系数 $$\lambda$$ 并迭代更新坐标，系统在力平衡下收敛至线长较短且局部密度达标的分布。

![](assets/s5-01-placement-3.svg)

*图 20.3　解析法全局布局的力平衡模型与合法化投影过程*

### 箱子密度与溢出率

为量化局部拥挤度，工具将 core 区域划分为均匀网格<strong>箱子</strong>（bin），定义箱子 $$b$$ 的面积密度与设计目标密度 $$\rho_t$$： 

$$
\rho_b = \frac{A_{\text{cell}, b}}{A_{\text{bin}, b}}, \qquad
\text{溢出率（overflow）} = \frac{\sum_{b} \max\left(0,\; A_{\text{cell}, b} - \rho_t \, A_{\text{bin}, b}\right)}{\sum_{b} A_{\text{cell}, b}}
$$

 当全局溢出率降至停止阈值以下时，全局布局结束。OpenROAD `global_placement` 默认目标密度 `-density 0.7`、停止条件 `-overflow 0.1`。

<strong>例 1</strong>：某区域含 4 个面积均为 $$100\ \text{µm}^2$$ 的箱子，$$\rho_t = 0.7$$（单箱面积上限 $$70\ \text{µm}^2$$）。各箱当前单元面积如图所示：

![](assets/s5-01-placement-4.svg)

溢出面积 $$= (85 - 70) + 0 + 0 + (95 - 70) = 40\ \text{µm}^2$$，总单元面积 $$= 85 + 60 + 40 + 95 = 280\ \text{µm}^2$$，溢出率 $$= 40 / 280 \approx 14.3\% > 10\%$$，因此全局布局继续迭代，密度斥力将第 1、4 箱内的单元推向第 2、3 箱。

{% hint style="warning" %}
**关键点**

目标密度 $$\rho_t$$ 权衡线长与可布线性：$$\rho_t$$ 越低，单元分散、布线宽松但线长增加；$$\rho_t$$ 越高，线长越短但易拥塞且缺乏缓冲器插入空间（ORFS sky130hd 默认 `PLACE_DENSITY = 0.60`）。注意 $$\rho_t$$ 为<strong>局部上限</strong>，floorplan 的 core 利用率 $$U_{\text{core}}$$ 为<strong>全局均值</strong>，必须满足 $$\rho_t \ge U_{\text{core}}$$，否则无解。

{% endhint %}

## 合法化与详细布局

合法化将连续坐标投影到制造约束集合上，必须满足以下硬约束：

  - <strong>行与电源轨对齐</strong>：单元下边界紧贴标准单元行，且方向（N/FN/S/FS）与该行一致，保证 VDD/VSS 电源轨及 N-well/P-well 连续；

  - <strong>site 对齐</strong>：单元左边界落在标准单元行的离散 site 网格上；

  - <strong>零重叠</strong>：不得与其它标准单元、宏单元 halo 或硬布局阻挡区（placement blockage）重叠。

合法化须最小化单元位移以保持全局布局的线长与时序解质量，OpenROAD `detailed_placement` 通过参数 `-max_displacement` 限制单单元最大允许位移。

随后的<strong>详细布局</strong>在合法位置空间内执行局部优化：同/邻行单元交换、行内平移、单元水平镜像翻转（使引脚朝向高扇出或关键连接端），在不破坏合法性的前提下再降低数个百分点的线长。OpenROAD 中对应 `improve_placement`（局部优化）与 `optimize_mirroring`（镜像翻转），最终由 `check_placement` 验证零重叠与全部合法性规则。

## 密度与布线拥塞

### GCell 容量与拥塞热力图

芯片布线资源按网格划分为<strong>全局布线单元</strong>（GCell）。每条 GCell 边界在各金属层上的可用布线轨道数构成<strong>容量</strong>（capacity），穿过该边界的连线数为<strong>需求</strong>（demand）： 

$$
\text{拥塞率} = \frac{\text{需求}}{\text{容量}}
$$

 比值大于 1 即发生<strong>溢出</strong>（overflow），迫使布线器绕远路甚至产生短路/开路 DRC 违例。布局阶段通过快速全局布线估算生成<strong>拥塞热力图</strong>（congestion map，图 20.4）。

![](assets/s5-01-congestion.svg)

*图 20.4　拥塞热力图示意（数据为人工构造）：绿色为余量充足，黄色接近容量上限，红色超过容量。热点集中于 1⃝ 宏单元间窄通道、2⃝ 宏单元拐角、3⃝ 宏单元引脚密集区、4⃝ 高连线密度逻辑（ROM、交叉开关、乘法器阵列）*

### 低密度仍发生拥塞的机理

局部面积密度低并不保证不拥塞，拥塞主要由<strong>局部互连需求与引脚接入密度</strong>决定：

  - 大位宽多路选择器阵列（如 32:1 MUX）：单元总面积不大，但扇入多、跨位交叉连线密集；

  - 移位器或交叉开关（crossbar）：全对全互连拓扑导致极高的局部轨道穿越需求；

  - 复杂多引脚标准单元（如大型 AOI/OAI 门）聚集：大量引脚争夺 M1/M2 低层金属接入轨道，导致引脚不可达（pin access failure）。

### 缓解拥塞的工程方法

  - 降低全局目标密度 `-density`，或在热点区域添加部分布局阻挡（partial blockage）限制局部密度上限；

  - <strong>单元膨胀（cell inflation）</strong>：开启 OpenROAD `global_placement -routability_driven` 后，工具周期性评估 GCell 拥塞并按比例放大拥塞区单元的等效面积权重，迫使密度斥力自动将其推开；

  - <strong>单元填充（padding）</strong>：通过 `set_placement_padding` 在高引脚密度单元左右预留若干 site 的空白隔离带；

  - 回溯 floorplan 调整宏单元朝向、加宽宏间通道，或回溯综合改写高交叉密度逻辑结构。

## 时序驱动布局

纯线长优化对所有线网等权处理，但芯片性能取决于负余量（negative slack）的关键路径。<strong>时序驱动布局</strong>（timing-driven placement）为关键线网分配大于 1 的权重 $$w_e > 1$$，增大其在目标函数中的线长吸引梯度，优先拉直并缩短关键路径（图 20.5）。

![](assets/s5-01-placement-5.svg)

*图 20.5　时序驱动布局对比：高权重使关键路径单元沿直线紧凑排列*

OpenROAD 在启用 `global_placement -timing_driven` 后，当溢出率降至预设节点时暂停迭代，基于 `set_wire_rc` 设定的单位长度 RC 执行虚拟 `repair_design`（模拟缓冲器插入后的状态）与静态时序分析，提取各线网 slack，对最差的约 $$0.2\%$$ 关键线网赋予最大权重，其余负余量线网按 slack 线性递减至 1，随后恢复梯度迭代。

## 布局阶段的物理优化

获得单元物理坐标后，互连线长与 RC 负载估算精度大幅高于综合线负载模型（WLM），原有隐藏的时序与电气规则违例随即暴露。布局阶段须交错执行物理优化（OpenROAD 由 Resizer 模块 `rsz` 负责）。

### 长线插缓冲器

分布式 RC 导线的电阻 $$R = r L$$ 与电容 $$C = c L$$ 均正比于长度 $$L$$，其本征 Elmore 延迟与长度呈平方关系： 

$$
t_{\text{wire}} \approx \frac{1}{2}\, r\, c\, L^2
$$

 其中 $$r$$、$$c$$ 为单位长度电阻与电容。将长度为 $$L$$ 的长线均分为 $$k$$ 段并插入 $$k-1$$ 个延时为 $$t_{\text{buf}}$$ 的缓冲器后，每段延迟降为 $$t_{\text{wire}}/k^2$$，总延迟变为： 

$$
t_{\text{total}}(k) = \frac{1}{2 k}\, r\, c\, L^2 + (k - 1)\, t_{\text{buf}}
$$

 从而将平方律 $$O(L^2)$$ 改善为线性律 $$O(L)$$，最优分段间隔约为 $$L_{\text{opt}} \approx \sqrt{2\, t_{\text{buf}} / (r c)}$$（忽略驱动器内阻与输入电容修正时）。OpenROAD `repair_design` 的 `-max_wire_length` 默认按 `set_wire_rc` 参数自动计算最优分段长度。

<strong>例 2</strong>：设导线长 $$2\ \text{mm}$$，单位参数 $$r = 1\ \Omega/\text{µm}$$，$$c = 0.2\ \text{fF/µm}$$，缓冲器自身延时 $$20\ \text{ps}$$（示意）：

  - 不插缓冲器：$$t = 0.5 \times 2000\ \Omega \times 400\ \text{fF} = 400\ \text{ps}$$。

  - 均分为 4 段（每段 $$500\ \text{µm}$$，插入 3 个缓冲器）：单段线延迟 $$0.5 \times 500\ \Omega \times 100\ \text{fF} = 25\ \text{ps}$$，总延迟 $$4 \times 25 + 3 \times 20 = 160\ \text{ps}$$（降幅 $$60\%$$）。

![](assets/s5-01-placement-6.svg)

*图 20.6　长线插缓冲器：将 $$O(L^2)$$ 的分布式 RC 延迟拆分为分段线性延迟*

### 单元尺寸调整与阈值电压替换

基于布局后估算的线电容与引脚电容之和，优化器对关键路径单元增大尺寸（upsize）以降低等效输出电阻 $$R_{\text{drv}}$$，或替换为低阈值电压（LVT）单元以换取更低延时（代价为静态漏功耗上升）；对拥有充裕正余量的非关键路径单元缩小尺寸（downsize）或替换为 HVT 单元，回收面积与漏功耗。

### 设计规则修复：slew、电容与扇出

标准单元库与 SDC 对输出引脚规定了<strong>最大负载电容</strong>（max capacitance）、<strong>最大转换时间</strong>（max transition / slew）和<strong>最大扇出</strong>（max fanout）约束，统称电气设计规则（DRV）。布局确定线长后，`repair_design` 通过提升驱动尺寸和插入缓冲器消除全部 DRV 违例。

### 高扇出网络综合

复位、全局使能、扫描使能等高扇出网络（HFN）需驱动数千至上万个触发器。单级单元直接驱动会产生过大的 RC 负载与长转换时间，工具需构建按物理位置聚类的<strong>多级缓冲器树</strong>。

<strong>例 3</strong>：某复位网络驱动 2000 个触发器，最大扇出限制为 20：

  - 第 2 级（末级）：$$\lceil 2000 / 20 \rceil = 100$$ 个缓冲器，每个就近驱动 20 个物理相邻的触发器簇；

  - 第 1 级：$$\lceil 100 / 20 \rceil = 5$$ 个缓冲器，由源端直接驱动。

共插入 $$100 + 5 = 105$$ 个缓冲器（图 20.7）。与时钟树不同，普通高扇出网络通常不要求严格的分支等延迟平衡。

![](assets/s5-01-placement-7.svg)

*图 20.7　高扇出网络的两级缓冲器树结构（例 3）*

## 扫描链重排

### 扫描链与物理位置失配

可测性设计（DFT）在综合阶段将普通触发器替换为带多路选择器的扫描触发器，测试模式下串接成移位寄存器链。由于综合阶段尚无物理坐标，初始串接顺序往往按寄存器命名或逻辑层次排列；布局后相邻扫描触发器可能相距甚远，造成跨芯片长距离折返绕线与严重拥塞（图 20.8(a)）。

### 基于物理坐标的重排

<strong>扫描链重排</strong>（scan chain reordering）在保持每条链长度及起止端口不变的前提下，依据布局后的物理坐标求解近邻连接序列（近似最短哈密顿路径问题），并同步更新 SCANDEF 文件供 ATPG 工具生成测试向量。OpenROAD 提供 `scan_opt` 命令执行单链重排，添加 `-rebalance_chains` 可在同时钟、同有效沿的多条链间交换触发器，使各链覆盖紧凑的局部区域。

![](assets/s5-01-placement-8.svg)

*图 20.8　扫描链重排：保持触发器集合不变，按物理邻近关系重组移位顺序以缩短总扫描线长*

需注意重排的副作用：相邻扫描触发器物理间距极近且测试路径无组合逻辑，极易在时钟树综合后引发测试模式下的 <strong>hold 违例</strong>，须在 CTS 后插入扫描路径延迟缓冲器修复。

## 布局阻挡与区域约束

除 floorplan 阶段的硬/软/部分布局阻挡外，布局阶段常用<strong>区域约束</strong>将特定逻辑模块限制在指定矩形域内，按约束强度分为三类（图 20.9）：

  - <strong>引导（guide）</strong>：软约束，优化器优先将目标模块单元拉入指定域，允许部分单元溢出或域外单元进入；

  - <strong>区域（region）</strong>：单向硬约束，模块 A 所有单元必须置于域内，但允许其他模块单元进入共享行空间；

  - <strong>围栏（fence）</strong>：双向排他硬约束，模块 A 必须在域内且域外单元严禁进入（OpenROAD 多电源域使用 `set_domain_area` 施加此类约束）。

![](assets/s5-01-placement-9.svg)

*图 20.9　三种区域约束强度对比（不同 EDA 工具命名略有差异）*

工程应用原则：除多电源域物理隔离及层次化硬宏划区外，过度使用硬区域约束会剥夺全局优化自由度并导致框内密度溢出或时序恶化，通常先运行无区域约束基准，再按需施加局部 guide。

## OpenROAD 布局流程与工程案例

OpenROAD-flow-scripts（ORFS）的布局阶段采用两遍全局布局策略：先忽略 IO 引脚执行初始全局布局，依据互连单元重心摆放 IO 引脚（`place_pins`），再基于固定 IO 坐标执行正式全局布局与物理优化（图 20.10）。

![](assets/s5-01-placement-10.svg)

*图 20.10　ORFS 布局阶段主要流程（对应 `flow/scripts` 下的 Tcl 脚本）*

最小 OpenROAD 布局流程脚本示例（命令来自 OpenROAD 官方文档，参数值为示意）：

``` Tcl
# 设定布局阶段单位长度 RC 模型
set_wire_rc -signal -layer met2
set_wire_rc -clock  -layer met5
# 全局布局：目标密度 0.6，启用时序与可布线性驱动
global_placement -density 0.6 -timing_driven -routability_driven
# 估算布局阶段寄生并修复 slew/cap/fanout 与长线缓冲
estimate_parasitics -placement
repair_design
# 合法化与详细布局，限制最大位移 10 um
detailed_placement -max_displacement 10
optimize_mirroring
check_placement -verbose
report_checks -path_delay max
```

{% hint style="info" %}
**案例：ORFS 中 ibex 处理器核的布局参数**

ibex 是 lowRISC 维护的 32 位 RISC-V 处理器核，ORFS 的 sky130hd 示例配置 `flow/designs/sky130hd/ibex/config.mk` 包含以下关键参数：

  - `CORE_UTILIZATION = 50`：floorplan 全局 core 利用率 $$50\%$$；

  - `PLACE_DENSITY_LB_ADDON = 0.25`：不直接指定固定目标密度，而是动态计算可容纳单元的最低密度下界后再加 $$0.25$$；

  - `CTS_CLUSTER_SIZE = 20`：CTS 阶段每簇最多 20 个触发器。

平台默认 `PLACE_DENSITY = 0.60`。这体现了全局均值与局部上限的区分：$$50\%$$ 的 core 利用率并非均匀填充，互连紧密的逻辑在局部允许达到较高密度（$$\le \rho_t$$），其余空间预留给缓冲器插入、时钟树及电源/信号通道。ORFS 文档指出，`PLACE_DENSITY` 过低会导致无法放置全部单元，过高则显著增加运行时间并在 CTS 或全局布线阶段诱发局部拥塞。 来源：OpenROAD-flow-scripts 仓库 `flow/designs/sky130hd/ibex/config.mk`、`flow/platforms/sky130hd/config.mk`、`flow/scripts/variables.yaml`。

{% endhint %}

{% hint style="info" %}
**案例：Basilisk 的布局布线协同调优**

ETH Zürich 采用开源工具流实现的 $$34\ \text{mm}^2$$ Linux SoC（Basilisk）在论文中披露了拥塞收敛方法：

  - boot ROM 等高交叉连线密度模块产生严重局部拥塞，全局布线需求一度达到容量的 $$210\%$$；

  - 调整全局布局可布线性超参数，提前触发并加强单元膨胀力度；

  - 通过 `set_global_routing_layer_adjustment` 将最底层两层金属的目标可用容量下调 $$30\%$$，为引脚接入和局部互连留出轨道余量；

  - 结合电源条带优化与局部布线阻挡，boot ROM 峰值需求降至 $$100\%$$，core 利用率从 $$50\%$$ 提升至 $$55\%$$ 且实现零 DRC 违例。

这表明布线拥塞收敛需在 floorplan、PDN、布局密度与全局布线层调整之间协同调参。 来源：P. Sauter 等，arXiv:2405.04257。

{% endhint %}

{% hint style="info" %}
**案例：DREAMPlace 基于 GPU 的数值加速**

几百万规模标准单元的全局布局在每次梯度迭代中均需计算平滑线长梯度与二维 FFT 密度场梯度。DREAMPlace（UT Austin 与 NVIDIA 合作，DAC 2019 最佳论文）指出，解析布局的目标函数定义—梯度反向传播—参数迭代更新计算模式与深度学习训练框架在计算图结构上同构。作者基于 PyTorch 将线长与静电密度梯度封装为定制 GPU 算子，在 ISPD 2005 基准上使用单块 NVIDIA Tesla V100 完成全局布局与合法化，相比多线程 CPU 版本的 RePlAce 取得超过 $$30\times$$ 的加速比且无质量损失。 来源：Y. Lin 等，<em>DREAMPlace: Deep Learning Toolkit-Enabled GPU Acceleration for Modern VLSI Placement</em>，DAC 2019。

{% endhint %}

{% hint style="info" %}
**案例：实测布局密度与利用率对 AES 线长及布线代价的影响**

在 `examples/03_aes_pnr/` 中，固定 Nangate45 平台与相同的 0.82 ns 时钟约束，对约 1.4 万门的 `aes_cipher_top` 改变 core 利用率与布局密度配置（`base` 固定大面积 floorplan、`balanced_adj` 设为 $$55\%$$、`dense_noadj` 设为 $$70\%$$），完整跑至详细布线后得到如下实测对比（数据源见 `examples/results/03_aes_pnr/`）：

| 实验组            |  利用率  |  单元数   | HPWL ($$\mu\text{m}$$) | 绕线长 ($$\mu\text{m}$$) | Iter-0 DRC | 迭代轮次  |
| :------------- | :---: | :----: | :--------------------: | :-------------------: | :--------: | :---: |
| `base`（默认）     | 35.7% | 14 801 |        193 529         |        222 950        |   7 276    | 5 轮归零 |
| `balanced_adj` | 66.8% | 14 328 |        165 524         |        195 932        |   8 686    | 5 轮归零 |
| `dense_noadj`  | 83.3% | 13 954 |        146 015         |        178 373        |   20 871   | 9 轮归零 |

实测现象直接印证了本章的密度权衡原则：(1) <strong>紧凑布局缩短互连</strong>：当最终利用率由 35.7% 提高至 66.8% 再至 83.3% 时，单元间距缩小使布局 HPWL 从 $$193\,529\,\mu\text{m}$$ 降至 $$146\,015\,\mu\text{m}$$（缩短 24.5%），由于互连电容减小，工具在综合/布局阶段需要插入的缓冲器更少，标准单元总数反而由 14 801 降至 13 954。(2) <strong>高密度推高局部布线冲突</strong>：83.3% 利用率虽然线长最短、Core 面积比 `base` 缩小 58.8%，但 TritonRoute 第 0 轮初始 DRC 违例骤增至 20 871 个（为 `base` 的 2.87 倍），需消耗 9 轮高代价迭代才能清零，单次总运行时间从 `base` 的 215 秒翻倍至 515 秒。相比之下，66.8% 利用率的 `balanced_adj` 兼顾了面积、线长与 5 轮快速收敛。

{% endhint %}

{% hint style="success" %}
**动手试试**

运行 `bash examples/03_aes_pnr/run.sh` 复现三组对比，查看 `examples/results/03_aes_pnr/congestion_compare.txt`：

1.  对比 `base` 与 `dense_noadj` 在 `5_1_grt.log` 中 `metal2`、`metal3` 的轨道总需求占可用资源百分比（Usage%），观察利用率突破 80% 后底层金属饱和的速度；

2.  尝试将 `CORE_UTILIZATION` 进一步提高至 80（并设 `PLACE_DENSITY=0.90`），验证详细布线是否出现不可收敛的残余 DRC。

{% endhint %}

{% hint style="danger" %}
**常见误区**

  - <strong>认为布局后时序应与综合一致</strong>：综合采用统计线负载模型，布局后引入物理距离与扇出拓扑信息，时序恶化属正常现象，必须依赖布局后 `repair_design` 修复。

  - <strong>盲目提高目标密度以缩短线长</strong>：过高 $$\rho_t$$ 会引发局部布线拥塞，并耗尽后续 CTS 与时序修复所需空白 site。

  - <strong>将 HPWL 等同于真实布线长度</strong>：多引脚线网真实 Steiner 树长于 HPWL，且拥塞绕线会进一步拉长物理走线。

  - <strong>认为低面积密度必然无拥塞</strong>：交叉开关、MUX 阵列及高引脚密度单元即便在低利用率下仍会占满局部布线轨道。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  布局分为全局布局（连续坐标、允许重叠）、合法化（行/site/电源轨对齐、最小位移去重叠）和详细布局（交换/平移/镜像）。

2.  解析法全局布局通过 Nesterov 梯度法求解光滑 HPWL 吸引与静电泊松密度排斥的平衡；停止条件由箱子溢出率控制，且需保证目标密度 $$\rho_t \ge U_{\text{core}}$$。

3.  时序驱动布局对负余量关键路径加权；可布线性驱动布局通过单元膨胀与 padding 缓解拥塞。

4.  布局后由 `rsz` 执行长线分段插缓冲器（将 $$O(L^2)$$ 延迟降为线性）、尺寸/阈值替换、DRV 修复及高扇出缓冲器树综合；`scan_opt` 按物理坐标重排扫描链以缩短线长（需防范后续 hold 违例）。

5.  OpenROAD 核心流程：`global_placement -skip_io` $$\to$$ `place_pins` $$\to$$ `global_placement` $$\to$$ `estimate_parasitics` $$\to$$ `repair_design` $$\to$$ `detailed_placement` $$\to$$ `optimize_mirroring` $$\to$$ `check_placement`。

{% endhint %}

## 练习

1.  一根线连接 5 个引脚，坐标分别为 (10,20)、(35,12)、(18,40)、(30,33)、(22,15)（单位 µm）。求它的 HPWL。

2.  四个单元 A、B、C、D 排成一行，可选位置为 $$x = 0, 1, 2, 3$$（$$y$$ 都为 0）。线有：A–B、B–C、C–D、A–D。比较顺序 A B C D 和 A B D C 的总 HPWL，哪个更好？有没有更好的？

3.  某区域 6 个箱子，每个 50 µm$$^2$$，目标密度 0.8。各箱子单元面积为 45、30、42、20、48、25 µm$$^2$$。求溢出率。如果全局布局的停止条件是溢出率 $$\le 10\%$$，能停吗？

4.  一根 3 mm 的长线，$$r = 0.8\ \Omega$$/µm，$$c = 0.2$$ fF/µm（示意）。不插缓冲器时线延迟多少？均分成 3 段（插 2 个缓冲器，每个 25 ps）呢？分成 6 段（插 5 个）呢？哪种最好？

5.  一个扫描使能信号要驱动 4000 个扫描触发器，每个缓冲器最多驱动 16 个负载。至少要几级缓冲器？每级多少个？

6.  布局后发现某个 32 位乘法器所在区域严重拥塞，但该区域的密度只有 55%。请分析可能原因，并给出至少三种处理办法。

## 练习答案与讲解

<strong>第 1 题。</strong> $$x$$ 坐标：10、35、18、30、22，最小 10、最大 35，差 25；$$y$$ 坐标：20、12、40、33、15，最小 12、最大 40，差 28。HPWL $$= 25 + 28 = 53$$ µm。 讲解：HPWL 仅取决于外接矩形的四个极值点坐标，对内部引脚数量与分布不敏感。多引脚线网真实 Steiner 树长于 HPWL，商用布局器常对高扇出线网施加修正系数。

<strong>第 2 题。</strong> 顺序 A B C D（A=0，B=1，C=2，D=3）：A–B $$=1$$，B–C $$=1$$，C–D $$=1$$，A–D $$=3$$，共 6。 顺序 A B D C（A=0，B=1，D=2，C=3）：A–B $$=1$$，B–C $$=2$$，C–D $$=1$$，A–D $$=2$$，共 6。 两种一样。这四根线构成环形拓扑（A–B–C–D–A），一维排列下总有至少一条跨距边，总 HPWL 下界为 6。 讲解：(1) 同一线长下界存在多个等价解，需由时序或拥塞指标决胜；(2) 若允许二维布局，将四单元摆成 $$2 \times 2$$ 网格可使每条边长为 1，总 HPWL 降至 4，这说明二维跨行聚类能有效缩短环形互连线长。

<strong>第 3 题。</strong> 上限 $$= 50 \times 0.8 = 40$$ µm$$^2$$。超出：$$45-40=5$$，$$42-40=2$$，$$48-40=8$$，其余不超。溢出量 $$= 5+2+8 = 15$$ µm$$^2$$。总单元面积 $$= 45+30+42+20+48+25 = 210$$ µm$$^2$$。溢出率 $$= 15 / 210 \approx 7.1\%$$，小于 10%，可以停止全局布局。 讲解：剩余 $$7.1\%$$ 溢出由合法化阶段通过邻近移位消除。阈值过大将导致合法化位移剧增并破坏全局优化结果，过小则显著增加全局布局迭代次数。

<strong>第 4 题。</strong> 总电阻 $$R = 0.8 \times 3000 = 2400$$ Ω，总电容 $$C = 0.2 \times 3000 = 600$$ fF。 不插：$$0.5 \times 2400\ \Omega \times 600\ \text{fF} = 720$$ ps。 3 段：每段 1000 µm，$$R=800$$ Ω，$$C=200$$ fF，每段 $$0.5 \times 800\ \Omega \times 200\ \text{fF} = 80$$ ps；总计 $$3 \times 80 + 2 \times 25 = 290$$ ps。 6 段：每段 500 µm，$$R=400$$ Ω，$$C=100$$ fF，每段 20 ps；总计 $$6 \times 20 + 5 \times 25 = 245$$ ps。 6 段最好。再试 8 段：每段 375 µm，每段 $$0.5 \times 300\ \Omega \times 75\ \text{fF} = 11.25$$ ps，总计 $$8 \times 11.25 + 7 \times 25 = 265$$ ps，延时回升。 讲解：总延时 $$720/k + 25(k-1)$$ 在 $$k = \sqrt{720/25} \approx 5.4$$（即 5 或 6 段）附近取最小值。实际工具还需计入驱动器内阻与缓冲器输入电容对最佳间距的修正。

<strong>第 5 题。</strong> 最后一级：$$4000 / 16 = 250$$ 个缓冲器；上一级：$$250 / 16 = 15.6$$，取 16 个；再上一级：$$16 / 16 = 1$$ 个（若信号源驱动能力足够可直接驱动这 16 个）。因此至少两级（$$16 + 250 = 266$$ 个缓冲器），若源端驱动不足则需三级（267 个）。 讲解：逐级向上取整，树深度约为 $$\lceil \log_{16} 4000 \rceil = 3$$。实际综合按物理聚类分簇，并非所有末级缓冲器均满载 16 个负载，缓冲器总数通常略高于理论下界。

<strong>第 6 题。</strong> 可能原因：乘法器部分积生成与压缩树结构内部连线极其密集且跨位交叉多，同时复杂全加器单元引脚密度高，低层金属轨道被引脚接入占满；若邻近宏单元拐角或窄通道则会进一步恶化。$$55\%$$ 的面积利用率并不等价于低布线需求。 处理办法：(1) 在乘法器区域设置部分布局阻挡降低局部密度上限；(2) 启用可布线性驱动布局（单元膨胀）或施加 `set_placement_padding`；(3) 降低全局 `-density`；(4) 优化 floorplan 中周边宏单元通道与朝向；(5) 综合阶段改写乘法器架构（如 Booth 编码或流水线切分）；(6) 通过 `set_global_routing_layer_adjustment` 为低层金属预留容量余量。

## 延伸阅读

  - OpenROAD 文档：Global Placement（`gpl`）、Detailed Placement（`dpl`）、Gate Resizer（`rsz`）、DFT（`dft`），<https://openroad.readthedocs.io>

  - OpenROAD-flow-scripts：<https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts>，`flow/scripts/` 下的布局脚本与 `variables.yaml`

  - C.-K. Cheng 等，<em>RePlAce: Advancing Solution Quality and Routability Validation in Global Placement</em>，IEEE TCAD, 2019

  - J. Lu 等，<em>ePlace: Electrostatics-Based Placement Using Fast Fourier Transform and Nesterov’s Method</em>，ACM TODAES, 2015

  - Y. Lin 等，<em>DREAMPlace</em>，DAC 2019；源码 <https://github.com/limbo018/DREAMPlace>

  - P. Sauter 等，<em>Insights from Basilisk</em>，arXiv:2405.04257
