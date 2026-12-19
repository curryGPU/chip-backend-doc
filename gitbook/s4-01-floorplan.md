# 布局规划 Floorplan

{% hint style="info" %}
**本课目标**

  - 区分 die（裸片）与 core（核心区），掌握基于利用率与长宽比的 die/core 尺寸计算方法

  - 理解等高标准单元行（row）、格点（site）与相邻行镜像翻转共用电源轨的物理机制

  - 掌握芯片级 IO pad 与模块级 pin 的摆放约束

  - 掌握宏单元（SRAM 等）布局五原则：靠边靠角、引脚朝向核心、通道宽度控制、halo 禁区与布局/布线阻挡

  - 能够依据飞线（flyline）、通道宽度与数据流拓扑评估 floorplan 质量及其对时序和拥塞的影响

{% endhint %}

逻辑综合生成的门级网表仅包含标准单元与宏单元的互连拓扑，不含任何几何坐标。物理实现（physical implementation）将网表转化为满足工艺设计规则的版图几何图形，其首要阶段为<strong>布局规划</strong>（floorplan）。

## 布局规划的核心约束与决策变量

Floorplan 阶段确定芯片或模块的物理边界与全局资源分配，直接设定下游标准单元布局、时钟树综合与信号布线的约束上限。该阶段必须率先确定五项核心决策：

1.  <strong>die 与 core 尺寸</strong>：由逻辑/宏单元总面积、目标利用率（utilization）及电源环留白决定；

2.  <strong>IO 接口位置</strong>：芯片外围 IO pad 顺序或模块边界 pin 的分布与金属层分配；

3.  <strong>硬宏单元（Macro）摆放</strong>：SRAM、PLL 等大面积刚性模块的坐标、旋转方向与引脚朝向；

4.  <strong>布线通道与保护环（Halo）</strong>：宏单元之间及周边预留的通道宽度与 keepout 禁区；

5.  <strong>物理阻挡（Blockage）</strong>：限制标准单元放置或高密度走线的局部区域约束。

由于宏单元面积庞大且固定后不可拆解，一旦位置或朝向失当，后续布局布线仅能局部绕线补偿，无法消除跨芯片长互连或狭窄通道拥塞。

{% hint style="warning" %}
**关键点**

Floorplan 决定物理实现的全局拓扑：die/core 几何尺寸、IO/pin 分布、宏单元位置与布线通道。该格局直接锁定关键路径的最小曼哈顿距离下界、局部布线拥塞热点与电源网格分布。

{% endhint %}

## die、core 与 IO 环

先认识几个最基本的区域。图 18.1 是一颗芯片的俯视示意图。

![](assets/s4-01-floorplan-1.svg)

*图 18.1　芯片俯视示意图：最外面是 die，沿四周一圈是 IO pad，中间是 core*

  - <strong>die（裸片）</strong>：从晶圆上切下来的那一小块硅片的全部面积。我们最终交给工厂的版图就是一个 die。

  - <strong>IO pad</strong>：芯片与外部封装及 PCB 进行电气互连的物理接口单元，内部集成焊盘/凸点金属、静电保护（ESD）电路与驱动缓冲器。四角配置<strong>角单元</strong>（corner cell）以连续闭合四边电源环。

  - <strong>core（核心区）</strong>：真正放逻辑电路的地方。标准单元、SRAM 这些都放在 core 里。core 和 IO 环之间通常留一圈空隙，后面要在这里放<strong>电源环</strong>（见《电源网络与 IR drop》一章）。

注意：如果我们做的不是整颗芯片，而是芯片里的一个<strong>模块</strong>（block，比如一个 GPU 的计算单元），那么这个模块没有 IO pad，只有<strong>引脚</strong>（pin）。模块的 die 即模块外框边界，此时 die 与 core 之间通常仅保留极窄的边界间距。后面第 18.5 节会再对比。

## 单元行（Row）与标准单元对齐机制

标准单元库中所有基础单元采用<strong>统一高度</strong>（即单元高度/轨道数，如 9T、7.5T），仅在水平宽度上按特征格点变化。这一标准化几何约束使工具能够将数百万个单元整齐排列在等高的<strong>单元行</strong>（row）阵列中。

![](assets/s4-01-floorplan-2.svg)

*图 18.2　单元行示意：每一行的高度等于标准单元的高度，宽度方向被切成一个个 site；相邻两行上下翻转，共用中间的电源轨*

看图 18.2，有几个要点：

1.  <strong>行高 = 标准单元高度</strong>。每个单元的上边沿是电源 VDD，下边沿是地 VSS（这两条横线叫<strong>电源轨</strong>，power rail）。单元一放进行里，它的电源轨就和行里的电源轨对齐、自动连上。

2.  <strong>site（格点）</strong>：单元行在水平方向被切分为最小放置栅格单元（site）。标准单元宽度均为 site 宽度的整数倍，合法化放置时单元左边界必须与 site 边界严格对齐。

3.  <strong>相邻两行上下翻转</strong>。第 0 行正放（下 VSS 上 VDD），第 1 行翻过来（下 VDD 上 VSS）。这样第 0 行顶上的 VDD 和第 1 行底下的 VDD 是<strong>同一条线</strong>，两行共用，省一半电源轨的面积。图中右侧的 N、FS 就是行的方向（FS = flip south，上下翻转）。

{% hint style="success" %}
**和后端的联系**

在 OpenROAD 里，`initialize_floorplan` 命令用 `-site` 参数指定标准单元格点，在 core 区域自动划分等高单元行阵列。后续放置 SRAM 宏单元时，被宏单元覆盖的单元行区段会被截断移除。

{% endhint %}

## 面积规划：利用率与长宽比

### 利用率（utilization）

<strong>利用率</strong>（utilization）定义为有效电路单元面积占 core 总可用面积的比例： 

$$
\text{利用率} = \frac{\text{单元面积之和}}{\text{core 面积}}
$$

工程中初始利用率不可设至 100%，原因有三：

  - 单元之间要<strong>走线</strong>。单元摆得太挤，线就没地方走（这叫<strong>拥塞</strong>，congestion）。

  - 后面的步骤还要<strong>加东西</strong>：布局时插缓冲器、换大单元，时钟树要加几百上千个时钟缓冲器，修 hold 还要加延迟单元。现在不留地方，到时候没处放。

  - 需预留<strong>物理辅助单元</strong>（physical-only cells）的放置空间，包括衬底接触单元（tap cell）、去耦电容（decap）与边界单元（endcap）等（见下一章）。

一般起步时利用率常设在 50%–70% 左右（经验范围，具体看工艺、设计和布线层数）。例如 OpenROAD 官方流程脚本里 sky130 工艺跑 ibex 处理器核的配置里，`CORE_UTILIZATION` 就设成了 50。

{% hint style="danger" %}
**常见误区**

利用率有两种常见算法，读报告时一定先看清楚是哪种：

1.  <strong>全部算</strong>：（标准单元面积 + 宏单元面积）÷ core 面积

2.  <strong>只算标准单元</strong>：标准单元面积 ÷（core 面积 $$-$$ 宏单元面积 $$-$$ 阻挡区面积）

宏单元多的设计，两种算法能差很多。第 2 种更能准确反映标准单元的实际布局拥挤程度。

{% endhint %}

### 长宽比（aspect ratio）

面积定了，形状还可以变。<strong>长宽比</strong>（aspect ratio）描述 core 是方的还是扁的。OpenROAD 里定义为 <strong>高 ÷ 宽</strong>，默认 1.0（正方形）。

![](assets/s4-01-floorplan-3.svg)

*图 18.3　同样面积，不同长宽比*

一般优先用接近正方形的形状，原因是：同样面积下，正方形里任意两点之间的平均距离最短，连线短、延迟小。只有在特殊情况下才用扁长的形状：比如该模块需嵌入顶层芯片的细长空槽，或者其数据通路呈一端输入、另一端输出的线性流水线布局。

### 算例：从单元面积算出芯片尺寸

<strong>例 1（没有宏单元）</strong>：综合后标准单元总面积 $$400\,000$$ µm$$^2$$（0.4 mm$$^2$$），目标利用率 70%，长宽比 1.0，core 四周各留 10 µm 给电源环。单元行高按 2.72 µm 算（这是 sky130 高密度库 `unithd` 的行高）。

1.  core 面积 $$= 400\,000 \div 0.7 = 571\,429$$ µm$$^2$$

2.  长宽比 1.0，所以 core 边长 $$= \sqrt{571\,429} \approx 755.9$$ µm

3.  die 边长 $$= 755.9 + 10 + 10 = 775.9$$ µm

4.  单元行数 $$= 755.9 \div 2.72 \approx 277.9$$，只能取整，所以是 277 行（工具会把 core 高度微调到行高的整数倍）

如果长宽比改成 0.5：宽 $$= \sqrt{571\,429 \div 0.5} \approx 1069$$ µm，高 $$= 1069 \times 0.5 \approx 535$$ µm，这就是图 18.3 右边那个扁的。

这正是 OpenROAD 文档里给出的公式： 

$$
\begin{gathered}
\text{core\_area} = \frac{\text{design\_area}}{\text{utilization}/100}\\
\text{core\_width} = \sqrt{\frac{\text{core\_area}}{\text{aspect\_ratio}}},\qquad
\text{core\_height} = \text{core\_width}\times\text{aspect\_ratio}\end{gathered}
$$

<strong>例 2（有宏单元）</strong>：同样的标准单元，再加两块 SRAM，每块 $$200 \times 300$$ µm，即一共 $$120\,000$$ µm$$^2$$。我们希望<strong>标准单元那部分</strong>的利用率仍是 70%（第 2 种算法）。

1.  标准单元所需净核心面积 $$= 400\,000 \div 0.7 = 571\,429$$ µm$$^2$$

2.  再加上 SRAM 本身：core 面积 $$= 571\,429 + 120\,000 = 691\,429$$ µm$$^2$$

3.  边长 $$\approx 831.5$$ µm

4.  如果按第 1 种算法算利用率：$$(400\,000+120\,000) \div 691\,429 \approx 75.2\%$$

同一个芯片，报告里可以写 70%，也可以写 75%，这就是上面常见误区里说的分母差异。实际上 SRAM 四周还要留 halo 和通道（后面讲），所以真实需要的面积还要再多一点。

{% hint style="success" %}
**动手试试**

在 OpenROAD 里，例 1 可以写成（site 名以 sky130hd 为例）：

``` Tcl
# 方法一：给利用率和长宽比，让工具算尺寸
initialize_floorplan -utilization 70 -aspect_ratio 1.0 \
    -core_space 10 -site unithd
# 方法二：直接给 die 和 core 的坐标（单位 µm）
initialize_floorplan -die_area {0 0 775.9 775.9} \
    -core_area {10 10 765.9 765.9} -site unithd
# initialize_floorplan 会清掉布线轨道，要重新生成
make_tracks
```

两种方法二选一，官方文档特别提醒不要同时给，否则结果不可预料。

{% endhint %}

### IO 限制与 core 限制

整颗芯片还存在另一类面积约束场景：逻辑门规模较小，但所需 IO 数量庞大。例如需要 200 个 pad，每个 pad 沿边方向占 60 µm（示意数字），四条边周长至少需 $$200 \times 60 = 12\,000$$ µm，即每边至少 3 mm，die 面积至少 $$3 \times 3 = 9$$ mm$$^2$$。若核心逻辑仅需 2 mm$$^2$$，则 die 尺寸完全由 IO 周长决定，称为<strong>IO 限制</strong>（pad-limited）；反之，die 尺寸由内部逻辑与宏单元面积主导，称为<strong>core 限制</strong>（core-limited）。

IO 限制的芯片里 core 会有大量空地，这时可以用错开两排的 pad（staggered pad）、或者改用面阵凸点（flip-chip，pad 分布在整个芯片表面而不只是四周）来缩小芯片。

## IO pad 与 pin 的摆放

![](assets/s4-01-floorplan-4.svg)

*图 18.4　整颗芯片用 IO pad，芯片里的模块用 pin*

<strong>整颗芯片的 IO pad</strong>（图 18.4(a)）一般在 floorplan 阶段由人来定顺序，主要看：

  - <strong>封装和电路板</strong>：pad 的顺序要和封装引脚、PCB 走线对得上，不能乱。

  - <strong>电源/地 pad 要均匀穿插</strong>：每隔若干个信号 pad 放一对电源地 pad，让电流从四面八方进来（下一章细讲）。

  - <strong>高速接口靠近对应的电路</strong>：比如 DDR/HBM 接口的 pad 要靠近内存控制器。

  - <strong>敏感信号远离噪声</strong>：模拟、时钟输入 pad 不要挨着一大排同时翻转的数据 pad。

<strong>模块的 pin</strong>（图 18.4(b)）则取决于外部互联模块的方位：

  - 和上方模块相连的 pin 放在上边，和左边模块相连的放在左边。放反了，线就要绕整个模块一圈。

  - 同一组总线的 pin 放在一起、按顺序排，不要散开。

  - pin 要放在允许的金属层上，彼此留够间距；拐角附近通常不放（拐角处走线最挤）。

OpenROAD 里 pin 摆放用 `place_pins` 命令，例如

`place_pins -hor_layers met3 -ver_layers met2`

表示水平边上的 pin 放在 met3、竖直边上的放在 met2（就是 sky130hd 平台的默认设置）。它会根据连线自动找位置，也可以用 `-group_pins` 把一组 pin 绑在一起、用 `-exclude` 规定某段边上不放、用 `-corner_avoidance` 让 pin 避开拐角。

## 宏单元（SRAM 等）的摆放原则

### 什么是宏单元

<strong>宏单元</strong>（macro，也叫硬宏 hard macro）指那些<strong>预先做好版图、内部不再改动</strong>的大块电路，最常见的就是 SRAM（由存储器编译器生成），还有 ROM、PLL、模拟 IP、别人做好的子模块等。

与标准单元相比，宏单元属于大型刚性物理模块：一块数十 KB 的 SRAM 面积相当于数万个标准单元，且其版图外形与引脚坐标固定，布局工具仅能对其执行整体平移与旋转，无法拆散重排。因此<strong>宏单元必须在 floorplan 阶段先行定位并固定（FIXED）</strong>，再放置标准单元。

### 原则一：靠边、靠角放

把宏单元推到 core 的边上或角上，原因是：

  - <strong>给标准单元留出一大块完整的空地</strong>。宏单元摆在中间，会把空地切成好几块，标准单元被分隔开，彼此连线只能绕路。

  - 宏单元上方的金属层往往被它自己占用了一部分（叫<strong>布线阻挡</strong>，routing blockage），线只能从上面更高层或旁边绕过去。放在边上，绕路的影响最小。

### 原则二：引脚朝向核心

SRAM 的引脚（地址、数据、控制）通常集中在一条边上。摆放时要让<strong>引脚那一边朝着标准单元区</strong>，而不是朝着芯片边缘或另一块 SRAM。否则所有的连线都得绕到 SRAM 背后再拐回来。

### 原则三：留够通道（channel）

两块宏单元之间、宏单元和 core 边之间的空隙叫<strong>通道</strong>（channel）。如果两块 SRAM 之间要走线（比如引脚朝着对方，或者这条缝是一条必经之路），那这条缝就必须够宽，能让足够多的线通过，否则就会在这里形成严重拥塞。

那留多宽？粗略估一下：假设要从缝里过 200 根线，可用的两层金属每层的走线间距是 0.2 µm（示意），每层各分一半，那么缝至少要 $$100 \times 0.2 = 20$$ µm 宽，再加上电源条带占的地方和余量。实际上很多团队的做法是：<strong>要么把两块宏单元紧紧挨在一起（中间不留缝，消除无效空隙）；要么留足通道宽度</strong>。最糟糕的是留一条不宽不窄的缝：标准单元会被布局进入缝隙，但互连引脚无法从两端有效疏出，从而形成局部布线拥塞死区。OpenROAD 的宏单元自动摆放命令 `rtl_macro_placer` 就有一个参数 `-min_channel_size` 专门控制宏单元之间的最小通道宽度。

### 原则四：加 halo（光环）

<strong>halo</strong>（光环，也叫 keepout margin）是宏单元四周的一圈保护禁区，严禁放置标准单元。设置该禁区的原因包括：

  - 宏单元的引脚边缘走线密度极高，需预留引脚出线（pin access）扇出空间；

  - 宏单元边上往往要接电源网格，需要放通孔。

  - 某些工艺对宏单元边上的器件有特殊的间距规则。

halo 一般是几微米（示意）。OpenROAD 在生成电源网络时也有类似设置，例如 sky130hd 平台的电源脚本给宏单元周围设了 `-halo {2.0 2.0 2.0 2.0}`（单位 µm）。

![](assets/s4-01-floorplan-5.svg)

*图 18.5　宏单元摆放示意：靠边靠角、引脚朝里、halo、通道，以及一块布局阻挡区*

### 原则五：用布局阻挡（blockage）管住标准单元

<strong>布局阻挡</strong>（placement blockage）用于约束指定区域内标准单元的放置密度或完全禁止放置，常见三种类型：

![](assets/s4-01-floorplan-6.svg)

*图 18.6　三种布局阻挡*

  - <strong>硬阻挡</strong>（hard）：完全禁止放置标准单元，常用于宏单元之间的中等宽度窄缝，防止标准单元被布局于窄缝中导致引脚无法疏出。

  - <strong>软阻挡</strong>（soft）：初始布局时不放，但后面的优化可以往里插缓冲器。常用在通道里，因为长线穿过通道时可能需要插缓冲器。

  - <strong>部分阻挡</strong>（partial）：允许放，但密度不超过某个比例。常用在宏单元的拐角、引脚密集处，或者已知拥塞的热点区。

还有一种是<strong>布线阻挡</strong>（routing blockage），它禁止的是某些金属层上走线，而不是放单元。比如某块模拟电路上方不许走数字信号线，就加布线阻挡。

## 按数据流和层次规划

摆放宏单元，最重要的依据不是好看，而是<strong>数据怎么流</strong>。

### 跟着数据走

把设计想成一条流水线：数据从 A 进，经过 B 处理，存到 C 里，再从 D 出去。那么 A、B、C、D 在芯片上的位置就应该<strong>按这个顺序排开</strong>，让每一段连线都尽量短。

![](assets/s4-01-floorplan-7.svg)

*图 18.7　按数据流规划的好坏对比（示意）*

几条具体的经验：

  - <strong>和 SRAM 打交道最多的逻辑，紧挨着那块 SRAM 放</strong>。比如缓存的标签比较逻辑，就放在标签 SRAM 旁边。

  - <strong>位宽很宽的总线，两端的模块要挨近</strong>。一条 512 位的总线，如果两端隔了 2 mm，那就是 512 根 2 mm 长的线，既占布线资源，又难满足时序。

  - <strong>同一个模块的东西尽量放在一起</strong>。按 RTL 的层次（hierarchy）规划区域（例如划分取指单元区与浮点单元区）。工具可以用<strong>区域约束</strong>（region / fence / guide，见《标准单元布局 Placement》一章）把某个层次的单元圈在指定范围里。

### 重复的结构，重复地摆

GPU、AI 芯片这类设计里，同样的计算单元会复制几十上百份。这种设计通常先把<strong>一个单元当作一个模块单独做好</strong>（这叫层次化设计，hierarchical design），再在顶层以二维阵列形式整齐地复制排列。好处是：一个模块只要做一遍时序收敛，复制出来的每一份都一样；顶层的连线也规整、对称。

{% hint style="info" %}
**案例：NVIDIA H100（GH100）的 SM 阵列**

NVIDIA 公开的 Hopper 架构资料给出了 GH100 这颗 GPU 的规模：采用为 NVIDIA 定制的台积电 4N 工艺，die 面积约 814 mm$$^2$$，约 800 亿个晶体管。完整的 GH100 包含 <strong>8 个 GPC</strong>（图形处理簇），每个 GPC 有 9 个 TPC，每个 TPC 有 2 个 SM，一共 <strong>144 个 SM</strong>；还有 <strong>60 MB 的 L2 缓存</strong>，以及 6 个 HBM3/HBM2e 堆栈，对应 <strong>12 个 512 位的内存控制器</strong>。（出售的 H100 产品会屏蔽掉一部分 SM，以提高良率。）

从 floorplan 的角度看，这种规模的芯片几乎只能这样做：

![](assets/s4-01-floorplan-10.svg)

*image*

示意图：按公开框图的思路自己画，方块大小和位置都不代表真实版图。每个深绿小方块代表一个 TPC（2 个 SM）。

  - <strong>层次化复用</strong>：SM 封装为硬化模块，数个 SM 组成 TPC，TPC 组成 GPC，逐级拼装复用。144 个 SM 只需针对单一 SM 模板完成时序收敛与物理验证即可大规模复制。

  - <strong>共享的东西放中间</strong>：所有 GPC 都要访问 L2，所以 L2 放在中间，离每个 GPC 都不太远。NVIDIA 的资料提到 L2 采用分区交叉开关（partitioned crossbar）结构：每个分区优先为直接相连的那些 GPC 里的 SM 缓存数据。图里把 L2 画成两半只是示意。

  - <strong>接口贴着边</strong>：HBM 显存堆栈在封装上就挨着 GPU 的两侧，所以 HBM 的物理接口（PHY）和内存控制器必然沿着 die 的边放，跟着外面的显存走。

来源：NVIDIA H100 Tensor Core GPU Architecture 白皮书；NVIDIA 技术博客 <em>NVIDIA Hopper Architecture In-Depth</em>。

{% endhint %}

## 好的与坏的 floorplan

把前面的原则放在一起，看一组对比（图 18.8）。

![](assets/s4-01-floorplan-8.svg)

*图 18.8　宏单元布局、halo、通道与飞线（flyline）对比（示意）。左图：1⃝ M1 与 M2 间窄缝形成拥塞热点；2⃝ 宏单元居中割裂标准单元区，飞线长且交叉；3⃝ M3、M4 引脚朝向芯片外缘导致绕线。右图：宏单元靠边靠角、M1/M2 紧贴无缝、halo 清晰、留足宽通道，引脚朝内以短飞线直连核心区*

| 检查项   | 坏的做法          | 好的做法            |
| :---- | :------------ | :-------------- |
| 宏单元位置 | 散在中间，把空地切碎    | 靠边靠角，留一大块整齐的空地  |
| 引脚方向  | 朝芯片边缘或朝另一块宏单元 | 朝向标准单元区         |
| 宏单元之间 | 留一条不宽不窄的缝     | 要么紧贴，要么留足通道并加阻挡 |
| 数据流   | 相互通信的模块隔得很远   | 按数据流顺序排，宽总线两端挨近 |
| 利用率   | 一开始就 85% 以上   | 留出余量给后面的优化和时钟树  |
| 形状    | 无理由地做成细长条     | 尽量接近方形          |

## floorplan 如何影响后面的时序和拥塞

floorplan 本身不算时序，但它<strong>决定了后面所有步骤能做到多好</strong>：

1.  <strong>决定了线有多长</strong>。两个互相通信的模块隔了 1 mm，那它们之间的线至少 1 mm 长。《延迟从哪来，时序违例怎么修》一章讲过延迟 $$\approx R \times C$$，线越长，$$R$$ 和 $$C$$ 都越大，延迟大约随长度的平方增长（所以长线中间要插缓冲器，见《标准单元布局 Placement》一章）。布局工具再聪明，也不能把这 1 mm 变短。

2.  <strong>决定了哪里会堵</strong>。窄通道、宏单元拐角、引脚密集处，都是天然的拥塞热点。拥塞严重时，布线工具只能绕路，线变长，时序变差；再严重就布不通，出现大量设计规则违例（DRC）。

3.  <strong>决定了时钟树好不好做</strong>。宏单元把空地切碎后，时钟线也得绕着走，不同触发器的时钟到达时间就难以对齐（见《时钟树综合 CTS》一章）。

4.  <strong>决定了电源好不好供</strong>。宏单元的位置影响电源条带怎么铺，某些区域可能电源网格稀疏，压降大（见下一章）。

所以实际工作中，floorplan 往往要<strong>反复迭代</strong>：先粗放一版，快速跑一遍布局和粗布线（global route），看拥塞图和时序报告，回头调整宏单元位置和利用率，再跑。花在 floorplan 上的时间，往往会在后面省回来好几倍。

{% hint style="info" %}
**案例：Basilisk，用开源工具做的 34 mm$$^2$$ Linux SoC**

Basilisk 是苏黎世联邦理工学院（ETH Zürich）PULP 团队做的一颗 64 位 RISC-V SoC，能跑 Linux。它的特点是<strong>从综合到版图全部用开源工具完成</strong>（Yosys + OpenROAD），工艺是 IHP 开放的 130 nm BiCMOS 工艺。论文里和 floorplan 相关的事实有：

  - 整个设计约 2.7 MGE（百万等效门），流片后 die 面积 <strong>34 mm$$^2$$</strong>，有 68 个 IO pad。

  - 版图里 core 的面积主要被 CVA6 处理器核（约 45.6%）和末级缓存 LLC（约 12.5%）占据。

  - 设计里用了 <strong>24 块 SRAM 宏单元，共 172 KiB</strong>。团队把 SRAM 数量从 36 块减到 24 块：总容量不变，只是改用更大的 SRAM、调整缓存组织方式，目的是<strong>减少宏单元数量来缓解布线拥塞</strong>（块数越多，宏单元之间的缝和拐角就越多）。

  - 通过调整 OpenROAD 的布局、布线参数，并在电源网格连接处附近有针对性地加一些小的布线阻挡，团队把拥塞降了下来，core 利用率从 50% 提高到 55%，die 面积从 39 mm$$^2$$ 缩小到 34 mm$$^2$$（$$-12\%$$）。

  - 论文特别提到，boot ROM 等高密度、多扇出交叉的模块是拥塞重灾区，其局部布线资源需求一度高达可用量的 210%，优化后降到 100%。

这个案例说明：floorplan 并非简单的面积框选，宏单元的<strong>数量和形状</strong>、利用率、阻挡怎么加，都直接换算成芯片面积和成本。

来源：P. Sauter 等，<em>Basilisk: A 34 mm$$^2$$ End-to-End Open-Source 64-bit Linux-Capable RISC-V SoC in 130nm BiCMOS</em>，arXiv:2505.10060；P. Sauter 等，<em>Insights from Basilisk: Are Open-Source EDA Tools Ready for a Multi-Million-Gate, Linux-Booting RV64 SoC Design?</em>，arXiv:2405.04257。

{% endhint %}

{% hint style="info" %}
**案例：Google 用强化学习摆 TPU 的宏单元**

2021 年 Google 在《Nature》上发表论文 <em>A graph placement methodology for fast chip design</em>（Mirhoseini 等）。他们将<strong>宏单元摆放</strong>（macro placement）形式化为序列决策问题：强化学习智能体每步在网格上放置一个宏单元，随后利用快速力导向算法摆放标准单元，并以半周线长（HPWL）、拥塞与密度作为奖励函数。

论文称这个方法能在几个小时内给出在主要指标上不差于人工专家的宏单元摆放，并且被用在了新一代 TPU 的实际流片中。这项工作后来也引起了学术界的争论，有研究者对其可复现性和与传统方法的对比方式提出了质疑。

该案例的关键工程启示在于：<strong>宏单元摆放是一个高复杂度、强影响全局 PPA 的核心优化问题</strong>，人工迭代往往耗时数周，因而成为大规模芯片自动化的重要研究方向。

来源：A. Mirhoseini 等，Nature 594, 207–212 (2021)；Google Research 博客 <em>Chip Design with Deep Reinforcement Learning</em>。

{% endhint %}

{% hint style="info" %}
**案例：开源 GPU Vortex 单核的面积估算**

以本书 `examples/06_vortex_gpu/` 中实测的最小单核 `VX_core_top`（RV32IM、1 核 / 4 warp / 4 thread，Nangate45）为例：综合后标准单元逻辑面积为 <strong>343 714 $$\mu$$m$$^2$$</strong>（159 667 个单元、33 472 个触发器），另有 <strong>9 个 SRAM 黑盒宏</strong>（共 20 KiB，由 Vortex 自带 `sram_cost.py` 按连通性估算面积为 17 284 $$\mu$$m$$^2$$，ASAP7 tiled 参考模型为 11 971 $$\mu$$m$$^2$$）。若按 55% 的初始利用率规划 core 面积： 

$$
A_{\text{core}} \approx \frac{343\,714}{0.55} + 17\,284 \approx 6.42\times 10^5\,\mu\text{m}^2 \approx 0.64\,\text{mm}^2
$$

 对应边长约 800 $$\mu$$m $$\times$$ 800 $$\mu$$m 的正方形 core（实际还需为 9 个 SRAM 宏各自预留 halo、电源环网与周边布线通道）。这正是本章例 1、例 2 方法在真实 GPU 核上的直接应用。

{% endhint %}

## floorplan 的工作流程

把本章内容串起来，一个典型的 floorplan 阶段大概是这样（图 18.9）：

![](assets/s4-01-floorplan-9.svg)

*图 18.9　floorplan 阶段的典型流程，右边一列是反复迭代的部分*

在 OpenROAD 官方流程脚本（OpenROAD-flow-scripts，简称 ORFS）里，对应的步骤依次是：`initialize_floorplan` 建 die/core 和单元行，`place_pins` 摆引脚，`rtl_macro_placer` 自动摆宏单元（也可以用 `place_macro` 手工指定某个宏单元的位置），`tapcell` 放 tap cell，`pdngen` 生成电源网络。

{% hint style="danger" %}
**常见误区**

  - <strong>误区：初始利用率越高越节省芯片面积，应直接设定 85% 以上。</strong> 初始利用率过高会剥夺后续缓冲器插入、时钟树综合与 hold 修复所需空间，最终引发严重布线拥塞并迫使放大芯片返工。应预留充足裕量，待时序与布线收敛后再逐步收紧。

  - <strong>误区：宏单元位置可完全交由工具自动放置。</strong> 自动宏单元布局是有效起点，但工具未必完全掌握系统级数据流向与封装引脚约束，关键宏单元须结合飞线分析进行人工干预与微调。

  - <strong>误区：宏单元之间留少许间隙比紧密贴合更安全。</strong> 不宽不窄的缝隙最危险：标准单元会被布局于窄缝内，但信号引脚无法从两端有效疏出，引发局部布线拥塞。要么紧贴零间隙，要么留足通道并加阻挡。

  - <strong>误区：floorplan 阶段无需关注时序。</strong> floorplan 阶段即应依据曼哈顿距离估算跨模块互连延迟与关键数据流飞线，若待详细布线后再发现跨芯片长路径则修改代价极高。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  die 是整块硅片，core 是放逻辑的区域，整颗芯片四周是 IO pad，模块边上是 pin。

2.  标准单元放在等高的单元行里，宽度方向按 site 对齐；相邻行上下翻转、共用电源轨。

3.  core 面积 = 单元面积 ÷ 利用率；长宽比 = 高 ÷ 宽，一般接近 1。利用率起步常用 50%–70%，留余量给后续优化。

4.  宏单元摆放五原则：靠边靠角、引脚朝里、通道要么够宽要么不留、四周加 halo、用阻挡管住标准单元。

5.  按数据流和层次规划；重复结构（如 GPU 的 SM）做成模块后整齐复制。

6.  floorplan 决定了线长、拥塞热点、时钟树和电源网络的难度，需要试跑、检查拥塞与飞线图并反复迭代优化。

{% endhint %}

## 练习

1.  一个模块综合后标准单元面积为 $$250\,000$$ µm$$^2$$，目标利用率 60%，长宽比 1.0，core 四周各留 5 µm。求 core 边长和 die 边长。如果单元行高为 2.72 µm，大约有多少行？

2.  某设计标准单元面积 0.3 mm$$^2$$，还有 4 块 SRAM，每块 $$150 \times 250$$ µm。若希望标准单元部分的利用率为 65%（仅统计标准单元面积的算法），core 面积至少多大？若按含宏单元总面积的算法计算，利用率是多少？

3.  一颗芯片需要 160 个 IO pad，每个 pad 沿边占 70 µm（示意）。它的逻辑只需要 1.5 mm$$^2$$ 的 core。这颗芯片是 IO 限制还是 core 限制？die 大约至少多大？

4.  看图 18.8 左边的坏 floorplan，指出至少三个问题，并分别说明它会导致后面什么后果。

5.  两块 SRAM 之间有一条 8 µm 宽的缝，两块 SRAM 的引脚都在背对这条缝的一侧。你会怎么处理这条缝？为什么？

6.  为什么相邻的单元行要上下翻转？如果所有行都正放，会怎样？

## 练习答案与讲解

<strong>第 1 题。</strong> core 面积 $$= 250\,000 \div 0.6 \approx 416\,667$$ µm$$^2$$。长宽比 1.0，边长 $$= \sqrt{416\,667} \approx 645.5$$ µm。die 边长 $$= 645.5 + 5 + 5 = 655.5$$ µm。行数 $$= 645.5 \div 2.72 \approx 237.3$$，取整为 237 行（工具会把 core 高度对齐到 $$237 \times 2.72 = 644.64$$ µm 之类的整数倍）。 讲解：计算顺序遵循：净单元面积 $$\to$$ 除以目标利用率得 core 面积 $$\to$$ 加四周电源环留白得 die 面积。行数只能是整数，这也是为什么工具报出来的 core 尺寸常常和你手算的差一点点。

<strong>第 2 题。</strong> SRAM 总面积 $$= 4 \times 150 \times 250 = 150\,000$$ µm$$^2$$。标准单元所需可用区域 $$= 300\,000 \div 0.65 \approx 461\,538$$ µm$$^2$$。core 面积至少 $$= 461\,538 + 150\,000 = 611\,538$$ µm$$^2$$。按含宏单元算法计算：$$(300\,000 + 150\,000) \div 611\,538 \approx 73.6\%$$。 讲解：同一版图中的 65% 与 73.6% 反映同一物理占用，仅分母定义不同。另外实际还要加上每块 SRAM 的 halo 和通道面积，因此计算出的值为面积下限。比如每块 SRAM 四周加 5 µm 的 halo，每块就多占 $$(160 \times 260 - 150 \times 250) = 4100$$ µm$$^2$$，四块多 $$16\,400$$ µm$$^2$$。

<strong>第 3 题。</strong> 160 个 pad 需要的周长 $$= 160 \times 70 = 11\,200$$ µm，平均每边 2800 µm，所以 die 至少约 $$2.8 \times 2.8 \approx 7.8$$ mm$$^2$$（还没算四个角单元的长度）。而 core 只需要 1.5 mm$$^2$$，边长约 1.22 mm。die 尺寸由 pad 数量决定，所以是<strong>IO 限制</strong>。 讲解：IO 限制的芯片 core 内存在大片冗余面积，可通过两排交错 pad（staggered pad）缩短单 pad 沿边占用长度、串行化压缩 IO 引脚数，或采用倒装（flip-chip）面阵凸点来减小芯片尺寸；也可利用该面积裕度降低初始利用率，以换取更低的布线拥塞与更高的时序裕量。

<strong>第 4 题。</strong> （1）M1 和 M2 之间留了一条窄缝，两边引脚又都朝向这条缝附近，会形成严重的布线拥塞，后果是绕线、时序变差、甚至布不通。（2）M1、M2 放在 core 中间，把标准单元区切成了上下左右几块，原本相邻的逻辑被隔开，连线要绕过宏单元，线变长；时钟树也要绕。（3）M3 的引脚朝上（朝向芯片边缘）、M4 的引脚朝下，所有连线都得先绕到宏单元背后，再回到标准单元区，线长增加，引脚附近局部拥塞。 讲解：判断 floorplan 好坏，就看三个问题：线会不会变长？哪里会堵？空地是不是完整？

<strong>第 5 题。</strong> 因为两边的引脚都背对这条缝，这条缝里本来就不需要接引脚的线，最好的办法是<strong>把两块 SRAM 挪到一起、去掉这条缝</strong>；如果因为其他原因不能挪（比如电源网格对齐要求），就在缝里加<strong>硬布局阻挡</strong>，不让标准单元放进去。 讲解：8 µm 的缝在几何尺寸上足以容纳标准单元，但单元布局其中后，信号线只能从通道两端狭长出口引出，极易造成局部拥塞，且单元与外围逻辑的互连距离被拉长。这正是中等窄缝引发布线拥塞死区的典型场景。

<strong>第 6 题。</strong> 相邻行上下翻转后，相邻两行在交界处的电源轨是同一种（都是 VDD 或都是 VSS），可以<strong>共用一条电源轨</strong>。如果所有行都正放，第 0 行顶上是 VDD，第 1 行底下是 VSS，两条不同的电源轨挨在一起，既不能共用，还得留出间距，浪费面积；而且每行都要独立的两条轨，电源轨总数翻倍。 讲解：这是标准单元等高架构带来的物理优势之一。下一章会看到，这些电源轨会被 M1 层的条带连起来，成为电源网络的最底层。

## 延伸阅读

  - OpenROAD 文档：Initialize Floorplan（`ifp`）、Pin Placement（`ppl`）、Macro Placement（`mpl`），<https://openroad.readthedocs.io>；源码仓库 <https://github.com/The-OpenROAD-Project/OpenROAD>

  - OpenROAD-flow-scripts：<https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts>，其中 `flow/scripts/floorplan.tcl` 和各平台的 `config.mk`

  - NVIDIA，<em>NVIDIA Hopper Architecture In-Depth</em>，<https://developer.nvidia.com/blog/nvidia-hopper-architecture-in-depth/>

  - P. Sauter 等，Basilisk 系列论文：arXiv:2505.10060、arXiv:2405.04257；源码 <https://github.com/pulp-platform/cheshire-ihp130-o>

  - A. Mirhoseini 等，<em>A graph placement methodology for fast chip design</em>，Nature 594 (2021)

  - 香山处理器文档中的参考 floorplan 说明：<https://docs.xiangshan.cc>（Integration / Floorplan 一节）
