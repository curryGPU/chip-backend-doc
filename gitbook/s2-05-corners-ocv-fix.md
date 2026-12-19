# 工艺角、片上偏差与时序修复

{% hint style="info" %}
**本课目标**

  - 理解 PVT（工艺、电压、温度）与 RC 寄生角对器件及互连延迟的影响，掌握 setup/hold 签核角选择及温度反转效应；

  - 掌握多模式多角（MCMM）、片上偏差（OCV/AOCV/POCV/LVF）与共同路径悲观消除（CRPR）的计算机制；

  - 掌握 setup、hold 与设计规则违例（DRV）的修复手段及各自在 CTS 前后的流程顺序。

{% endhint %}

SDC 规定了时序目标与路径例外，而芯片在不同制造批次、供电波动与工作温度下的真实延迟边界由 PVT 工艺角、RC 寄生角及片上偏差（OCV）共同决定。本章先建立多角多模式分析与片上偏差模型，再系统阐述时序与电气规则违例的工程修复方法。

## PVT 参数对器件延迟的物理影响

集成电路单元的开关延迟主要由三大物理维度决定：工艺（Process）、电压（Voltage）与温度（Temperature），合称 <strong>PVT</strong>。

![](assets/s2-05-corners-ocv-fix-1.svg)

### 工艺（P）

晶圆制造中有效沟道长度 $$L_{\text{eff}}$$ 起伏、栅氧厚度 $$t_{\text{ox}}$$ 偏差及随机掺杂涨落（RDF）会直接改变晶体管的阈值电压 $$V_{th}$$ 与载流子迁移率 $$\mu$$，进而导致等效导通电阻 $$R_{\text{on}}$$ 与寄生电容偏离标称值，使单元延迟呈现统计分布。

### 电压（V）

电压越高，晶体管导通越充分，等效导通电阻越小，开关速度越快。标称电压为设计基准值，但实际芯片内部电压存在全局供电偏差及电流流经电源网络产生的压降（IR drop，见《电源网络与 IR drop》一章）。因此分析时通常取标称值 $$\pm$$ 一定百分比，以最低电压校验最慢路径，以最高电压校验最快路径。

### 温度（T）

芯片工作时会产生自热，工作结温（junction temperature）范围取决于应用场景（如消费级常见 0–125°C，工业/车规常见 $$-40$$–125°C）。传统工艺下温度升高导致载流子迁移率下降、单元变慢；但在先进工艺及低电压下可能出现反向趋势，即温度反转现象。

## 工艺角：边界工艺偏差建模

### 五个角

工艺偏差是连续分布的，不可能每种情况都去分析。代工厂的做法是：用 SPICE 模型给出几组<strong>极端但仍合格</strong>的情况，叫<strong>工艺角</strong>（process corner）。名字用两个字母，<strong>第一个字母说 NMOS，第二个字母说 PMOS</strong>：

![](assets/s2-05-corners-ocv-fix-2.svg)

  - <strong>tt</strong>（typical-typical）：典型，大多数芯片落在这附近

  - <strong>ss</strong>（slow-slow）：NMOS 与 PMOS 均慢，对应最慢器件条件——setup 签核主工艺角

  - <strong>ff</strong>（fast-fast）：NMOS 与 PMOS 均快，对应最快器件条件——hold 签核主工艺角

  - <strong>fs / sf</strong>：一个快一个慢。上升沿（PMOS 负责）和下降沿（NMOS 负责）速度差别很大，对数字时序一般不是最坏，但对上升下降对称性敏感的电路（比如时钟占空比、SRAM、模拟电路）很重要

### PVT 组合工艺角

单元库（Liberty 文件）按 PVT 组合分别建库：每一组工艺角、电压与温度条件对应一个 `.lib` 文件，内部所有单元的延迟与功耗查找表均在该条件下仿真提取。例如开源 SkyWater 130 nm 标准单元库 `sky130_fd_sc_hd` 包含：

| 文件名中的角         | 含义                                  | 典型用途  |
| :------------- | :---------------------------------- | :---- |
| `tt_025C_1v80` | 典型工艺，25°C，1.80V                     | 参考    |
| `ss_100C_1v60` | 慢工艺，100°C，1.60V（电压低于标称）             | setup |
| `ff_n40C_1v95` | 快工艺，$$-40$$°C（n 表示负号），1.95V（电压高于标称） | hold  |

可见最慢角由<strong>慢工艺 + 低电压 + 高温</strong>构成，最快角由<strong>快工艺 + 高电压 + 低温</strong>构成（不考虑温度反转时）。

### 读懂 `tt_v0p9_25c`

工作区 `eda.toml` 里的 corner 名是 `tt_v0p9_25c`，拆开看：

![](assets/s2-05-corners-ocv-fix-3.svg)

使用小写字母 `p` 替代小数点、用 `n` 替代负号，是为了避免文件名中包含非法字符或歧义符号。不同代工厂的字段顺序各有差异（sky130 按工艺、温度、电压排列，本例按工艺、电压、温度排列），读取时依据字母前缀识别即可。

需要说明的是：`tt_v0p9_25c` 仅属于<strong>典型角</strong>，可用于评估设计在标称条件下的频率潜力，但<strong>不可用于签核</strong>。流片签核前，setup 必须在慢角下验证、hold 必须在快角下验证。当前工作区仅包含该典型角，适合早期架构探索与综合评估，尚不满足全角签核条件（工作区 `rtl/impl/asic/asap7_liberty.py` 也仅支持合并 ASAP7 RVT 库的 TT 与 FF 两个工艺角，同属探索用途）。

## RC 角：导线也有快慢

### 导线的工艺偏差

工艺偏差不只发生在晶体管上，金属导线也一样：线做得宽一点、厚一点，电阻 $$R$$ 变小，但和邻居、和上下层的电容 $$C$$ 变大；做得窄一点、薄一点，$$R$$ 变大，$$C$$ 变小。

![](assets/s2-05-corners-ocv-fix-4.svg)

于是寄生参数提取（见《寄生参数与信号完整性》一章）也要分几个角：

| RC 角             | 特征                     | 对谁最坏                                     |
| :--------------- | :--------------------- | :--------------------------------------- |
| typical（nominal） | 典型                     | 参考                                       |
| Cworst（Cmax）     | 电容最大                   | 门延迟主导的路径（输出驱动面临更大的容性负载充放电时间常数），常用于 setup |
| RCworst          | $$R \times C$$ 最大（电阻大） | 长导线为主的路径，常用于 setup                       |
| Cbest（Cmin）      | 电容最小                   | 常用于 hold                                 |
| RCbest           | $$R \times C$$ 最小      | 常用于 hold                                 |

为什么 setup 需要同时验证 Cworst 与 RCworst？因为不同路径的延迟主导成分不同：短线高扇出路径由单元延迟主导，电容越大延迟越差；跨模块长连线路径由互连线 $$RC$$ 延迟主导，线电阻越大延迟越差，单一角无法覆盖所有路径极值。

## setup 和 hold 分别在哪些角查

{% hint style="warning" %}
**关键点**

<strong>setup 关注最慢路径</strong>：数据到达过晚导致下个捕获沿无法锁存，故必须在最慢组合下验证：慢工艺 + 低电压 +（常规）高温 + Cworst/RCworst。

<strong>hold 关注最快路径</strong>：新数据到达过早破坏同沿旧数据保持窗口，故必须在最快组合下验证：快工艺 + 高电压 +（常规）低温 + Cbest/RCbest。

{% endhint %}

![](assets/s2-05-corners-ocv-fix-5.svg)

实际项目里往往更保守：<strong>hold 在所有角都要查</strong>。原因是 hold 主要取决于<strong>时钟偏差</strong>和<strong>最短数据路径</strong>之差，而时钟树和数据路径的单元、线长比例不同，在慢角下它们的变化幅度也不同，慢角下也可能冒出 hold 违例。

## 温度反转效应

### 现象

传统高电压工艺下温度越高单元越慢。但在先进工艺节点（约 65 nm 及以下）与低工作电压下，部分单元反而在低温下延迟更大，称为<strong>温度反转</strong>（temperature inversion，亦称 inverted temperature dependence，ITD）。

![](assets/s2-05-corners-ocv-fix-6.svg)

### 原因（简化版）

温度对晶体管有两个作用，方向相反：

1.  温度升高，载流子<strong>迁移率下降</strong>，电流变小 $$\Rightarrow$$ 变慢

2.  温度升高，<strong>阈值电压 $$V_{th}$$ 下降</strong>，晶体管更容易打开，电流变大 $$\Rightarrow$$ 变快

电源电压较高时，栅源过驱动电压远高于 $$V_{th}$$，阈值变化影响微弱，迁移率下降机制占主导；在低电源电压下，栅压余量缩小，阈值电压升高引起的驱动电流衰减占主导，导致温度越低速度越慢。

### 对签核的影响

Synopsys 的 Ali Dasdan 和 Ivan Hom 在 2006 年的论文 <em>Handling Inverted Temperature Dependence in Static Timing Analysis</em>（ACM TODAES）中系统分析了该现象：

  - 最慢延迟温度不一定对应最高温，而可能出现在最低温；先进工艺 setup 签核通常需同时覆盖 $$-40$$°C 与 125°C 两个慢角

  - 延迟随温度的变化曲线可能呈非单调性，极值点可能落于中间温度，仅验证端点温度存在漏检风险

  - 同理，最快延迟温度亦不必然为最低温

`tensor_slice` 用的 SMIC 28nm 库、0.9V 电压，正处在需要关注温度反转的范围里。它在哪个温度最慢，要以代工厂和库的说明为准，这里不做猜测。

## 多模式多角 MCMM

### 模式和角

除了 PVT，芯片还会在不同的<strong>工作模式</strong>（mode）下运行，每种模式的 SDC 不同：

  - 功能模式（functional）：正常跑 800MHz

  - 扫描测试模式（scan / test）：用测试机慢速移入移出测试向量，时钟和路径完全不同

  - 低功耗模式：降压降频

一个工作模式与一个工艺角的组合称为一个<strong>场景</strong>（scenario；OpenSTA 新版本称 scene）。同时在多个场景下进行静态时序分析与优化，称为<strong>多模式多角</strong>（MCMM，multi-mode multi-corner）。

![](assets/s2-05-corners-ocv-fix-7.svg)

上表为示意场景矩阵（电压与温度按标称 0.9 V 的 $$\pm$$10% 取值）。每个单元格标明该场景的主检查目标，横线表示不分析该组合。工程量产项目中场景数量可达数十个，为控制计算开销，通常会筛选出具备包络覆盖能力的支配场景（dominant scenarios）。

在 OpenSTA 中，早期版本通过 `define_corners` 定义工艺角，并配合 `read_liberty -corner` 与 `read_spef -corner` 绑定单元库与寄生参数；新版引入 `define_scene`，将模式（SDC）、单元库与寄生参数统一绑定为场景对象。

## 片上偏差 OCV 与 derate

### 同一颗芯片上也不一样

工艺角表征不同晶圆或不同芯片之间的全局系统性偏差（inter-die variation）。然而在<strong>同一颗芯片</strong>内部，不同物理位置的晶体管和互连线仍存在局部掺杂涨落、光刻线宽微差以及局部 IR drop 与温度梯度，导致同型号相邻器件速度不一致。这种芯片内部的空间局部差异称为<strong>片上偏差</strong>（OCV，on-chip variation，即 intra-die variation）。

### 为什么对时序很要紧

setup 检查涉及两条路径：发射时钟路径加数据路径，以及捕获时钟路径。最坏情形为<strong>发射侧整体偏慢而捕获侧偏快</strong>；若对所有单元采用统一延迟值，将漏检此类空间偏差。

### derate：给延迟乘一个系数

最简单的做法是给延迟乘一个<strong>降额系数</strong>（derate）。OpenSTA 的命令：

``` SDC
set_timing_derate -early 0.95    ;# 早到的路径：延迟按 95% 算（更快）
set_timing_derate -late  1.05    ;# 晚到的路径：延迟按 105% 算（更慢）
```

可以用 `-clock`/`-data` 只对时钟或数据路径设，用 `-cell_delay`/`-net_delay` 只对单元或导线设。

对 setup 检查，最慢（late）路径为发射时钟路径与数据路径，最快（early）路径为捕获时钟路径：

![](assets/s2-05-corners-ocv-fix-8.svg)

### 算例

设（示意数字）：时钟周期 1.25ns；发射时钟路径 0.40ns；数据路径 0.90ns；捕获时钟路径 0.40ns；setup 时间 0.04ns，不计 uncertainty。

|                            |           不加 derate           |             derate $$\pm$$5%              |
| :------------------------- | :---------------------------: | :---------------------------------------: |
| 到达 = 发射时钟 + 数据             |    $$0.40 + 0.90 = 1.30$$     |   $$(0.40 + 0.90) \times 1.05 = 1.365$$   |
| 要求 = 周期 + 捕获时钟 $$-$$ setup | $$1.25 + 0.40 - 0.04 = 1.61$$ | $$1.25 + 0.40 \times 0.95 - 0.04 = 1.59$$ |
| slack                      |           $$+0.31$$           |                $$+0.225$$                 |

施加 derate 后 slack 减小 0.085 ns，反映了平坦 OCV 模型引入的额外时序悲观裕量。

## AOCV、POCV 与 LVF

### 平坦 derate 的问题

上述全局统一降额称为平坦 OCV（flat OCV）。其缺陷在于过度悲观：当路径上各逻辑级的随机工艺偏差近似相互独立时，正负快慢偏差在统计上部分抵消，路径总标准差随级数 $$N$$ 按 $$\sqrt{N}$$ 增长而非线性增长。假设一条 30 级的长路径每一级同时处于最坏单边极值（+5%），在统计上极难发生。

### AOCV：按深度和距离查表

<strong>AOCV</strong>（advanced OCV）把 derate 做成一张表，按<strong>路径深度</strong>（经过几级单元）和<strong>距离</strong>（路径覆盖的芯片范围）查值：级数越多，derate 越小（随机偏差抵消）；距离越远，derate 越大（远处的系统性差异更大）。

![](assets/s2-05-corners-ocv-fix-9.svg)

### POCV 与 LVF：单元延迟统计建模

<strong>POCV</strong>（parametric OCV）采用统计参数化方法：每个单元延迟由均值 $$\mu$$ 与标准差 $$\sigma$$ 表征。整条路径的均值延迟为各级 $$\mu$$ 之和；在各单元随机偏差相互独立的假设下，路径标准差为各级 $$\sigma$$ 的均方根和（$$\sqrt{\sum \sigma_i^2}$$），进而以 $$\mu + 3\sigma$$ 作为统计检查边界。

以一条 10 级路径为例（每级 $$\mu = 50$$ ps，$$\sigma = 3$$ ps）：

  - 若每级独立按最坏 $$3\sigma$$ 边界线性累加（等效于平坦降额）：$$10 \times (50 + 9) = 590$$ ps

  - 按统计平方和开方合成：$$\mu_{\text{路径}} = 500$$ ps，$$\sigma_{\text{路径}} = \sqrt{10} \times 3 \approx 9.5$$ ps，取 $$\mu + 3\sigma \approx 528$$ ps

后者少了约 60ps 的悲观量。在 1.25ns 的周期里，60ps 相当于周期的近 5%，足够决定一条路径是否需要修。

单元的 $$\sigma$$ 从哪里来？由单元库提供。<strong>LVF</strong>（Liberty Variation Format）是 Liberty 格式的扩展，在每个单元的每条时序弧上，按输入转换时间和输出负载给出一张 $$\sigma$$ 表（比如 `ocv_sigma_cell_rise` 这类表格），由 Liberty 技术咨询委员会（LTAB）推动标准化。AOCV、POCV、LVF 主要在商用签核工具（PrimeTime、Tempus 等）中使用；本书用到的开源 OpenSTA 提供 `set_timing_derate` 这样的平坦 derate。

![](assets/s2-05-corners-ocv-fix-10.svg)

## CRPR：共同路径悲观消除

### 物理矛盾：共用时钟缓冲器无法同时快慢分裂

再看前面 derate 那张图：发射时钟和捕获时钟在分叉之前<strong>共用</strong>了一段时钟树（图里的第一个缓冲器）。做 setup 检查时，这段共同路径在发射侧按 late（慢）算，在捕获侧又按 early（快）算。可它是<strong>同一个物理单元</strong>，在同一个时钟沿上不可能既快又慢。这部分人为多出来的悲观量必须减掉，这叫<strong>共同路径悲观消除</strong>（CRPR，clock reconvergence pessimism removal；也叫 CPPR，common path pessimism removal）。

![](assets/s2-05-corners-ocv-fix-11.svg)

### 算例

接着上一节的例子，把时钟路径拆开：共同路径 0.30ns，分叉后发射侧、捕获侧各自 0.10ns，derate 仍是 $$\pm$$5%。

  - 共同路径在发射侧按 late：$$0.30 \times 1.05 = 0.315$$ns

  - 共同路径在捕获侧按 early：$$0.30 \times 0.95 = 0.285$$ns

  - 两者之差 $$0.315 - 0.285 = 0.03$$ns，就是共同路径带来的悲观量

CRPR 把这 0.03ns 加回 slack：$$+0.225 + 0.03 = +0.255$$ns。

{% hint style="warning" %}
**关键点**

CRPR 补偿值等于共同路径的（late 延迟 $$-$$ early 延迟）。时钟树分叉点越靠近终点触发器（共同路径越长），消除的人为悲观量越多。这也是物理实现中优先将紧耦合通信寄存器布局在相近时钟分支的原因之一。

{% endhint %}

对 hold 检查，如果发射和捕获是<strong>同一个时钟沿</strong>，共同路径的悲观量同样要全部去掉。商用签核工具和 OpenSTA 都实现了 CRPR（OpenSTA 源码里有专门的 `Crpr` 模块，并有 `sta_crpr_enabled` 变量控制开关）。

## 时序修复大全

前文明确了工艺角与偏差检查条件，本节系统梳理违例修复措施。基础器件级延迟调控包括调整驱动尺寸、缩减逻辑级数、调整时钟频率与供电电压，后端实现主要通过前两类衍生工程手段完成优化（<strong>本节示例延迟均为示意数值</strong>）。

统一的例子：时钟周期 1.25ns，setup 时间与 uncertainty 合计 0.09ns，所以数据路径（含 clk$$\to$$Q）最多可用 1.16ns。

### setup 修复 1：换大单元（upsize）

关键路径上有一个驱动了很多负载的 X1 门，延迟 0.30ns。换成 X4，自己的延迟降到 0.14ns，但输入电容变大，让前一级慢了 0.04ns：

![](assets/s2-05-corners-ocv-fix-12.svg)

净收益 $$0.16 - 0.04 = 0.12$$ns。代价：面积和功耗增加，前级变慢（所以要算净收益）。这是工具最常做、改动最小的修复。

### setup 修复 2：换低阈值电压单元（Vt swap）

同一个功能、同样大小的单元，代工厂常常提供几种<strong>阈值电压</strong>（$$V_{th}$$）的版本，比如 HVT（高阈值）、RVT/SVT（标准阈值）、LVT（低阈值）、ULVT/SLVT（更低）。阈值越低，晶体管越容易打开，<strong>越快</strong>；但关断时也关不紧，<strong>漏电越大</strong>——亚阈值漏电随阈值电压降低大致呈指数增长。

![](assets/s2-05-corners-ocv-fix-13.svg)

修前修后：路径上把两个 RVT 单元换成同尺寸的 LVT，每个快 0.03 ns，路径从 1.21 ns 降到 1.15 ns，slack 从 $$-0.05$$ 变成 $$+0.01$$ ns。优势在于<strong>物理占地面积（footprint）不变、无需重排布局</strong>，极适合布线后精细修复。代价是静态漏电功耗大幅上升，移动及低功耗芯片对此高度敏感。

常见策略：主体用 RVT 或 HVT，只在关键路径上用 LVT，并统计 LVT 单元的比例作为一项指标。OpenROAD 的 ASAP7 平台允许通过 `ASAP7_USE_VT` 选择多种阈值电压的库（默认只用 RVT），OpenROAD-flow-scripts 在布线前的修复步骤里也有 `vt_swap` 这一类修复动作。工作区目前使用的是 SMIC 28 nm 的 <strong>RVT</strong> 库（`summary.json` 记录为 `HDC30P140 RVT`），若需通过阈值电压替换优化时序，须引入对应的 LVT 库。

### setup 修复 3：插缓冲器（buffering）

<strong>长导线</strong>的延迟和长度大致是<strong>平方</strong>关系：导线的 $$R$$ 和 $$C$$ 都和长度成正比，所以 $$R \times C \propto L^2$$。在中间插一个缓冲器（repeater），把一根长线切成两段：每段长度减半，每段的 $$RC$$ 延迟变成原来的 1/4，两段加起来是原来的一半，再加上缓冲器自己的延迟。

![](assets/s2-05-corners-ocv-fix-14.svg)

缓冲器还有第二个用途：<strong>隔离非关键负载</strong>。当某单元驱动 30 个负载时，可将非关键的 25 个分支挂接至新增缓冲器下游，使关键路径仅承受剩余 5 个负载电容。

代价：多了单元（面积、功耗），而且缓冲器要有地方放；插太多会造成局部拥塞。

### setup 修复 4：逻辑重构

在保持布尔功能不变的前提下，除了缩减总体逻辑级数，还可以重构逻辑树拓扑，将<strong>最晚到达的关键信号</strong>前移至靠近输出端的位置。

![](assets/s2-05-corners-ocv-fix-15.svg)

如果 late 信号到达时已经是 0.80 ns，每级 AND 0.10 ns：修前 $$0.80 + 3 \times 0.10 = 1.10$$ ns，修后 $$0.80 + 0.10 = 0.90$$ ns，快了 0.20 ns，而门的数量一个没变。综合工具会自动执行结合律、交换律重组、提取公因式及复合门映射等变换——这也是综合工具优化质量差异的重要来源，后文 Basilisk 案例即体现了这一效果。

### setup 修复 5：有用偏斜（useful skew）

前述方法均着眼于<strong>缩短数据路径延迟</strong>。有用偏斜则采用另一维度：<strong>推迟捕获触发器的时钟到达时刻</strong>以放宽当前级周期预算。由于捕获触发器同时作为下一级路径的发射端，下一级可用时间会等量缩减，因此前提条件是下一级具备充足正裕量。

![](assets/s2-05-corners-ocv-fix-16.svg)

有用偏斜通常在 CTS 阶段或之后由工具自动做（调整某些触发器的时钟树延迟）。代价：时钟树更复杂；而且一个触发器往往同时是很多路径的终点和起点，要所有相关路径都有余量才能挪。还要注意它对 hold 的影响：捕获时钟晚到会让这一级的 hold 更难满足。

### setup 修复 6：加流水线（pipelining）

如果一条路径的组合逻辑本身就是 2.0ns，怎么改单元都不可能塞进 1.16ns，就只能<strong>改设计</strong>：在中间插一级触发器，把它拆成两段，每段一个周期。

![](assets/s2-05-corners-ocv-fix-17.svg)

代价：输出延时增加一个时钟周期（latency 增加 1 拍），且额外引入一组寄存器（面积、功耗与时钟负载上升）；更重要的是需要修改 RTL 及配套控制逻辑并重新进行功能验证，须由前后端协同评估。部分综合工具支持寄存器重定时（retiming），可在保持功能等价的前提下自动迁移已有寄存器位置。

### setup 修复小结

| 方法    | 原理                   | 主要代价          | 谁来做       |
| :---- | :------------------- | :------------ | :-------- |
| 换大单元  | 驱动电阻 $$R\downarrow$$ | 面积、功耗；拖慢前级    | 工具自动      |
| 换 LVT | 阈值低，电流大              | 漏电大幅增加        | 工具自动，人控比例 |
| 插缓冲器  | 切长线、隔离负载             | 面积、拥塞         | 工具自动      |
| 逻辑重构  | 晚到信号靠近输出、减级数         | 几乎无，但工具能力有限   | 综合工具 / 前端 |
| 有用偏斜  | 向有余量的下一级转移时间裕量       | 时钟树复杂；影响 hold | CTS 工具    |
| 加流水线  | 一段拆两段                | 多 1 拍延迟；改 RTL | 前端        |

### hold 修复：插延迟单元

hold 违例说明数据<strong>来得太快</strong>。修复的办法简单直接：<strong>在数据路径上加延迟</strong>。单元库里常有专门的延迟单元（delay cell，名字里常带 DLY），它们故意做得很慢、面积又不太大；也可以用小缓冲器。

![](assets/s2-05-corners-ocv-fix-18.svg)

算例：FF2 的时钟比 FF1 晚到 0.12 ns（时钟偏差），hold 时间 0.02 ns；FF1 的 clk$$\to$$Q 0.08 ns，路径线延迟 0.05 ns，hold 要求新数据到达时刻 $$\ge$$ 捕获时钟到达时刻 + hold 时间：

  - 修前：到达 $$0.08 + 0.05 = 0.13$$，要求 $$0.12 + 0.02 + 0.02$$（最后一项是 hold uncertainty，示意）$$= 0.16$$，slack $$= -0.03$$ns

  - 插 0.05ns 延迟单元：到达 $$0.18$$，slack $$= +0.02$$ns

<strong>但一定要检查 setup</strong>：这条路径如果同时也是某个长路径的一部分（比如 FF1 的输出既直接到 FF2，又经过一大串逻辑到 FF3），延迟单元要插在<strong>只影响短路径</strong>的分支上，否则修好 hold 弄坏 setup。工具在修 hold 时会同时看 setup 余量，OpenROAD 的文档也写明，修 hold 插入的缓冲器默认不会造成 setup 违例（除非显式允许）。

### 为什么 hold 修复要放在 CTS 之后

![](assets/s2-05-corners-ocv-fix-19.svg)

原因有三：

1.  <strong>hold 违例主要由时钟偏差决定</strong>。CTS 之前用的是理想时钟，所有触发器的时钟同时到达，skew 为 0，算出来的 hold 情况和真实情况相差很大。CTS 之后时钟树建好了，每个触发器的时钟到达时间才算得出来。

2.  <strong>提前修会白修甚至修反</strong>。CTS 前按假设修了一堆 hold，CTS 后 skew 一变，有些地方的延迟单元白插了（浪费面积、可能损害 setup），有些地方又冒出新违例。

3.  <strong>先 setup 后 hold</strong>。setup 优化涉及单元尺寸更换与缓冲器插入，会改变路径延迟；hold 修复通过增加延迟实现，须安排在 setup 收敛基本稳定之后，避免两者相互干扰。

OpenROAD 的 `repair_timing` 文档就明确写着：它应该在时钟树综合之后、使用传播时钟时运行。OpenROAD-flow-scripts 的流程也在 CTS 之后、全局布线之后分别调用修复。布线之后还要再查一次，因为真实的线负载和串扰（SI）会改变短路径延迟。

### 设计规则违例（DRV）的修复

上一章讲了三种设计规则：最大转换时间、最大电容、最大扇出。它们的修复办法和 setup 修复的工具箱基本相同：

![](assets/s2-05-corners-ocv-fix-20.svg)

  - <strong>最大扇出 / 最大电容</strong>：插缓冲树，把负载分摊（上图）；或者把负载很重的驱动门换大

  - <strong>最大转换时间</strong>：通常是驱动太弱或线太长。换大驱动、在长线中间插缓冲器

  - <strong>长线</strong>：OpenROAD 的 `repair_design` 命令正是做这些事：它在线网上插入缓冲器来修复最大转换时间、最大电容和最大扇出违例，并在长线上插缓冲器减小线上的 RC 延迟，同时调整门的尺寸让转换时间正常化

为什么要先修 DRV 再修时序？因为转换时间超出单元库表格范围时，延迟是外推出来的，不可信。电气上不健康的网络，算出来的时序也没有意义。所以 OpenROAD-flow-scripts 的流程是：布局后先 `repair_design`，再在 CTS 之后 `repair_timing`。

## 案例

{% hint style="info" %}
**案例：Caravel 的三角签核与 3.75% 的 derate**

Caravel（Efabless 与 Google 开放 MPW 流片计划使用的 SoC，SkyWater 130nm）的公开仓库里，顶层 `Makefile` 给出了三个 STA 目标：`caravel_timing_typ`、`caravel_timing_slow`、`caravel_timing_fast`。它们读入的标准单元库分别是：

  - 典型：`sky130_fd_sc_hd__tt_025C_1v80.lib`（tt，25°C，1.80V）

  - 慢：`sky130_fd_sc_hd__ss_100C_1v60.lib`（ss，100°C，1.60V）

  - 快：`sky130_fd_sc_hd__ff_n40C_1v95.lib`（ff，$$-40$$°C，1.95V）

每个目标均同时报告 `report_checks -path_delay min` 与 `-path_delay max`（即 hold 与 setup），以及 `report_worst_slack -max/-min`，严格遵循慢角查 setup、快角查 hold 且全角覆查双向违例的签核规范。

它的签核 SDC（`signoff/caravel/caravel.sdc`）最后几行是：

``` SDC
# check ocv table (not provided)
set derate 0.0375
set_timing_derate -early [expr 1-$derate]
set_timing_derate -late [expr 1+$derate]
```

注释说得很坦白：没有拿到 OCV 表（也就没法用 AOCV/POCV），于是用了 $$\pm$$3.75% 的平坦 derate。这是开源工艺、开源工具下非常实际的做法。

另外，VLSI-DA 的开源教程《Multi-corner STA》用同样的 sky130 库演示了 OpenSTA 的多角分析：定义 `wc`/`bc`/`typ` 三个角，`wc` 用 ss 库配 max 寄生参数查 setup，`bc` 用 ff 库配 min 寄生参数查 hold。

来源：  
<https://github.com/efabless/caravel>（`Makefile`、`signoff/caravel/caravel.sdc`）；<https://vlsida.github.io/chip-tutorials/sta-mc.html>。

{% endhint %}

{% hint style="info" %}
**案例：Basilisk 通过逻辑重构将主频提升 2.3 倍**

Basilisk 是 ETH Zürich 和博洛尼亚大学的开源、能跑 Linux 的 64 位 RISC-V SoC，用 IHP 的开放 130 nm 工艺、全开源 EDA 工具（Yosys + OpenROAD）实现。论文 <em>Basilisk: Achieving Competitive Performance with Open EDA Tools on an Open-Source Linux-Capable RISC-V SoC</em>（Sauter 等，arXiv:2405.03523）报告，通过改进<strong>综合</strong>，设计的时序提高了 2.3 倍（33 MHz $$\to$$ 77 MHz），主要分三步：

| 改进                                |   频率   | 关键路径逻辑级数 |
| :-------------------------------- | :----: | :------: |
| 起点                                | 33 MHz |   182    |
| 多路选择器优化：将 Yosys 为部分位选生成的移位器改为选择器树 | 37 MHz |   149    |
| 重写 ABC 逻辑优化脚本（与逻辑综合研究者、ABC 开发者合作） | 71 MHz |    54    |
| 手写 FMA 单元代替通用的乘加推断，关键路径缩短 9%      | 77 MHz |    —     |

该案例表明：<strong>逻辑级数</strong>对主频影响决定性极强——级数从 182 降至 54 使频率翻倍以上，后端换单元或插缓冲器难以达到同等收益；此外，结构级逻辑重构主要依赖综合工具，后端遇到大面积深逻辑违例时应协同前端与综合优化。

另一篇关于流片结果的论文（arXiv:2505.10060）报告，Basilisk 芯片在标称 1.2V 下跑到 62MHz，把电压提到 1.64V 时能到 102MHz——这直接印证了电源电压对 CMOS 器件延迟与芯片最高工作频率的影响。

来源：  
<https://arxiv.org/abs/2405.03523>，<https://arxiv.org/abs/2505.10060>。

{% endhint %}

{% hint style="info" %}
**案例：OpenROAD 流程里的修复顺序**

OpenROAD-flow-scripts 的脚本把本章的修复方法按顺序编排（以仓库 `flow/scripts/` 下的脚本为准）：

  - 布局之后（`resize.tcl`）：`repair_design` 修 DRV；如果打开了 `ENABLE_PLACE_REPAIR_TIMING`，还会用布局阶段估算的寄生参数先修一轮时序

  - CTS 之后（`cts.tcl`）：在有了真实时钟树后调用 `repair_timing`，setup 和 hold 都修

  - 全局布线之后（`global_route.tcl`）：再次 `repair_design` 和 `repair_timing`；其中一组参数是 `-setup -sequence "vt_swap reroute"`，即用换阈值电压等手段做最后的 setup 修复

OpenROAD 的 `repair_timing` 文档写明：它修复 setup 和 hold 违例，应在时钟树综合之后、使用传播时钟时运行；为修 hold 插入的缓冲器默认不会造成 setup 违例。

来源：  
<https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts>；OpenROAD Gate Resizer 文档 <https://openroad.readthedocs.io/en/latest/main/src/rsz/README.html>。

{% endhint %}

{% hint style="info" %}
**案例：实测 OCV 降额与 `repair_timing` 修复前后对比（Nangate45 AES）**

在 `examples/05_timing_eco/` 中，我们读取在 Nangate45 上完成全局布线的 `aes_cipher_top`（`5_1_grt.odb`，时钟周期 0.82 ns），在 OpenSTA 中施加与工业界一致的早期/晚期片上偏差系数（`set_timing_derate -early 0.95`、`set_timing_derate -late 1.05`）及 20 ps 时钟不确定度，随后执行 `repair_timing -setup`、`repair_timing -hold`、`detailed_placement` 与增量全局布线重估。实测结果汇总如下（完整日志见 `examples/results/05_timing_eco/before_after_eco.txt`）：

| 阶段与约束条件                                            |           WNS (setup)           |          TNS (setup)          |  WNS (hold)  |
| :------------------------------------------------- | :-----------------------------: | :---------------------------: | :----------: |
| 基准（无 derate，无 uncertainty）                         |          $$-0.02$$ ns           |         $$-0.07$$ ns          | $$+0.11$$ ns |
| 施加 $$\pm 5\%$$ OCV derate + 20 ps uncertainty（修复前） | <strong>$$-0.0896$$ ns</strong> | <strong>$$-8.53$$ ns</strong> | $$+0.07$$ ns |
| `repair_timing` + 合法化 + 增量布线（修复后）                  | <strong>$$-0.0278$$ ns</strong> | <strong>$$-1.13$$ ns</strong> | $$+0.07$$ ns |

从真实报告中的同一条关键路径（`u0.r0.out[25]$_SDFF_PP0_` $$\to$$ `u0.u3.d[1]$_DFF_P_`）可以观察到三项核心机制：

1.  <strong>OCV 暴露隐藏违例</strong>：在标称无偏差分析下，该设计几乎收敛（WNS $$-0.02$$ ns，TNS 仅 $$-0.07$$ ns）；一旦计入 $$\pm 5\%$$ OCV 降额与 20 ps uncertainty，160 个端点转为违例，WNS 放大至 $$-0.0896$$ ns，TNS 达 $$-8.53$$ ns。

2.  <strong>CRPR 实测补偿</strong>：展开时钟树报告显示，发射与捕获路径在前级共享时钟缓冲器链，OpenSTA 自动计算并加回了约 14 ps 的 CRPR（clock reconvergence pessimism）余量，避免重复悲观扣减。

3.  <strong>修复手段与代价</strong>：OpenROAD 共执行 1215 次单元尺寸放大（upsize）、插入 692 个缓冲器与 53 次单元克隆（clone），在保持 hold slack 为 $$+0.07$$ ns 不退化的前提下，将 setup TNS 由 $$-8.53$$ ns 压减至 $$-1.13$$ ns（收窄 86.8%）；代价是逻辑单元面积由 $$18\,858.07\,\mu\text{m}^2$$ 增至 $$20\,596.38\,\mu\text{m}^2$$（$$+9.2\%$$），总功耗由 47.4 mW 增至 52.2 mW（$$+10.1\%$$）。

{% endhint %}

## 常见误区

{% hint style="danger" %}
**常见误区**

1.  <strong>仅在典型角验证</strong>：典型角仅代表标称制造条件，签核必须覆盖慢角（setup）和快角（hold）。当前工作区仅含 `tt_v0p9_25c` 一个角，只可用于前期探索。

2.  <strong>将高温视为唯一最慢条件</strong>：先进工艺低电压下存在温度反转，低温慢角必须纳入 setup 签核。

3.  <strong>只在快角查 hold</strong>：hold 主要取决于时钟偏差，慢角下也可能出 hold 违例，稳妥的做法是所有角都查。

4.  <strong>CTS 前就大修 hold</strong>：理想时钟下的 hold 结果不可信，白插延迟单元还会伤 setup 和面积。

5.  <strong>修 hold 不看 setup</strong>：延迟单元插在长短路径共用的段上，hold 好了 setup 坏了。

6.  <strong>无节制地换 LVT</strong>：时序是过了，漏电功耗翻了几倍。LVT 比例要作为指标管控。

7.  <strong>忘了 CRPR</strong>：关掉 CRPR 会让时钟树的共同路径被重复计算悲观量，出现大量假违例。

8.  <strong>用 multicycle 或 false path 掩盖时序违例</strong>：此举并未修复硬件，而是将真实失效风险隐藏在报告之外（见《SDC 时序约束》一章）。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  PVT：工艺、电压、温度三个物理维度决定单元延迟。工艺角用两个字母表示 NMOS/PMOS 快慢（tt、ss、ff、fs、sf）。`tt_v0p9_25c` = 典型工艺、0.9 V、25°C

2.  导线也有 RC 角：Cworst/RCworst 常用于 setup，Cbest/RCbest 常用于 hold

3.  setup 需在最慢角下验证，hold 需在最快角下验证（工程上常全角覆查）。存在温度反转效应时，最慢工作条件可能出现在低温角

4.  MCMM：模式 $$\times$$ 角 = 场景，同时分析和优化

5.  OCV：同一颗芯片上的偏差，用 derate 建模；AOCV 按深度和距离查表，POCV/LVF 用统计 $$\sigma$$，更准、悲观更少

6.  CRPR：共同时钟路径不可能同时快慢，要把这部分悲观量加回 slack

7.  setup 修复：换大单元、换 LVT（漏电代价）、插缓冲器、逻辑重构、有用偏斜、加流水线

8.  hold 修复：插延迟单元，在 CTS 之后、setup 修好之后做，布线后再查；修时要保 setup

9.  DRV 修复：缓冲树、换大驱动、长线插缓冲器，一般先于时序修复

{% endhint %}

## 练习

1.  解读下面的 corner 名，并说出各自主要用于 setup 还是 hold：(a) `ss_v0p81_125c`；(b) `ff_v0p99_m40c`（假设 m 表示负号）；(c) `sky130_fd_sc_hd__ss_100C_1v60`。

2.  某路径（示意数字）：发射时钟路径 0.50ns，数据路径 0.80ns，捕获时钟路径 0.48ns，周期 1.25ns，setup 0.04ns。其中发射和捕获时钟路径共用前 0.35ns。设 derate 为 early 0.95、late 1.05（时钟和数据都加）。求：(a) 不加 derate 的 slack；(b) 加 derate、不做 CRPR 的 slack；(c) 做 CRPR 后的 slack。

3.  一条 16 级的路径，每级平均延迟 40ps，标准差 2ps（相互独立）。(a) 每级都按 $$\mu + 3\sigma$$ 算，路径延迟多少？(b) 按统计合成取 $$\mu + 3\sigma$$，路径延迟多少？(c) 差了多少？

4.  一条 setup 违例 $$-0.06$$ns 的路径，上面有一个驱动 20 个负载的 X1 与非门（延迟 0.22ns），还有两个 RVT 单元。你有哪些修法？各自的代价是什么？如果这颗芯片用于手机待机场景，你会优先选哪种？

5.  为什么 hold 修复要放在 CTS 之后？如果某条路径在 CTS 后 hold slack 是 $$-0.04$$ns，setup slack 是 $$+0.03$$ns，插一个 0.05ns 的延迟单元可以吗？如果不行怎么办？

6.  一个门驱动 64 个触发器，库要求最大扇出 16。画出（或描述）一种两级缓冲树的修法，并说说为什么要先修 DRV 再修时序。

## 练习答案与讲解

<strong>第 1 题。</strong>

  - (a) `ss`：慢工艺；`v0p81`：0.81V（标称 0.9V 的 $$-10$$%）；`125c`：125°C。慢工艺 + 低电压 + 高温，典型的 <strong>setup</strong> 角。在先进工艺下，还应该有一个对应的低温慢角（比如 $$-40$$°C）同样用于 setup，因为温度反转。

  - (b) `ff`：快工艺；0.99V（$$+10$$%）；$$-40$$°C。快工艺 + 高电压 + 低温，典型的 <strong>hold</strong> 角。同理，有温度反转时也可能要加一个高温快角。

  - (c) sky130 的命名顺序是工艺、温度、电压：`ss`、100°C、1.60V（标称 1.8V 之下），是 sky130 常用的 <strong>setup</strong> 角，Caravel 的 `caravel_timing_slow` 就用它。

<strong>第 2 题。</strong>

  - (a) 到达 $$= 0.50 + 0.80 = 1.30$$；要求 $$= 1.25 + 0.48 - 0.04 = 1.69$$；slack $$= +0.39$$ns。

  - (b) 发射时钟和数据按 late：$$(0.50 + 0.80) \times 1.05 = 1.365$$；捕获时钟按 early：$$0.48 \times 0.95 = 0.456$$；要求 $$= 1.25 + 0.456 - 0.04 = 1.666$$；slack $$= 1.666 - 1.365 = +0.301$$ns。

  - (c) 共同路径 0.35ns 的悲观量 $$= 0.35 \times 1.05 - 0.35 \times 0.95 = 0.35 \times 0.10 = 0.035$$ns，加回去：slack $$= 0.301 + 0.035 = +0.336$$ns。

讲解：derate 使 slack 减少 0.089 ns，其中 0.035 ns 源于同一共用时钟树段在同沿被人为赋予互斥快慢系数所造成的假性悲观量，CRPR 将其抵消还回；共同路径越长，CRPR 补偿量越大。

<strong>第 3 题。</strong>

  - (a) 每级 $$40 + 3 \times 2 = 46$$ ps，16 级共 $$736$$ ps。

  - (b) $$\mu = 16 \times 40 = 640$$ ps；$$\sigma = \sqrt{16} \times 2 = 8$$ ps；$$\mu + 3\sigma = 664$$ ps。

  - (c) 差 72 ps。

讲解：当各逻辑级随机偏差相互独立时，方差具有可加性，总标准差按 $$\sqrt{N}$$ 增长而非按 $$N$$ 线性增长。级数越多，统计合成相对单级最坏边界累加所减少的过度悲观量越大（节省 $$3\sigma \times (N - \sqrt{N})$$）。这正是 AOCV 随深度降低 derate 以及 POCV/LVF 按标准差均方根合成的数学依据。需注意该抵消仅针对随机独立偏差；系统性偏差（如区域电压降）不满足独立性，仍需配合工艺角与 IR drop 分析。

<strong>第 4 题。</strong>可选的修法：

  - <strong>换大单元</strong>：把 X1 与非门换成 X2 或 X4，它驱动 20 个负载，换大收益明显（比如 0.22 $$\to$$ 0.14ns）。代价是面积、功耗增加，且它的输入电容变大，会拖慢前一级，要算净收益。

  - <strong>插缓冲器隔离负载</strong>：把 20 个负载里不关键的挪到一个缓冲器后面，关键的负载留给原来的门直接驱动。代价是多一个单元。

  - <strong>换 LVT</strong>：两个 RVT 单元换成 LVT，每个快几十皮秒就可能够了，不用动布局。代价是漏电。

  - 如果都不够：逻辑重构、有用偏斜，最后才是改 RTL。

手机待机场景对<strong>漏电</strong>非常敏感（待机时电路不怎么翻转，漏电是主要功耗），所以应优先用换大单元、插缓冲这些<strong>只增加少量动态功耗</strong>的方法，尽量避免换 LVT；实在要用，也只换最关键的一两个。

<strong>第 5 题。</strong>原因：CTS 之前是理想时钟，skew 为 0，而 hold 主要由时钟偏差决定，算出来的结果不可信；CTS 前修会白插或漏修；另外应先让 setup 稳定再修 hold，避免两者来回拉锯。

插 0.05ns 延迟单元：如果插在<strong>只属于这条短路径</strong>的位置，hold slack 变成 $$+0.01$$ns；但如果这段同时属于那条 setup 余量只有 0.03ns 的路径，setup slack 会变成 $$0.03 - 0.05 = -0.02$$ns，<strong>不行</strong>。办法：

  - 找只影响短路径的分支插（比如靠近 FF2 的 D 端、只走短路径的那一段）

  - 用更小的延迟（0.04ns 级别，刚好够 hold）并同时在 setup 侧想办法（换大单元等）挣一点余量

  - 从时钟侧入手：hold 违例往往是捕获时钟到得太晚，调整时钟树让 skew 变小

<strong>第 6 题。</strong>64 个负载、最大扇出 16：第一级驱动门接 4 个缓冲器，每个缓冲器驱动 16 个触发器。这样驱动门扇出 4，每个缓冲器扇出 16，都合格；如果 16 个负载电容仍超过缓冲器的最大电容，可以改成 8 个缓冲器、每个带 8 个。实际工具还会按触发器的物理位置分组（就近接同一个缓冲器），以缩短线长。

先修 DRV 再修时序，是因为转换时间和负载电容超出单元库表格范围时，延迟是靠外推算出来的，不可信；在不可信的数字上修时序属于无效优化。而且 DRV 修复本身（插缓冲、换大驱动）就会改变很多路径的延迟，先把它做完，时序修复面对的才是稳定的电路。

## 延伸阅读

  - A. Dasdan, I. Hom, <em>Handling Inverted Temperature Dependence in Static Timing Analysis</em>, <em>ACM Transactions on Design Automation of Electronic Systems</em>, 2006

  - J. Bhasker, R. Chadha, <em>Static Timing Analysis for Nanometer Designs: A Practical Approach</em>, Springer, 2009（工艺角、OCV、CRPR 都有专门章节）

  - OpenSTA 命令手册（`set_timing_derate`、`define_scene` 等）：<https://github.com/The-OpenROAD-Project/OpenSTA/blob/master/doc/Commands.md>

  - OpenROAD Gate Resizer（`repair_design`、`repair_timing`）：<https://openroad.readthedocs.io/en/latest/main/src/rsz/README.html>

  - VLSI-DA 多角 STA 教程：<https://vlsida.github.io/chip-tutorials/sta-mc.html>

  - P. Sauter et al., <em>Basilisk: Achieving Competitive Performance with Open EDA Tools on an Open-Source Linux-Capable RISC-V SoC</em>, arXiv:2405.03523

  - Caravel 仓库：<https://github.com/efabless/caravel>
