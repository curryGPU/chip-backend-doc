# STA 基础：时序路径与 setup/hold

{% hint style="info" %}
**本课目标**

  - 掌握静态时序分析（STA）的图模型机制及其与动态仿真的本质差异；

  - 识别时序路径的起点与终点，并完成四类基本路径及发射/捕获沿的划分；

  - 推导建立时间（setup）与保持时间（hold）约束公式，计算到达时间、要求时间、slack、WNS 与 TNS，并理解 hold 约束的频率无关性。

{% endhint %}

在集成电路后端流程（综合、布局、时钟树综合、布线与签核）的每一步迭代中，工具都需要验证所有路径是否满足时序约束。本章从触发器的基本时序参数出发，建立理想时钟条件下的静态时序分析（Static Timing Analysis，STA）数学模型，推导 setup 与 hold 约束的判定条件及其物理与工程意义。

## 静态时序分析与动态时序仿真的对比

### 动态仿真的状态空间爆炸

功能验证通常依赖动态仿真：向电路施加激励（stimulus）并比对响应。即便将门延迟与连线延迟（如 SDF 反标）引入门级时序仿真，其覆盖范围仍受限于输入激励所激活的路径集合。

电路路径是否被触发取决于前后连续两个时钟周期的输入向量对（用于确定信号是上升还是下降跳变）。以一个 32 位加法器为例，单拍输入组合已达 $$2^{64} \approx 1.8 \times 10^{19}$$ 种；即便按 $$10^6$$ 向量/秒的仿真速率计算，仅单拍输入穷举就需要： 

$$
\frac{1.8\times 10^{19}}{10^{6}\ \text{组/秒}} = 1.8\times10^{13}\ \text{秒} \approx 58\ \text{万年}
$$

 若再乘以输入跳变对以及不同工艺、电压、温度（PVT）组合，动态仿真在计算复杂度上无法实现全路径覆盖。

### STA 的图模型与最坏情况遍历

STA 摆脱了对具体输入激励的依赖，将网表抽象为有向无环图（DAG）：引脚为节点，单元与互连线的时序弧为带权边。只要电路拓扑上存在路径，STA 就沿图传播最慢延迟（用于 setup 检查）和最快延迟（用于 hold 检查），在 $$O(|V|+|E|)$$ 线性时间复杂度内完成所有结构路径的穷举检查。

![](assets/s2-01-sta-basics-1.svg)

|         | 时序仿真        | 静态时序分析 STA                    |
| :------ | :---------- | :---------------------------- |
| 需要激励吗   | 需要，结果取决于激励  | 不需要                           |
| 覆盖率     | 只覆盖被激活的路径   | 结构上所有路径（穷尽）                   |
| 速度      | 慢，大设计跑一次要很久 | 快，复杂度大致和电路规模成正比               |
| 能查功能错误吗 | 能           | 不能（仅检查时序约束是否满足）               |
| 可能的缺点   | 存在路径漏检      | 偏悲观：会报告逻辑上不可达的伪路径，需通过时序例外约束排除 |

工程流程采用明确分工：<strong>功能正确性由仿真与形式验证保证，时序收敛由 STA 保证</strong>。针对 STA 拓扑遍历带来的悲观性，可在《SDC 时序约束》一章中用 `set_false_path`、`set_multicycle_path` 显式排除非功能路径或放宽多周期路径。

{% hint style="warning" %}
**关键点**

STA 不依赖输入激励，而是将电路抽象为带权时序图，在 $$O(|V|+|E|)$$ 复杂度内对结构上存在的所有路径进行最坏情况（极值）检查。

{% endhint %}

## 时序路径：起点、终点和四种类型

### 触发器的基本时序参数

D 触发器在有效时钟沿（通常为上升沿）采样输入端 D，经过内部传输后在输出端 Q 更新数据。STA 分析依赖单元库（Liberty 文件）中定义的三个核心参数（其数值随输入转换时间 slew 与输出负载电容变化）：

| 参数                  | 符号         | 含义                                   |
| :------------------ | :--------- | :----------------------------------- |
| 时钟到输出延迟（clock-to-Q） | $$T_{cq}$$ | 时钟沿到来后，Q 端新值出现需要的时间                  |
| 建立时间（setup time）    | $$T_{su}$$ | 时钟沿<strong>之前</strong>，D 必须提前稳定的时间   |
| 保持时间（hold time）     | $$T_{h}$$  | 时钟沿<strong>之后</strong>，D 必须继续保持不变的时间 |

这三个数都由单元库（Liberty 文件，见《PDK、标准单元库与后端文件》一章）给出，而且会随输入信号的陡峭程度、负载而变。本章算例里先把它们当常数。

### 起点和终点

STA 把电路拆成一段一段的<strong>时序路径</strong>（timing path）。每条路径有一个起点（startpoint）和一个终点（endpoint）：

  - <strong>起点</strong>（startpoint）：数据发出的引脚或端口，即触发器的<strong>时钟端</strong>（CK）或芯片的<strong>输入端口</strong>（input port）。

  - <strong>终点</strong>（endpoint）：数据被采样检查的引脚或端口，即触发器的<strong>数据输入端</strong>（D）或芯片的<strong>输出端口</strong>（output port）。

两个触发器之间无论级联多少级组合逻辑，均属于<strong>同一条</strong>时序路径；信号到达终点触发器 D 端后路径即终止，后续级由下一级触发器的 CK 端作为新路径的起点独立计算。

### 四种路径

按起点和终点的组合，路径分成四类：

![](assets/s2-01-sta-basics-2.svg)

|    | 类型                     | 起点     | 终点    | 说明                                    |
| :-: | :--------------------- | :----- | :---- | :------------------------------------ |
| 1⃝ | 输入$$\to$$寄存器（in2reg）   | 输入端口   | 触发器 D | 外面的电路先用掉一部分时间，用 `set_input_delay` 描述  |
| 2⃝ | 寄存器$$\to$$寄存器（reg2reg） | 触发器 CK | 触发器 D | 最常见、数量最多，后端主要和它打交道                    |
| 3⃝ | 寄存器$$\to$$输出（reg2out）  | 触发器 CK | 输出端口  | 外面的电路还要用一部分时间，用 `set_output_delay` 描述 |
| 4⃝ | 输入$$\to$$输出（in2out）    | 输入端口   | 输出端口  | 信号穿过芯片不经过任何触发器，两头都要用约束描述              |

除了上述四类数据路径，STA 还会对触发器的异步复位端进行恢复/移除（recovery/removal）检查，以及对时钟门控单元的使能端进行门控检查（详见下一章）。其基本数学模型与 setup/hold 一致。

{% hint style="success" %}
**和后端的联系**

项目脚本 `rtl/impl/asic/nvriscv_core_sta.tcl` 即按路径类型分组执行分析：利用 OpenSTA 分别统计 `reg2reg`、`in2reg`、`reg2out` 三类路径的最差 setup 与 hold slack，并将报告输出至 `strict/` 目录。脚本中设定时钟周期 `set period 1.25`、I/O 外部延迟为 0（`set_input_delay 0`、`set_output_delay 0`），并将异步复位端口 `rst_ni` 设为 `false_path`。

{% endhint %}

## 发射沿、捕获沿与统一时序窗口模型

在同步时序路径（以 reg2reg 为例）中，信号传输涉及两个触发器的时钟采样行为：

  - <strong>发射沿</strong>（launch edge）：触发起点寄存器 FF1 将新数据由 Q 端发出的有效时钟沿；

  - <strong>捕获沿</strong>（capture edge）：触发终点寄存器 FF2 将数据由 D 端锁存的参考时钟沿。

当 FF1 与 FF2 由同一理想时钟上升沿触发时，数据在时钟周期 $$t=0$$ 发射：

  - <strong>Setup 检查</strong>跨周期进行：在 $$t=0$$ 发射的数据必须经过最慢路径（$$T_{cq,\max}+T_{\text{comb,max}}$$），并在下一个周期的捕获沿（$$t=T$$）之前至少提前 $$T_{su}$$ 稳定；

  - <strong>Hold 检查</strong>在同一沿进行：在 $$t=0$$ 时刻，FF2 正在捕获上一拍的旧数据，同时 FF1 发射的新数据经最快路径（$$T_{cq,\min}+T_{\text{comb,min}}$$）到达 FF2.D，因此新数据不能早于 $$t=0+T_h$$ 破坏 FF2.D 的旧值。

![](assets/s2-01-sta-basics-3.svg)

如上图所示，组合逻辑中同时存在最快路径（决定最早到达时刻 $$T_{cq,\min}+T_{\text{comb,min}}$$）与最慢路径（决定最晚到达时刻 $$T_{cq,\max}+T_{\text{comb,max}}$$）。只有当最快路径晚于 $$T_h$$ 结束、最慢路径早于 $$T-T_{su}$$ 稳定时，FF2 才能可靠锁存数据。

{% hint style="danger" %}
**常见误区**

捕获沿并非固定为发射后的下一个上升沿。若 FF2 为下降沿触发，捕获沿即为第一个下降沿（周期减半）；在同源异频的多时钟路径中，STA 引擎会遍历公倍数周期，选取 Launch 与 Capture 之间间隔最紧的一对有效沿。

{% endhint %}

## 到达时间与要求时间

STA 将所有时序验证归结为两个基准量的比较：

  - <strong>数据到达时间</strong>（Data Arrival Time，AT）：从发射沿起算，经发射时钟路径、$$T_{cq}$$ 与组合逻辑延迟累加到达终点的数据时刻；

  - <strong>数据要求时间</strong>（Data Required Time，RT）：由捕获沿位置结合捕获时钟路径及触发器建立/保持时间推算出的允许边界时刻。

{% hint style="warning" %}
**关键点**

$$
\text{slack} =
\begin{cases}
\text{RT} - \text{AT} & \text{setup 检查（最晚到达约束：AT} \le \text{RT）}\\[2pt]
\text{AT} - \text{RT} & \text{hold 检查（最早到达约束：AT} \ge \text{RT）}
\end{cases}
$$

 统一判定准则：$$\text{slack} \ge 0$$ 表示满足时序，$$\text{slack} < 0$$ 表示违例。

{% endhint %}

以下时间轴展示一条典型 reg2reg 路径的 setup 计算过程（示意数值）：

![](assets/s2-01-sta-basics-4.svg)

## 建立时间检查（Setup Check）

### 公式推导

在理想时钟假设（零时钟延迟与零偏斜）下，设时钟周期为 $$T$$，发射沿位于 $$t=0$$，捕获沿位于 $$t=T$$。

<strong>到达时间</strong>取组合逻辑最慢分支延迟 $$T_{comb,max}$$： 

$$
AT_{setup} = 0 + T_{cq} + T_{comb,max}
$$

<strong>要求时间</strong>由捕获沿减去触发器建立时间 $$T_{su}$$ 得到： 

$$
RT_{setup} = T - T_{su}
$$

由 $$AT_{setup} \le RT_{setup}$$ 得：

{% hint style="warning" %}
**关键点**

$$
T_{cq} + T_{comb,max} + T_{su} \;\le\; T
\qquad\qquad
\text{slack}_{setup} = (T - T_{su}) - (T_{cq} + T_{comb,max})
$$

{% endhint %}

### 波形图

![](assets/s2-01-sta-basics-5.svg)

图里 A 在 FF2.D 稳定的时刻已经<strong>进入</strong>了捕获沿前的 setup 窗口（蓝色区域），所以这条路径 setup 违例。要满足 setup，A 稳定的时刻必须在蓝色窗口的左边。

### 算例 1：800 MHz 下的一条路径

`tensor_slice` 的目标周期是 $$T=1.25$$ ns（800 MHz）。某条 reg2reg 路径（示意数字）：$$T_{cq}=0.10$$ ns，$$T_{comb,max}=0.95$$ ns，$$T_{su}=0.05$$ ns。 

$$
\begin{aligned}
AT &= 0.10 + 0.95 = 1.05\ \text{ns}\\
RT &= 1.25 - 0.05 = 1.20\ \text{ns}\\
\text{slack} &= 1.20 - 1.05 = +0.15\ \text{ns}\quad\text{✓}\ \text{满足}
\end{aligned}
$$

### 算例 2：逻辑变长了

同一条路径，前端加了一个功能，组合逻辑变成 $$T_{comb,max}=1.15$$ ns： 

$$
AT = 0.10 + 1.15 = 1.25,\qquad RT = 1.20,\qquad \text{slack} = 1.20 - 1.25 = -0.05\ \text{ns}\quad\text{✗}\ \text{违例}
$$

差 50 ps。按《延迟从哪来，时序违例怎么修》一章的方法，可以换大单元、减少级数，把 $$T_{comb}$$ 压到 1.10 ns 以下。

### 算例 3：工作频率上限与降频恢复

如果修不动，把周期放宽到 $$T=1.35$$ ns（约 741 MHz）： 

$$
RT = 1.35 - 0.05 = 1.30,\qquad \text{slack} = 1.30 - 1.25 = +0.05\ \text{ns}\quad\text{✓}
$$

 <strong>能救</strong>。这条路径能跑的最高频率是： 

$$
f_{max} = \frac{1}{T_{cq}+T_{comb,max}+T_{su}} = \frac{1}{0.10+1.15+0.05\ \text{ns}} = \frac{1}{1.30\ \text{ns}} \approx 769\ \text{MHz}
$$

一颗芯片能跑多快，就是由 setup slack 最差的那条路径（叫<strong>关键路径</strong>，critical path）决定的。

### 算例 4：哪条分支说了算

组合逻辑经常有分叉。比如 FF1 到 FF2 之间有三条分支，延迟分别是 0.60、0.95、0.40 ns（示意）。setup 检查取最慢的 0.95；而后面 hold 检查要取最快的 0.40。<strong>同一对触发器之间，setup 看最长的那条，hold 看最短的那条</strong>，这个习惯一定要养成。

## 保持时间检查（Hold Check）

### 物理机制

hold 检查用于防止<strong>数据竞争覆盖</strong>：在同一个有效时钟沿（$$t=0$$）上，FF2 需要锁存 FF1 在上一拍发出的旧数据，并在沿后继续保持 $$T_h$$；与此同时，FF1 在该沿发出的新数据经最短路径到达 FF2.D。若新数据到达时刻早于 $$T_h$$，FF2 将发生采样错误或因数据在采样窗内跳变而进入<strong>亚稳态</strong>（metastability）。

![](assets/s2-01-sta-basics-6.svg)

### 公式推导

仍然用理想时钟，发射沿和捕获沿是<strong>同一个沿</strong>，都在 0 时刻。

<strong>到达时间</strong>：这次要取<strong>最快</strong>的情况： 

$$
AT_{hold} = 0 + T_{cq,min} + T_{comb,min}
$$

<strong>要求时间</strong>：新数据最早允许在 $$T_h$$ 时刻到： 

$$
RT_{hold} = 0 + T_h
$$

<strong>hold 条件</strong>：$$AT \ge RT$$，即

{% hint style="warning" %}
**关键点**

$$
T_{cq,min} + T_{comb,min} \;\ge\; T_h
\qquad\qquad
\text{slack}_{hold} = (T_{cq,min} + T_{comb,min}) - T_h
$$

{% endhint %}

### 算例 5：普通路径

$$T_{cq,min}=0.08$$ ns，$$T_{comb,min}=0.02$$ ns，$$T_h=0.03$$ ns（示意）： 

$$
AT = 0.08+0.02 = 0.10,\qquad RT = 0.03,\qquad \text{slack}_{hold} = 0.10 - 0.03 = +0.07\ \text{ns}\quad\text{✓}
$$

### 算例 6：触发器直连

移位寄存器里 FF1.Q 直接连 FF2.D，中间没有任何门：$$T_{comb,min}=0$$。同一个库里，$$T_{cq}$$ 通常比 $$T_h$$ 大，在理想时钟下一般能过： 

$$
\text{slack}_{hold} = 0.08 + 0 - 0.03 = +0.05\ \text{ns}\quad\text{✓}
$$

 但只要<strong>捕获触发器的时钟比发射触发器晚到</strong>一些（叫时钟偏差 skew），要求时间就跟着往后推。如果晚了 0.07 ns： 

$$
RT = 0.07 + 0.03 = 0.10,\qquad \text{slack}_{hold} = 0.08 - 0.10 = -0.02\ \text{ns}\quad\text{✗}
$$

 这就是真实芯片里 hold 违例最常见的来源：<strong>短路径 + 时钟偏差</strong>。下一章专门讲偏差。

### 算例 7：从输入端口进来的路径

输入端口的数据由片外电路驱动。如果约束设定外部最小延迟为 0（`set_input_delay -min 0`），端口到触发器之间又只有一个小缓冲器（0.01 ns），而触发器的 $$T_h=0.03$$ ns： 

$$
\text{slack}_{hold} = (0 + 0.01) - 0.03 = -0.02\ \text{ns}\quad\text{✗}
$$

 修复手段通常是在短数据路径分支插入延迟单元（delay cell）或缓冲器（buffer）以增加 $$T_{comb,min}$$。同时需检查边界约束本身：若 `set_input_delay -min` 设得过于保守（如设为 0），会人为制造虚假 hold 违例。

## Hold 约束的频率无关性

回头看两个公式： 

$$
\text{slack}_{setup} = (\boldsymbol{T} - T_{su}) - (T_{cq} + T_{comb,max})
\qquad
\text{slack}_{hold} = (T_{cq,min} + T_{comb,min}) - T_h
$$

 <strong>hold 公式中不含周期 $$T$$</strong>，因为 hold 检查的发射沿与捕获沿为<strong>同一时钟沿</strong>，两者时间间隔恒为 0，与时钟周期长度无关。

![](assets/s2-01-sta-basics-7.svg)

图中蓝线对应算例 2–3 的路径（$$T_{cq}+T_{comb,max}+T_{su}=1.30$$ ns），红线对应算例 6 的 hold 违例路径。周期从 1.0 ns 放宽至 1.6 ns 时，setup slack 呈线性增长并在 $$T=1.30$$ ns 处过零；hold slack 始终维持 $$-0.02$$ ns 水平不变。

对比波形可见：周期加倍仅拉宽了 setup 发射沿与捕获沿之间的时间窗，而 hold 对应的同一沿约束基准完全不受周期影响。

![](assets/s2-01-sta-basics-8.svg)

{% hint style="warning" %}
**关键点**

setup 检查相邻两个时钟沿之间的数据传输延迟上限，周期越长越宽松；hold 检查同一时钟沿上的新旧数据竞争，约束条件与时钟周期 $$T$$ 无关。

{% endhint %}

## Setup 违例与 Hold 违例的工程后果对比

### setup 违例：芯片跑不到目标频率，但能降频用

setup 违例表明路径延迟超出了当前时钟周期上限。流片回片后，只要降低工作时钟频率（如从 800 MHz 降至 741 MHz），setup 约束即可重新满足，芯片<strong>逻辑功能完全正常，仅吞吐速率降低</strong>。

商用处理器的<strong>速度分档</strong>（speed binning）即基于此原理：同一批晶圆因制造工艺偏差导致芯片最高频率存在离散分布，测试后按各颗芯片能稳定通过 setup 的最高频率分级出售。

### hold 违例：芯片在任何频率下都可能出错

hold 违例和周期无关，降频救不了。芯片造出来后，除非能改变电压、温度（这会改变门延迟，但手段有限），否则只能<strong>改设计重新流片</strong>——那意味着几个月的时间和一大笔掩膜费用。

|                | setup 违例       | hold 违例                     |
| :------------- | :------------- | :-------------------------- |
| 本质             | 数据来得太晚         | 数据来得太早                      |
| 看哪条路径          | 最长（最慢）的路径      | 最短（最快）的路径                   |
| 公式里有没有周期 $$T$$ | 有              | 没有                          |
| 芯片回来后能补救吗      | 能，降频           | 基本不能，降频无效                   |
| 设计阶段常见修法       | 换大单元、减少级数、改流水线 | 插缓冲器/延迟单元，把数据拖慢             |
| 签核时的态度         | 达不到目标频率是性能问题   | <strong>必须清零</strong>，是功能问题 |

{% hint style="danger" %}
**常见误区**

极小幅度的 hold 违例（如数皮秒）同样具有致命风险。setup 裕量不足仅降低最高工作频率；而数皮秒的 hold 违例会导致芯片在特定工艺角或温度条件下发生<strong>随机功能失效</strong>，且无法通过降频消除，因此签核阶段 hold 违例必须彻底清零。

{% endhint %}

{% hint style="info" %}
**案例：Caravel 开放流片里的 hold 违例**

Efabless 和 Google 合作的 sky130 开放流片（Open MPW）采用 <strong>Caravel</strong> 作为 SoC 载体，其 GPIO 配置通过一条<strong>串行移位寄存器链</strong>实现：上电后逐位移入各 IO 的配置位。

早期 MPW-1/MPW-2 流片回片测试发现，该移位链存在 <strong>hold 违例</strong>。由于降频无法消除 hold 违例，社区采取了芯片级补偿措施：

  - Efabless 在 `caravel_board` 仓库中为 MPW-2 提供了 `gpio_config_builder.py` 与 `gpio_config_checker.py`：在测试板上对每颗芯片实测失效图样（`gpio_config_def.py`），再反向生成补偿位流以抵消移位错位；

  - 部分芯片上的部分 IO 因不可靠被标记为 `H_UNKNOWN` 而禁用；

  - 基于 MPW-2 的 FABulous FPGA 项目在 bring-up 文档中规定：加载比特流前必须先筛查 GPIO 配置链的 hold 失效图样并挑选可用样片。

后续版本的 Caravel 在硬件设计中修复了该链路。该案例直接说明 hold 违例属于破坏功能与良率的致命缺陷。

<em>来源</em>：GitHub 上 `efabless/caravel_board` 仓库的 `firmware/mpw2-5/gpio_config/README.md`；GitHub 上 `IAmMarcelJung/fabulous-mpw-bringup` 仓库的 README。

{% endhint %}

{% hint style="info" %}
**案例：香山处理器的频率从哪来**

中科院计算所等单位开发的开源高性能 RISC-V 处理器<strong>香山</strong>（XiangShan）公开了它的流片情况：

  - 第一代雁栖湖架构，2021 年 7 月流片，<strong>28 nm 工艺，1.3 GHz</strong>；

  - 第二代南湖架构，<strong>14 nm 工艺，目标频率 2 GHz</strong>，2023 年完成 RTL 冻结和 GDSII 冻结。

1.3 GHz 对应的时钟周期是 $$1/1.3\,\text{GHz}\approx 0.77$$ ns，2 GHz 是 0.5 ns。这就意味着：芯片里<strong>每一条</strong> reg2reg 路径都要满足 

$$
T_{cq} + T_{comb,max} + T_{su} + (\text{时钟偏差、抖动等余量}) \le 0.5\ \text{ns}
$$

 扣掉触发器自身的开销，留给组合逻辑的时间只剩几百皮秒。处理器设计者为此要把流水线切得足够细，让每一级的逻辑都足够短——这正是处理器最高工作频率由 setup 约束决定的直接体现。

芯片标称的工作频率完全由 setup 关键路径决定，不存在由 hold 决定的最高频率——hold 必须在所有工作频率下均保持满足。

<em>来源</em>：OpenXiangShan/XiangShan 仓库 README；MICRO 2022 论文 <em>Towards Developing High Performance RISC-V Processors Using Agile Methodology</em>。

{% endhint %}

## slack、WNS 和 TNS

一个设计有成千上万条路径，每条路径都有一个 slack。工程师不可能一条条看，所以用几个汇总指标：

  - <strong>WNS</strong>（Worst Negative Slack，最差负余量）：所有路径中最差的那个 slack。它决定了芯片能跑的最高频率（对 setup 而言）。

  - <strong>TNS</strong>（Total Negative Slack，总负余量）：所有<strong>违例终点</strong>的负 slack 之和，用于度量违例路径的整体分布规模。

  - <strong>违例终点数</strong>（number of violating endpoints）：有多少个终点是负的。

注意 TNS 一般是<strong>按终点</strong>累加的：一个终点可能有很多条路径到达，只算其中最差的那一条，避免重复计数。

### 算例 8：五个终点

某模块 5 个终点的 setup slack 是（ns）：$$-0.12,\ -0.05,\ -0.03,\ +0.02,\ +0.30$$。 

$$
\text{WNS} = -0.12,\qquad
\text{TNS} = (-0.12)+(-0.05)+(-0.03) = -0.20,\qquad
\text{违例终点} = 3\ \text{个}
$$

 正的 slack 不参与 TNS。如果所有 slack 都是正的，工具通常把 WNS、TNS 报成 0。例如 OpenSTA 的 `report_wns` 在没有违例时输出 0，而 `report_worst_slack` 会给出真实的最差 slack（可能是正数）——两个命令要区分开。

![](assets/s2-01-sta-basics-9.svg)

上述直方图给出了典型的端点 slack 分布：多数端点位于正余量区，左侧负值区即为违例端点。WNS 对应分布最左端的极值，TNS 等于所有负值柱状区域的加权和。

### WNS 和 TNS 一起看

| 情况                | 例子                          | 怎么理解、怎么办                                    |
| :---------------- | :-------------------------- | :------------------------------------------ |
| WNS 很差，TNS 接近 WNS | WNS $$-0.30$$，TNS $$-0.35$$ | 问题集中在一两条路径上，可能是个别结构问题（比如一个超大的扇出），针对性地改      |
| WNS 一般，TNS 很大     | WNS $$-0.05$$，TNS $$-120$$  | 几千个终点都差一点，说明整体约束偏紧或者某个公共部分（比如时钟、某个总线）有系统性问题 |
| WNS、TNS 都是 0      |                             | setup 满足，再去看 hold                           |

{% hint style="success" %}
**动手试试**

OpenSTA（OpenROAD 里的 STA 引擎）提供了这几个汇总命令，下一章和《读懂时序报告》一章还会用到：

``` Tcl
report_wns                 ;# 最差负 slack（没有违例时报 0）
report_tns                 ;# 总负 slack
report_worst_slack -max    ;# setup 方向真实的最差 slack
report_worst_slack -min    ;# hold 方向真实的最差 slack
```

{% endhint %}

## 理想时钟下的 STA 公式汇总

本节汇总理想时钟假设下的核心公式；后续章节引入时钟延迟、偏斜与片上偏差时，将在保持相同框架的基础上增加相应修正项：

|           | setup（max 路径）             | hold（min 路径）                  |
| :-------- | :------------------------ | :---------------------------- |
| 发射沿 / 捕获沿 | 0 / $$T$$                 | 0 / 0（同一个沿）                   |
| 到达时间 AT   | $$T_{cq} + T_{comb,max}$$ | $$T_{cq,min} + T_{comb,min}$$ |
| 要求时间 RT   | $$T - T_{su}$$            | $$T_h$$                       |
| slack     | RT $$-$$ AT               | AT $$-$$ RT                   |
| 违例时降频有用吗  | 有用                        | 没用                            |

{% hint style="danger" %}
**常见误区**

1.  <strong>忽略微小正 slack</strong>：正值但裕量极小的 slack（如 +5 ps）在后续布线、串扰与片上偏差计入后极易转为负值，早期阶段需保留充足裕量。

2.  <strong>负值 hold 时间属于正常单元库特性</strong>：并非库文件错误。当触发器内部数据引脚到采样锁存节点之间的固有延迟明显大于时钟引脚到采样节点的延迟时，外部引脚表现出的 $$T_h$$（甚至 $$T_{su}$$）即可为负值，代入公式时保留负号即可。

3.  <strong>增大时钟周期无法消除所有违例</strong>：延长周期 $$T$$ 仅能缓解 setup 违例，hold 违例必须通过调整数据路径延迟或时钟偏斜单独修复。

4.  <strong>无约束插入缓冲器修 hold</strong>：在数据路径插入延迟单元或缓冲器会同步增大到达时间；若该段路径同时属于某条长路径的共有段，可能诱发新的 setup 违例，因此修复 hold 时必须联动检查 setup 裕量。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  STA 基于网表有向图进行与激励无关的最坏情况遍历，复杂度 $$O(|V|+|E|)$$，覆盖所有结构路径；伪路径需通过 SDC 例外排除。

2.  时序路径在触发器处截断，按起点（CK 或输入端口）和终点（D 或输出端口）分为 in2reg、reg2reg、reg2out、in2out 四类。

3.  理想时钟下，setup 检验相邻沿（$$T_{cq}+T_{comb,max}+T_{su}\le T$$），hold 检验同一沿（$$T_{cq,min}+T_{comb,min}\ge T_h$$）。

4.  $$\text{slack}_{setup}=\text{RT}-\text{AT}$$，$$\text{slack}_{hold}=\text{AT}-\text{RT}$$，$$\text{slack}<0$$ 即违例。

5.  hold 约束不含周期 $$T$$，降频无法消除；流片前 hold 违例必须清零，而 WNS/TNS 分别刻画极值瓶颈与违例分布规模。

{% endhint %}

## 练习

1.  一个电路有 2 个输入端口 A、B，1 个输出端口 Y，3 个触发器 R1、R2、R3（同一时钟）。连接是：A $$\to$$ 与门 $$\to$$ R1.D；R1.Q $$\to$$ 加法器 $$\to$$ R2.D；B 和 R2.Q $$\to$$ 或门 $$\to$$ Y；B $$\to$$ 反相器 $$\to$$ R3.D；R3.Q $$\to$$ R1 的与门的另一个输入。列出所有时序路径，指出各属于哪一类。

2.  某路径 $$T_{cq}=0.12$$ ns，组合逻辑最长 0.88 ns、最短 0.15 ns，$$T_{su}=0.06$$ ns，$$T_h=0.04$$ ns，时钟周期 1.0 ns（理想时钟）。(a) 求 setup slack；(b) 求 hold slack；(c) 这条路径的最高频率是多少？

3.  接上题，如果时钟周期改成 0.9 ns，setup slack 和 hold slack 各是多少？如果改成 2.0 ns 呢？用这道题说明 hold 和频率的关系。

4.  7 个终点的 setup slack 是（ns）：$$+0.10,\ -0.02,\ -0.20,\ +0.01,\ -0.02,\ +0.40,\ -0.06$$。求 WNS、TNS 和违例终点数。如果某次优化后，WNS 变成 $$-0.08$$，TNS 变成 $$-0.40$$，这次优化是变好了还是变坏了？

5.  一颗芯片回片测试，发现 800 MHz 下某个模块偶尔出错，降到 400 MHz 依然偶尔出错，把电压调高一点后出错更频繁。你怀疑是 setup 问题还是 hold 问题？说明理由。

6.  判断对错并说明：同一对触发器之间，setup 和 hold 检查的是同一条组合逻辑路径。

## 练习答案与讲解

### 第 1 题：找路径

先把起点和终点列出来，再顺着连线找。

  - 起点：输入端口 A、B；触发器 R1、R2、R3 的时钟端。

  - 终点：输出端口 Y；触发器 R1、R2、R3 的 D 端。

| 路径              | 经过                | 类型            |
| :-------------- | :---------------- | :------------ |
| A $$\to$$ R1.D  | 与门                | 输入$$\to$$寄存器  |
| R3 $$\to$$ R1.D | 与门（R3.Q 是与门另一个输入） | 寄存器$$\to$$寄存器 |
| R1 $$\to$$ R2.D | 加法器               | 寄存器$$\to$$寄存器 |
| R2 $$\to$$ Y    | 或门                | 寄存器$$\to$$输出  |
| B $$\to$$ Y     | 或门                | 输入$$\to$$输出   |
| B $$\to$$ R3.D  | 反相器               | 输入$$\to$$寄存器  |

一共 6 条（按起点-终点对统计，组合逻辑内部的分叉不单独拆分）。容易遗漏的是 <strong>R3 $$\to$$ R1</strong>（R3.Q 反馈至 R1 前置与门输入，构成 reg2reg 路径）以及 <strong>B $$\to$$ Y</strong>（纯组合穿通路径，属于 in2out）。

### 第 2 题：算 slack

(a) setup 用最长路径： 

$$
AT = 0.12 + 0.88 = 1.00,\quad RT = 1.0 - 0.06 = 0.94,\quad \text{slack}_{setup} = 0.94 - 1.00 = -0.06\ \text{ns}
$$

 setup 违例 60 ps。

(b) hold 用最短路径（这里把 $$T_{cq}$$ 当作同一个值）： 

$$
AT = 0.12 + 0.15 = 0.27,\quad RT = 0.04,\quad \text{slack}_{hold} = 0.27 - 0.04 = +0.23\ \text{ns}
$$

 hold 满足。

(c) 最高频率： 

$$
T_{min} = 0.12 + 0.88 + 0.06 = 1.06\ \text{ns},\qquad f_{max} = 1/1.06\ \text{ns} \approx 943\ \text{MHz}
$$

 目标 1 GHz 达不到，差 6%。

很多初学者会在 (b) 里也使用 0.88 ns，这是错误的：hold 检查关注最快传输情况，必须取最短组合路径。

### 第 3 题：周期变化

| 周期 $$T$$ |       setup slack       | hold slack |    说明    |
| :------: | :---------------------: | :--------: | :------: |
|  0.9 ns  | $$0.9-0.06-1.00=-0.16$$ | $$+0.23$$  | setup 更差 |
|  1.0 ns  |        $$-0.06$$        | $$+0.23$$  |    原题    |
|  2.0 ns  | $$2.0-0.06-1.00=+0.94$$ | $$+0.23$$  | setup 宽裕 |

setup slack 和周期是一一对应地增减：周期每加 0.1 ns，setup slack 就加 0.1 ns。hold slack 始终是 $$+0.23$$，因为 hold 公式里没有 $$T$$——它检查的是同一个时钟沿上的新旧数据交接。

### 第 4 题：WNS 和 TNS

违例的是 $$-0.02,\ -0.20,\ -0.02,\ -0.06$$，共 4 个。 

$$
\text{WNS} = -0.20,\qquad \text{TNS} = -0.02-0.20-0.02-0.06 = -0.30
$$

优化后 WNS 从 $$-0.20$$ 变成 $$-0.08$$，最差的那条好了很多；但 TNS 从 $$-0.30$$ 变成 $$-0.40$$，总量反而变差了。这说明优化把最差的路径救回来，代价是让更多路径变成了轻微违例（比如修关键路径时把某个公共单元换大，拖慢了别的路径）。

能否判定优化变好需结合设计阶段：若目标为评估最高频率上限，WNS 更为关键；若距离收敛尚远，TNS 恶化意味着后续修复工作量增大。工程实践中需同时监控 WNS、TNS 与违例终点数。

### 第 5 题：setup 还是 hold

<strong>更像 hold 问题</strong>。理由有三：

1.  降频到一半，出错依旧。setup 问题在降频后应该消失，hold 和频率无关，降频没用。

2.  提高电压后出错更频繁。电压升高会加速标准单元开关延迟（见《延迟从哪来，时序违例怎么修》一章），使 setup 裕量增大、hold 裕量收紧——数据到达更早，与 hold 违例特征吻合。

3.  偶发性出错表明违例幅度极小且处于临界区，芯片间工艺偏差与工作温度起伏决定了失效是否发生，与 Caravel 案例的现象一致。

当然，真实调试中还要排除跨时钟域没同步好、电源噪声等原因（下一章和第八部分会讲），不能只凭一个现象下定论。

### 第 6 题：判断对错

<strong>错</strong>。同一对触发器之间往往有很多条组合逻辑分支。setup 检查取其中<strong>最慢</strong>的一条，hold 检查取其中<strong>最快</strong>的一条，它们通常是不同的分支。

举例：R1 到 R2 之间，一条分支经过一个 32 位加法器（0.9 ns），另一条分支经过一个缓冲器直接到 R2 前的选择器（0.05 ns）。setup 报告里看到的是加法器那条，hold 报告里看到的是缓冲器那条。修 hold 时在缓冲器那条分支上插延迟，不会影响加法器那条的 setup；但如果插在两条分支<strong>共用</strong>的部分（比如选择器之后），两条都会变慢，就可能把 setup 修坏。

## 延伸阅读

  - J. Bhasker, R. Chadha. <em>Static Timing Analysis for Nanometer Designs: A Practical Approach</em>. Springer, 2009. 第 1、7、8 章讲时序路径、setup/hold 检查。

  - OpenSTA 项目主页与文档：<https://github.com/parallaxsw/OpenSTA>（OpenROAD 中使用的版本位于 <https://github.com/The-OpenROAD-Project/OpenSTA>）。

  - OpenROAD 文档：<https://openroad.readthedocs.io>。

  - 香山处理器：<https://github.com/OpenXiangShan/XiangShan>。

  - Caravel 板级固件与 GPIO 配置工具：<https://github.com/efabless/caravel_board>。
