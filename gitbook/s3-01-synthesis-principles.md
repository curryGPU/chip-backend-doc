# 逻辑综合原理

{% hint style="info" %}
**本课目标**

掌握逻辑综合的三阶段流水线（RTL 翻译、工艺无关布尔优化、受约束的工艺映射）；能够通过定量算例分析工艺映射覆盖、时序驱动优化、数据通路结构选择、重定时（retiming）、常量/等价寄存器优化、层次打平与时钟门控（ICG）的工程折中；理解线负载模型（WLM）与物理感知综合在互连寄生估算上的差异。

{% endhint %}

行为级/寄存器传输级（RTL）Verilog 代码仅描述功能行为与算术运算（如 `assign y = a + b;`），不包含物理标准单元。将 RTL 与时序/物理约束转化为由特定工艺库中的标准单元（逻辑门、触发器、宏单元）构成的门级网表（gate-level netlist）的过程，称为<strong>逻辑综合</strong>（logic synthesis）。

## 逻辑综合的三阶段流水线

逻辑综合工具的核心流程可划分为三个连续阶段：

1.  <strong>翻译（Elaboration / Translation）</strong>：解析 RTL 语法与参数化配置，推断触发器、锁存器与粗粒度算术运算符块，生成与目标工艺库无关的通用门网表（generic netlist）。

2.  <strong>逻辑优化（Logic Optimization）</strong>：在工艺无关图表示（如 AIG）上执行布尔代数化简、常量传播、公共子式提取与死逻辑删除，压缩逻辑冗余。

3.  <strong>工艺映射（Technology Mapping）</strong>：结合时序/面积/功耗约束（SDC）与工艺标准单元库（`.lib`/`.db`），利用库内真实单元对优化后的逻辑图进行有向无环图（DAG）覆盖，并执行时序驱动的尺寸调整与缓冲器插入。

![](assets/s3-01-synthesis-principles-1.svg)

{% hint style="warning" %}
**关键点**

<strong>综合 = 翻译 + 优化 + 映射</strong>。翻译阶段仅依赖 RTL 语义，与目标工艺无关；优化与映射阶段受<strong>约束（SDC）</strong>和<strong>单元库（.lib/.db）</strong>共同驱动，同一份 RTL 在不同约束或工艺库下生成的电路PPA（性能、功耗、面积）差异显著。

{% endhint %}

## 第一步：翻译成通用门

### 什么是通用门

工具首先将 RTL 解析为由<strong>通用门</strong>（generic cells）构成的电路图。通用门仅表达布尔功能或时序行为，不包含晶体管尺寸、单元面积及物理延迟参数，与具体工艺库解耦。

不同工具有不同的叫法：

  - Synopsys Design Compiler（下面简称 DC）用 <strong>GTECH</strong> 库（generic technology，通用工艺），里面有 `GTECH_AND2`、`GTECH_OR2`、`GTECH_MUX2`、`GTECH_FD1`（触发器）等。在下一章 DC 的日志里，你会看到 elaborate 时它会加载 `gtech.db`。

  - 开源工具 Yosys 用自己的内部单元：粗粒度的 `$add`、`$mux`、`$dff`，以及细粒度的 `$_AND_`、`$_OR_`、`$_MUX_`、`$_DFF_P_` 等。

另一类是多比特算术运算符：加法器、乘法器、比较器。工具在翻译阶段暂不将其展开为基本门，而是先保留为<strong>运算符块</strong>（DC 中称为 synthetic operator，由 DesignWare 库实现；Yosys 中表示为 `$add`、`$mul`），待后续结合时序约束再选定具体微架构实现。这一点在15.6节细讲。

### 一个例子：带使能的计数器

``` verilog
always @(posedge clk or negedge rst_n)
  if (!rst_n)      cnt <= 4'd0;
  else if (en)     cnt <= cnt + 4'd1;
```

翻译之后，它在工具眼里大致是下图这个样子：一个 4 位加法运算符、一个二选一选择器（MUX）、一组 4 位触发器。

![](assets/s3-01-synthesis-principles-2.svg)

这里的 MUX：`en=0` 时选择保持原值，`en=1` 时选择加 1 后的新值。这一步尚不涉及具体工艺单元库。

{% hint style="success" %}
**和后端的联系**

翻译阶段可暴露锁存器（latch）意外推断、多驱动冲突、组合环路及位宽不匹配等 RTL 缺陷。DC 在 `elaborate` 阶段输出的 Inferred memory devices 表汇总了所有推断出的触发器与锁存器位宽，具体判读方法将在下一章与《读懂综合报告与案例分析》一章展开。

{% endhint %}

## 第二步：工艺无关的布尔优化

### 代数化简

获得通用门网表后，工具执行基于布尔代数的逻辑化简。例如：

$$
Y = A\cdot B + A\cdot C
$$

直接照写需要两个 AND 门和一个 OR 门。提公因式：

$$
Y = A\cdot (B + C)
$$

只要一个 OR 门和一个 AND 门。门少了一个，信号经过的级数也一样是 2 级：

![](assets/s3-01-synthesis-principles-3.svg)

再看一例：$$Y = A\cdot B + A\cdot \overline{B}$$。由互补律 $$B + \overline{B} = 1$$ 可化简为 $$Y = A$$，无需任何逻辑门，直接连线即可。

### 常量传播与死逻辑删除

工艺无关优化还包括两类全局冗余消除：

  - <strong>常量传播</strong>（constant propagation）：若某输入端口或寄存器输出恒定为 0/1，则与其相连的组合逻辑（如 `x & 0`）将折叠为常量并向扇出锥传播。

  - <strong>死逻辑删除</strong>（dead logic removal）：未直接或间接驱动任何主输出（primary output）或有效时序单元的逻辑锥将被彻底移除。

{% hint style="danger" %}
**常见误区**

单模块试综合时若模块输出未连接至顶层端口或有效时序节点，整块逻辑会被死逻辑删除优化清空。进行局部模块综合评估时，必须将待测输出信号引至顶层端口（或添加 `dont_touch` 属性防止被裁除）。

{% endhint %}

### 启发式优化与 AIG 表示

精确求解任意布尔函数的最小门数电路属于 NP 难问题，超大规模电路无法求取全局最优。综合工具通常将组合逻辑转化为统一的有向无环图表示——例如开源工具 ABC 采用的<strong>与非图</strong>（AIG，And-Inverter Graph，仅含二输入与门节点及带反相标记的有向边）——并在其上反复迭代执行局部子图改写（rewriting）、重构（refactoring）与平衡（balancing）。因此：

  - 不同综合工具、软件版本或优化脚本的启发式搜索路径不同，最终面积与延迟通常存在数个百分点的波动；

  - 提高优化 effort（如延长迭代轮次）可逐步逼近局部最优，但运行时间往往呈超线性增长。

## 第三步：工艺映射

### 标准单元库的组成

标准单元库（Liberty `.lib` 文本或 DC 编译后的二进制 `.db`）记录了工艺库中每个可用单元的逻辑功能表达式、版图面积、输入引脚电容，以及二维非线性延迟模型（NLDM）和功耗查找表（以输入转换时间 `input_transition` 与输出负载电容 `output_capacitance` 为索引）。除基本门（INV、NAND、NOR、AND、OR）外，库内通常提供多种<strong>复合门</strong>（complex gates）：

  - <strong>AOI22</strong>（AND-OR-Invert）：单级晶体管网络实现 $$Y=\overline{A_1A_2 + B_1B_2}$$，替代两级 AND 加一级 OR 再加反相器的多级结构；

  - <strong>OAI21</strong>、<strong>MUX2</strong>、<strong>XOR2</strong>、一位全加器 <strong>FA</strong> 等。

在 CMOS 电路中，天然具备反相输出的门（NAND、NOR、AOI、OAI）仅需单级下拉/上拉网络即可实现，通常比同功能非反相门（AND2 本质为 NAND2 级联 INV）面积更小、本征延迟更低。

### 覆盖：基于 DAG 的库单元匹配

工艺映射的本质是在工艺无关逻辑网络（如 AIG）上求解受约束的<strong>有向无环图覆盖</strong>（DAG covering）问题：在功能严格等价的前提下，将 AIG 节点划分并匹配为单元库中的标准单元模式（pattern），使加权代价函数（总面积或关键路径到达时间）最小。

以布尔函数 $$Y=\overline{A\cdot B + C\cdot D}$$ 为例。利用德摩根定律将其变换为 $$Y = \overline{AB}\cdot\overline{CD}$$，该逻辑在 AIG 中仅由 3 个二输入与门节点与边上的反相标记构成。图 15.1 展示了同一 AIG 在 `{NAND2, INV}` 与 `{AOI22}` 两种单元子集下的结构覆盖方式；下表为一组教学用<strong>示意</strong>单元库参数（不对应具体流片工艺）：

| 单元    | 面积（示意） | 延迟（示意） | 功能                           |
| :---- | :----: | :----: | :--------------------------- |
| INV   |   1    | 10 ps  | $$\overline{A}$$             |
| NAND2 |   2    | 15 ps  | $$\overline{AB}$$            |
| AND2  |   3    | 22 ps  | $$AB$$                       |
| OR2   |   3    | 24 ps  | $$A+B$$                      |
| NOR2  |   2    | 18 ps  | $$\overline{A+B}$$           |
| AOI22 |   4    | 28 ps  | $$\overline{A_1A_2+B_1B_2}$$ |

![](assets/s3-01-synthesis-principles-4.svg)

*图 15.1　AIG 有向无环图工艺映射覆盖对比：$$Y=\overline{AB+CD}$$ 在 `{NAND2, INV}` 与 `{AOI22}` 下的匹配切分*

对比三种常见门级实现方案（包含直接照写布尔式的方案 A）：

![](assets/s3-01-synthesis-principles-5.svg)

（方案 B 用的是德摩根定律：$$\overline{\overline{AB}\cdot\overline{CD}} = AB + CD$$，再取反就是 $$Y$$。）

| 方案              | 单元数 |       面积（示意）       |         延迟（示意）         |
| :-------------- | :-: | :----------------: | :--------------------: |
| A：AND+OR+INV    |  4  |         10         |         56 ps          |
| B：NAND+NAND+INV |  4  |         7          |         40 ps          |
| C：AOI22         |  1  | <strong>4</strong> | <strong>28 ps</strong> |

在这个小例子里，方案 C 兼具最小面积与最低延迟。但在实际电路中，AOI22 内部包含串联堆叠管（如两级 PMOS/NMOS 串联），<strong>本征输出电阻较大、驱动能力较弱</strong>。当其输出端驱动较大扇出或长互连负载时，负载相关延迟（$$\propto R_{\text{out}} C_{\text{load}}$$）会迅速恶化，此时工具往往退而选择方案 B 配合大驱动号反相器（如 INVX4）以获得更佳的驱动性能。因此，映射引擎需联合评估<strong>布尔等价性、单元面积与带载延迟</strong>。

### 面积–延迟折中曲线

对于同一块逻辑，工具能找到一系列实现方案，有的面积小但较慢，有的速度快但面积大，在坐标平面上构成面积–延迟 Pareto 折中曲线：

![](assets/s3-01-synthesis-principles-6.svg)

{% hint style="warning" %}
**关键点**

面积–延迟 Pareto 曲线越靠近左侧，边际面积代价越高：榨取最后数个百分点的速度提升需付出成倍的面积与功耗代价。设置过严的时钟周期约束会迫使工具在大量非关键路径上盲目替换大尺寸单元并复制逻辑，导致面积、漏电功耗与编译时间同时恶化。

{% endhint %}

## 时序驱动的优化

综合工具内置静态时序分析引擎，并非盲目追求全局最小面积或最小延迟，而是执行<strong>时序驱动</strong>（timing-driven）优化：先计算每条时序路径的裕量（slack），再实施分级优化策略。

  - <strong>slack 为负的路径</strong>（关键路径）：换大单元（upsize）、改用更快的结构、复制驱动（减小扇出）、插缓冲器、把晚到的信号挪到离输出近的输入脚上……

  - <strong>slack 很富余的路径</strong>：换小单元（downsize）、用更省面积的结构，省下面积和功耗。

![](assets/s3-01-synthesis-principles-7.svg)

路径 1 靠换大单元、改结构变快；路径 2 被换成小单元，慢了一些但仍有很多余量，省下了面积。所以综合出来的电路里，关键路径上可能是 X4、X8 的大单元，而大量不紧张的路径上全是 X1 的小单元——这正是《延迟从哪来，时序违例怎么修》一章指出的单元尺寸与路径负载匹配原则。

{% hint style="danger" %}
**常见误区**

综合阶段 slack 为正并不代表物理实现后时序必然收敛。综合阶段尚未进行物理布局布线，无法获得真实连线寄生（见15.10节），且时钟树处于理想状态（无真实时钟偏斜）。综合所得 slack 仅是早期估计，布局布线后通常会退化，因此工程上常在综合阶段设置更保守的时钟不确定度（uncertainty）以预留余量。

{% endhint %}

## 数据通路：运算单元架构选择

加法器、乘法器、比较器、移位器这类运算叫<strong>数据通路</strong>（datapath）。它们在 RTL 里只是一个运算符，在电路里却有好几种结构可选。

### 加法器：串行进位与并行前缀

最直观的加法器是<strong>行波进位加法器</strong>（ripple-carry adder，RCA）：每一位由一个全加器构成，进位信号从最低位逐级串联传递至最高位。$$N$$ 位加法器的关键路径经过 $$N$$ 级全加器，延迟与位宽呈线性正比 $$O(N)$$。

另一类是<strong>并行前缀加法器</strong>（parallel-prefix adder），例如 Kogge-Stone、Brent-Kung、Sklansky。它们先计算每一位的进位产生信号 $$g_i = a_i b_i$$ 与传播信号 $$p_i = a_i \oplus b_i$$，再通过树状前缀网络逐级合并各比特组的前缀进位，$$N$$ 位加法的进位级数降至 $$O(\log_2 N)$$，代价是逻辑门数与互连布线显著增加。

![](assets/s3-01-synthesis-principles-8.svg)

用数字比较一下（示意）：假设一个全加器的进位延迟是 30 ps，前缀结构每一级 25 ps，另加 40 ps 的首尾处理：

| 位宽 $$N$$ | 行波：$$30N$$ | 前缀：$$40+25\lceil\log_2 N\rceil$$ | 前缀面积 / 行波面积（示意） |
| :------- | :--------: | :------------------------------: | :-------------: |
| 8        |   240 ps   |              115 ps              |     约 1.8 倍     |
| 32       |   960 ps   |              165 ps              |     约 2.5 倍     |
| 64       |  1920 ps   |              190 ps              |      约 3 倍      |

32 位加法，行波结构要 960 ps，800 MHz（1.25 ns 周期）下几乎占满整个周期；前缀结构只要 165 ps。可是如果这个加法器在一条很松的路径上，用行波结构就能省下一大半面积。

### 综合工具怎么选

这就是为什么工具在翻译阶段将算术运算符保留为粗粒度运算符块：

  - DC 有一个叫 <strong>DesignWare</strong> 的库，同一个运算符里有多种实现（例如面积优先的、速度优先的），`compile_ultra` 会根据这条路径的时序要求挑选，必要时还会做<strong>数据通路优化</strong>——例如将 $$a+b+c+d$$ 合并成进位保留加法树（carry-save adder tree），仅在末级执行一次进位传播。

  - Yosys 默认的 `techmap` 会把 `$add` 展开成一种固定结构；也可以通过额外的映射文件换结构，例如 Yosys 自带 `+/choices/kogge-stone.v`。本书配套的 curryGPU 项目自己的综合脚本里就写着 `techmap -map +/techmap.v -map +/choices/kogge-stone.v`（见下一章）。

### 乘法器

乘法器的硬件开销显著高于加法器。$$N\times N$$ 位乘法需产生 $$N^2$$ 个部分积并完成归约求和，常见优化结构包括：

  - <strong>Booth 编码</strong>（radix-4 Booth）：把部分积的个数大约减半；

  - <strong>Wallace 树 / Dadda 树</strong>：用一层层全加器把很多行部分积压成两行，层数约为 $$\log_{1.5}$$ 行数；

  - 最后再用一个快速加法器把两行加起来。

{% hint style="info" %}
**案例：Basilisk 芯片——换一套运算单元，关键路径短 9%**

Basilisk 是苏黎世联邦理工学院（ETH Zürich）PULP 团队做的开源 Linux 级 RISC-V SoC，用 IHP 的开放 130 nm 工艺流片，全流程用开源 EDA 工具（综合用 Yosys）。他们发现 Yosys 默认的加法器（Brent-Kung）和乘法器实现不够快，于是自己做了一套运算单元库（文中叫 LAU），每种运算有三档速度可选。

对芯片里最关键的 53$$\times$$53 位乘法（双精度浮点尾数乘），他们用了 <strong>radix-4 Booth 编码 + Sklansky 并行前缀加法器</strong>，关键路径比 Yosys 自带的 `booth` 实现短 9%，比 `maccmap` 实现短 11%。

这正是本节的结论：<strong>同一个乘法运算符对应的硬件微架构选择，直接决定关键路径延迟</strong>。

来源：P. Sauter, T. Benz 等，<em>Insights from Basilisk: Are Open-Source EDA Tools Ready for a Multi-Million-Gate, Linux-Booting RV64 SoC Design?</em>，arXiv:2405.04257。

{% endhint %}

## 时序电路的优化

除组合逻辑外，综合工具还会对触发器（寄存器）执行消除、合并与位置重排，从而直接改变最终网表中的寄存器数量与命名边界。

### 常量寄存器删除

如果一个寄存器复位后是 0，而它的 D 端也永远是 0，那它永远输出 0，即构成<strong>常量寄存器</strong>，可直接移除并用常数 0 替代。同理，两个寄存器的 D 端接的是同一个信号、时钟和复位也一样，那它们永远相等，可以合并成一个。

![](assets/s3-01-synthesis-principles-9.svg)

DC 做这些优化时会在日志里打印信息，例如：

    Information: The register '...' is a constant and will be removed. (OPT-1206)
    Information: In design '...', the register '...' is removed because
                 it is merged to '...'. (OPT-1215)

第一条说常量寄存器被删，第二条说等价寄存器被合并。

这两条都是在 curryGPU 的 tensor\_slice 综合日志里真实出现过的（《读懂综合报告与案例分析》一章会详细看这份日志：其中 OPT-1206 出现 273 次，OPT-1215 出现 3448 次）。

{% hint style="danger" %}
**常见误区**

寄存器被删、被合并，大多数时候是好事（省面积）。但有两种情况要警惕：<strong>(1)</strong> 删掉的是设计意图保留的寄存器，说明 RTL 存在逻辑缺陷（如使能信号意外恒定）；<strong>(2)</strong> 做形式验证（等价性检查）时，寄存器节点无法一一对应，需将综合工具记录变换过程的 SVF 文件交给验证工具。因此日志中出现大量 `will be removed` 提示时应抽样核查。

{% endhint %}

### Retiming：把寄存器挪个位置

<strong>Retiming</strong>（重定时）是指在<strong>不改变电路功能</strong>（从输入到输出的周期数不变）的前提下，把寄存器往前或往后挪，让各级流水线的组合逻辑延迟更平均。

举一个带数字的例子。时钟周期 1.25 ns（800 MHz），一条两级流水线：

![](assets/s3-01-synthesis-principles-10.svg)

总的组合延迟还是 $$1.6+0.6=2.2$$ ns，只是重新分了一下：$$1.1+1.1$$。不用改 RTL，也不增加流水线级数，就把时序修好了。

##### 代价和限制

  - 寄存器移动至多扇出组合逻辑下游后，总寄存器比特数可能增加（例如将 32 位总线寄存器后移跨越三路分叉逻辑后，将分裂为 3 组寄存器）；

  - 寄存器的名字和 RTL 对不上了，调试和形式验证会麻烦一些；

  - 有复位、有使能的寄存器挪起来受限制，带 `dont_touch` 的不能动。

DC 里可以用 `compile_ultra -retime` 做局部 retiming（Synopsys 资料里称作 adaptive retiming），也可以对指定模块用 `optimize_registers`。Yosys 的 `abc` 在给了 `-D`（延迟目标）时也会做简单的 retiming；OpenROAD-flow-scripts 里有一个实验性的 `SYNTH_RETIME_MODULES` 变量，文档特别注明其不做等价性检查。

## 层次与打平

### 层次是什么

RTL 是一层套一层写的：顶层 `tensor_slice` 里面例化了 `tensor_dot_core`，它里面又有 `tensor_dot_group`、`tensor_dot_lane`…… 这叫<strong>层次</strong>（hierarchy）。

综合时有两种层次处理策略：

  - <strong>保留层次</strong>：各子模块作为独立优化单元，模块边界限制了跨端口逻辑化简与常量穿透。

  - <strong>打平</strong>（flatten / ungroup）：移除模块边界，将多层结构展开为单一平面网表，使工具能够跨模块边界执行布尔合并与共用子式消除。

![](assets/s3-01-synthesis-principles-11.svg)

### 打平的好处与代价

|            | 打平（ungroup / flatten）                 | 保留层次                 |
| :--------- | :------------------------------------ | :------------------- |
| QoR（面积、时序） | 通常更好，能跨边界优化                           | 稍差，边界挡住优化            |
| 运行时间、内存    | 一次处理整个设计，<strong>大设计会很慢、很吃内存</strong> | 每个模块小，可以并行、可以增量      |
| 调试、形式验证    | 名字被改，难对照 RTL                          | 层次清楚，好对照             |
| 后端         | 和层次化布局规划不匹配                           | 便于分块（hierarchical）实现 |

DC 的 `compile_ultra` 默认会<strong>自动打平</strong>比较小的层次（auto-ungroup），如果要保留全部层次，可以加 `-no_autoungroup`；也可以用 `ungroup` 命令手动打平指定模块，或者对某个模块设 `set_ungroup ... false` 不让它被打平。Yosys 的 `synth -flatten` 会在综合前把整个设计打平。

{% hint style="info" %}
**案例：开源处理器在 OpenROAD 流程里的分层综合开关**

OpenROAD-flow-scripts（ORFS）是 OpenROAD 项目的参考流程，综合用 Yosys。它默认是<strong>打平综合</strong>，但提供了一个变量 `SYNTH_HIERARCHICAL`，打开后改为分层综合，只保留大于 `SYNTH_MINIMUM_KEEP_SIZE` 的模块，小模块照样打平。

在 ORFS 自带的设计里，几个大处理器都打开了这个开关：例如 `nangate45/ariane133`（CVA6/Ariane 处理器，带 133 个 SRAM 宏单元）和 `nangate45/black_parrot`（BlackParrot 处理器）的 `config.mk` 里都写着 `export SYNTH_HIERARCHICAL = 1`；BlackParrot 还设了 `ABC_AREA = 1`，让 ABC 用面积优先策略（默认是速度优先）。这说明：对百万门级的大设计，全打平并不总是最佳选择，保留一部分层次可以换来可控的运行时间，也方便后面的宏单元布局。

来源：OpenROAD-flow-scripts 文档 FlowVariables 页面；GitHub 仓库 `flow/designs/nangate45/ariane133/config.mk`、`flow/designs/nangate45/black_parrot/config.mk`。

{% endhint %}

## 自动插入时钟门控

### 为什么要时钟门控

一组寄存器只有在使能 `en=1` 时才更新。最直接的综合结果是：每个寄存器前面放一个 MUX，`en=0` 时把自己的输出送回自己。这样功能对了，但<strong>时钟每个周期都在翻转</strong>，寄存器内部的时钟电路每拍都在耗电，哪怕数据根本没变。

<strong>时钟门控</strong>（clock gating）的思路是：既然 `en=0` 时不需要更新，干脆把这组寄存器的时钟关掉。

![](assets/s3-01-synthesis-principles-12.svg)

标准单元库里有专门的<strong>集成时钟门控单元</strong>（ICG，integrated clock gating cell），内部由锁存器与门组合构成，保证门控后的时钟无毛刺。

### 综合工具怎么插

工具会在网表里识别共用同一使能信号 `en` 的寄存器组，满足最小比特位宽阈值时就用一个 ICG 替换掉这些反馈 MUX。DC 里用 `compile_ultra -gate_clock`（或 `insert_clock_gating`）打开；可以用 `set_clock_gating_style` 设定触发自动门控的最小寄存器位宽。

好处：

  - 去掉了一堆 MUX，面积变小；

  - en=0 时这组寄存器的时钟不翻转，动态功耗明显下降。

代价：

  - 时钟路径上多了一个单元，时钟树综合（CTS）和时序分析都要考虑它（en 到 ICG 有自己的 setup/hold 检查，叫 clock gating check）；

  - 门控单元太多太碎，反而给时钟树添麻烦。

{% hint style="success" %}
**和后端的联系**

curryGPU 的 `tensor_slice` RTL 里有一个手写的时钟门控模块 `tensor_clk_gate`。DC 日志的 Inferred memory devices 表中，它被推断出了一个 1 位锁存器 `GATE_GEN.en_l_reg`——这正是锁存器加与门式门控中的使能锁存器，属于有意设计而非编码缺陷。《读懂综合报告与案例分析》一章讲推断出锁存器警告时会再提到如何区分。项目文档 `rtl/impl/asic/check_clock_gate.md` 还记录了时钟门控在边界时序模型中导致下游时钟链路缺失的失效模式，因此门控单元在分层流程中须重点核查。

{% endhint %}

## 综合看不见连线：线负载模型与物理感知综合

### 问题在哪

《延迟从哪来，时序违例怎么修》一章说过：延迟 $$\approx R\times C$$，负载电容 = 后面所有门的输入电容 + <strong>导线电容</strong>。在先进工艺里，导线的电阻电容占的比重越来越大。

可是综合的时候，单元还没有摆放，<strong>谁离谁多远完全不知道</strong>，导线有多长也就不知道。不算导线，延迟会被严重低估；乱算，又会把工具引向错误的优化方向。

### 办法一：线负载模型（WLM）

传统做法是<strong>线负载模型</strong>（wire load model，WLM）：根据统计特性，按扇出数 $$k$$ 给出单根线网的平均线长与寄生电容估算值，本质上是一张查找表：

| 扇出 | 估计线长（示意） | 估计电容（示意） | 估计电阻（示意） |
| :-: | :------: | :------: | :------: |
| 1  |   8 µm   |  1.6 fF  |    少量    |
| 2  |  14 µm   |  2.8 fF  |    少量    |
| 4  |  26 µm   |  5.2 fF  |    较多    |
| 8  |  50 µm   |  10 fF   |    较多    |

WLM 通常按模块面积分档（模块越大，同样扇出的线越长）。问题也很明显：它只看扇出，不看位置。一根扇出为 2 的线，可能两个门挨着（几微米），也可能隔了半块芯片（几百微米）。在 90 nm 以前，连线影响相对小，WLM 还凑合；工艺越先进，WLM 和布局后的实际结果偏差越大。

### 办法二：物理感知综合

于是 EDA 厂商推出了<strong>物理感知综合</strong>（physical-aware synthesis）：在综合阶段执行快速粗布局，以基于几何坐标估算的曼哈顿线长替代 WLM 查表。

![](assets/s3-01-synthesis-principles-13.svg)

几家工具的叫法：

  - Synopsys DC 的 <strong>topographical 模式</strong>（启动 `dc_shell -topographical_mode`，需要 DC Ultra/Graphical 授权）：Synopsys 官方资料指出，该模式结合布局规划与物理约束替代线负载模型，显著提升与布局后结果的时序相关性；DC Graphical 还能将粗布局结果作为物理指导（physical guidance，`compile_ultra -spg`）传递给下游布局工具。物理感知需要额外提供工艺物理库（如 Milkyway 或 NDM 库、TLU+ 寄生参数文件）与布局规划边界（DEF 或物理约束）。

  - Cadence Genus 的 `syn_opt -physical`（iSpatial）等，思路相同。

  - 开源的 Yosys 不做物理感知；OpenROAD 流程在布局之后用 OpenROAD 自己的修复步骤（缓冲、改尺寸）去补。

{% hint style="warning" %}
**关键点**

看一份 DC 日志，可以从优化阶段的名字判断它是哪种模式。下一章和《读懂综合报告与案例分析》一章会看到 curryGPU 的 tensor\_slice 日志里出现了 `Beginning WLM Backend Optimization` 这一阶段——它跑的是<strong>传统的线负载模型模式</strong>，脚本里也没有设置任何物理信息。

{% endhint %}

## 综合在后端流程中的位置

最后用一张图把本章内容串起来：

![](assets/s3-01-synthesis-principles-14.svg)

## 带数字的综合算例

下面通过一个定量算例联合分析架构选择与流水线划分。

##### 题目

时钟周期 1.25 ns。一个模块里有：

  - 路径 P1：寄存器 $$\to$$ 32 位加法 $$\to$$ 寄存器；除加法外还有 0.25 ns 的其他逻辑；

  - 路径 P2：寄存器 $$\to$$ 8 位加法 $$\to$$ 寄存器；除加法外还有 0.20 ns 的其他逻辑。

加法器用本章表格里的示意数字（行波 $$30N$$ ps，前缀 $$40+25\lceil\log_2 N\rceil$$ ps；前缀 32 位面积是行波的 2.5 倍，8 位是 1.8 倍）。假设行波 32 位面积 100、8 位面积 25（示意）。寄存器的 clk$$\to$$Q 加 setup 共 0.10 ns。

##### 第一步：P1

行波：$$0.96 + 0.25 + 0.10 = 1.31$$ ns $$> 1.25$$，slack $$=-0.06$$ ✗。前缀：$$0.165 + 0.25 + 0.10 = 0.515$$ ns，slack $$=+0.735$$ ✓。工具会选前缀结构，面积 $$100\times 2.5 = 250$$。

##### 第二步：P2

行波：$$0.24 + 0.20 + 0.10 = 0.54$$ ns，slack $$=+0.71$$，已经满足，工具会选省面积的行波结构，面积 25。若全模块无差别采用最快前缀结构，P2 面积将变为 $$25\times1.8=45$$，产生 20 单位的面积浪费。

##### 第三步：如果 P1 是两级流水线

假设 P1 将 0.96 ns 加法与 0.25 ns 其他逻辑划分在两级流水线中，行波加法单级延迟为 $$0.96+0.10=1.06$$ ns，无需面积 250 的前缀结构即可收敛——这体现了 RTL 架构划分与逻辑综合之间的协同折中：合理增加一级流水线往往比在综合阶段以大幅面积代价换取速度更高效，而 retiming 正是工具在网表级自动调整寄存器边界的优化手段。

{% hint style="info" %}
**本章小结**

1.  逻辑综合包含三阶段：<strong>翻译</strong>（RTL $$\to$$ 通用门网表与运算符块）、<strong>工艺无关优化</strong>（布尔化简、常量传播、死逻辑删除）与<strong>工艺映射</strong>（受约束的 DAG 覆盖）。

2.  同一逻辑具有多种覆盖方案，面积与延迟呈 Pareto 折中；复合门（AOI/OAI）面积小且本征延迟低，但串联管结构使其带载能力较弱。

3.  综合是<strong>时序驱动</strong>的：负 slack 路径升尺寸/重组结构，正 slack 路径降尺寸省功耗；过严约束会导致面积、功耗与编译时间急剧膨胀。

4.  算术数据通路按路径约束选择结构（RCA vs 并行前缀、Booth + Wallace/Dadda 树）；时序优化包含常量删除（OPT-1206）、等价合并（OPT-1215）与 retiming。

5.  打平允许跨边界优化，但大设计需分层或自底向上综合以控制内存与时间；自动时钟门控用 ICG 替代反馈 MUX，降低动态翻转功耗并引入时钟门控时序检查。

6.  WLM 仅依扇出查表估算线载；物理感知综合通过粗布局获得互连几何距离，显著提升与后端签核的相关性。

{% endhint %}

## 练习

1.  化简 $$Y = A\cdot B\cdot C + A\cdot B\cdot\overline{C} + \overline{A}\cdot B$$，并说明化简后需要几个门。

2.  用本章的示意单元库，给 $$Y = A\cdot B + C\cdot D$$（不取反）找出面积最小的覆盖方案，并算出它的面积和延迟。

3.  一条三级流水线，各级组合延迟依次是 0.5 ns、1.5 ns、0.7 ns，寄存器开销（clk$$\to$$Q + setup）每级 0.1 ns。(a) 现在最高能跑多少 MHz？(b) 如果只允许 retiming（不加级数，组合逻辑可以在任意位置切开），最好能跑多少 MHz？

4.  某模块里有 64 个寄存器都由同一个 `en` 控制，`en` 平均只有 10% 的时间为 1。用自己的话解释为什么这里适合插时钟门控，以及插了以后时序分析多了什么检查。

5.  综合后得到 slack $$=+0.02$$ ns 时，能否保证布局布线后时序依然收敛？请给出至少两条工程理由。

6.  一个设计有 10 万个寄存器、上千个小模块，用 DC 全部打平综合跑了很久。列出两种可以缩短运行时间的层次化综合策略，并说明各自代价。

## 练习答案与讲解

### 第 1 题：布尔化简

前两项提公因式 $$A\cdot B$$： 

$$
A B C + A B \overline{C} = A B (C+\overline{C}) = A B
$$

 于是 $$Y = A B + \overline{A} B = B (A + \overline{A}) = B$$。

答案是 $$Y=B$$，<strong>一个门都不需要</strong>，直接把 B 连到 Y。这个例子说明：RTL 里写得再啰嗦，只要逻辑等价，综合工具会帮你化简到底。但反过来也要小心——若 RTL 编码错误导致逻辑意外冗余，工具也会严格按布尔等价性将其化简消除，因此功能仿真验证必不可少。

### 第 2 题：$$AB+CD$$ 的覆盖

几个候选：

  - AND2 + AND2 + OR2：面积 $$3+3+3=9$$，延迟 $$22+24=46$$ ps；

  - NAND2 + NAND2 + NAND2：$$\overline{\overline{AB}\cdot\overline{CD}} = AB+CD$$，面积 $$2+2+2=6$$，延迟 $$15+15=30$$ ps；

  - AOI22 + INV：面积 $$4+1=5$$，延迟 $$28+10=38$$ ps。

面积最小的是 <strong>AOI22 + INV（面积 5，延迟 38 ps）</strong>；延迟最小的是<strong>三个 NAND2（面积 6，延迟 30 ps）</strong>。若该路径位于关键路径，工具倾向选择全 NAND2 方案；若时序裕量充裕，则选择 AOI22+INV 以节省面积，这体现了工艺映射中的面积–延迟折中。

### 第 3 题：retiming 的极限

(a) 最慢的一级是 $$1.5 + 0.1 = 1.6$$ ns，周期至少 1.6 ns，频率 $$1000/1.6 = 625$$ MHz。

(b) 总组合延迟 $$0.5+1.5+0.7 = 2.7$$ ns，三级平均分，每级 0.9 ns，加寄存器开销 0.1 ns，周期 1.0 ns，频率 1000 MHz。

讲解：retiming 不改变总的组合延迟，也不改变级数，只是在各流水级之间均衡分配组合延迟。理想情况下能把每一级都均衡到平均值。但现实中逻辑不能在任意位置切开（比如一个乘法器内部能切的点有限），寄存器挪过去位数还可能变多，所以实际结果会比 1000 MHz 低一些，介于 625 和 1000 MHz 之间。

### 第 4 题：时钟门控

不门控时，64 个寄存器每个时钟有效沿都被触发一次，即使 90% 的时间数据不变，寄存器内部的时钟相关电路也在白白耗电，另外还要 64 个 MUX。插一个 ICG 以后，90% 的时间这 64 个寄存器的时钟都停着，时钟翻转功耗大约降到原来的 10% 左右（再加上 ICG 自己的功耗），MUX 也省掉了。

多出来的检查：`en` 信号到 ICG 的使能端要满足<strong>时钟门控检查</strong>（clock gating setup/hold），保证 `en` 在时钟有效沿之前稳定，否则门控后的时钟会出毛刺或丢拍。此外 ICG 在时钟路径上，CTS 和时钟延迟分析都要把它算进去。

### 第 5 题：综合 slack 为正不等于没问题

至少三条理由：

1.  <strong>连线是估计的</strong>：WLM 只按扇出查表，物理感知综合也只是粗摆放，布局布线后真实线长、绕线、耦合电容都会让延迟变大；

2.  <strong>时钟是理想的</strong>：综合时一般没有真实时钟树，时钟偏斜（skew）、时钟树带来的不确定性都没算进去；

3.  <strong>后端还会插入东西</strong>：缓冲器、扫描链（DFT）、保持时间修复等，都会改变路径。

\+0.02 ns 的余量非常小，布局布线后几乎一定会变成负的。正确做法是综合时就留出余量（适当加大 clock uncertainty），并在布局布线后用签核 STA 重新确认。

### 第 6 题：大设计的层次策略

1.  <strong>保留层次 / 分层综合</strong>：用 `compile_ultra -no_autoungroup` 或对大模块 `set_ungroup false`，让工具按模块分开优化。代价：跨模块边界的优化没了，面积和时序可能变差一些。

2.  <strong>自底向上（bottom-up）综合</strong>：先单独综合大的子模块，存成网表或 `.ddc`，顶层综合时把它们当作已完成的块（设 `dont_touch` 或用模块时序模型）。代价：需要给每个子模块写约束（时间预算），预算分配不好，子模块各自满足、拼起来却不满足。

这两种做法的核心都是将大规模单一网表分解为多个可控子问题。《读懂综合报告与案例分析》一章的 `tensor_slice` 案例里，DC 日志显示它在 Pass 1 之前打平了 12066 个层次中的 11801 个——这和本题讨论的正是同一问题。

## 延伸阅读

  - Yosys 官方文档，Mapping to cell libraries 一节：`https://yosyshq.readthedocs.io/projects/yosys/en/latest/using_yosys/synthesis/cell_libs.html`

  - Yosys 源码中 `synth` 命令的完整步骤：`https://github.com/YosysHQ/yosys/blob/main/techlibs/common/synth.cc`

  - OpenROAD-flow-scripts 流程变量说明（含 `SYNTH_HIERARCHICAL`、`ABC_AREA` 等变量）：`https://openroad-flow-scripts.readthedocs.io/en/latest/user/FlowVariables.html`

  - P. Sauter, T. Benz 等，<em>Insights from Basilisk: Are Open-Source EDA Tools Ready for a Multi-Million-Gate, Linux-Booting RV64 SoC Design?</em>，arXiv:2405.04257：`https://arxiv.org/abs/2405.04257`

  - Synopsys Design Compiler Graphical 产品页（topographical 技术与物理指导的官方介绍）：`https://www.synopsys.com/implementation-and-signoff/rtl-synthesis-test/design-compiler-graphical.html`

  - G. De Micheli，<em>Synthesis and Optimization of Digital Circuits</em>，McGraw-Hill，1994（逻辑综合经典教材）
