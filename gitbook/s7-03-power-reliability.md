# 功耗、IR/EM 与可靠性签核

{% hint style="info" %}
**本课目标**

  - 掌握动态功耗（翻转功耗 $$\alpha C V_{DD}^2 f$$、短路功耗）与静态漏电功耗（亚阈值/栅极/结漏电）的物理机理及估算方法；

  - 理解翻转率与静态概率的获取途径（vectorless、SAIF 与 VCD 的适用边界）及标准功耗分析流程；

  - 掌握 IR drop、电迁移（EM）Black 方程、热阻模型及器件老化（NBTI/HCI/TDDB）之间的电—热—可靠性物理耦合与签核方法；

  - 掌握时钟门控、Multi-$$V_{th}$$、电源关断（UPF）及 DVFS 等低功耗技术的物理机制、代价与签核约束。

{% endhint %}

签核阶段除验证功能、几何与时序外，还必须完成功耗与物理可靠性签核。高功耗不仅受限于封装散热与电源网络（IR drop）压降裕量，更会通过焦耳热触发漏电正反馈、按指数律加速金属互连电迁移（EM）失效与栅介质/界面老化（NBTI/HCI/TDDB），最终在流片量产后的服役期内引发功能或时序失效。

## 功耗、热效应与物理可靠性的耦合机制

功耗、电源完整性、热效应与器件可靠性并非孤立问题，而是通过电—热—材料物理方程紧密耦合的闭环系统（图 26.1）。动态与漏电功耗转化为焦耳热使结温升高；温度上升不仅指数级推高亚阈值漏电（可能诱发热失控），还同步加速遵守 Arrhenius 规律的电迁移退化与 NBTI 老化；而 PDN 压降与 $$\Delta V_{th}$$ 漂移最终共同表现为门延迟退化与时序裕量收缩。

![](assets/s7-03-power-reliability-1.svg)

*图 26.1　功耗、结温与电—热—可靠性物理耦合关系*

## 功耗从哪里来

### 动态功耗之一：翻转功耗

《延迟从哪来，时序违例怎么修》一章已经见过这个公式。一个门的输出从 0 翻到 1，电源通过 PMOS 给负载电容 $$C$$ 充电；从 1 翻到 0，电容通过 NMOS 放电到地。一次完整的充放电周期从电源取走的能量为 $$C V_{DD}^2$$。

![](assets/s7-03-power-reliability-2.svg)

*图 26.2　翻转功耗：充电时从电源取能量，放电时把能量变成热*

整个芯片的翻转功耗：

{% hint style="warning" %}
**关键点**

$$
P_{\text{翻转}} = \alpha \cdot C \cdot V_{DD}^2 \cdot f
$$

 $$\alpha$$：<strong>翻转率</strong>（activity factor），平均每个时钟周期有多大比例的节点完成一次充放电；$$C$$：所有节点的电容总和；$$V_{DD}$$：电源电压；$$f$$：时钟频率。

{% endhint %}

（有的书把一次 0$$\to$$1 和一次 1$$\to$$0 各算半次，公式里多一个 $$\frac{1}{2}$$，这只是翻转率定义方式的不同，本书采用上面的写法。）

<strong>算例（示意数字）</strong>：一个模块有 100 万个节点，平均每个节点电容 2fF，$$V_{DD}=0.9$$V，$$f=800$$MHz，翻转率 $$\alpha=0.1$$： 

$$
P = 0.1 \times (10^6 \times 2\,\text{fF}) \times 0.9^2 \times 800\,\text{MHz}
  = 0.1 \times 2\,\text{nF} \times 0.81 \times 8\times10^8 \approx 0.13\,\text{W}
$$

 注意时钟网络：时钟每个周期翻转两次（上升与下降各一次），$$\alpha=1$$（按本书定义），而且时钟树驱动着所有触发器，电容很大。所以时钟网络往往占动态功耗的相当大一部分，这是后文采用时钟门控能够显著降功耗的原因。

### 动态功耗之二：短路功耗

输入从 0 缓缓升到 1 的过程中，有一小段时间输入电压在中间：PMOS 还没完全关，NMOS 已经开始导通，电源到地之间短暂地有一条直通路径，电流直接从 VDD 流到 GND，这就是<strong>短路功耗</strong>（short-circuit power）。

![](assets/s7-03-power-reliability-3.svg)

*图 26.3　短路电流只出现在输入的过渡期间：输入转换越慢，过渡越长，短路功耗越大*

短路功耗和输入的<strong>转换时间</strong>（transition / slew）有关：转换越慢，两管同时导通的时间越长。这就是 SDC 和库里要设最大转换时间（max transition）的原因之一。在合理设计的电路里，短路功耗通常只占动态功耗的一小部分。单元库（Liberty）中的内部功耗（internal power）查找表按输入转换时间与输出负载电容二维索引，统一表征单元内部节点充放电与短路电流所消耗的能量。

### 静态功耗：漏电

晶体管关断时并不是完全不导电，总有微小的<strong>漏电流</strong>（leakage current）。主要有：

  - <strong>亚阈值漏电</strong>（subthreshold leakage）：栅压低于阈值时，源漏之间仍有微弱电流。它随阈值电压 $$V_{th}$$ 降低和温度升高<strong>呈指数增长</strong>，是最主要的部分。

  - <strong>栅极漏电</strong>（gate leakage）：电子穿过极薄的栅氧化层（隧穿）。

  - <strong>结漏电</strong>：源漏和衬底之间的 PN 结反向漏电。

![](assets/s7-03-power-reliability-4.svg)

*图 26.4　漏电随温度指数上升，低阈值单元漏电更大（趋势示意，不是任何工艺的数据）*

漏电功耗与亚阈值指数物理依赖： 

$$
P_{\text{漏电}} = V_{DD} \times I_{\text{漏电总和}}, \qquad I_{\text{sub}} \propto \frac{W}{L} \exp\!\left(\frac{V_{GS} - V_{th}}{n V_T}\right),\quad V_T = \frac{kT}{q}
$$

 它<strong>只要上电即持续存在</strong>。随着工艺节点微缩，电源电压 $$V_{DD}$$ 降低迫使阈值电压 $$V_{th}$$ 同步下调以维持驱动电流，导致亚阈值漏电在总功耗中的占比显著抬升；对于长待机设备，静态漏电往往主导电池续航。

### 三者合起来

$$
P_{\text{总}} = \underbrace{P_{\text{翻转}} + P_{\text{短路}}}_{\text{动态功耗}} + \underbrace{P_{\text{漏电}}}_{\text{静态功耗}}
$$

![](assets/s7-03-power-reliability-5.svg)

*图 26.5　不同场景下功耗组成差别很大（纯示意，比例因工艺、设计和工作负载而异）*

## 翻转率：功耗分析最难拿准的输入

### 为什么关键

公式里的 $$C$$ 可以从网表和 SPEF 算出来，$$V_{DD}$$ 和 $$f$$ 是已知的。最难拿准的是翻转率 $$\alpha$$：它取决于芯片<strong>在跑什么程序、处理什么数据</strong>。同一颗 GPU，跑矩阵乘法时乘法器满负荷翻转，空闲时几乎不动。翻转率差 10 倍，功耗就差将近 10 倍。

![](assets/s7-03-power-reliability-6.svg)

*图 26.6　8 个周期里：A 翻转 6 次，B 翻转 1 次，C 翻转 0 次。翻转率分别约为 6/8、1/8、0*

功耗工具里常用两个量描述一个信号：

  - <strong>翻转率</strong>（toggle rate）：单位时间（或每个周期）内翻转的次数；

  - <strong>静态概率</strong>（static probability）：信号为 1 的时间占比。它影响漏电（有的单元在输出为 1 和为 0 时漏电不同）。

### 翻转率从哪来

1.  <strong>无向量估计</strong>（vectorless）：不跑仿真，给输入端口设一个默认翻转率（比如每周期 0.1 到 0.2，示意），工具沿着逻辑往后传播估算。快，但不准，适合早期估算。

2.  <strong>基于仿真</strong>：用真实的测试程序跑门级（或 RTL）仿真，记录每个信号的翻转情况，交给功耗工具。准，但仿真慢，而且结果只代表这一段测试程序。

仿真结果有两种常见文件格式：

|      | VCD（Value Change Dump）                | SAIF（Switching Activity Interchange Format） |
| :--- | :------------------------------------ | :------------------------------------------ |
| 记录什么 | 每个信号<strong>每一次</strong>变化的时间和新值      | 每个信号的<strong>统计量</strong>：翻转次数、为 0/1/X 的总时间 |
| 文件大小 | 很大（大设计长仿真可达 GB 级）                     | 小得多                                         |
| 能做什么 | 平均功耗，也能看<strong>随时间变化</strong>的功耗、找峰值 | 平均功耗                                        |
| 来源   | Verilog 标准（IEEE 1364）定义               | 最初由 Synopsys 提出的开放格式                        |

VCD 保存完整的离散时间波形序列（记录每个信号每次跳变的时间戳与逻辑值），可按时钟周期切片提取瞬时峰值电流，是动态 IR drop 仿真的必备输入；SAIF 仅存储各信号在指定仿真窗口内的跳变总次数与 $$T_0/T_1/T_X$$ 驻留时长统计量，体积比 VCD 小 2–3 个数量级，适用于快速评估平均功耗与静态 IR drop。

## 功耗分析流程

![](assets/s7-03-power-reliability-7.svg)

*图 26.7　功耗分析的输入和输出*

商用工具有 Synopsys PrimePower、Cadence Voltus 等。开源方面，OpenSTA 支持读取 VCD 与 SAIF 翻转率活动文件（其 README 明确列出了 `VCD power activities` 与 `SAIF power activities` 功能），OpenROAD 的 `report_power` 即基于该引擎。

{% hint style="info" %}
**案例：用 Verilator + OpenROAD 做基于 SAIF 的功耗分析**

Antmicro 在 2025 年的一篇技术博客里演示了完整的开源功耗分析流程：用 ASAP7 单元库的一个 8 位计数器为例，先让 Verilator 仿真时直接输出 SAIF（编译时加 `–trace-saif`，测试平台里用 `VerilatedSaifC` 类记录），再在 OpenROAD 里读入布线后的设计和 SAIF 报告功耗。博客给出的关键步骤是：

``` Tcl
read_liberty $f            ;# 逐个读入单元库
read_db 5_route.odb        ;# 布线后的设计
read_sdc constraint.sdc
read_saif -scope counter_tb/counter sim.saif
report_power
```

`-scope` 指明 SAIF 里哪一层层次对应被分析的设计（测试平台 `counter_tb` 里例化的 `counter`）。博客特别强调，SAIF 比 VCD 小得多，设计一大差别就是 kB 和 GB 的量级。它报告的结果里，内部功耗（internal power）是这个小计数器的主要部分。

来源：Antmicro 博客，<em>Power estimation in OpenROAD using the SAIF wave format in Verilator</em>，2025 年 7 月。

{% endhint %}

## IR drop 与 EM 签核

### IR drop 签核

《电源网络与 IR drop》一章讲过：电源网络有电阻，电流流过就有压降，单元实际拿到的电压比标称值低，于是变慢。签核时要分析：

  - <strong>静态 IR drop</strong>：用平均功耗算出每个单元的平均电流，求解电源网络的电阻网络，得到每个点的平均压降。

  - <strong>动态 IR drop</strong>：用基于时间的翻转信息（VCD 或工具生成的最坏翻转场景），看某个瞬间大量单元同时翻转时的瞬时压降。它通常比静态的大得多，也更容易出问题，因为局部的去耦电容和封装电感都参与进来。

![](assets/s7-03-power-reliability-8.svg)

*图 26.8　IR drop 分布图（示意）：电源从四周的焊盘进来，远离焊盘的中部和大功耗模块附近压降最大*

签核标准一般规定最大压降不得超过标称 $$V_{DD}$$ 的一定百分比。例如项目规定 5%（示意），$$V_{DD}=0.9$$V 时对应限值为 45mV。在图 26.8 里，中间偏右的热点接近 60mV，超标了，需要在那里加密电源条带、加去耦电容，或者把高功耗单元分散开。

另一种更直接的签核方式是<strong>带 IR drop 的时序分析</strong>：把每个单元实际拿到的电压反标给 STA，看时序是否仍然满足。

商用的电源完整性签核工具有 Cadence Voltus、Ansys RedHawk-SC 等。OpenROAD 有 PDNSim 模块，命令 `analyze_power_grid` 可以做静态 IR 分析，加 `-enable_em` 选项还能报告每段电源网格的电流用于 EM 检查：

``` Tcl
set_pdnsim_net_voltage -net VDD -voltage 0.9
analyze_power_grid -net VDD -vsrc vsrc.loc -enable_em -em_outfile em.rpt
```

### EM：电迁移

<strong>电迁移</strong>（electromigration，EM）：金属互连中的传导电子在高电流密度下与金属晶格离子发生动量传递（电子风效应，electron wind force），驱使金属原子沿电子流方向（与常规电流方向相反）发生质量迁移。长期累积将造成两类物理损伤：

  - 原子被推走的地方形成<strong>空洞</strong>（void），导线变细，电阻变大，最后可能完全断开；

  - 原子堆积的地方形成<strong>小丘</strong>（hillock），可能顶破绝缘层，和旁边的线短路。

![](assets/s7-03-power-reliability-9.svg)

*图 26.9　电迁移：原子被电子流推走，上游留下空洞，下游堆出小丘（示意）*

导线寿命常用 <strong>Black 方程</strong>描述： 

$$
\text{MTTF} = A \cdot J^{-n} \cdot \exp\!\left(\frac{E_a}{kT}\right)
$$

 MTTF 是平均失效时间，$$J$$ 是电流密度（电流除以导线截面积），$$n$$ 通常取 1 到 2 左右，$$E_a$$ 是激活能，$$k$$ 是玻尔兹曼常数，$$T$$ 是绝对温度。它告诉我们两件事：

1.  <strong>电流密度越大，寿命越短</strong>。$$n=2$$ 时，电流密度加倍，寿命变成 $$1/4$$。

2.  <strong>温度越高，寿命越短</strong>，而且是指数关系。

<strong>算例</strong>：取 $$E_a = 0.9$$eV（示意值），$$k = 8.617\times10^{-5}$$eV/K，比较 105°C 和 125°C 下的寿命： 

$$
\frac{\text{MTTF}_{105}}{\text{MTTF}_{125}}
= \exp\!\left[\frac{E_a}{k}\left(\frac{1}{378.15} - \frac{1}{398.15}\right)\right]
= \exp\!\left(10444 \times 1.328\times10^{-4}\right) = e^{1.387} \approx 4.0
$$

 温度只高了 20°C，寿命缩短到约四分之一。

<strong>EM 签核要查什么</strong>：PDK 给出每层金属、每种通孔在一定温度下允许的最大电流密度（或直接规定每微米线宽允许的最大电流 mA/$$\mu$$m）。签核工具算出每段导线、每个通孔的电流，和限值比较。分两类：

  - <strong>电源网络 EM</strong>：电流单向、持续，看平均电流（DC）。电源条带太窄、通孔太少的地方容易超标。

  - <strong>信号线 EM</strong>：电流来回双向，具有一定自愈（self-healing）效应，主要考察有效值（RMS）电流与峰值电流。驱动强、负载大、翻转率高的线网（如时钟主干）风险最高。

修复手段包括加宽导线、增加冗余通孔（阵列孔）、将高电流线网迁移至较厚的高层金属、降低驱动强度或拆分负载。此外，对于较短的互连线段，金属两端应力梯度产生的反向力学回流（back-stress）会抵消电子风力；当电流密度与线长乘积低于工艺特定的 <strong>Blech 临界值</strong> $$(J \cdot L)_c$$ 时，该线段可视为不发生 EM 失效（Blech immortal）。

## 热阻模型与热失控机制

功耗最终都变成了热。芯片的温度可以粗略估算： 

$$
T_{\text{结}} = T_{\text{环境}} + P \times \theta_{ja}
$$

 $$\theta_{ja}$$ 是从芯片结（junction）到环境（ambient）的<strong>热阻</strong>（单位 °C/W），由封装、散热器、风扇等决定。

<strong>算例（示意数字）</strong>：环境 35°C，芯片功耗 20W，封装加散热的热阻 2.5°C/W： 

$$
T_{\text{结}} = 35 + 20 \times 2.5 = 85\,\text{°C}
$$

 如果功耗升到 30W：$$35 + 30\times2.5 = 110$$°C，可能就超过工艺允许的最高结温了。

![](assets/s7-03-power-reliability-10.svg)

*图 26.10　芯片散热路径（剖面示意）*

如图 26.1 所示，温度升高通过物理场耦合对多项指标产生级联放大效应：

  - 温度升高 $$\to$$ 漏电指数上升 $$\to$$ 功耗更大 $$\to$$ 温度更高。最坏时形成正反馈，叫<strong>热失控</strong>（thermal runaway）。

  - 温度升高 $$\to$$ 导线电阻变大、EM 寿命指数缩短、老化加快。

  - 芯片上各处温度不同，有<strong>热点</strong>（hot spot）。时序签核用的温度角，要覆盖热点的实际温度。

{% hint style="info" %}
**案例：NVIDIA H100 的功耗密度**

据 NVIDIA 2022 年发布的资料和 Tom’s Hardware 等媒体报道，H100（GH100 核心）有 800 亿个晶体管，用台积电定制的 4N 工艺制造，核心面积约 814mm$$^2$$；SXM5 版本的 TDP（热设计功耗）为 700W，而上一代 A100 SXM 是 400W。

用本章的知识粗算一下：$$700 / 814 \approx 0.86$$ W/mm$$^2$$。也就是说，指甲盖大小（约 1cm$$^2$$ = 100mm$$^2$$）的硅片上平均要散掉约 86W 的热，而且这只是平均值，计算单元密集的区域会更高。这个模块同时要求供电系统在零点几伏的电压下提供上千安培量级的电流（$$700\,\text{W} / \text{约 }0.7\text{--}1\,\text{V}$$，电压为示意范围），电源网络的 IR drop 和 EM 签核压力可想而知。这也是 GPU 这类芯片必须在设计早期就规划电源网络和散热的原因。

来源：Tom’s Hardware，<em>Nvidia Reveals Hopper H100 GPU With 80 Billion Transistors</em>，2022；TechPowerUp GPU Database，NVIDIA GH100 / H100 SXM5 条目。

{% endhint %}

## 晶体管老化机制与可靠性签核

### 两种主要机制

晶体管用久了，特性会慢慢变化，最典型的是阈值电压 $$V_{th}$$ 慢慢升高，晶体管变弱，电路变慢。

  - <strong>NBTI</strong>（negative bias temperature instability，负偏压温度不稳定性）：PMOS 的栅极相对源极处于负偏压（也就是 PMOS 导通的状态）时，在高温下栅氧界面会产生缺陷，$$V_{th}$$ 的绝对值变大。撤掉偏压后能<strong>部分恢复</strong>。所以一个 PMOS 导通时间占比越高、温度越高，老化越快。

  - <strong>HCI</strong>（hot carrier injection，热载流子注入）：晶体管开关瞬态过程中，沟道载流子在强横向电场加速下成为高能热载流子，部分载流子注入栅氧化层形成陷阱电荷，导致 $$V_{th}$$ 不可逆漂移。退化程度与<strong>累计翻转次数</strong>强相关，主要影响 NMOS。

![](assets/s7-03-power-reliability-11.svg)

*图 26.11　老化让路径延迟随时间增加；前期增长快、后期变缓（趋势示意，形状和数值都不是真实数据）*

### 签核怎么考虑老化

  - <strong>留余量</strong>：最简单的办法，在时序签核里额外加一点降额或不确定性，覆盖产品寿命（比如 10 年）末期的变慢。

  - <strong>老化库</strong>：部分晶圆厂或库供应商提供已表征寿命末期（EOL）退化的老化单元库（aged library），直接代入 STA 验证寿命末期时序收敛。

  - <strong>设计上规避</strong>：比如让长期不翻转的时钟门控后的时钟树停在 PMOS 不受 NBTI 压力的状态；关键的模拟电路避免长期偏置在最坏状态。

除 BTI（含高 $$k$$ 金属栅工艺下影响 NMOS 的正偏压温度不稳定性 PBTI）与 HCI 外，栅氧<strong>经时击穿</strong>（TDDB，time-dependent dielectric breakdown）也是关键可靠性限制机制：栅氧在长期高电场下逐渐累积导电陷阱路径并最终发生硬击穿，其失效时间随栅压和温度呈指数下降，需通过最高工作电压与过冲限值签核予以约束。

{% hint style="info" %}
**案例：Intel Atom C2000 的时钟输出老化问题**

2017 年初，Intel 在 Atom C2000 系列（面向服务器、网络设备的 SoC）的规格更新中公布了一个勘误（编号 AVR54）：芯片的 LPC 总线时钟输出（LPC\_CLKOUT0 / LPC\_CLKOUT1）可能随着使用时间退化，最终停止工作。按 AnandTech、ServeTheHome 等媒体的报道，问题大约在运行 18 个月以后开始可能出现，概率随时间上升；由于很多系统通过 LPC 总线读取启动固件，时钟一停，系统就无法启动。板级的临时缓解办法是在这些引脚上加一个上拉电阻；Intel 随后推出了修复问题的新步进（C0）。

和本章的联系：这是一个典型的<strong>晶体管老化导致功能失效</strong>的案例，报道中提到这类退化与温度和使用强度密切相关，温度越高、工作负载越重，退化越快。它说明可靠性签核不可或缺：芯片出厂测试通过但在服役数年后集中失效，其召回与维护代价远高于流片前可靠性分析。《签核时序与 ECO》一章中的 Intel Cougar Point 芯片组 SATA 退化缺陷同样属于随时间演化的可靠性失效。

来源：AnandTech，<em>Semi-Critical Intel Atom C2000 SoC Flaw Discovered, Hardware Fix Required</em>，2017；ServeTheHome 与 CNX Software 的相关报道，2017。

{% endhint %}

## 低功耗手段汇总

各类低功耗技术分别针对总功耗方程 $$P = \alpha C V_{DD}^2 f + P_{\text{sc}} + V_{DD}I_{\text{leak}}$$ 中的特定物理项进行优化。

### 时钟门控（clock gating）：让 $$\alpha$$ 变小

一组寄存器在某段时间不需要更新（比如某个计算单元空闲），就没必要每个周期给它们送时钟。在时钟路径上加一个<strong>门控单元</strong>，使能为 0 时把时钟关掉，这组寄存器和后面的时钟树都不翻转。

![](assets/s7-03-power-reliability-12.svg)

*图 26.12　时钟门控：EN 为 0 时 GCLK 不翻转，下游寄存器和时钟树都不耗翻转功耗*

门控单元（ICG，integrated clock gating cell）内部有一个锁存器，保证使能信号只在时钟低电平时变化，不会在 GCLK 上产生毛刺。综合工具能根据 RTL 中带使能条件的寄存器自动插入时钟门控。签核时须检查门控使能端的 setup/hold（即《签核时序与 ECO》一章的时钟门控检查）。

在开源 GPU 项目 Vortex 中也采用类似机制：开启时钟门控时，RTL 例化的 `VX_clockgate_asic` 经 `techmap` 映射为工艺库 ICG 单元（如 Nangate45 的 `CLKGATETST_X1`）。STA 时必须确保时钟正确传播穿过门控单元，否则门控之后的寄存器会丢失时钟，相关的建立时间路径会被错误地报成 `INF`（不受约束）。这正好说明：时钟门控省电，但也给时序分析带来额外的复杂度。

### 多阈值（multi-$$V_{th}$$）：降漏电

同一个功能的单元，库里提供几种阈值电压的版本：低阈值（LVT，快但漏电大）、标准阈值（RVT/SVT）、高阈值（HVT，慢但漏电小）。做法是：<strong>默认用高阈值或标准阈值，只在时序紧张的关键路径上换成低阈值</strong>。因为大部分路径都有时序余量，这样能在几乎不损失速度的情况下大幅降低漏电。综合和布局布线工具都支持按时序自动选择阈值，与《签核时序与 ECO》一章的换阈值 ECO 原理一致。

### 电源关断（power gating）：漏电直接归零

一个模块长时间不用，干脆把它的电源断掉，漏电就没了。实现方法：在模块的电源和全局电源之间加一排<strong>电源开关</strong>（header 接 VDD 一侧，或 footer 接 VSS 一侧），由电源管理控制器控制。

![](assets/s7-03-power-reliability-13.svg)

*图 26.13　电源关断：电源开关、虚拟电源、隔离单元和保持寄存器*

电源关断带来一串新问题，每个都有对应的单元：

  - 关断模块的输出变成不确定的值，会污染常开模块 $$\Rightarrow$$ 在输出上加<strong>隔离单元</strong>（isolation cell），关断时把输出钳位到固定值。

  - 关断后寄存器的内容全丢了 $$\Rightarrow$$ 需要保存状态的用<strong>保持寄存器</strong>（retention flop），里面有一个接常开电源的小锁存器。

  - 上电瞬间大量电流涌入，会让旁边模块的电压掉下来 $$\Rightarrow$$ 电源开关要分批依次打开。

  - 这些电源意图写在 <strong>UPF</strong>（Unified Power Format，IEEE 1801）文件里，综合、布局布线、验证工具都读它。

### DVFS：同时降电压和频率

<strong>动态电压频率调节</strong>（DVFS，dynamic voltage and frequency scaling）：任务轻的时候，不需要全速运行，就同时<strong>降低频率和电压</strong>。电压降低以后门变慢，所以频率必须跟着降；但因为功耗和电压是平方关系，省得非常多。

<strong>算例（示意数字）</strong>：满速 0.9V、800MHz；轻负载时切换到 0.72V、500MHz。动态功耗之比： 

$$
\frac{P_{\text{轻}}}{P_{\text{满}}} = \left(\frac{0.72}{0.9}\right)^2 \times \frac{500}{800} = 0.64 \times 0.625 = 0.40
$$

 频率降到 62.5%，动态功耗却降到 40%。完成同一份工作需要的时间变长为 $$800/500 = 1.6$$ 倍，所以<strong>能量</strong>（功耗 $$\times$$ 时间）是 $$0.40 \times 1.6 = 0.64$$，仍然省了 36%。如果只降频不降压，功耗降到 62.5%，但时间变成 1.6 倍，能量是 $$0.625 \times 1.6 = 1.0$$，一点没省（漏电还因为时间更长而多耗了）。

![](assets/s7-03-power-reliability-14.svg)

*图 26.14　DVFS 的工作点：每个电压对应一个能安全运行的最高频率（曲线和数值均为示意）*

对后端来说，DVFS 意味着<strong>每个电压—频率档位都是一组签核场景</strong>：每档的时序、IR drop 都要单独签核。这也是《签核时序与 ECO》一章里 MCMM 场景数大幅膨胀的原因之一。

### 汇总

| 手段   | 打的是哪一项          | 主要代价              | 后端要做的事                 |
| :--- | :-------------- | :---------------- | :--------------------- |
| 时钟门控 | $$\alpha$$（翻转率） | 门控单元面积、时钟树变复杂     | 插 ICG、做门控时序检查、CTS 考虑门控 |
| 多阈值  | 漏电              | 高阈值单元变慢           | 按时序选阈值、限制 LVT 比例       |
| 电源关断 | 漏电              | 开关面积、隔离/保持单元、唤醒延迟 | 读 UPF、放开关和隔离单元、多电源网络   |
| DVFS | $$V^2$$ 和 $$f$$ | 电压调节器、切换开销        | 每个档位都签核                |
| 多电压域 | $$V^2$$         | 电平转换器、电源网络更复杂     | 放电平转换器、分电源域            |

{% hint style="success" %}
**和后端的联系**

至此，第六至第七部分完成了从布线与设计规则、寄生参数与信号完整性、签核 STA 与 ECO、物理与形式验证到功耗/IR/EM/老化签核的完整流片前验证体系。下一部分《搭建开源后端环境 OpenROAD》将基于开源工具链开展完整的 RTL-to-GDS 工程实战。

{% endhint %}

{% hint style="success" %}
**动手试试**

1.  在 OpenROAD 里对一个布完线的小设计执行 `report_power`，看看翻转、内部、漏电三项各占多少。

2.  用 OpenSTA 的 `set_power_activity -input -activity 0.1` 和 `0.3` 分别设置输入翻转率，再报功耗，看看动态功耗怎么变，漏电变不变。

3.  用 `analyze_power_grid -net VDD` 对 sky130hd 的一个小设计做静态 IR 分析，看最大压降是多少。

{% endhint %}

{% hint style="danger" %}
**常见误区**

  - <strong>仅凭默认翻转率完成功耗签核</strong>：vectorless 估计仅适用于早期量级评估，签核须基于代表性工作负载的 SAIF/VCD。

  - <strong>以平均功耗替代峰值电源完整性分析</strong>：动态 IR drop 与电源地弹由瞬间同步开关电流（$$dI/dt$$）主导，平均功耗合格不代表峰值压降达标。

  - <strong>在低温工艺角评估静态漏电</strong>：亚阈值漏电随结温指数上升，漏电签核必须在最高结温角下执行。

  - <strong>忽视高频信号线的交流 EM</strong>：不仅电源网格存在直流 EM，大驱动、高翻转频率的时钟主干与高速信号线同样受 RMS/峰值 EM 约束。

  - <strong>仅降频而不降压以期望降低总能耗</strong>：完成固定计算任务时动态能耗 $$\propto C V_{DD}^2$$，仅降频不降压无法降低动态能耗且会增加漏电积分能耗。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  总功耗包含翻转功耗（$$\alpha C V_{DD}^2 f$$）、短路功耗（受输入 slew 影响）与指数依赖 $$V_{th}$$ 和 $$T$$ 的静态漏电功耗。

2.  VCD 记录完整时间序列（支持动态峰值 IR 分析），SAIF 记录统计翻转率与静态概率（体积小，用于平均功耗与静态分析）。

3.  功耗分析输出各模块功率分布及单元电流，作为静态/动态 IR drop 与 Black 方程 EM（$$\mathrm{MTTF} \propto J^{-n} e^{E_a/kT}$$）签核输入。

4.  结温 $$T_J = T_A + P\theta_{ja}$$ 通过正反馈推高漏电并指数加速 EM 与 NBTI/HCI/TDDB 老化退化，需配合老化降额或老化库签核。

5.  低功耗手段（ICG、Multi-$$V_{th}$$、Power Gating/UPF、DVFS）需在面积、唤醒开销及多档位签核复杂度之间权衡。

{% endhint %}

## 练习

1.  一个模块总开关电容 5nF（所有节点电容之和），$$V_{DD}=0.8$$V，$$f=1$$GHz，平均翻转率 0.15。翻转功耗是多少？如果电压升到 0.9V，翻转功耗变为多少？

2.  你拿到一个 2GB 的 VCD 文件和一个 3MB 的 SAIF 文件，来自同一段仿真。分别能用它们做什么分析？只想得到平均功耗，用哪个？

3.  一条电源条带，在 105°C 下按 EM 规则电流密度刚好达标。现在发现最坏情况下这里的电流要增加 40%。若 $$n=2$$，寿命变成原来的多少？为了让寿命回到原来水平，导线宽度至少要加宽多少（假设厚度不变、电流均匀）？

4.  环境温度 40°C，芯片功耗 15W，热阻 3°C/W。结温是多少？如果工艺允许的最高结温是 105°C，功耗最多能到多少？

5.  某个模块 70% 的时间处于空闲。请分别说明时钟门控和电源关断各能省掉哪部分功耗，各有什么代价。如果它的空闲时间每次只有几十个时钟周期，你选哪种？

6.  满速档 1.0V、1GHz；节能档 0.8V、600MHz。完成同一个任务，节能档的动态功耗和动态能耗分别是满速档的多少？

## 练习答案与讲解

<strong>第 1 题。</strong> 

$$
P = 0.15 \times 5\,\text{nF} \times 0.8^2 \times 1\,\text{GHz} = 0.15 \times 5\times10^{-9} \times 0.64 \times 10^9 = 0.48\,\text{W}
$$

 电压升到 0.9V：$$P' = P \times (0.9/0.8)^2 = 0.48 \times 1.2656 \approx 0.61$$W，增加约 27%。电压只升了 12.5%，功耗却升了 27%，这就是平方关系。实际上电压升高后漏电也会上升，总功耗增加得更多。

<strong>第 2 题。</strong>

  - <strong>VCD</strong>：记录了每次信号变化的时间，可以算平均功耗，也可以做<strong>随时间变化的功耗分析</strong>：找出功耗峰值出现在哪些周期、哪些模块同时翻转，用于动态 IR drop 分析和电源噪声分析。代价是文件大、读入慢。

  - <strong>SAIF</strong>：只有每个信号的翻转次数和 0/1 时间等统计量，只能算<strong>平均功耗</strong>，看不出某一时刻的峰值。好处是小、快。

只想要平均功耗，用 SAIF 即可，结果和用 VCD 算的平均值基本一致，但快得多。

<strong>第 3 题。</strong> 电流增加 40%，截面积不变，电流密度 $$J$$ 变为 1.4 倍。$$n=2$$ 时： 

$$
\frac{\text{MTTF}'}{\text{MTTF}} = 1.4^{-2} = \frac{1}{1.96} \approx 0.51
$$

 寿命大约减半。

要让寿命回到原来水平，电流密度必须回到原值。厚度不变时 $$J = I/(W \cdot T)$$，电流变成 1.4 倍，宽度也要变成 1.4 倍，即至少<strong>加宽 40%</strong>。实际中也可以再加一条并联的条带，或者在通孔处多打几个孔（通孔往往是 EM 的薄弱环节）。

<strong>第 4 题。</strong> 结温：$$T = 40 + 15 \times 3 = 85$$°C。

最大功耗：$$40 + P \times 3 \le 105$$，得 $$P \le 65/3 \approx 21.7$$W。

注意这是粗略估算。实际的热点温度比平均结温更高，而且温度升高会让漏电上升，功耗本身也会随温度增加。所以设计时要留出余量，不能把功耗做到 21.7W 的边缘。

<strong>第 5 题。</strong>

  - <strong>时钟门控</strong>：空闲时关掉这组寄存器和其下游时钟树的翻转，省掉的是<strong>动态功耗</strong>（时钟树的翻转，加上寄存器内部的时钟翻转）。漏电照样存在。代价小：只需几个门控单元，开关瞬间完成，下一个周期就能恢复工作。

  - <strong>电源关断</strong>：空闲时整个模块断电，动态和<strong>漏电</strong>全部省掉。代价大：要加电源开关、隔离单元、保持寄存器；关断和唤醒需要时间（电源要稳定、状态要保存和恢复），还要消耗额外的能量。

如果每次空闲只有几十个周期，选<strong>时钟门控</strong>。电源关断的唤醒时间和唤醒能量可能比这几十个周期能省下的漏电还多，得不偿失。电源关断适合长时间的空闲（比如毫秒级以上，手机待机时关掉大部分模块）。

<strong>第 6 题。</strong> 动态功耗之比： 

$$
\left(\frac{0.8}{1.0}\right)^2 \times \frac{600}{1000} = 0.64 \times 0.6 = 0.384
$$

 完成同一任务需要的时间是 $$1000/600 \approx 1.667$$ 倍，动态能耗之比： 

$$
0.384 \times 1.667 = 0.64
$$

 也就是说，能耗之比就等于电压平方之比 $$(0.8/1.0)^2$$。这是一个很有用的结论：在完成固定工作量时，动态能耗只和电压的平方有关（每次翻转耗 $$CV^2$$，翻转次数由任务决定），频率只影响快慢。所以 DVFS 省能量靠的是<strong>降压</strong>，降频只是降压的必要条件。

## 延伸阅读

  - Neil H. E. Weste, David Money Harris，<em>CMOS VLSI Design: A Circuits and Systems Perspective</em>（第 4 版），Addison-Wesley，2010（功耗、可靠性相关章节）

  - OpenROAD PDNSim（psm）模块文档：<https://openroad.readthedocs.io>

  - OpenSTA 仓库：<https://github.com/parallaxsw/OpenSTA>

  - Antmicro，<em>Power estimation in OpenROAD using the SAIF wave format in Verilator</em>：<https://antmicro.com/blog/>

  - IEEE Std 1801（UPF，统一功耗格式）
