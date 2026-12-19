# 后端流程全景

{% hint style="info" %}
**本课目标**

  - 掌握数字芯片 RTL-to-GDS 物理实现主干流程：逻辑综合 $$\to$$ DFT $$\to$$ 布局规划 $$\to$$ 布局 $$\to$$ 时钟树综合 $$\to$$ 布线 $$\to$$ 签核 $$\to$$ GDSII

  - 明确各阶段的输入数据、输出文件（`.v`、`.sdc`、`.lib`、`.lef`、`.def`、`.spef`、`.gds`）及核心优化目标

  - 理解同一信号实体与时序精度随物理信息逐步完善而演进的过程

  - 熟悉数字芯片团队工程分工、主流商用与开源 EDA 工具链，以及多轮迭代与 ECO 收敛机制

{% endhint %}

上一章阐明了晶圆厂如何依据光掩膜组逐层制造晶体管与金属互连。本章从电子设计自动化（EDA）与物理工程视角出发，解析如何将前端交付的寄存器传输级（RTL）代码逐级转换为符合制造规则与时序规格的 GDSII 版图数据。各具体阶段的算法与命令细节将在后续对应章节展开。

## RTL-to-GDS 流程架构与文件交互

图 8.1 展示了从 RTL 代码到 GDSII 版图的全阶段数据交换与收敛迭代架构。左侧输入工艺库与设计约束，主干自上而下逐阶段细化物理与寄生信息，右侧为基于时序、拥塞与物理规则检查的闭环反馈路径。

![](assets/s1-02-flow-overview-1.svg)

*图 8.1　RTL-to-GDS 全流程数据交互与迭代收敛架构（含关键文件格式与典型反馈闭环）*

行业组织划分中，部分公司将逻辑综合归属前端团队，部分归属后端实现团队。物理设计工程师必须深入理解综合阶段生成的网表拓扑与约束，因为综合质量直接决定了后续布局布线的可收敛性。

## 物理实现各阶段输入、输出与核心问题

下面按流程顺序解析 8 个核心阶段的输入数据、输出产物、核心工程问题及物理状态前后对比。

### 第 1 步：逻辑综合（Synthesis）

  - <strong>输入</strong>：RTL 代码（Verilog/SystemVerilog）、时序约束（`.sdc`，定义时钟周期与 IO 边界条件）、标准单元时序库（`.lib`，提供逻辑功能、面积及 NLDM 延迟/功耗模型）。

  - <strong>输出</strong>：门级网表（gate-level netlist，`.v`），由标准单元库实例与信号线网（wire）组成，消除了 `+`、`if`、`always` 等行为级语法。

  - <strong>核心问题</strong>：在满足 `.sdc` 时序要求的前提下，通过布尔化简、工艺映射与驱动强度选择，将 RTL 描述转换为面积与功耗最优的标准单元网表（图 8.2）。

![](assets/s1-02-flow-overview-2.svg)

*图 8.2　逻辑综合：将行为级 RTL 映射为目标工艺标准单元网表*

综合工具基于线负载模型（WLM）或物理感知估算线长，自动执行逻辑重排、缓冲与单元尺寸调整（细节见《逻辑综合原理》一章）。

### 第 2 步：可测性设计（DFT）与扫描链

  - <strong>输入</strong>：门级网表、测试覆盖率及扫描链数量约束。

  - <strong>输出</strong>：插入测试逻辑的网表、扫描链定义协议（如 `.spf`）以及自动测试向量生成（ATPG）激励文件。

  - <strong>核心问题</strong>：芯片制造必然存在随机物理缺陷，而外部封装引脚无法直接观测芯片内部数百万个触发器状态。DFT 通过提高电路可控性与可观性，使晶圆测试（CP）与成品测试（FT）能够筛选出故障芯片。

数字设计最主流的结构化可测性技术是<strong>扫描链</strong>（<strong>scan chain</strong>）：将普通 D 触发器替换为前端带二选一多路选择器（MUX）的扫描触发器（scan flip-flop）。当扫描使能（SE）有效时，所有触发器首尾串联构成长移位寄存器（图 8.3）。

![](assets/s1-02-flow-overview-3.svg)

*图 8.3　扫描链结构：灰色为正常工作数据通路，红色为扫描移位测试通路*

DFT 对物理实现的影响包括两方面：扫描触发器面积及引脚负载大于普通触发器；扫描链逻辑连接顺序应在布局（Placement）完成后执行物理重排（<strong>scan reordering</strong>），依据触发器真实空间坐标就近重连，以避免长距离跨区扫描连线引发布线拥塞。

### 第 3 步：布局规划（Floorplan）

  - <strong>输入</strong>：门级网表、物理库（tech LEF 与 cell LEF）、芯片面积目标及封装引脚位置约束。

  - <strong>输出</strong>：定义芯片裸片轮廓（`DIEAREA`）、标准单元核心区（`CORE`）、宏单元（SRAM 等硬核 IP）摆放坐标、IO 引脚位置、标准单元行（row）以及电源分配网络（PDN）的初始 `.def` 数据库（图 8.4）。

  - <strong>核心问题</strong>：确立物理实现顶层框架。该阶段的宏单元朝向、通道留白与供电网格规划直接决定了后续布线拥塞与电压降（IR drop）上限，规划失误往往无法在布线阶段弥补。

![](assets/s1-02-flow-overview-4.svg)

*图 8.4　布局规划前后对比：确立芯片尺寸、宏单元布局、IO 分布与电源网络*

该阶段的核心控制指标为<strong>初始利用率</strong>（<strong>utilization</strong>），即所有标准单元面积之和占核心区可用面积的比例。典型初始利用率设定在 60%–75%，预留 25%–40% 空间供后续布局阶段插入缓冲器、时序尺寸调整及释放布线通道。利用率过低直接推高硅片成本，过高则极易引发详细布线拥塞失效。细节见《布局规划 Floorplan》与《电源网络与 IR drop》两章。

### 第 4 步：布局（Placement）

  - <strong>输入</strong>：布局规划后的 `.def` 框架、门级网表与 `.sdc` 约束。

  - <strong>输出</strong>：为网表中每个标准单元分配精确合法坐标与朝向（无重叠且对齐标准单元行与 site 格点），输出更新的 `.def` 与网表（图 8.5）。

  - <strong>核心问题</strong>：在时序驱动（timing-driven）和拥塞感知（congestion-aware）目标下，最小化互连线总长（HPWL）并避免局部密度过高导致布线资源枯竭。

![](assets/s1-02-flow-overview-5.svg)

*图 8.5　标准单元布局两阶段：先以连续优化求近似最优解，再离散合法化消除重叠并对齐行格点*

布局执行过程通常包含<strong>全局布局</strong>（global placement，允许单元暂时重叠以求解线长最小化目标）、<strong>合法化</strong>（legalization，将单元离散吸附到合法行与 site 格点上消除重叠）以及<strong>详细布局</strong>（detailed placement，局部交换优化线长）。在此期间工具同步基于 Steiner 树估算线网寄生参数并执行布局后时序优化（换大单元、插缓冲器）。细节见《标准单元布局 Placement》一章。

### 第 5 步：时钟树综合（CTS）

  - <strong>输入</strong>：已完成标准单元布局的设计数据库与 `.sdc` 时钟树约束（目标偏斜、最大转换时间等）。

  - <strong>输出</strong>：从时钟根节点（root）扇出到全部时序单元时钟引脚的多级时钟缓冲器（clock buffer/inverter）树拓扑与布线（图 8.6）。

  - <strong>核心问题</strong>：单时钟网络需驱动数万至数百万个触发器。若直接扇出，庞大电容负载会导致严重压摆率退化（slew 过慢）与巨大的到达时间差异。CTS 通过构建平衡缓冲器网络，在控制插入延迟（insertion delay）与功耗的前提下，使各叶子触发器之间的<strong>时钟偏斜</strong>（clock skew，$$t_{\text{capture}} - t_{\text{launch}}$$）最小化（或实现受控有用偏斜）。

![](assets/s1-02-flow-overview-6.svg)

*图 8.6　时钟树综合（CTS）：将高扇出理想时钟重构为延迟均衡的多级缓冲器树*

CTS 完成后时钟网络被标记为真实传播时钟（propagated clock），此时即可执行包含真实时钟偏斜的时序检查与保持时间（hold）修复。细节见《时钟树综合 CTS》与《时钟：latency、skew、jitter、uncertainty》两章。

### 第 6 步：布线（Routing）

  - <strong>输入</strong>：已完成 CTS 的物理数据库、tech LEF 定义的各金属层首选方向（HV/VH）、轨道间距（pitch）与布线规则。

  - <strong>输出</strong>：全部信号线网在各金属层上的具体几何路径与层间通孔坐标（写入 `.def`），可供寄生提取工具生成 `.spef`（图 8.7）。

  - <strong>核心问题</strong>：在有限的多层金属轨道资源内完成数百万至上亿条信号连接，确保零开路（open）、零短路（short）、零设计规则违例（DRC），并控制耦合串扰与关键路径延迟。

![](assets/s1-02-flow-overview-7.svg)

*图 8.7　布线阶段：将拓扑飞线映射至正交首选方向金属层的布线轨道与通孔上*

布线通常分为两级执行：<strong>全局布线</strong>（global routing，将芯片划分为 GCell 网格分配各层走线容量并评估拥塞溢出 overflow）与<strong>详细布线</strong>（detailed routing，将导线精确落位至离散轨道中心线并执行迷宫寻路与 DRC 修复）。布线结束后，寄生参数提取工具从真实几何版图中计算线网电阻与耦合电容（写入 `.spef`），供精确静态时序分析使用。

### 第 7 步：签核（Signoff）

  - <strong>输入</strong>：布线完成后的版图数据、提取出的寄生网络（`.spef`）以及代工厂认证的签核规则文件。

  - <strong>输出</strong>：涵盖时序、物理规则、电路一致性与电学可靠性的全维度签核报告。

  - <strong>核心问题</strong>：利用精度最高的黄金签核（golden signoff）工具执行流片前全面验证，确保所有维度的违例归零（图 8.8）。

![](assets/s1-02-flow-overview-8.svg)

*图 8.8　流片前签核（Signoff）的五类核心验证维度*

  - <strong>时序签核（Signoff STA）</strong>：在多模式多工艺角（MCMM）与片上偏差（OCV）模型下全面检查所有路径的建立时间与保持时间；

  - <strong>设计规则检查（DRC）</strong>：验证全部几何多边形是否符合代工厂制造公差、最小面积、金属密度及天线效应限制；

  - <strong>版图原理图一致性检查（LVS）</strong>：从 GDSII 版图反向提取晶体管器件与互连网表，与物理设计最终网表执行图同构比对；

  - <strong>电源完整性与电迁移分析（IR/EM）</strong>：校验供电网格压降（IR drop）是否在允许预算内，以及信号与电源金属电流密度是否诱发电迁移（EM）失效；

  - <strong>形式等价性验证（LEC）</strong>：采用数学形式化证明最终物理网表与原始 RTL 在功能逻辑上完全等价。

### 第 8 步：输出 GDSII

全部签核违例清零后，将标准单元、宏单元底版与顶层布线多边形合并（stream-out）导出为二进制 <strong>GDSII</strong>（或更紧凑的 <strong>OASIS</strong>）文件。文件中各图层编号（layer/datatype）严格对应晶圆厂掩膜数据准备（MDP）与光学邻近修正（OPC）的输入规范。

### 各阶段工程参数汇总

| 阶段    | 核心输入                | 核心输出                  | 解决的关键工程问题                |
| :---- | :------------------ | :-------------------- | :----------------------- |
| 逻辑综合  | RTL、`.sdc`、`.lib`   | 门级网表（`.v`）            | 布尔优化与工艺映射，平衡频率与逻辑面积      |
| DFT   | 门级网表                | 扫描链网表、ATPG 向量         | 插入可控可观测试路径以筛选物理缺陷        |
| 布局规划  | 网表、LEF、引脚约束         | 芯片外框、宏位置、PDN（`.def`）  | 确定物理面积、宏单元间距及供电网络架构      |
| 布局    | 规划 `.def`、网表、`.sdc` | 合法化单元坐标（`.def`）       | 最小化线长、控制局部拥塞并优化数据路径时序    |
| CTS   | 布局数据库、时钟约束          | 平衡时钟缓冲器树（`.def`）      | 控制大扇出时钟偏斜（skew）与边沿转换时间   |
| 布线    | CTS 数据库、tech LEF    | 物理走线与通孔（`.def`）       | 在 DRC 合规下完成全连线并满足串扰/时序约束 |
| 签核    | 版图、`.spef`、规则文件     | STA/DRC/LVS/IR/LEC 报告 | 流片前高可信度全维度合规验证           |
| GDSII | 签核通过版图              | `.gds` / `.oas`       | 生成掩膜制造用物理几何数据            |

## 跨阶段实体演化追踪：以 `acc_q[0]` 为例

观察一个具体寄存器信号在流程各阶段的数据表示与约束信息增量，可以直观理解时序分析精度为何逐步提升。假设 RTL 代码中包含如下累加寄存器逻辑（示意片段）：

``` verilog
always @(posedge clk_i)
  acc_q <= acc_q + prod;   // 同步时序累加逻辑
```

追踪第 0 位寄存器信号 `acc_q[0]` 在八个阶段的实体演化，如图 8.9 所示。

![](assets/s1-02-flow-overview-9.svg)

*图 8.9　信号 `acc_q[0]` 在各阶段的数据表示演化（实例名与坐标为示意）*

上述跨阶段演化揭示三项核心工程规律：

  - <strong>命名映射与可追溯性</strong>：RTL 变量名在综合与物理优化后会被重命名为工具生成的实例名（如 `acc_q_reg_0_`），排查时序报告时必须建立网表实例与 RTL 源码之间的对应关系。

  - <strong>信息维度单调递增</strong>：综合确定单元类型，布局确定空间距离，CTS 确定真实时钟到达时间，布线后提取确定实际导线 $$R$$、$$C$$ 与耦合电容。

  - <strong>时序分析随阶段收敛</strong>：由于综合阶段缺乏真实坐标与布线寄生，时序模型早期偏理想或依赖统计估算，因此每个物理阶段完成后均须重新执行静态时序分析以监控违例趋势。

{% hint style="info" %}
**案例：OpenROAD-flow-scripts 真实中间数据库目录**

开源流程 OpenROAD-flow-scripts（ORFS）将上述阶段封装为带编号的自动化步骤。以下为本机使用 ORFS 在 ASAP7 工艺上运行 `fa_recip_iter` 模块后 `results/` 目录的真实产物列表（节选）：

    1_synth.odb      1_synth.sdc        <- 逻辑综合
    2_1_floorplan.odb  2_2_floorplan_macro.odb
    2_3_floorplan_tapcell.odb  2_4_floorplan_pdn.odb  <- 布局规划
    3_3_place_gp.odb   3_4_place_resized.odb  3_5_place_dp.odb  <- 布局
    4_1_cts.odb                                  <- 时钟树综合
    5_1_grt.odb  5_2_route.odb  5_3_fillcell.odb <- 布线与物理填充
    6_final.def  6_final.gds  6_final.spef  6_final.v  6_final.sdc

目录结构与流程阶段严格对应：

  - 阶段 2 细分为尺寸规划（`floorplan`）、宏摆放（`macro`）、阱接触单元插入（`tapcell`）与电源网络构建（`pdn`）；

  - 阶段 3 依次执行全局布局（`gp`）、布局后时序调整（`resized`）与详细布局（`dp`）；

  - 阶段 5 依次完成全局布线（`grt`）、详细布线（`route`）与空隙填充单元插入（`fillcell`）；

  - 阶段 6 导出最终物理网表（`.v`）、版图（`.def`/`.gds`）、寄生参数（`.spef`）与约束（`.sdc`）。

ORFS 默认开源流程未包含扫描链插入，商用工程通常在综合阶段同步完成 DFT 逻辑嵌入。

{% endhint %}

## 芯片研发团队职能分工

大规模集成电路研发通常按领域划分为多个专业职能团队，各岗位的核心职责与跨团队交接接口如图 8.10 及下表所示。

![](assets/s1-02-flow-overview-10.svg)

*图 8.10　数字芯片研发团队职能协同关系*

| 岗位职能   | 核心工程任务                            | 与物理实现的协同接口                           |
| :----- | :-------------------------------- | :----------------------------------- |
| 系统架构   | 确定指令集/微架构、性能与面积预算，选定工艺节点          | 制定目标时钟频率、芯片面积上限与功耗包络                 |
| 前端 RTL | 编写可综合 Verilog/SystemVerilog 代码    | 交付冻结版 RTL；若物理路径无法收敛，配合修改 RTL（如拆分流水级） |
| 功能验证   | 构建测试平台并验证 RTL 功能正确性               | 后端网表变更或时序敏感路径常需配合执行后仿（门级带 SDF 仿真）    |
| DFT 工程 | 插入扫描链、存储器内建自测（MBIST）及生成 ATPG 向量   | 协同物理后端执行扫描链重排与测试功耗控制                 |
| 物理实现   | 执行布局规划、布局、CTS、布线与模块级时序收敛          | 本书核心工程环节，输出合规版图与更新网表                 |
| 签核验证   | 执行全工艺角 STA、功耗/IR/EM、DRC/LVS 及 LEC | 向物理实现团队反馈违例列表并协同制定 ECO 方案            |

在中小型项目或高校科研流片中，往往由单一工程师独立承担综合、物理实现与全部签核任务。

## 主流 EDA 工具链：商用与开源

后端各环节均由专用 EDA 软件支撑。商用工具主要由 Synopsys、Cadence 与 Siemens EDA 三家厂商垄断，而开源社区已构建出功能完整、可独立完成 RTL-to-GDS 流程的工具生态。

| 流程阶段    | Synopsys                              | Cadence / Siemens                 | 开源工具                           |
| :------ | :------------------------------------ | :-------------------------------- | :----------------------------- |
| 逻辑综合    | Design Compiler (DC)、Fusion Compiler  | Genus（Cadence）                    | Yosys（配合 ABC）                  |
| DFT     | TestMAX 系列                            | Modus（Cadence）、Tessent（Siemens）   | OpenROAD 初步扫描链支持               |
| 布局布线    | IC Compiler II (ICC2)、Fusion Compiler | Innovus（Cadence）                  | OpenROAD；iEDA                  |
| 静态时序分析  | PrimeTime                             | Tempus（Cadence）                   | OpenSTA（内置于 OpenROAD）          |
| 寄生提取    | StarRC                                | Quantus（Cadence）                  | OpenRCX（内置于 OpenROAD）          |
| 功耗 / IR | PrimePower、RedHawk-SC                 | Voltus（Cadence）                   | OpenROAD PDN 分析（PSM）           |
| 物理验证    | IC Validator                          | Calibre（Siemens）、Pegasus（Cadence） | KLayout、Magic（DRC），Netgen（LVS） |
| 形式验证    | Formality                             | Conformal（Cadence）                | Yosys 等价性检查                    |
| 版图浏览    | —                                     | —                                 | KLayout、Magic                  |

工具链工程要点如下：

  - <strong>一体化与分立商用工具</strong>：Synopsys Fusion Compiler 将综合与布局布线统一于同一物理数据模型下；ICC2 专注于纯物理布局布线；工作区 `tensor_slice` 默认采用 Design Compiler（`dc`）执行逻辑综合。

  - <strong>签核黄金标准</strong>：Siemens Calibre 长期担任晶圆厂物理验证规则的事实标准，多数代工厂优先发布 Calibre 语法的 DRC/LVS/PEX 规则脚本。

  - <strong>开源生态</strong>：OpenROAD 集成了布局规划、布局、CTS、布线与 OpenSTA 引擎，OpenROAD-flow-scripts（ORFS）将其与 Yosys、KLayout 串联为支持 ASAP7、Nangate45、sky130 等工艺的完整流程；OpenLane 主要面向 sky130；<strong>iEDA</strong> 为国内（鹏城实验室、中国科学院计算技术研究所等）研发的开源物理设计平台。

{% hint style="warning" %}
**关键点**

无论采用商用还是开源平台，物理实现的核心算法阶段（综合、布局规划、布局、CTS、布线、签核）与标准数据接口格式（`.v`、`.sdc`、`.lib`、LEF/DEF、`.spef`、GDSII）高度通用。掌握流程原理与文件语义后，跨工具迁移主要是指令集与调优策略的适配。

{% endhint %}

{% hint style="info" %}
**案例：一生一芯计划与 iEDA 开源流片实践**

中国科学院大学于 2019 年发起一生一芯计划，旨在培养学生从零设计 RISC-V 处理器并完成真实物理流片。据 iEDA 团队发表的论文（Li 等，arXiv:2308.01857）及 ASP-DAC 2024 报告，开源工具链 iEDA 已成功支持多期一生一芯处理器流片：

  - ysyx-03：110 nm 工艺，规模约 70 万门；

  - ysyx-04：110 nm 工艺，规模约 150 万门；

  - ysyx-04：28 nm 工艺，规模约 150 万门。

该实践验证了开源物理实现工具在百万门级、28 nm 工艺节点真实流片中的可行性，同时说明相同的设计流程可在更换 PDK 与标准单元库后直接迁移至不同工艺节点。

{% endhint %}

## 设计收敛与多轮迭代机制

实际物理实现极少单次通过。由于上游阶段的线长、寄生电容与时钟延迟均为估算值，随着物理细节在下游逐步展开，各类违例会触发不同深度的回退迭代（图 8.11）。

![](assets/s1-02-flow-overview-11.svg)

*图 8.11　按违例性质分级的迭代回退路径：问题越晚暴露，返工代价与周期越长*

典型迭代诱因与工程对策如下：

  - <strong>综合线负载失准</strong>：综合阶段缺乏物理坐标，扇出线长与电容估计往往偏乐观；布局后真实半周长线长（HPWL）导致某些路径裕量急剧恶化，需调整过约束（over-constraining）或启用物理感知综合重新映射。

  - <strong>局部布线拥塞</strong>：宏单元通道过窄或高密度组合逻辑（如大型交叉开关、乘法器阵列）引发 GCell 溢出，必须退回布局规划或布局阶段调整宏单元位置、设置布局阻挡（halo）或降低局部密度上限。

  - <strong>大幅度时序违例</strong>：数十 ps 以内的违例通常可通过驱动升级、缓冲器插入与多 $$V_t$$ 替换解决；若关键路径违例达到时钟周期的 20%–30% 以上，则须协同前端设计修改 RTL（如切分组合逻辑插入流水级）。

  - <strong>签核阶段局部违例（ECO）</strong>：签核阶段发现少量路径 hold 违例、微小 setup 违例或个别 DRC 违规，通过工程变更指令（<strong>ECO</strong>）执行最小扰动修改（原地更换等封装不同 $$V_t$$ 单元、插缓冲器或局部绕线），避免推翻整版布局布线结果。

{% hint style="warning" %}
**关键点**

设计收敛的核心策略是尽早暴露结构性瓶颈（shift-left）。在综合、布局规划与布局每个阶段结束后立即审计时序报告、拥塞热图与功耗分布，可避免在耗时的布线与签核后期发生全局返工。

{% endhint %}

{% hint style="info" %}
**案例：Basilisk —— 开源流程多轮迭代调优效果**

Basilisk 是 ETH Zürich 等机构研制的开源 64 位可启动 Linux 的 RISC-V SoC，采用 IHP 130 nm 开放工艺与全开源工具链（Yosys 综合 + OpenROAD 物理实现）完成流片（Sauter 等，arXiv:2405.03523、arXiv:2406.15107）。

该芯片最终硅面积约 $$34\,\text{mm}^2$$，规模约 270 万等效门（2.7 MGE）。论文披露了迭代优化对结果质量（QoR）的显著影响：采用默认基础脚本时主频受限，研究团队通过多轮综合映射与物理流程调优，在典型工艺角下将时钟频率<strong>提升至初始基准的 2.3 倍</strong>（达 77 MHz），同时将<strong>逻辑面积缩减至原来的 $$1/1.6$$</strong>。流片回片实测在标称 1.2 V 下稳定运行于 62 MHz，升压至 1.64 V 时可达 102 MHz，定量印证了电源电压提升对门延迟的改善效果。

{% endhint %}

{% hint style="success" %}
**和后端的联系**

curryGPU 工作区中的脚本架构直接体现了大设计的迭代分治思想：`tensor_slice` 在使用 Synopsys Design Compiler 单体综合 17400.9 s（近 5 小时）后触发超时限制而未输出面积与时序报告（见 `summary.json`）。与此同时，项目 `rtl/impl/asic/flow.py` 实现了模块化拆解流程，将大型 RTL 按子模块拆分后分别调用 Yosys 映射与静态时序分析，并依据历史耗时调度并行任务。这种层次化拆解能够把耗时数小时的单体大迭代转化为可快速定位瓶颈的并行小迭代。

{% endhint %}

## 典型物理设计工程周期

中等规模子系统（数百万等效门）从早期 RTL 交付到完成流片签核的典型工程周期如图 8.12 所示，各阶段在时间轴上存在显著重叠。

![](assets/s1-02-flow-overview-12.svg)

*图 8.12　数百万门级模块物理实现工程周期示意（各阶段伴随 RTL 迭代并行重叠）*

工程进度安排要点：

  - <strong>早期试跑（Trial Run）</strong>：在 RTL 尚未完全冻结前，物理团队即利用早期版本开展综合与布局规划试跑，提前核实宏观面积、宏单元通道及电源压降瓶颈。

  - <strong>签核与 ECO 占比高</strong>：全工艺角静态时序签核、物理 DRC/LVS 清理及多轮 ECO 收敛通常占据整体物理周期的三分之一以上。

  - <strong>层次化集成</strong>：超大规模 SoC 采用自底向上（bottom-up）层次化实现，各子模块先完成内部时序与 DRC 收敛，随后作为硬核宏单元在顶层完成总线连接与全芯片签核。

{% hint style="danger" %}
**常见误区**

  - <strong>误区一：将 RTL-to-GDS 视为单向线性流程</strong>。真实工程中每步均需依据时序和拥塞反馈进行多轮局部回退与参数调优。

  - <strong>误区二：盲目采信综合阶段时序报告</strong>。综合未考虑真实物理距离与详细布线耦合电容，布局布线后时序通常恶化，必须在各物理阶段持续跟踪 WNS/TNS。

  - <strong>误区三：低估物理实现的工程权衡复杂度</strong>。后端设计需要综合运用电路延时物理、约束建模与拥塞缓解策略，在时序、功耗、面积与可制造性之间寻找最优可行解。

  - <strong>误区四：忽视签核的非时序维度</strong>。即便 STA 全部通过，任何一项 DRC、LVS、IR/EM 或 LEC 违例均会直接阻断流片放行。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  主干流程：RTL $$\to$$ 综合（`.v`）$$\to$$ DFT（扫描链）$$\to$$ 布局规划（尺寸/宏/PDN）$$\to$$ 布局（合法坐标）$$\to$$ CTS（平衡时钟树）$$\to$$ 布线（走线/`.spef`）$$\to$$ 签核（STA/DRC/LVS/IR/LEC）$$\to$$ GDSII。

2.  信号实体信息随阶段逐级细化（逻辑类型 $$\to$$ 物理坐标 $$\to$$ 时钟网络 $$\to$$ 真实寄生 $$R, C$$），驱动时序分析逐步逼近硅片真实行为。

3.  商用工具（Synopsys、Cadence、Siemens）与开源工具（Yosys、OpenROAD、iEDA、KLayout）遵循相同流程语义与标准交换文件格式。

4.  依据违例量级分级闭环：数 ps 局部违例采用 ECO；拥塞退回布局/布局规划；大规模关键路径违例回溯综合或 RTL 架构修改。

{% endhint %}

## 练习

1.  按依赖顺序列出 RTL-to-GDS 流程的 8 个主要阶段，并精确说明各阶段解决的核心工程问题。

2.  分别指出以下文件在主干流程中的生成阶段及主要用途：(a) 门级网表 `.v`；(b) 包含全部标准单元合法坐标但尚未布线的 `.def`；(c) 寄生参数文件 `.spef`；(d) 二进制文件 `.gds`。

3.  结合延时公式 $$t_d \approx R \cdot C$$，分析为何不能由单一驱动门直接将时钟端口扇出连接至数万个触发器，并说明 CTS 如何同时解决转换时间与偏斜问题。

4.  某设计在综合后最差时序裕量（WNS）为 $$+20\,\text{ps}$$，布局后变为 $$-60\,\text{ps}$$，详细布线后变为 $$-85\,\text{ps}$$。解释该时序退化机制，并说明预防此类退化的早期控制措施。

5.  签核阶段发现以下三类问题：(a) 3 条路径存在 $$3\text{--}5\,\text{ps}$$ 的 hold 违例；(b) 某局部区域因单元密度过高产生上千条 DRC 短路违例；(c) 某关键路径存在 $$400\,\text{ps}$$ setup 违例（时钟周期 $$1.25\,\text{ns}$$）。分别制定处理策略与对应回退阶段。

6.  评估以下命题的合理性与工程局限：掌握开源 EDA 工具后迁移至商用工具只需记忆命令名称差异。

## 练习答案与讲解

<strong>第 1 题</strong>

按依赖顺序排列的 8 个阶段：

1.  逻辑综合：将行为级 RTL 布尔优化并映射为目标工艺标准单元门级网表，满足频率与面积目标；

2.  可测性设计（DFT）：插入扫描链等测试电路结构，实现制造缺陷的自动化向量检测；

3.  布局规划（Floorplan）：确立芯片边界、宏单元坐标、IO 引脚排布及电源分配网络（PDN）；

4.  布局（Placement）：确定所有标准单元合法物理坐标，最小化线长、抑制拥塞并优化路径时序；

5.  时钟树综合（CTS）：构建多级平衡时钟缓冲器网络，将时钟偏斜与转换时间控制在预算范围内；

6.  布线（Routing）：在合规金属层轨道上完成所有信号与电源的物理金属与通孔连接；

7.  签核（Signoff）：利用黄金标准工具全面验证 STA、DRC、LVS、IR/EM 与 LEC 等价性；

8.  输出 GDSII：合并全部几何图层并导出制造用二进制版图文件。

该顺序遵循物理约束逐步收紧的工程依赖：综合先行确定逻辑拓扑，DFT 嵌入测试结构后，布局规划先划定物理外框与大尺度宏/供电框架，随后放置小尺寸标准单元；CTS 先于普通信号布线执行，确保最关键的时钟网络优先获得低阻平衡的布线资源。

<strong>第 2 题</strong>

(a) 门级网表 `.v` 最初由综合与 DFT 阶段输出，但在后续布局优化、CTS 与 ECO 插入缓冲器或替换单元后均会同步更新，LVS 与 LEC 签核使用的是最终物理网表；(b) 包含全部标准单元合法坐标但无走线的 `.def` 由布局（Placement）阶段输出（布局规划输出仅含芯片外框、宏单元与 PDN）；(c) `.spef` 由布线后寄生提取工具生成，记录金属线与通孔的电阻及对地/耦合电容；(d) `.gds` 在全部签核通过后导出，作为光掩膜制造输入。

<strong>第 3 题</strong>

数万个触发器时钟引脚输入电容与长距离金属布线电容之和极为庞大。依据 $$t_d \approx R_{\text{on}} C_{\text{total}}$$，单一驱动器有限的导通电阻无法快速对超大电容充放电，导致时钟边沿严重退化（slew 极大）、插入延迟剧增；此外近端与远端触发器之间的 $$RC$$ 路径差异巨大，产生不可接受的时钟偏斜（skew），破坏同步时序约束。CTS 通过分级扇出缓冲器树，使每级驱动器仅承担有限扇出电容以维持陡峭边沿，同时平衡从时钟根到各叶子触发器的总延迟使 skew 趋近于零。

<strong>第 4 题</strong>

裕量从 $$+20\,\text{ps}$$ 逐级恶化至 $$-85\,\text{ps}$$ 反映了物理寄生信息由理想估计向真实几何的逼近过程：综合阶段线长模型忽略真实坐标与拥塞绕线，通常过于乐观；布局后单元实际间距暴露了跨模块长线延迟，导致裕量跌至 $$-60\,\text{ps}$$；详细布线后因绕开阻挡、多层通孔串联电阻以及相邻线耦合电容（串扰），进一步使裕量跌至 $$-85\,\text{ps}$$。

早期控制措施应从综合阶段启动：综合时通过增加合理的时钟不确定度（clock uncertainty）或过约束预留物理实现余量，并在布局规划阶段合理摆放交互密集的模块与宏单元以缩短跨区连线。

<strong>第 5 题</strong>

(a) $$3\text{--}5\,\text{ps}$$ 的 hold 违例量级极小，属于典型签核 ECO 问题，无需回退主流程，直接在违例路径局部插入延迟缓冲器即可修复；(b) 局部密度过高导致的成片 DRC 拥塞无法通过布线器单独绕线解决，必须退回布局阶段（通过设置局部密度上限 max density 或局部布局阻挡）甚至布局规划阶段重新分配空间通道；(c) $$400\,\text{ps}$$ setup 违例高达时钟周期（$$1.25\,\text{ns}$$）的 32%，超出后端尺寸调整的物理极限，必须退回前端 RTL 阶段切分组合逻辑（增加流水线级数）或重新评估架构与频率指标。

<strong>第 6 题</strong>

该命题在流程理论与标准接口层面成立：两类工具均遵循一致的物理阶段划分与工业标准格式（`.v`、`.sdc`、`.lib`、LEF/DEF、`.spef`、GDSII），时序与物理约束概念完全相通。然而工程实践中存在显著差异：(1) 商用工具在拥塞预测、并发时序优化及增量物理合成算法上通常具备更优的 QoR；(2) 代工厂认证的签核规则脚本（如 Calibre DRC/LVS/PEX deck）在先进工艺中通常仅提供商用验证格式；(3) 先进节点（如 FinFET 多重曝光、EM/IR 耦合分析）大量依赖商用工具专属特性；(4) 工具脚本调优策略与报告诊断经验仍需针对具体软件重新积累。

## 延伸阅读

  - OpenROAD 项目文档：openroad.readthedocs.io；OpenROAD-flow-scripts 仓库：<https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts>。

  - T. Ajayi 等, <em>Toward an Open-Source Digital Flow: First Learnings from the OpenROAD Project</em>, DAC 2019。

  - Yosys 手册：yosyshq.readthedocs.io；OpenLane 文档：openlane.readthedocs.io。

  - X. Li 等, <em>iEDA: An Open-Source Intelligent Physical Implementation Toolkit and Library</em>, arXiv:2308.01857。

  - Sauter 等, <em>Basilisk: Achieving Competitive Performance with Open EDA Tools on an Open-Source Linux-Capable RISC-V SoC</em>, arXiv:2405.03523。

  - Synopsys Fusion Compiler 技术白皮书：synopsys.com（Implementation and Signoff 栏目）。
