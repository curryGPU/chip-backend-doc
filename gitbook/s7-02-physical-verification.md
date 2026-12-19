# 物理验证：DRC、LVS 与形式验证

{% hint style="info" %}
**本课目标**

  - 区分 DRC（几何可制造性）、LVS（版图与网表拓扑图同构）、ERC（电气约束）与 LEC（逻辑功能等价）的验证边界；

  - 掌握 LVS 提取与图同构比对流程，能依据报告中的网表/器件计数差定位短路、开路与器件参数失配；

  - 理解签核天线检查及 CMP 金属密度（侵蚀与碟形凹陷）与 dummy fill 的物理机理及寄生影响；

  - 掌握基于比较点配对与 Miter/SAT 的组合及时序 LEC 原理，熟悉流片前检查清单与 GDSII/OASIS、XOR 交付流程。

{% endhint %}

签核 STA 仅验证电路的时序裕量；流片交付前还必须通过物理验证（physical verification）与形式验证（formal verification），以保证版图满足晶圆厂工艺几何制造约束、提取出的器件与连接拓扑与门级网表完全同构，且最终网表与参考 RTL 在全输入空间功能严格等价。任何一项未通过均构成流片阻塞。

## 物理验证与形式验证的验证边界

| 验证项目    | 验证对象                      | 判定模型与原理                     | 典型失效类型                |
| :------ | :------------------------ | :-------------------------- | :-------------------- |
| DRC     | 最终 GDS 版图几何图形             | 多边形宽度、间距、覆盖、面积等工艺规则         | 断线、桥连、光刻失效            |
| 天线 / 密度 | 版图布线及各层金属占比               | 栅氧面积比（充电效应）与滑窗面积占比（CMP）     | 栅氧击穿、散焦与 $$R/C$$ 漂移   |
| LVS     | GDS 提取网表 vs. 门级/SPICE 源网表 | 器件识别、连通图提取与图同构（isomorphism） | 短路、开路、器件类型/$$W/L$$ 失配 |
| ERC     | 版图提取网表与供电拓扑               | 电气连接合理性规则（浮空、阱偏置、多驱动）       | 栅极悬空、闩锁风险、输出冲突        |
| LEC     | 参考 RTL vs. 网表（或网表 vs. 网表） | 比较点配对、逻辑锥分解与 Miter/SAT 求解   | 综合/ECO/扫描链引入的逻辑错误     |

![](assets/s7-02-physical-verification-1.svg)

*图 25.1　物理验证与形式验证全景：各项检查分别比较什么*

## DRC 签核

### 和布线时的 DRC 有什么区别

《布线 Routing 与设计规则》一章说过，布线器读 LEF 里的简化规则，边布边检查。签核 DRC 不同：

  - 规则来源是<strong>晶圆厂发布的完整规则文件</strong>（rule deck），一个先进工艺可能有几千条规则；

  - 检查对象是<strong>最终的 GDS</strong>，包括标准单元内部、SRAM 等宏单元、IO、密封环（seal ring）等所有图形，而不只是布线器画的线；

  - 用晶圆厂认证过的签核工具，结果以它为准。

### DRC 的流程

![](assets/s7-02-physical-verification-2.svg)

*图 25.2　DRC 签核流程*

DRC 规则在规则文件里是用一种专门的语言写的。比如开源工具 KLayout 用基于 Ruby 的 DRC 脚本语言。下面是一个只检查 sky130 met1 三条规则的<strong>示意</strong>脚本（met1 在 sky130 GDS 里的层号是 68/20；数值来自 SkyWater 官方规则 m1.1、m1.2、m1.6）：

    # m1_check.drc  —— KLayout DRC 脚本（示意，只含三条规则）
    source($input)
    report("met1 basic rules", $report)
    met1 = input(68, 20)
    met1.width(0.14).output("m1.1", "met1 width < 0.14um")
    met1.space(0.14).output("m1.2", "met1 spacing < 0.14um")
    met1.with_area(nil, 0.083).output("m1.6", "met1 area < 0.083um^2")

在命令行里批处理运行：

``` bash
klayout -b -r m1_check.drc -rd input=top.gds -rd report=m1.lyrdb
```

`-b` 是不开图形界面的批处理模式，`-rd` 给脚本传变量。生成的 `.lyrdb` 可以在 KLayout 图形界面里打开，逐条点击违例，自动跳到版图中的位置。真实的 PDK 会提供完整的 DRC 脚本，不需要自己写。

### 豁免（waiver）

部分特定 IP（如晶圆厂自研 SRAM 宏单元内部紧凑图形）可能触发通用 DRC 规则报错。此类违例仅在由晶圆厂或 IP 提供方经硅片验证并出具正式书面批准后方可<strong>豁免</strong>（waive），严禁未经书面授权自行忽略。

## LVS：版图提取与网表图同构比对

### 原理：版图提取与图同构比较

LVS 分为两个核心阶段（图 25.3）：

1.  <strong>版图器件与连通性提取</strong>（extraction）：通过规则文件中的层间布尔运算识别器件（例如 `Poly` $$\cap$$ `Active` 形成 MOSFET 沟道并计算其 $$W$$、$$L$$，结合 N/P 注入层区分 NMOS 与 PMOS），并沿金属图形与通孔交叠关系执行连通性追踪（connectivity tracing），构建版图网表图 $$G_L(V_L, E_L)$$。

2.  <strong>网表化简与图同构比对</strong>（comparison）：将门级 Verilog 结合标准单元 CDL/SPICE 子电路展开为源网表并完成串联/并联器件合并等化简，构建源网表图 $$G_S(V_S, E_S)$$。随后通过节点度与器件签名迭代细分（signature refinement）及可交换引脚（pin swapping）等价判定，验证 $$G_L$$ 与 $$G_S$$ 是否一一对应（图同构）。

![](assets/s7-02-physical-verification-3.svg)

*图 25.3　LVS 版图提取与原理图网表图同构比对流程*

在数字后端中，标准单元内部晶体管已由单元库厂商预先完成签核验证，因此常规数字 LVS 流程可将每个标准单元作为黑盒器件（black-box cell）比对，仅核查单元类型与端口拓扑连接一致性；但各单元的电源/地轨、阱连接及所有顶层互连仍须逐一核对。

### 错误一：短路

两根本该分开的线网，在版图上碰到了一起。最常见的原因：手工改版图时画错了、ECO 时新加的线和旧线重叠、两个电源网络（比如 VDD 和 VDD\_SRAM）意外接通。

![](assets/s7-02-physical-verification-4.svg)

*图 25.4　LVS 短路（short）：提取出来 A 和 B 成了同一个线网*

LVS 报告会指出：源网表中有两个线网 A 和 B，版图中仅提取出一个线网，且同时连接本应分属 A 与 B 的引脚。单一短路往往会连带诱发大量表象上的拓扑不匹配报错，因此调试时务必<strong>先修短路</strong>。

### 错误二：开路

一根本该连通的线网，在版图上断开了。原因：漏了一个通孔、某段线被误删、单元引脚没有接上。

![](assets/s7-02-physical-verification-5.svg)

*图 25.5　LVS 开路（open）：提取出来 N 变成了两段互不相连的线网*

注意：不同金属层在二维俯视投影上交叠并不构成电气连接，层间被绝缘介质隔离，必须通过通孔（via）方可形成垂直导通。缺失通孔是版图开路的典型成因。

### 错误三：器件不匹配

连接都对，但器件本身不对：类型不同（网表里是 NAND2，版图里放的是 NOR2）、尺寸不同（网表里晶体管宽 0.42$$\mu$$m，版图里是 0.36$$\mu$$m）、或者器件数量不同（少放了一个单元）。

![](assets/s7-02-physical-verification-6.svg)

*图 25.6　LVS 器件不匹配：类型或参数和网表不同（示意数值）*

数字设计里，器件不匹配最常见的来源是：ECO 在网表里换了单元，版图却没跟着换（或者反过来）；用了错误版本的单元库；以及模拟、IO 等手工版图里的尺寸错误。

### 怎么读 LVS 报告

不同工具格式不同，但都会给出类似的统计：

``` 
                 Layout    Source    Status
Instances:        52314     52314    match
Nets:             61877     61878    MISMATCH
  -> net N_1042 in source not found in layout
  -> layout net 'X3/net17' connects source nets {A_12, B_7}
```

以下示意报告片段展示了典型短路特征：版图线网数比源网表少 1 个，且版图线网 `X3/net17` 同时连接了源网表中的 `A_12` 与 `B_7`，表明这两条线网在版图上发生了<strong>短路</strong>。LVS 调试的标准顺序为：<strong>核对线网与器件计数差 $$\to$$ 优先修复短路 $$\to$$ 其次修复开路 $$\to$$ 最后排查器件类型与尺寸失配</strong>。

## ERC：电气规则检查

<strong>ERC</strong>（electrical rule check，电气规则检查）基于 LVS 提取出的连通拓扑，排查连通关系合法但违反电气约束的缺陷，常见检查项包括：

  - <strong>浮空栅极</strong>（floating gate）：晶体管栅极未接有效驱动，电位不定，可能处于亚阈值半导通状态引发静态直通漏电或逻辑振荡。

  - <strong>衬底/阱悬空</strong>：N 阱未接 VDD 或 P 衬底/P 阱未接 VSS。标准单元行需按规则间距插入阱接触单元（tap cell），缺失会导致体效应失控并诱发闩锁（latch-up）。

  - <strong>电源地短接</strong>与<strong>多驱动输出冲突</strong>：VDD 与 VSS 直接短接，或两个输出端口直接相连导致电平竞争与大电流直通通路。

  - <strong>跨电压域直连</strong>：不同供电电压域信号未经过电平转换器（level shifter）直接互连。

![](assets/s7-02-physical-verification-7.svg)

*图 25.7　几种典型的 ERC 错误*

## 天线检查

天线效应的原理和修复方法在《布线 Routing 与设计规则》一章讲过。到了签核阶段，要用签核 DRC 工具按晶圆厂的完整天线规则<strong>再查一遍</strong>。原因是布线器用的天线规则可能是简化的，而且 ECO 改动后新增的线也可能产生新的天线违例。天线检查通常是 DRC 规则文件里的一组规则，有的流程会单独跑。

## 金属密度与填充

### CMP 平坦化机理与金属密度窗口约束

每完成一层金属淀积与刻蚀后，晶圆厂必须采用<strong>化学机械抛光</strong>（CMP，chemical mechanical polishing）平坦化晶圆表面，以保证后续光刻焦面一致。由于金属导体（如铜）与层间介质（ILD，如 $$\mathrm{SiO}_2$$ 或低 $$k$$ 介质）在化学腐蚀速率与机械硬度上存在显著差异，局部图形密度不均会引发表面形貌畸变：

  - <strong>金属过稀区域（介质侵蚀，oxide erosion）</strong>：大面积暴露的介质层研磨速率偏高，被过度减薄形成局部凹陷；

  - <strong>金属过密或大面积实心金属块（碟形凹陷，copper dishing）</strong>：较软的金属在抛光垫弹性形变下中心被过度磨蚀，形成碟状凹坑；

  - <strong>电学与制造后果</strong>：表面高度非平坦化会导致高层光刻超出景深（DOF）引起散焦断线，同时改变导线实际厚度与横截面积，导致方块电阻 $$R_s$$ 与层间电容 $$C$$ 偏离提取模型。

因此，PDK 规定在任意指定尺寸的滑动检查窗口内，每层金属的面积占比（density）必须严格落入工艺允许的上下限区间 $$[D_{\min}, D_{\max}]$$（部分先进工艺还要求渐变梯度密度规则）。

### 填充（fill）

布完线后，很多区域金属太稀，于是要往空白处加一些<strong>不连接任何电路的金属小块</strong>，把密度补上来，这叫<strong>金属填充</strong>（metal fill，也叫 dummy fill）。

![](assets/s7-02-physical-verification-8.svg)

*图 25.8　金属密度检查与填充：往稀疏的窗口里加 dummy 金属（俯视示意）*

填充有代价：dummy 金属虽然不接电路，但会和旁边的信号线形成<strong>耦合电容</strong>，让信号线变慢。所以：

  - 填充要在<strong>最终寄生参数提取之前</strong>做，签核 STA 要包含填充的影响；

  - 时钟线、关键信号线附近可设置禁止填充区域（fill blockage / keepout），或加大填充图形与关键线的最小间距；

  - 填充之后，DRC 要再跑一遍（填充本身也要满足规则）。

## 形式等价性检查 LEC

### 为什么不用仿真

综合把 RTL 变成门级网表，之后又插了扫描链、时钟门控，做了 ECO……怎么确认网表的功能还和 RTL 一样？

最直接的办法是仿真：给两边同样的输入，比较输出。但一个 64 位加法器就有 $$2^{128}$$ 种输入组合，加上寄存器状态，仿真永远跑不完，只能抽样。<strong>形式等价性检查</strong>（LEC，logic equivalence check）用数学方法<strong>证明</strong>两份电路在所有可能的输入下都相同，不是抽样。

### 原理：比较点配对与组合逻辑锥证明

LEC 采用基于逻辑锥分解（logic cone partitioning）的分治策略：

1.  <strong>提取比较点</strong>（compare points / key points）：双方电路的主输出端口（PO）、各寄存器 D/置位/复位/使能输入端以及黑盒输入端口；

2.  <strong>状态点配对</strong>（key-point mapping）：依据实例名映射与结构特征，将参考设计（RTL）与实现设计（门级网表）的寄存器及端口一一配对；

3.  <strong>逻辑锥数学证明</strong>：对每对已配对比较点向前追踪至主输入或已配对寄存器输出端，提取对应的组合逻辑锥（cone of influence）。将其转化为与非图（AIG）后，借助布尔可满足性（SAT）求解器或有序二叉决策图（BDD）证明两函数在全输入空间等价。

![](assets/s7-02-physical-verification-9.svg)

*图 25.9　LEC 的比较点：寄存器配对以后，只需证明每个比较点前面的组合逻辑等价*

如果某个比较点不等价，工具会给出一个<strong>反例</strong>（counterexample）：一组具体的输入值，在这组输入下两边输出不同。这对查 bug 非常有用。

### 两种典型用法

  - <strong>RTL 对网表</strong>（RTL vs netlist）：确认综合没有改错功能。

  - <strong>网表对网表</strong>（netlist vs netlist）：确认后端每一步（插扫描链、CTS 插缓冲器、物理优化换单元、ECO）未篡改功能。例如功能 ECO 完成后，须将新 RTL（或其综合网表）与手工 ECO 修改后的网表执行比对。

### 要告诉工具的事

以下预期性的结构变换须提前向 LEC 工具声明约束或映射规则，否则将误报不等价：

  - <strong>扫描链</strong>：网表插了扫描链，多了扫描使能和扫描输入。LEC 时要把扫描使能约束为 0（功能模式），两边才能比较。

  - <strong>时钟门控</strong>：网表里多了时钟门控单元，工具需要识别它，否则寄存器的时钟会对不上。

  - <strong>寄存器被优化掉或合并</strong>：综合发现某个寄存器恒为常数而删掉它，或者把两个等价寄存器合并成一个，配对时要处理。

  - <strong>重定时</strong>（retiming）：寄存器被挪过组合逻辑，比较点对不上，需要时序等价检查，比普通 LEC 难得多。

### 工具

商用：Synopsys Formality、Cadence Conformal LEC。开源：Yosys 自带一组以 `equiv_` 开头的等价性检查命令（如 `equiv_make`、`equiv_simple`、`equiv_induct`），YosysHQ 还提供 EQY（基于 Yosys 的等价性检查前端驱动程序）。

{% hint style="info" %}
**案例：curryGPU 项目里的等价性检查**

项目的 `rtl/impl/asic/` 目录下有两个和本节直接相关的脚本（以下只描述读到的内容）：

  - `check_hierarchy_fanout.py`：在一个自动生成的小层次化设计上运行扇出缓冲插入，然后用 Yosys 读入插入前（`gold`）和插入后（`gate`）两份网表，执行 `equiv_make gold gate equiv`、`equiv_simple`、`equiv_induct -seq 4`、`equiv_status -assert`，证明插缓冲器没有改变功能。这正是网表对网表的 LEC：插缓冲器是后端典型修改，插完必须证明功能等价。

  - `seq_equiv.py`：比较某个 RTL 模块在两个版本（git 提交）之间是否<strong>时序等价</strong>：把两边各自用 Yosys 降成与门和触发器，组成一个 miter（两边输出不同时输出 1），再用 ABC 证明 miter 的输出在任何输入、任何周期下都是 0。结果打印 EQUIVALENT、NOT EQUIVALENT（并给出第一次出现差异的周期）或 UNDECIDED。

`seq_equiv.py` 所采用的 Miter 结构是形式等价性检查的标准数学归约方法：将参考电路与待测电路的对应输出接入异或门（XOR），再将所有异或输出相或（OR）；两电路功能等价当且仅当该 Miter 组合输出在全输入空间与可达状态空间内恒为逻辑 0（即 Miter 输出 $$= 1$$ 被 SAT 或模型检验器判定为不可满足 UNSAT）。

{% endhint %}

## 流片前检查清单与 GDS 交付

### GDS 是什么

交给晶圆厂的最终版图文件传统上采用 <strong>GDSII</strong> 格式（二进制分层多边形描述），先进节点亦广泛采用压缩率更高的 <strong>OASIS</strong> 格式。流片（tape-out）一词源自早期将掩模图形数据写入磁带交付晶圆厂的工艺流程。

把布局布线数据库转成 GDS 的过程叫 <strong>stream out</strong>。此时要把标准单元、SRAM、IO 等单元的真实版图（之前在布局布线工具里只是 LEF 抽象）合并进来，加上金属填充、密封环、芯片标识等，得到完整的版图。

### 流片前检查清单（tape-out checklist）

![](assets/s7-02-physical-verification-10.svg)

*图 25.10　流片前检查清单（示意，各公司和晶圆厂的清单会更长）*

最后一项 <strong>XOR</strong> 检查极为关键：将当前 GDS 与上一版已验证 GDS 逐层执行图形异或运算，输出结果仅保留两版之间的几何差异。对于局部 ECO 修改，XOR 差异图形应严格局限于改动区域内部；若非改动区出现差异，则表明存在非预期版图篡改。

{% hint style="info" %}
**案例：Efabless Caravel 开放流片的 MPW 预检查**

Efabless 曾组织基于 sky130 的开放多项目晶圆（MPW）流片，用户的设计放在 Caravel 芯片框架里的用户区域。提交之前，必须通过开源的 `mpw_precheck` 工具。按其 GitHub 仓库说明，检查项包括：

  - 许可证、文档、Makefile 等工程检查；网表一致性检查（网表是结构化的、不含行为级代码等）；

  - <strong>XOR</strong>：确认用户没有改动规定区域以外的版图；

  - <strong>Magic DRC</strong>，以及 <strong>KLayout</strong> 的前道（FEOL）DRC、后道（BEOL）DRC、偏离网格（off-grid）检查；

  - <strong>KLayout 金属密度</strong>检查；

  - <strong>LVS</strong>（包括层次、软连接、ERC 等子项）；

  - 输出使能（OEB）连接等与 Caravel 框架相关的检查。

这份清单几乎就是本章的目录：XOR、DRC（两种工具交叉检查）、密度、LVS、ERC。对一个开放流片平台来说，自动化的预检查是保证上百个用户设计不会毁掉整片晶圆的关键。

来源：GitHub efabless/mpw\_precheck 仓库 README。

{% endhint %}

{% hint style="info" %}
**案例：IHP 开源 PDK 的 KLayout DRC**

IHP 的 SG13G2 是一个开放的 130nm SiGe BiCMOS 工艺 PDK，Basilisk 等开源芯片就是用这个工艺制造的。它的官方文档提供了基于 KLayout 的 DRC 规则和运行方法，文档写明需要 Python 3.9 以上、KLayout 0.29.0 以上版本。这说明：开源 PDK 已经可以用开源工具完成 DRC 签核，学生和小团队不必依赖昂贵的商用工具就能实践完整的物理验证流程。

来源：IHP Open PDK 文档，Verification / DRC 章节，<https://ihp-open-pdk-docs.readthedocs.io>。

{% endhint %}

## 工具对照

| 工具                     | 来源                    | 主要用途                             |
| :--------------------- | :-------------------- | :------------------------------- |
| Calibre（nmDRC、nmLVS 等） | Siemens EDA（原 Mentor） | 业界最常用的签核 DRC/LVS，规则文件用 SVRF 语言   |
| IC Validator（ICV）      | Synopsys              | 签核 DRC/LVS                       |
| Pegasus                | Cadence               | 签核 DRC/LVS                       |
| KLayout                | 开源                    | 版图查看编辑；Ruby/Python 脚本的 DRC 和 LVS |
| Magic                  | 开源                    | 版图编辑、交互式 DRC、寄生提取，可导出 GDS        |
| Netgen                 | 开源                    | 网表比较，做 LVS；常与 Magic 搭配           |
| Formality              | Synopsys              | 形式等价性检查                          |
| Conformal LEC          | Cadence               | 形式等价性检查                          |
| Yosys（equiv\_）/ EQY    | 开源（YosysHQ）           | 形式等价性检查                          |

开源工具组合在 sky130、GF180、IHP SG13G2 等开放 PDK 上的典型用法：KLayout 和 Magic 跑 DRC（两个工具互相印证），Magic 从版图提取 SPICE 网表、Netgen 和源网表比较完成 LVS。Netgen 典型的批处理调用形如：

``` bash
netgen -batch lvs "top_extracted.spice top" "top.v top" \
       sky130A_setup.tcl lvs_report.out
```

第一个引号里是版图提取出的网表和顶层名，第二个是源网表，后面是 PDK 提供的设置文件和输出报告。

{% hint style="success" %}
**和后端的联系**

物理验证和形式验证是流片放行的硬性门禁。每次 ECO（见《签核时序与 ECO》）之后，DRC、LVS、LEC 均须重跑。下一章《功耗、IR/EM 与可靠性签核》将阐述电源完整性、电迁移、热效应与器件老化可靠性签核。

{% endhint %}

{% hint style="success" %}
**动手试试**

1.  在 OpenROAD-flow-scripts 跑完 sky130hd 的 `gcd` 设计后，用 KLayout 打开最终的 GDS，打开图层面板，找到 met1（68/20）层，观察标准单元行和布线。

2.  把本章的 `m1_check.drc` 脚本用在这个 GDS 上，看看结果（应该是 0 个违例）；再故意在 KLayout 里画一个宽 0.1$$\mu$$m 的 met1 矩形，保存后重跑，看看是否报出 m1.1 和 m1.6。

3.  用 Yosys 对一个小模块综合前后做 `equiv_make` / `equiv_simple` / `equiv_status -assert`，再故意改坏网表里的一个门，看看工具怎么报错。

{% endhint %}

{% hint style="danger" %}
**常见误区**

  - <strong>误将二维投影交叠等同于电气连通</strong>：不同金属层之间必须通过通孔（via）连接，漏孔将直接导致 LVS 开路。

  - <strong>盲目按 LVS 报告行号逐条修复</strong>：应先统计线网与器件总数差并优先修复短路，短路消除后大量连带拓扑失配会自动消失。

  - <strong>签核数据源版本不一致</strong>：DRC、LVS、LEC 与签核 STA 必须严格针对同一冻结版本的最终 GDS 与网表。

  - <strong>金属填充后未重新提取寄生参数</strong>：dummy fill 会引入额外层间与耦合电容，签核提取与 STA 必须在填充之后执行。

  - <strong>无依据地屏蔽或豁免 LEC 比较点</strong>：任何被屏蔽或豁免的比较点均须具备可追溯的设计依据与正式书面审批。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  DRC 依据晶圆厂完整规则文件核查最终 GDS 的几何可制造性、天线效应与 CMP 金属密度；仅官方书面豁免的特定 IP 报错可放行。

2.  LVS 通过层布尔提取版图网表图 $$G_L$$，与展平化简后的源网表图 $$G_S$$ 执行图同构比对，排查短路、开路与器件参数失配；ERC 检查浮空栅、衬底/阱接电与多驱动冲突。

3.  CMP 要求金属密度落入窗口上下限以避免介质侵蚀与铜碟形凹陷；dummy fill 必须在最终寄生提取与 DRC 之前完成。

4.  LEC 通过比较点配对与 Miter/SAT 证明逻辑锥功能等价（RTL vs. 网表或网表 vs. 网表），需正确约束扫描使能与时钟门控。

5.  流片前需逐项签署签核清单，合并交付完整 GDSII/OASIS，并通过版图 XOR 确认改动严格局限于预期区域。

{% endhint %}

## 练习

1.  DRC 干净的版图，LVS 一定能过吗？LVS 干净的版图，DRC 一定能过吗？各举一个例子。

2.  LVS 报告：源网表 1000 个线网，版图 998 个线网，器件数一致。最可能是什么问题？下一步怎么查？

3.  在一块 50$$\mu$$m $$\times$$ 50$$\mu$$m 的密度窗口里，M3 只有一根宽 0.2$$\mu$$m、长 50$$\mu$$m 的线。如果规则要求最低密度 20%（示意数字），现在密度是多少？至少要补多少面积的填充？

4.  后端在网表里插入了扫描链。不做任何设置直接跑 RTL 对网表的 LEC，会出现什么情况？应该怎么设置？

5.  做了一个只改金属层的 ECO（用备用单元修了一个 bug）。请列出流片前必须重新执行的检查，并说明为什么 XOR 检查在这里特别有用。

6.  为什么开源流程里常常同时用 Magic 和 KLayout 两个工具做 DRC？

## 练习答案与讲解

<strong>第 1 题。</strong> 都不一定。

DRC 干净、LVS 不过：比如两根本该相连的线之间少了一个通孔。每根线自己的宽度、间距都合规，DRC 挑不出毛病，但连接断了，LVS 报开路。又比如 ECO 时把一个单元换错成另一个同样尺寸的单元，几何上完全合规，LVS 报器件不匹配。

LVS 干净、DRC 不过：比如两根线连接全对，但它们离旁边一根无关的线只有最小间距的一半。没有碰上，所以没有短路，LVS 通过；但违反了间距规则，DRC 报错。或者某块金属面积太小、密度不够，都和连接关系无关。

两种检查覆盖不同的物理与逻辑维度：DRC 核查几何与制造规则合规性，LVS 核查拓扑连接与器件参数一致性，两者缺一不可。

<strong>第 2 题。</strong> 版图比源网表少了 2 个线网，器件数一致，最可能是<strong>短路</strong>：版图里有两处（或一处三根线）把本应分开的线网连在了一起，提取后它们合并成一个线网，总数就少了。

下一步：在 LVS 报告中检索单个版图线网对应多个源网表线网的条目，定位被短接的线网名；随后在版图查看工具中高亮该线网并沿拓扑追踪交汇处。常见短路点位于 ECO 修改区、手工修版位置以及电源网络与信号线交界处。修复短路后重跑 LVS，再排查剩余差异。

<strong>第 3 题。</strong> 窗口面积 $$= 50 \times 50 = 2500\,\mu\text{m}^2$$。M3 面积 $$= 0.2 \times 50 = 10\,\mu\text{m}^2$$。密度 $$= 10/2500 = 0.4\%$$，远低于 20%。

需要的金属面积 $$= 2500 \times 20\% = 500\,\mu\text{m}^2$$，至少要补 $$500 - 10 = 490\,\mu\text{m}^2$$ 的填充。比如用 1$$\mu$$m $$\times$$ 1$$\mu$$m 的 dummy 小块（示意），大约要放 490 个。实际的填充工具会按规则自动计算小块的尺寸和间距，并和信号线保持一定距离。注意这根孤零零的 M3 信号线，填充后两侧会出现 dummy 金属，耦合电容增加，所以要在最终提取之前加填充。

<strong>第 4 题。</strong> 网表多了扫描使能（SE）、扫描输入（SI）等端口，每个寄存器前面多了一个选择器：SE $$= 1$$ 时选 SI，SE $$= 0$$ 时选原来的 D。不做设置直接比，LEC 会认为 SE $$= 1$$ 的情况下寄存器输入和 RTL 不同，于是报大量比较点<strong>不等价</strong>。

正确做法：告诉 LEC 工具把 SE 约束为 0（功能模式），并把扫描链相关的新端口标注为不参与比较（或忽略扫描输出）。在 SE $$= 0$$ 时，选择器选原来的 D，网表和 RTL 应该完全等价。

<strong>第 5 题。</strong> 必须重做：

  - <strong>LEC</strong>：手工或工具做的功能 ECO，必须证明新网表和修复后的 RTL 等价；

  - <strong>签核 STA</strong>（含重新提取 SPEF、SI）：新接进来的备用门和连线改变了时序；

  - <strong>DRC</strong>（含天线、密度）：新加的金属连线要合规；

  - <strong>LVS 和 ERC</strong>：版图要和 ECO 后的网表一致；

  - <strong>IR/EM</strong> 等，如果改动影响电源或大电流路径。

XOR 特别有用：金属层 ECO 的前提是<strong>底层一张掩模都不变</strong>。和上一版 GDS 做 XOR，可以确认：（1）FEOL 和不打算改的低层金属上的差异为 0，否则就需要重制对应掩模，违背仅改金属层的前提；（2）有差异的金属层上，差异只出现在 ECO 改动的位置附近，没有意外改动。

<strong>第 6 题。</strong> 原因：

  - <strong>交叉验证</strong>：两个独立实现的工具，规则脚本也是分别编写的。一个工具的规则有遗漏或 bug 时，另一个可能查出来。开源 PDK 的规则文件不像商用 PDK 那样经过晶圆厂多年认证，交叉检查能提高信心。

  - <strong>能力各有侧重</strong>：Magic 和设计流程结合紧密，还能做提取、配合 Netgen 做 LVS；KLayout 处理大 GDS 文件速度快，规则脚本灵活，前道和后道规则可以分开跑。

Caravel 的 MPW 预检查就同时包含 Magic DRC 和 KLayout 的 FEOL/BEOL DRC，正是这个思路。

## 延伸阅读

  - KLayout DRC 文档：<https://www.klayout.de/doc/manual/drc_basic.html>

  - Netgen 说明（R. Timothy Edwards）：<https://github.com/RTimothyEdwards/netgen>

  - Efabless MPW 预检查：<https://github.com/efabless/mpw_precheck>

  - YosysHQ EQY 文档：<https://yosyshq.readthedocs.io/projects/eqy>

  - IHP Open PDK 文档：<https://ihp-open-pdk-docs.readthedocs.io>

  - Andrew B. Kahng 等，<em>VLSI Physical Design: From Graph Partitioning to Timing Closure</em>，Springer，2011
