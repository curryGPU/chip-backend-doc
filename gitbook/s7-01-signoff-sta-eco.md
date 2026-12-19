# 签核时序与 ECO

{% hint style="info" %}
**本课目标**

  - 掌握签核 STA 与实现阶段 STA 在寄生提取、MCMM 场景、SI 串扰及 AOCV/POCV 上的建模差异与相关性收敛方法；

  - 掌握多模式多角（MCMM）场景裁剪原则及流片放行签核标准清单（WNS/TNS、DRV、未约束路径、约束完备性）；

  - 区分时序 ECO、功能 ECO 与仅改金属层 ECO 的物理实现边界、掩模层级影响及迭代收敛判据。

{% endhint %}

布局、时钟树与布线阶段嵌入的时序引擎为保证优化吞吐率，通常采用估算或简化寄生模型、有限工艺角与简化的串扰/偏差模型。流片前必须采用独立且经晶圆厂认证的签核（sign-off）STA 工具执行全场景验证。对于签核暴露的局部违例，设计进入冻结（freeze）阶段后不再全流程重跑，而通过工程变更（ECO，engineering change order）实施局部增量修复。

## 签核收敛闭环与 ECO 掩模层级影响

根据违例性质与设计冻结阶段的不同，ECO 分为三类：仅修改单元尺寸/阈值或插入缓冲器的<strong>时序 ECO</strong>、修改门级逻辑的<strong>功能 ECO</strong>，以及保持底层晶体管不变、仅重制高层金属与通孔掩模的<strong>金属层 ECO</strong>。图 24.1 对比了全层 ECO 与仅改金属层备用单元 ECO 在制造掩模层级与签核闭环上的差异。

![](assets/s7-01-signoff-sta-eco-1.svg)

*图 24.1　全层 ECO 与仅改金属层 ECO 的掩模层级影响及统一签核闭环*

## 签核 STA 与实现阶段 STA 的差异

### 实现阶段 STA 与签核 STA 的建模差异

布局布线工具（Innovus、ICC2、OpenROAD）内部都带一个时序引擎，在优化的每一步都要调用成千上万次。为了速度，它会做简化：用估算的线长代替真实布线、只看少数几个角、不算或简化算串扰。

签核 STA 用的是独立的、经过晶圆厂认证的时序工具，比如 Synopsys PrimeTime、Cadence Tempus。它跑得慢，但每一项都按最严格的方式算。

![](assets/s7-01-signoff-sta-eco-2.svg)

*图 24.2　实现阶段 STA 与签核 STA 的对比*

各关键差异项如下：

1.  <strong>寄生参数</strong>：签核阶段必须读入由签核提取工具（StarRC、Quantus 等）从最终物理版图提取的 SPEF（含高精度耦合电容），而实现工具内部多采用全局布线或查表 RC 估算。

2.  <strong>全工艺角覆盖</strong>：除基础 PVT 角外，每个 PVT 角需与 RC 工艺角正交组合，防止最坏互连延迟或最坏时钟偏斜被遗漏。

3.  <strong>全工作模式</strong>：除正常功能模式外，必须覆盖扫描移位（scan shift）、扫描捕获（scan capture）、内建自测试（MBIST）、低功耗休眠/多频档位（DVFS）等模式及其独立 SDC 约束。

4.  <strong>信号完整性（SI）</strong>：签核必须开启耦合电容串扰分析，计算攻击线翻转导致的增量延迟（delta delay）与毛刺噪声（glitch noise）。

5.  <strong>高阶片上偏差（AOCV / POCV）</strong>：采用基于路径深度与物理距离的 AOCV，或基于统计分布（单元延迟高斯分布 $$\mu, \sigma$$ 按方和根累加）的 POCV，替代实现阶段的统一全局降额系数，在保障收敛安全的同时消除过度悲观。

### 相关性（correlation）

实现阶段 STA 报告时序通过而签核 STA 报违例，两者的偏差称为<strong>相关性偏差</strong>（miscorrelation）。偏差主要源于四方面：内部 RC 估算与签核 SPEF 提取精度差异、延迟计算器对有效电容与波形的处理差异、SI 串扰建模差异以及 OCV 降额模型差异。若相关性偏差过大，实现引擎将基于失真目标优化。工程上通常通过以下手段控制偏差：用签核 SPEF 校准实现工具的寄生缩放系数（RC scaling factors）、对齐两边库的降额与 slew 门限设置，并在实现阶段预留正的时序裕量（如要求实现阶段 WNS $$\ge +10\text{--}20\,\text{ps}$$）。

## 多模式多角（MCMM）

### 场景的组合

将工作模式与工艺角正交组合，每一种组合称为一个<strong>场景</strong>（scenario）；同时针对多模式与多工艺角执行静态时序分析称为 <strong>MCMM</strong>（multi-mode multi-corner）。

![](assets/s7-01-signoff-sta-eco-3.svg)

*图 24.3　MCMM 场景矩阵（示意：哪些格子要查哪种检查，实际以项目的签核规范为准）*

### 算一算场景数

假设一个项目（示意）：

  - 4 种模式：功能、扫描移位、扫描捕获、低功耗；

  - 5 个 PVT 角：如图 24.3；

  - 5 个 RC 角：Cmax、Cmin、RCmax、RCmin、Typical。

全部组合共有 $$4 \times 5 \times 5 = 100$$ 个场景。每个场景在大规模设计上均需数小时计算与百 GB 级内存，因此工程中依据物理极值特征进行场景裁剪（pruning）：setup 检查主要选取慢工艺角配合 Cmax/RCmax；在低电压先进工艺中由于存在<strong>温度反转效应</strong>（temperature inversion，低温下阈值电压 $$V_{th}$$ 升高反而使晶体管变慢），因此慢角需同时覆盖高温（$$125^\circ\mathrm{C}$$）与低温（$$-40^\circ\mathrm{C}$$）。hold 检查主要选取快工艺角配合 Cmin/RCmin（最小数据延迟）及 RCmax（评估最大时钟偏斜）；扫描移位模式频率较低，通常仅检查 hold。经裁剪后保留 20–30 个主导场景。

{% hint style="warning" %}
**关键点**

签核的原则：<strong>每一个可能出现的工作状态，都必须有至少一个场景覆盖它的最坏情况</strong>。删减场景可以，但必须能够从物理极值角度论证被删减的场景不可能比保留场景更差。

{% endhint %}

PrimeTime 支持把多个场景分发到多台机器上同时分析，再汇总结果，这叫 DMSA（distributed multi-scenario analysis）。

## 签核标准清单

签核放行必须满足书面定义的量化<strong>签核标准</strong>（sign-off criteria）。典型检查清单如下（具体门限由项目定义）：

| 检查项                           | 要求                                    | 在哪看                             |
| :---------------------------- | :------------------------------------ | :------------------------------ |
| setup                         | 全部场景 WNS $$\ge 0$$（或 $$\ge$$ 项目规定的余量） | `report_timing -delay_type max` |
| hold                          | 全部场景 WNS $$\ge 0$$                    | `report_timing -delay_type min` |
| 恢复 / 移除时间（recovery / removal） | 异步复位/置位释放满足时序                         | `report_timing`                 |
| 最大转换时间（max transition）        | 没有违例                                  | `report_constraint`             |
| 最大电容（max capacitance）         | 没有违例                                  | `report_constraint`             |
| 最大扇出（max fanout）              | 没有违例（如有约束）                            | `report_constraint`             |
| 最小脉冲宽度（min pulse width）       | 时钟脉冲不能太窄                              | 脉冲宽度检查                          |
| 时钟门控检查                        | 门控使能的 setup/hold 满足                   | 时钟门控检查                          |
| 串扰噪声                          | 毛刺不超过噪声容限                             | 噪声报告                            |
| 未约束的路径                        | 数量为 0，或者都有解释                          | `check_timing`                  |
| 约束本身                          | SDC 已评审，没有可疑的 false path              | 约束检查                            |

几点说明：

  - <strong>WNS 和 TNS</strong>：WNS（worst negative slack）是最差路径的 slack；TNS（total negative slack）是所有违例路径 slack 之和。签核放行看 WNS 是否 $$\ge 0$$，TNS 用于评估违例路径的整体规模。

  - <strong>未约束路径的风险</strong>：未施加时钟或端口延迟约束的路径不参与 STA 检查，报告中亦不会显示违例。因此 `check_timing` 报告中的 `unconstrained endpoints` 必须清零或逐条给出书面豁免说明。

  - <strong>约束错误导致假性收敛</strong>：若误加 `set_false_path` 排除真实关键路径，STA 报告将掩盖实际违例，因此签核前必须审计 SDC 约束完备性与合理性。

{% hint style="info" %}
**案例：项目 tensor\_slice 离签核还有多远**

读 `.eda_staging/tensor_slice/eda.toml`，目标是 `clk_i` 周期 1.25ns（800MHz），角只有一个 `tt_v0p9_25c`。`.eda_staging/tensor_slice_out/summary.json` 记录 DC 综合跑了 17400.9 秒后超时，没有面积和时序结果。项目自己的 `rtl/impl/asic/` 下有用 OpenSTA 做逐端点分析的脚本（`sta_endpoints.tcl`、`sta_modules.py`），我们读到的这些脚本里没有读入 SPEF 的步骤，分析对象是综合后的网表。

对照本章签核要求：该项目当前流程仅处于<strong>综合阶段的静态时序估算</strong>，尚缺少布线后 SPEF 寄生参数、多 PVT/RC 工艺角（当前仅含单一 TT 角）、SI 串扰延迟、快角 hold 检查及多模式（扫描/低功耗）约束。

{% endhint %}

## ECO 的工程意义与分类

### 设计冻结后为何采用增量 ECO

若在签核阶段发现少量（如 50 条）hold 违例而退回综合重跑全流程，将面临三方面工程风险：

  - <strong>迭代周期不可控</strong>：大规模设计从综合到布线完成需数天至数周，无法满足流片时间窗口；

  - <strong>扰动发散（非单调收敛）</strong>：全局重跑会改变全部单元布局与布线拓扑，修复原 50 条违例的同时可能在其他区域引入新的违例，导致收敛振荡；

  - <strong>既有签核作废</strong>：全盘重构会使此前完成的 DRC、LVS、IR drop 与 EM 签核结果全部失效。

因此后端到达签核前阶段必须实行<strong>设计冻结</strong>，后续修正严格限制为局部、增量的 ECO 修改，保持未受影响区域版图与绕线拓扑不变。

### ECO 的三种类型

| 类型      | 目标               | 修改对象        | 影响掩模层                         | 必做关联检查                                                     |
| :------ | :--------------- | :---------- | :---------------------------- | :--------------------------------------------------------- |
| 时序 ECO  | 修 setup/hold/DRV | 单元尺寸、阈值、缓冲器 | FEOL+BEOL（或仅换 $$V_{th}$$/插缓冲） | 寄生提取、签核 STA、DRC/LVS                                        |
| 功能 ECO  | 修逻辑功能缺陷          | 组合/时序门与连线拓扑 | FEOL + BEOL 全层                | <strong>LEC</strong>、时序 ECO、全部物理签核                         |
| 金属层 ECO | 流片后/晶圆暂停后修补      | 高层金属与通孔连接   | 仅指定层及以上 BEOL                  | <strong>LEC</strong>、STA、BEOL DRC/LVS、<strong>XOR</strong> |

## 时序 ECO

### 修 setup：让慢路径变快

和《延迟从哪来，时序违例怎么修》一章讲的方法完全一样，只是改动量很小、很精准：

  - <strong>换大单元</strong>（upsize）：把路径上最慢的门换大一号。

  - <strong>换低阈值单元</strong>（VT swap）：把普通阈值（RVT）的单元换成低阈值（LVT）的同功能同尺寸单元，更快，但漏电更大。好处是<strong>单元大小不变</strong>，不用挪位置。

  - <strong>插缓冲器</strong>：长线中间插缓冲器，或者把一个大扇出拆开。

### 修 hold：让快路径变慢

hold 违例是数据到得<strong>太早</strong>。修法是在路径上<strong>加延迟</strong>：插入专门的延迟单元（delay cell）或缓冲器，或者把单元换小、换成高阈值的。

![](assets/s7-01-signoff-sta-eco-4.svg)

*图 24.4　hold ECO：在过快的路径上插入一个延迟单元（示意数字）*

### Setup 与 Hold 冲突时的路径解耦

插延迟单元修 hold，可能使同一条公共路径上的<strong>另一条</strong>路径 setup 恶化。因此时序 ECO 工具在修复 hold 时必须基于全量 MCMM 场景协同分析，将延迟单元插入修复 hold 且不破坏相邻路径 setup 裕量的位置。

<strong>算例</strong>：一个公共节点 N，经过它的路径 A 的 hold slack 是 $$-12$$ps，路径 B 的 setup slack 是 $$+8$$ps。如果在 N 后面插一个 15ps 的延迟单元：A 的 hold slack 变成 $$+3$$ps，但 B 的 setup slack 变成 $$8-15=-7$$ps，新的违例。正确做法是把延迟插在<strong>只属于 A</strong>、不属于 B 的那一段上，比如 A 的终点触发器 D 端前面。

![](assets/s7-01-signoff-sta-eco-5.svg)

*图 24.5　修 hold 要插在只影响 A、不影响 B 的地方*

### 时序 ECO 命令与增量实现

PrimeTime 提供 ECO 命令：`fix_eco_timing`（按 `-type setup` 或 `-type hold` 修时序，手段包括换单元、插缓冲器）和 `fix_eco_drc`（修最大转换时间、最大电容、噪声等违例）。修完用 `write_changes` 把改动写成一个脚本，交给布局布线工具执行：

``` Tcl
# PrimeTime 中（示意流程）
fix_eco_drc    -type max_transition
fix_eco_timing -type setup
fix_eco_timing -type hold
write_changes -format icc2tcl -output eco_changes.tcl
```

ECO 脚本里是一条条非常具体的修改，比如：

  - 把实例 `u_alu/U123` 从 `NAND2_X1` 换成 `NAND2_X2`；

  - 在线网 `u_ctrl/n45` 上插一个 `BUF_X1`。

布局布线工具读入后，只把新加或变大的单元放到附近的空位上（ECO placement），只重布受影响的线（ECO route），其他一概不动。

## 功能 ECO

### 功能 ECO 的原理与等价性验证

后期验证若发现逻辑缺陷（如状态机控制条件遗漏），直接修改 RTL 并重新综合会重构整个网表，导致既有布局布线与物理签核全部作废。工程上采用以下流程：

1.  前端在 RTL 中修正缺陷生成参考新 RTL（golden RTL）；

2.  后端在<strong>冻结网表</strong>上人工或借助自动工具施加等价的最小拓扑补丁（增删逻辑门、改接连线）；

3.  通过形式等价性检查（LEC，见《物理验证：DRC、LVS 与形式验证》一章）数学证明：<strong>ECO 修正后网表与新 RTL 在全输入空间功能等价</strong>。

![](assets/s7-01-signoff-sta-eco-6.svg)

*图 24.6　功能 ECO：在网表上直接加一个反相器和一个与门（示意）*

商用工具里，Cadence Conformal ECO 和 Synopsys Formality ECO 可以自动比较新旧 RTL 和旧网表，生成最小的网表修改补丁。小的改动也常由工程师手工完成。

### 功能 ECO 后的时序与等价性闭环

功能 ECO 改变了逻辑结构与网络负载，必然扰动路径延迟。因此功能 ECO 必须在完成 LEC 验证后重新提取寄生参数并执行一轮时序 ECO，确保新增逻辑门位置合法、布线无 DRC 违例且不引入新的 setup/hold 违例。

## 只改金属层的 ECO 与备用单元

### 掩模成本结构与晶圆暂停（Wafer Hold）

集成电路光刻制造通常需要数十张掩模，其中前道工艺（FEOL：阱、有源区、多晶硅/金属栅）与中道/底层金属（MEOL、M1–M2）特征尺寸最小，往往需要极紫外光刻（EUV）或多重曝光（SADP/SAQP），单张掩模的非重复性工程费用（NRE）最高且制造周期最长；而高层厚金属间距宽松，掩模成本低、交期短。

若 ECO 仅涉及高层金属与通孔，则底层全部掩模保持不变，仅需重制少量高层掩模。晶圆厂常采用<strong>晶圆暂停</strong>（wafer hold / metal hold）策略：提前完成底层晶体管与低层金属制造，将晶圆停留在指定金属层之前等待测试验证结果；一旦需要功能/偏置修正，仅需更新高层金属掩模即可继续流片，大幅压缩重流片周期与成本。

![](assets/s7-01-signoff-sta-eco-7.svg)

*图 24.7　只改金属层的 ECO：底层掩模保持不变（示意，具体从哪层开始可改由工艺和备用单元决定）*

### 备用单元（Spare Cell）与可编程填充单元

仅改金属层的约束意味着<strong>不能新增、移动或改变任何底层晶体管图形</strong>。为支持逻辑增量修改，布局阶段需在芯片核心区各处均匀预埋<strong>备用单元</strong>（spare cell），包括与非门（NAND）、或非门（NOR）、反相器（INV）、触发器（DFF）与多路选择器（MUX）等。备用单元输入端通过 tie cell 钳位至固定逻辑电平（0 或 1，防止栅极浮空引发亚阈值直通漏电或天线违例），输出端悬空。执行金属层 ECO 时，仅需通过高层金属与通孔将目标区域附近的备用单元接入信号路径即可实现新逻辑功能。

![](assets/s7-01-signoff-sta-eco-8.svg)

*图 24.8　备用单元均匀分布在芯片上（俯视示意）*

备用单元的设计讲究：

  - <strong>种类要全</strong>：常见的与、或、非、触发器、选择器都要有，否则需要的门没有。

  - <strong>分布要匀</strong>：ECO 要用的门必须离修改点近，太远了连线长、时序差。

  - <strong>数量要够但不能太多</strong>：它们占面积、漏电。常见做法是占总单元数的一个小比例，具体由项目经验决定。

还有一类更灵活的方案是采用可编程<strong>门阵列风格 ECO 填充单元</strong>（gate-array ECO filler cell）。此类单元日常填充行内空隙，内部包含未布线连接的成对 PMOS/NMOS 晶体管阵列；金属层 ECO 时仅通过修改 M1/M2 及通孔即可将其内部互连配置为所需的任意基础逻辑门或触发器。

{% hint style="info" %}
**案例：Intel Cougar Point 芯片组的金属层修复**

2011 年 1 月，Intel 公布其 6 系列芯片组（代号 Cougar Point，配套 Sandy Bridge 处理器）存在设计问题：芯片组里部分 3Gb/s SATA 端口会随着使用时间逐渐退化，影响性能甚至功能。Intel 暂停出货，并表示这一问题预计使 2011 年第一季度营收减少约 3 亿美元（InfoWorld 报道）。

按 AnandTech 等媒体的分析报道，问题出在 3Gb/s SATA 时钟电路里的一个晶体管，在偏置电压过高的条件下会随时间、温度和电压逐渐劣化。修复后的 B3 步进（stepping）于 2011 年 2 月中旬开始出货。Intel 在产品变更通知中将该修订描述为一次轻微的金属层修改（minor metal layer change），从而在不改变逻辑功能与规格的前提下消除了寿命退化问题。

和本章的联系：这就是一个典型的<strong>只改金属层的 ECO</strong>，而且是在产品已经量产、出货之后进行的。底层晶体管一张掩模都没改，只通过改金属连线，让出问题的那个晶体管不再承受导致劣化的电压。新的步进号（B2 $$\to$$ B3）正是芯片行业标记这类修订的方式。

来源：AnandTech，<em>The Source of Intel’s Cougar Point SATA Bug</em>，2011；Tom’s Hardware，<em>Intel Shipping Revised Cougar Point Next Week</em>，2011；InfoWorld，<em>Intel finds design flaw in Sandy Bridge chipset</em>，2011。

{% endhint %}

## ECO 的流程与迭代

### 一轮 ECO 要做什么

![](assets/s7-01-signoff-sta-eco-9.svg)

*图 24.9　ECO 的闭环：改动 $$\to$$ 实现 $$\to$$ 提取 $$\to$$ 签核 $$\to$$ 再判断*

为什么改完要重新提取、重新签核？因为 ECO 改动会改变周围：新插的缓冲器挤占了位置、新布的线成了别人的邻居（串扰变了）、换大的单元给前一级加了负载。这些都可能带来<strong>新的违例</strong>。

### 收敛

健康的 ECO 过程，违例数应该一轮比一轮少，几轮之后归零：

![](assets/s7-01-signoff-sta-eco-10.svg)

*图 24.10　ECO 迭代的两种走势（示意）*

若违例数呈现红线所示的振荡态势且无法收敛，说明问题超出局部增量修补的能力边界——可能源于 SDC 约束错误、组合逻辑级数过深或全局布局/时钟树拓扑存在结构性缺陷。此时必须停止 ECO 盲目迭代，回退至约束审查、RTL 流水线切分或全局布局/CTS 阶段重构。

{% hint style="warning" %}
**关键点**

ECO 仅适用于数量有限、分布局部的后期违例；若违例大规模分布或出现振荡发散，应回退至前序物理实现或综合阶段重构。

{% endhint %}

{% hint style="info" %}
**案例：OpenTitan Earl Grey 从 RTL 冻结到量产**

OpenTitan 是 Google、lowRISC 等发起的开源硅信任根（root of trust）项目。2023 年 6 月 16 日，lowRISC 宣布 Earl Grey 分立芯片（第一颗 OpenTitan 流片芯片）达到 <strong>RTL 冻结</strong>（RTL freeze）这一里程碑，合作方包括 Nuvoton 等。2025 年 2 月，Nuvoton 宣布基于 Earl Grey 的量产芯片已开始制造，并计划在当年春季量产。

<strong>RTL 冻结</strong>在业界的一般含义是：自该里程碑起 RTL 不再随意修改，后端以冻结版本为基准推进物理实现；此后暴露的缺陷须经严格评审，并在后期通常以 ECO 形式落到网表与版图上（此处为业界通用流程说明，并非 OpenTitan 公告原文）。从冻结到量产，中间经过的正是本书第三到第七部分讲的全部流程。

来源：lowRISC，<em>OpenTitan’s RTL Freeze: Leveraging Transparency to Create Trustworthy Computing</em>，2023-06-16；CNX Software，<em>Nuvoton introduces the first security chip based on OpenTitan open-source silicon Root of Trust</em>，2025-02-07。

{% endhint %}

{% hint style="info" %}
**案例：端到端时序 ECO 实操——从违例报告到增量收敛（Nangate45 AES）**

以完成布线规划的 Nangate45 `aes_cipher_top`（14 801 个逻辑单元）为例，当在签核阶段引入 $$\pm 5\%$$ OCV 降额与 20 ps 时钟不确定度后，设计在 0.82 ns 周期下暴露出 160 个 setup 违例端点。完整实验脚本见 `examples/05_timing_eco/eco_demo.tcl`。

<strong>第一步：读取修复前最差违例路径</strong>（完整报告见 ）：

    Startpoint: u0.r0.out[25]$_SDFF_PP0_ (rising edge-triggered flip-flop clocked by clk)
    Endpoint:   u0.u3.d[1]$_DFF_P_       (rising edge-triggered flip-flop clocked by clk)
    ---------------------------------------------------------------------------
      0.0000    0.0000   clock clk (rise edge)
      0.1419    0.1419   clock network delay (propagated)
      0.1045    0.2464   u0.r0.out[25]$_SDFF_PP0_/Q (DFF_X1)
      ...                (16 stages of combinational logic + RC interconnect)
                0.9617   data arrival time
      0.8200    0.8200   clock clk (rise edge)
      0.1328    0.9528   clock network delay (propagated)
     -0.0200    0.9328   clock uncertainty
      0.0141    0.9469   clock reconvergence pessimism (CRPR)
     -0.0748    0.8721   library setup time
                0.8721   data required time
    ---------------------------------------------------------------------------
               -0.0896   slack (VIOLATED)

<strong>第二步：执行增量物理 ECO 闭环命令</strong>：

``` Tcl
global_route -start_incremental -allow_congestion
repair_timing -setup -verbose
repair_timing -hold -verbose
detailed_placement
global_route -end_incremental
estimate_parasitics -global_routing
```

<strong>第三步：修复前后量化对比</strong>：

| 评估指标                       |    ECO 修复前     |    ECO 修复后     | 变化幅度                          |
| :------------------------- | :------------: | :------------: | :---------------------------- |
| 逻辑单元数                      |     14 801     |     15 540     | $$+739$$（插入缓冲 692、克隆 53 等）    |
| 逻辑单元面积 ($$\mu\text{m}^2$$) |   18 858.07    |   20 596.38    | $$+9.2\%$$                    |
| 最差 setup slack (WNS)       | $$-0.0896$$ ns | $$-0.0278$$ ns | 改善 $$+61.8$$ ps               |
| 总负裕量 (setup TNS)           |  $$-8.53$$ ns  |  $$-1.13$$ ns  | 违例总量收窄 <strong>86.8%</strong> |
| 最差 hold slack              |  $$+0.07$$ ns  |  $$+0.07$$ ns  | 未产生新 hold 违例                  |
| 估算总功耗 (mW)                 |      47.4      |      52.2      | $$+10.1\%$$                   |

关键工程细节：在布线后执行单元尺寸替换（共放大 1215 个实例）与插缓冲器时，必须用 `global_route -start_incremental / -end_incremental` 与 `detailed_placement` 同步更新合法化位置和布线通道，否则修改后新网表会因缺少对应导线寄生树而无法触发闭环寄生重算；同时从数据可见，当纯靠门尺寸与缓冲已将 TNS 收窄近九成、余下 $$-0.0278$$ ns 属于极限单路径瓶颈时，进一步强攻极易出现面积与功耗边际爆炸，工程上此时会转为与前端协商局部寄存器调整或微调时钟约束。

{% endhint %}

{% hint style="success" %}
**和后端的联系**

签核 STA 过了还不够，版图还必须通过 DRC、LVS 等物理验证，网表必须和 RTL 等价，功耗和 IR/EM 也要签核。下面两章《物理验证：DRC、LVS 与形式验证》《功耗、IR/EM 与可靠性签核》分别讲。每做一次 ECO，这些检查也要跟着重跑。

{% endhint %}

{% hint style="success" %}
**动手试试**

1.  用 OpenSTA 打开一个布完线的小设计，分别用 `report_checks -path_delay max` 和 `-path_delay min` 看 setup 和 hold；再用 `report_check_types -max_slew -max_capacitance -violators` 看 DRV 违例。

2.  在 OpenROAD 里用 `repair_timing -hold` 修 hold，修之前和修之后各统计一次单元数，看看工具插了多少缓冲器。

{% endhint %}

{% hint style="danger" %}
**常见误区**

  - <strong>仅在单一工艺角下签署时序</strong>：hold 违例在慢角下往往被掩盖，必须在快角（FF + Cmin/RCmin/RCmax）下核查。

  - <strong>篡改 SDC 约束以掩盖违例</strong>：约束必须忠实反映电路真实工作条件，严禁滥用 `set_false_path` 消除负 slack。

  - <strong>功能 ECO 后遗漏形式等价性检查</strong>：手工或脚本修改网表极易引入逻辑错误，必须通过 LEC 证明与参考 RTL 等价。

  - <strong>未预埋足够的备用单元</strong>：缺少可用 spare cell 将使仅改金属层 ECO 无法实施，迫使底层掩模全面重制。

  - <strong>在发散的 ECO 循环中无效迭代</strong>：当违例呈现振荡不收敛时应及时定位根因并回退阶段。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  签核 STA 采用独立签核工具、三维/2.5D 提取 SPEF、全量 MCMM 场景、SI 串扰及 AOCV/POCV；实现阶段需控制相关性偏差并预留余量。

2.  MCMM 场景总数 $$=$$ 模式 $$\times$$ PVT 角 $$\times$$ RC 角，裁剪需以覆盖最坏物理极值为前提（含低温温度反转效应）。

3.  ECO 分为时序 ECO（尺寸、$$V_{th}$$、缓冲/延迟）、功能 ECO（改逻辑+必做 LEC）与金属层 ECO（复用 spare cell，底层掩模冻结，支持 wafer hold）。

4.  修 hold 应将延迟插在非共享路径段以避免恶化相邻路径 setup；每轮 ECO 需闭环重跑提取、STA 与物理验证，发散则回退。

{% endhint %}

## 练习

1.  布局布线工具报告 WNS $$= +3$$ps，签核工具报告 WNS $$= -12$$ps。可能的原因有哪些（至少三条）？以哪个为准？

2.  一个设计有 3 种模式、4 个 PVT 角、5 个 RC 角，全部组合有多少场景？如果规定扫描移位模式仅检查 hold 且只在 2 个快 PVT 角下评估，其余模式全查，场景数变成多少？

3.  一条路径 hold slack 为 $$-18$$ps，可用的延迟单元有 DLY1（10ps）、DLY2（20ps）、DLY4（40ps）。插哪个最合适？插完 slack 是多少？如果这条路径的终点所在的另一条路径 setup slack 只有 $$+5$$ps 且共享这段线，应该怎么办？

4.  芯片已经流片，晶圆的底层已经做完、停在 M3 之前。此时发现一个 bug，需要在逻辑里加一个两输入与门和一个反相器。这种修改可能吗？需要什么前提？

5.  签核 ECO 做了 5 轮，违例数分别是 900、600、650、580、700。你会怎么判断，下一步怎么做？

6.  为什么换阈值（VT swap）在时序 ECO 后期特别受欢迎？它的代价是什么？

## 练习答案与讲解

<strong>第 1 题。</strong> 可能的原因：

  - <strong>寄生参数不同</strong>：布局布线工具用内部 RC 估算，签核用签核提取工具的 SPEF，后者通常更精确，耦合电容也更全。

  - <strong>SI</strong>：签核打开了串扰分析，delta delay 让路径变慢；实现工具没算或者算得简化。

  - <strong>角和模式</strong>：签核查了更多的角（比如某个 RC 角），最坏的场景实现阶段根本没看。

  - <strong>OCV 模型</strong>：签核用 AOCV/POCV，和实现阶段的简单降额不同。

  - <strong>延迟计算方法</strong>：两个工具对同一个 RC 网络的延迟计算算法不同。

以<strong>签核工具</strong>为准。这就是相关性问题，实践中要在实现阶段留余量，并尽量让两边的设置一致。

<strong>第 2 题。</strong> 全部：$$3 \times 4 \times 5 = 60$$ 个场景。

扫描移位只在 2 个快 PVT 角下查 hold：$$1 \times 2 \times 5 = 10$$。其余 2 种模式全查：$$2 \times 4 \times 5 = 40$$。合计 $$40 + 10 = 50$$ 个场景。注意这里只是对扫描移位做了删减，另外两个模式的场景数一个没少，而且这 50 个里有的只查 setup、有的只查 hold，实际运行时还可以进一步按检查类型拆分。

<strong>第 3 题。</strong> 需要至少补 18ps。DLY2（20ps）最合适：插完 slack $$= -18 + 20 = +2$$ps。DLY1 只有 10ps 不够；DLY4 40ps 过多，会让 setup 变差 40ps，面积也大。

如果终点处另一条路径共享这段线、setup slack 只有 $$+5$$ps，那么在共享段插 DLY2 会让那条路径 setup 变成 $$5-20=-15$$ps，产生新违例。应该：

  - 把延迟单元插到<strong>只属于 hold 违例路径</strong>的分支上（往路径起点方向找，找到两条路径分叉之前属于 hold 路径独有的段）；

  - 或者组合使用：在独有段插 DLY1，再把独有段上某个单元换小/换高阈值，凑够 18ps；

  - 实在找不到独有段，就要考虑调整时钟（比如有用偏斜），这已经超出普通 ECO 的范围。

<strong>第 4 题。</strong> 有可能，前提是<strong>附近有可用的备用单元</strong>（与门和反相器，或者能组合出这个功能的门，比如 NAND + INV 也能当 AND 用），并且从 M3 往上的金属层有足够的空间把它们连进去。另外，要改的连接本身也只能在 M3 及以上完成：如果某个必须断开的连接在 M2 或 M1 上，而这两层已经做完了，就改不了。这就是为什么金属层 ECO 一般希望改动集中在上层，备用单元的输入输出引脚也最好容易从上层接入。改完要做 LEC、签核 STA、DRC/LVS，全部过了才能发新的金属层掩模。如果附近没有合适的备用单元，就只能重做底层掩模，时间和费用都大幅增加。

<strong>第 5 题。</strong> 900 $$\to$$ 600 有下降，但之后 650、580、700 在 600 上下来回波动，<strong>不收敛</strong>。说明每轮修掉的违例和新产生的违例数量相当，引发了时序违例在相邻路径间转移的振荡效应（ping-pong effect）。

下一步应该停下来分析违例的<strong>特征</strong>，而不是继续第 6 轮：

  - 违例集中在哪些模块、哪些时钟域、哪些终点？是不是同一批路径反复出现？

  - 是 setup 和 hold 在互相冲突吗？如果是，可能时钟树的偏斜有问题。

  - 违例路径的逻辑级数是不是本来就太多？如果是，需要 RTL 层面加流水线。

  - 约束是否合理？有没有漏掉的多周期路径或者不该有的严格约束？

找到根因后，回到相应的阶段（约束、RTL、布局或 CTS）去修，再重新进入签核。

<strong>第 6 题。</strong> 受欢迎的原因：同一功能、同一尺寸的 LVT 单元和 RVT 单元<strong>外形和引脚位置一样</strong>，换过去不用挪位置、不用改布线，对周围几乎没有扰动。在后期 ECO 中，这种零布局扰动特性尤为关键，可避免引发新的布线拥塞、DRC 违例与邻近串扰变化。

代价：低阈值单元的<strong>漏电功耗</strong>明显更大（阈值低，亚阈值漏电流显著上升）。大量换 LVT 会让芯片静态功耗上升。所以项目一般会限制 LVT 单元的比例，只在关键路径上用。反过来，在时序宽松的路径上把单元换成高阈值（HVT），可以降低静态漏电，这也是一种常见的功耗 ECO（参见《功耗、IR/EM 与可靠性签核》一章的多阈值优化部分）。

## 延伸阅读

  - J. Bhasker, R. Chadha，<em>Static Timing Analysis for Nanometer Designs: A Practical Approach</em>，Springer，2009

  - OpenSTA 仓库与文档：<https://github.com/parallaxsw/OpenSTA>

  - lowRISC 新闻：OpenTitan RTL freeze，<https://lowrisc.org/news/>

  - AnandTech，<em>The Source of Intel’s Cougar Point SATA Bug</em>，2011：<https://www.anandtech.com/show/4143>
