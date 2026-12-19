# PDK、标准单元库与后端文件

{% hint style="info" %}
**本课目标**

  - 掌握工艺设计套件（PDK）的组成结构及其与标准单元库（standard cell library）的接口关系

  - 理解标准单元的物理架构：等高排布、VDD/VSS 电源轨共享、单元行（row）、site 网格与 track 高度定义

  - 掌握多阈值电压单元（HVT/RVT/LVT/SLVT）的载流子导电与亚阈值漏电物理机制及其工程折中

  - 掌握同一标准单元在 `.v`、`.lib`、`.lef`、`.gds` 中的多视图抽象，以及 `.sdc`、`.def`、`.spef` 语法，能够基于 NLDM 查找表手算单元延迟

{% endhint %}

后端流程各个阶段依赖工艺库、物理规则与设计约束作为输入，并产生描述网表、布局几何与寄生参数的标准交换文件。本章基于公开的工业级格式规范，结合 ASAP7（7 nm FinFET 预测工艺，BSD 许可）、SkyWater sky130（130 nm 开源可流片工艺，Apache 2.0 许可）以及 OpenROAD-flow-scripts（ORFS）在 ASAP7 上生成的真实数据，逐一解析后端核心文件格式及其内部一致性约束（工作区 SMIC 28 nm 受保密协议限制，本书不引用其专有参数）。

## PDK 组成与工艺设计套件架构

<strong>PDK</strong>（Process Design Kit，工艺设计套件）是晶圆代工厂向设计方发布的工艺接口数据包，用于将物理制造能力精确映射为 EDA 工具可读取的模型与规则。图 9.1 展示了 PDK 的核心构成模块。

![](assets/s1-03-pdk-files-1.svg)

*图 9.1　工艺设计套件（PDK）与周边库文件的组成架构*

  - <strong>器件紧凑模型</strong>：以 SPICE（如 BSIM4、BSIM-CMG）参数描述不同沟道尺寸、偏置电压与温度下的器件 $$I\text{--}V$$ 和 $$C\text{--}V$$ 特性，是模拟电路仿真及标准单元特征化（characterization）的物理基准。

  - <strong>设计规则手册（DRM）</strong>：规定全部前道与后道工艺层的几何公差上限与下限（最小线宽、最小间距、通孔覆盖、最小面积及金属密度）。

  - <strong>物理验证与提取规则文件</strong>：将 DRM 规则与层间电学参数编译为 Calibre、Pegasus 或 ICV 等工具可执行的 DRC、LVS 与寄生提取（PEX）规则脚本。

  - <strong>标准单元库</strong>：预先完成晶体管级版图绘制、DRC/LVS 验证及电学特征化的数字逻辑构建模块集合。

物理实现工程师通常不直接调用 SPICE 器件模型，但静态时序分析依赖的 `.lib` 延迟查找表正是由库特征化工具基于该工艺 SPICE 模型执行海量瞬态仿真提取而成。

{% hint style="info" %}
**案例：开放源代码 PDK 平台**

商业晶圆厂 PDK 受保密协议（NDA）严格约束。近年来业界与学术界推出了多套完全开放的 PDK，其文件语法与工业标准完全一致：

  - <strong>SkyWater sky130</strong>：2020 年由 SkyWater 与 Google 联合开源的 130 nm 工艺（Apache 2.0 许可）。其高密度库 `sky130_fd_sc_hd` 构建在 $$0.46\,\mu\text{m} \times 2.72\,\mu\text{m}$$ 的 site 网格上（来源：SkyWater PDK 文档），支持免费 MPW 真实流片。

  - <strong>IHP SG13G2</strong>：德国 IHP 研究所于 2023 年开源的 130 nm BiCMOS 工艺 PDK（Apache 2.0 许可，github.com/IHP-GmbH/IHP-Open-PDK），支持真实流片（前章 Basilisk SoC 即基于该工艺）。

  - <strong>GF180MCU</strong>：GlobalFoundries 开源的 180 nm 微控制器工艺平台。

  - <strong>ASAP7 与 FreePDK45</strong>：学术界广泛采用的预测型 PDK（不可用于晶圆流片），其中 FreePDK45 由北卡州立大学（NCSU）发布并配套 Nangate Open Cell Library，ASAP7 面向 7 nm FinFET 先进物理设计研究。

{% endhint %}

## 标准单元几何结构与行排布规范

### 等高单元与标准单元行

<strong>标准单元</strong>（<strong>standard cell</strong>）是完成版图绘制与特征化的基础逻辑门（如反相器、与非门、复合门 AOI/OAI）及时序元件（触发器、锁存器），同一逻辑功能通常提供多种驱动强度（如 X1、X2、X4）。标准单元库的几何约束核心在于<strong>等高变宽</strong>：库中所有标准单元具有完全一致的垂直高度，而水平宽度随晶体管数量与驱动强度变化（图 9.2）。

![](assets/s1-03-pdk-files-2.svg)

*图 9.2　标准单元行（row）排布与隔行垂直翻转（`N`/`FS` 交替）共享电源/地轨结构*

  - <strong>电源轨水平abutment拼接</strong>：每个单元顶部边界布设横贯全宽的 M1 电源轨（VDD），底部边界布设 M1 地轨（VSS）。统一高度允许标准单元沿水平方向紧密排布形成<strong>标准单元行</strong>（<strong>row</strong>），相邻单元电源轨自动对接连通。

  - <strong>隔行镜像翻转共用电源轨</strong>：奇数行单元执行沿 X 轴的上下镜像翻转（DEF 中记为 `FS`，flipped south），使第 0 行顶部的 VDD 轨与第 1 行底部的 VDD 轨重叠共享；同理第 1 行与第 2 行共享 VSS 轨。该结构消除了相邻行间的电源隔离间隙，显著提升面积密度。

  - <strong>Site 离散步进网格</strong>：单元行在水平方向被划分为等宽的最小摆放格位 <strong>site</strong>（通常等于工艺栅极间距 CPP）。所有标准单元宽度均为 site 宽度的整数倍，确保合法化后单元内部晶体管栅极与全芯片统一栅格严格对齐。

### Track 高度定义与面积校验

标准单元高度通常以参考布线金属层的轨道（track）数量度量。<strong>track</strong>（布线轨道）指各金属层上按工艺最小中心距（pitch）平行分布的合法布线中心网格线。

{% hint style="warning" %}
**关键点**

$$
\text{单元高度（track 数）} = \frac{\text{标准单元物理高度}}{\text{参考金属层的间距（pitch）}}
$$

{% endhint %}

以 ASAP7 7.5-track 标准单元库（`asap7sc7p5t`）为例（图 9.3）：单元物理高度为 $$0.27\,\mu\text{m}$$（$$270\,\text{nm}$$），tech LEF 中参考层 M2 间距为 $$36\,\text{nm}$$（`PITCH 0.036`），因此： 

$$
\frac{270\,\text{nm}}{36\,\text{nm}} = 7.5\ \text{track}.
$$

![](assets/s1-03-pdk-files-3.svg)

*图 9.3　ASAP7 7.5-track 标准单元几何尺寸比例图（高 270 nm，容纳 7.5 倍 36 nm M2 轨道间距）*

track 数量体现了集成密度与性能/可布线性的直接权衡：较低的 track 高度（如 6-track 高密度库）缩小单元面积，但限制了内部器件有效沟道宽度（FinFET 鳍片数量减少，驱动电流减弱）及引脚接入轨道数（易引起局部布线拥塞）；较高的 track 高度（如 9-track 或 12-track 高性能库）可容纳更多并行鳍片与内部布线资源，适合高频关键路径。

交叉验证 ASAP7 中 `INVx1_ASAP7_75t_R` 单元在两类核心库文件中的几何一致关系：cell LEF 中声明尺寸为 `SIZE 0.162 BY 0.27`（宽 $$0.162\,\mu\text{m} = 3 \times 0.054\,\mu\text{m}$$，即 3 个 CPP 宽度），而 `.lib` 文件中记录面积为 `area : 0.04374`： 

$$
0.162 \times 0.27 = 0.04374\ \mu\text{m}^2.
$$

 两类库文件从不同维度刻画同一物理单元，其尺寸、引脚名称与电学特性必须严格匹配。

## 多阈值电压：RVT、LVT、HVT

### 阈值电压分类

<strong>阈值电压</strong>（threshold voltage，$$V_t$$）是使 MOS 晶体管沟道反型并形成导电通路所需施加的最小栅源电压。同一代工艺通过改变沟道离子注入剂量与栅极功函数金属层，提供多组不同 $$V_t$$ 规格的单元族：

| 规格标识        | 英文全称                       | 相对 $$V_t$$ 水平 | 延迟与静态功耗特性       |
| :---------- | :------------------------- | :------------ | :-------------- |
| HVT         | High $$V_t$$               | 高             | 延迟较大，亚阈值漏电流极低   |
| RVT（或 SVT）  | Regular / Standard $$V_t$$ | 中等            | 速度与漏电均衡，作为综合默认库 |
| LVT         | Low $$V_t$$                | 低             | 开关速度快，亚阈值漏电显著增大 |
| SLVT / ULVT | Super / Ultra Low $$V_t$$  | 极低            | 最高开关速度，静态漏电最大   |

### 阈值电压对导通延迟与亚阈值漏电的物理影响

降低 $$V_t$$ 同时改变晶体管在导通态与关断态的载流子输运特性（图 9.4）：

  - <strong>导通态电流与门延迟</strong>：在饱和区及速度饱和近似下，MOSFET 饱和导通电流随过驱动电压 $$(V_{DD} - V_t)$$ 增大而上升： 
    
    $$
    I_{\text{on}} \propto \mu C_{\text{ox}} \frac{W}{L} (V_{DD} - V_t)^{\alpha} \qquad (1 < \alpha \le 2).
    $$
    

     降低 $$V_t$$ 增大了 $$I_{\text{on}}$$，直接减小等效导通电阻 $$R_{\text{on}} \approx V_{DD}/(2I_{\text{on}})$$，进而缩短负载电容充放电延迟 $$t_d \propto R_{\text{on}} C_L$$。

  - <strong>关断态亚阈值漏电流</strong>：当栅源电压 $$V_{gs} = 0$$ 时，晶体管并未完全截止，沟道中仍存在热扩散引起的亚阈值漏电流 $$I_{\text{sub}}$$： 
    
    $$
    I_{\text{sub}} = I_0 \, e^{-\frac{V_t}{n V_T}} \left(1 - e^{-\frac{V_{ds}}{V_T}}\right)
    $$
    

     其中 $$V_T = kT/q \approx 26\,\text{mV}$$（室温 300 K 热电压），$$n \approx 1.2\text{--}1.5$$ 为亚阈值摆幅因子。由于 $$I_{\text{sub}}$$ 对 $$V_t$$ 呈<strong>指数依赖</strong>，阈值电压每降低约 $$60\text{--}90\,\text{mV}$$，关断静态漏电流即增加约一个数量级（10 倍）。

![](assets/s1-03-pdk-files-4.svg)

*图 9.4　不同 $$V_t$$ 晶体管的转移特性曲线（对数纵轴示意）。$$V_{gs}=0$$ 处截距对应静态亚阈值漏电流，曲线左移导致漏电呈数量级增长，右端 $$V_{gs}=V_{DD}$$ 处对应导通驱动电流*

### 多 $$V_t$$ 时序与功耗协同优化策略

同一功能与驱动强度的 HVT、RVT、LVT 与 SLVT 标准单元具有<strong>完全相同的外形尺寸（footprint）与引脚金属坐标</strong>，差异仅在于内部前道阈值注入掩膜层。因此设计工具或签核 ECO 阶段可在不移动周边单元且不修改信号布线的前提下，执行原地单元替换（VT swapping）：

1.  初始综合与布局布线优先采用 RVT 或 HVT 单元以压低全芯片静态漏电基线；

2.  在建立时间（setup）存在负裕量的关键路径上，将高延迟节点替换为 LVT 或 SLVT 单元（不增加硅片面积及前级输入电容负载）；

3.  工程上通常设定严格的 LVT/SLVT 单元面积占比上限（例如低于 10%–15%），防止芯片静态漏电功耗与热密度失控。

{% hint style="success" %}
**和后端的联系**

<strong>工作区 RVT 库配置</strong>：`tensor_slice` 综合日志标识库为 `SMIC 28 nm HDC30P140 RVT standard cells`，表明当前仅加载了常规阈值电压（RVT）库。若后续高频时序无法通过单元尺寸调整收敛，可在保留同一物理 footprint 的前提下引入配套 LVT 库开展多 $$V_t$$ 优化。

<strong>ASAP7 单元命名规范</strong>：ASAP7 提供 SLVT、LVT、RVT 与 SRAM 四类阈值变体，由单元后缀标识：`_R` 为 RVT，`_L` 为 LVT，`_SL` 为 SLVT。工作区脚本 `rtl/impl/asic/asap7_liberty.py` 解析 ASAP7 RVT 库（含 INVBUF、SIMPLE、AO、OA、SEQ 五个功能族文件），并将匹配 `SDF*`（扫描触发器）及 `ICG*`（集成时钟门控）的单元标记为 `DONT_USE`。

{% endhint %}

## 物理实现核心文件体系与多视图抽象

图 9.5 与表 9.1 梳理了物理设计主干流程中八种核心工业标准文件的生产者、消费者及封装的数据维度。

![](assets/s1-03-pdk-files-5.svg)

*图 9.5　物理实现核心文件在工具流中的数据传递关系*

<div id="s1-03:tab-files">

| 文件后缀       | 格式名称                               | 核心数据内容                       | 提供方         |
| :--------- | :--------------------------------- | :--------------------------- | :---------- |
| `.lib`     | Liberty                            | 逻辑功能、面积、引脚电容、NLDM/CCS 延迟与功耗表 | 库厂商         |
| `tech.lef` | Library Exchange Format            | 金属/通孔层物理规则、首选方向、轨道间距、site 定义 | PDK / 库厂商   |
| `cell.lef` | Library Exchange Format            | 标准单元外框尺寸、引脚端口多边形及布线障碍（OBS）   | 库厂商         |
| `.v`       | Verilog 网表                         | 门级标准单元实例化列表及信号线网拓扑连接         | 综合 / PnR 工具 |
| `.sdc`     | Synopsys Design Constraints        | 时钟周期、偏斜不确定度、输入输出边界延迟与例外路径    | 设计工程师       |
| `.def`     | Design Exchange Format             | 芯片外框、标准单元行、实例物理坐标与金属布线几何     | 布局布线工具      |
| `.spef`    | Standard Parasitic Exchange Format | 提取后的线网分段电阻、对地电容及邻线耦合电容       | 寄生提取工具      |
| `.gds`     | GDSII / OASIS                      | 分层二进制物理版图多边形全集，供掩膜制造输入       | PnR / 版图工具  |

后端物理实现核心文件格式汇总

</div>

### 同一标准单元的多视图抽象：以 `NAND2_X1` 为例

EDA 工具在不同设计阶段仅读取完成当前计算任务所需的最小必要信息，以控制内存占用并加速求解。因此同一个标准单元（如二输入与非门 `NAND2_X1`）在库中被拆分为四种视图文件（图 9.6）：逻辑视图（`.v`）、时序功耗视图（`.lib`）、物理抽象视图（`.lef`）与完整掩膜视图（`.gds`）。

![](assets/s1-03-pdk-files-6.svg)

*图 9.6　标准单元 `NAND2_X1` 在四种核心工艺库视图中的分层抽象*

## Liberty（`.lib`）：时序、功耗与电学特性库

### 整体结构

Liberty 格式（`.lib`）由 Synopsys 制定并成为行业通用标准，采用纯文本树形嵌套结构：`library` 根节点包含全局单位与操作条件（PVT）、查找表模板（`lu_table_template`）及各 `cell` 定义；每个 `cell` 内声明引脚方向、输入电容、布尔函数与时序弧（`timing`）。以下节选自 ASAP7 真实库文件 `asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib`：

    library (asap7sc7p5t_INVBUF_RVT_TT_nldm_211120) {
      delay_model : table_lookup;
      capacitive_load_unit (1,ff);
      time_unit : "1ps";
      voltage_unit : "1V";
      nom_voltage : 0.7;
      nom_temperature : 25;
      lu_table_template (delay_template_7x7_x1) {
        variable_1 : input_net_transition;
        variable_2 : total_output_net_capacitance;
        index_1 ("5, 10, 20, 40, 80, 160, 320");
        index_2 ("0.72, 1.44, 2.88, 5.76, 11.52, 23.04, 46.08");
      }
      cell (INVx1_ASAP7_75t_R) {
        area : 0.04374;
        pin (A) {
          direction : input;
          capacitance : 0.619928;
        }
        pin (Y) {
          direction : output;
          function : "!A";
          max_capacitance : 46.08;
          timing () {
            related_pin : "A";
            timing_sense : negative_unate;
            cell_rise (delay_template_7x7_x1) {
              index_1 ("5, 10, 20, 40, 80, 160, 320");
              index_2 ("0.72, 1.44, 2.88, 5.76, 11.52, 23.04, 46.08");
              values ( \
                "6.90715, 9.84125, 15.5755, 26.9756, 49.6911, 95.0852, 185.841", \
                "8.69936, 11.6159, 17.3129, 28.738, 51.4415, 96.774, 187.526", \
                "11.5932, 15.2686, 21.1646, 32.4575, 55.0418, 100.506, 191.151", \
                "15.6899, 20.6986, 28.2361, 39.9619, 62.513, 107.798, 198.791", \
                ... );
            }
            rise_transition (...) { ... }
            cell_fall (...) { ... }
            fall_transition (...) { ... }
          }
        }
      }
    }

核心语法字段解析：

  - `time_unit` 与 `capacitive_load_unit`：指定时间单位为 $$1\,\text{ps}$$、电容单位为 $$1\,\text{fF}$$（部分商用库采用 ns 与 pF）。读取任意 `.lib` 前必须首先核对单位定义。

  - `nom_voltage : 0.7`、`nom_temperature : 25` 与工艺角 `TT`：标明该文件对应典型工艺（TT）、0.7 V 供电及 25°C 环境；不同 PVT 工艺角对应独立文件（例如工作区中 `tt_v0p9_25c` 即代表典型工艺、0.9 V、25°C）。

  - `pin (A) { capacitance : 0.619928 }`：输入引脚电容为 $$0.62\,\text{fF}$$，构成前级驱动单元的电容性负载。

  - `function : "!A"` 与 `timing_sense : negative_unate`：定义反相逻辑与单调反相时序弧（输入上升触发输出下降）。

  - `max_capacitance : 46.08`：设计规则约束（DRC constraint），输出驱动总负载超出此值即报告 max-capacitance 违例。

  - 四个核心二维查找表：`cell_rise`（输出上升传播延迟）、`cell_fall`（输出下降传播延迟）、`rise_transition`（输出上升转换时间）以及 `fall_transition`（输出下降转换时间）。

### NLDM 非线性延迟模型

CMOS 门延迟由驱动晶体管导通电阻与负载电容充放电过程共同决定，受两个动态电路变量支配：

1.  <strong>输入信号转换时间（input transition / slew）</strong>：输入电压从低电平阈值跃迁至高电平阈值（或反向，常见 20%–80% 或 10%–90% 阈值）的时间。输入边沿越平缓（slew 越大），PMOS/NMOS 管开启过程越缓慢且可能存在更长的直通电流区，导致单元传播延迟增大；

2.  <strong>总输出负载电容（total output net capacitance）</strong>：扇出各接收门输入电容与互连导线电容之和。负载越大，充放电时间常数 $$\tau = R_{\text{on}} C_{\text{load}}$$ 越大。

<strong>NLDM</strong>（Non-Linear Delay Model，非线性延迟模型）预先通过 SPICE 对各输入 slew（`index_1`，表行索引）与输出负载（`index_2`，表列索引）采样网格点仿真，形成二维矩阵（图 9.7）。

![](assets/s1-03-pdk-files-7.svg)

*图 9.7　NLDM 二维延迟查找表及双线性插值区间示意*

### 算例：基于 NLDM 表的双线性插值计算

条件：ASAP7 `INVx1_ASAP7_75t_R` 输入 slew 为 $$30\,\text{ps}$$，驱动 3 个同类 `INVx1` 输入端及 $$0.14\,\text{fF}$$ 导线寄生电容，求输出上升延迟 `cell_rise`。

<strong>第一步：计算输出总负载。</strong> 

$$
C_{\text{load}} = 3 \times 0.62 + 0.14 = 2.0\ \text{fF}.
$$

<strong>第二步：确定包围网格点。</strong>slew $$= 30\,\text{ps}$$ 位于 $$[20, 40]$$ 之间，负载 $$= 2.0\,\text{fF}$$ 位于 $$[1.44, 2.88]$$ 之间，提取四个相邻表项（单位 ps）：

|       | 1.44 fF | 2.88 fF |
| :---: | :-----: | :-----: |
| 20 ps | 15.2686 | 21.1646 |
| 40 ps | 20.6986 | 28.2361 |

<strong>第三步：沿负载维度线性插值。</strong>归一化比例因子 $$t = \frac{2.0 - 1.44}{2.88 - 1.44} = \frac{0.56}{1.44} \approx 0.389$$： 

$$
\begin{aligned}
\text{slew}=20\,\text{ps}\text{：}\quad & 15.2686 + 0.389 \times (21.1646 - 15.2686) \approx 17.56\ \text{ps},\\
\text{slew}=40\,\text{ps}\text{：}\quad & 20.6986 + 0.389 \times (28.2361 - 20.6986) \approx 23.63\ \text{ps}.\end{aligned}
$$

<strong>第四步：沿输入 slew 维度线性插值。</strong>slew $$= 30\,\text{ps}$$ 对应中点比例 $$u = \frac{30-20}{40-20} = 0.5$$： 

$$
\text{delay} \approx 17.56 + 0.5 \times (23.63 - 17.56) \approx 20.6\ \text{ps}.
$$

STA 引擎对路径上每个逻辑级依次执行上述<strong>双线性插值</strong>（bilinear interpolation），先由 `cell_rise/fall` 求得门延迟，再查 `rise/fall_transition` 表计算输出转换时间，并将该值作为下一级的输入 slew 逐级前向传播（图 9.8）。

![](assets/s1-03-pdk-files-8.svg)

*图 9.8　ASAP7 `INVx1`（RVT、TT、0.7 V、25°C）的 `cell_rise` 延迟随负载与输入转换时间变化曲线*

由曲线特性可得两项电路设计规律：

  - 大负载区域斜率趋近常数：$$(185.8 - 95.1)/(46.08 - 23.04) \approx 3.9\,\text{ps/fF} = 3.9\,\text{k}\Omega$$，该斜率即表征 `INVx1` 的等效输出驱动电阻 $$R_{\text{on}}$$；

  - 输入 slew 恶化会显著抬升整条延迟曲线，产生级联放大效应，因此必须通过 `max_transition` 约束限制全芯片信号边沿退化上限。

{% hint style="danger" %}
**常见误区**

NLDM 将输入波形简化为单一斜坡并假设纯容性负载。在先进 FinFET 工艺中，高频长互连线呈现出显著的电阻屏蔽效应（resistive shielding，门驱动端感知的有效电容小于总电容），NLDM 精度下降。签核阶段通常采用基于等效电流源波形的 <strong>CCS</strong>（Composite Current Source）或 <strong>ECSM</strong>（Effective Current Source Model）模型。

{% endhint %}

## Tech LEF：金属层叠与几何布线规则

<strong>LEF</strong>（Library Exchange Format）为开放物理交换格式，通常拆分为描述工艺层规则的 <strong>tech LEF</strong> 与描述单元物理抽象的 <strong>cell LEF</strong>。以下节选自 sky130 高密度库文件 `sky130_fd_sc_hd.tlef`：

    UNITS
      DATABASE MICRONS 1000 ;
    END UNITS
    
    SITE unithd
      SYMMETRY Y ;
      CLASS CORE ;
      SIZE 0.46 BY 2.72 ;
    END unithd
    
    LAYER met1
      TYPE ROUTING ;
      DIRECTION HORIZONTAL ;
      PITCH 0.34 ;
      OFFSET 0.17 ;
      WIDTH 0.14 ;                     # Met1 1
      SPACINGTABLE
         PARALLELRUNLENGTH 0
         WIDTH 0 0.14
         WIDTH 3 0.28 ;
      AREA 0.083 ;                     # Met1 6
      THICKNESS 0.35 ;
      RESISTANCE RPERSQ 0.125 ;
      ...
    END met1
    
    LAYER via
      TYPE CUT ;
      WIDTH 0.15 ;                  # Via 1a
      SPACING 0.17 ;                # Via 2
      ...

核心规则字段解析：

  - `DATABASE MICRONS 1000`：设定数据库精度为 $$1\,\mu\text{m} / 1000 = 1\,\text{nm}$$，DEF 文件中的整型坐标除以该系数即转换为微米。

  - `SITE unithd ... SIZE 0.46 BY 2.72`：定义标准单元行网格单元宽度为 $$0.46\,\mu\text{m}$$、高度为 $$2.72\,\mu\text{m}$$。

  - `TYPE ROUTING` 与 `DIRECTION HORIZONTAL`：声明 `met1` 为可布线层，首选布线方向为水平方向（用于减少相邻同层平行走线干扰并规范垂直通孔连接）。

  - `PITCH 0.34`、`WIDTH 0.14` 与 `SPACINGTABLE`：规定轨道中心距、默认最小线宽以及基于线宽与平行长度（parallel run length）的动态最小间距规则（线宽达到 $$3\,\mu\text{m}$$ 以上时最小间距由 $$0.14\,\mu\text{m}$$ 放宽至 $$0.28\,\mu\text{m}$$）。

  - `AREA 0.083`：单块金属孤岛的最小面积约束，防止光刻剥离失效。

  - `RESISTANCE RPERSQ 0.125`：方块电阻 $$R_{\square} = 0.125\,\Omega/\square$$。一条宽 $$0.14\,\mu\text{m}$$、长 $$14\,\mu\text{m}$$ 的 `met1` 导线包含 $$14/0.14 = 100$$ 个方块，估算总电阻为 $$12.5\,\Omega$$。

  - `TYPE CUT`：定义通孔层 `via` 的截面积（$$0.15\,\mu\text{m}$$）与最小通孔中心间距（$$0.17\,\mu\text{m}$$）。

tech LEF 仅抽取了设计规则手册（DRM）中与布局布线相关的子集规则（如注释中标出的 `Met1 1`、`Via 2` 规则号），最终流片前仍需依赖完整 DRC 脚本执行全面几何校验。

## Cell LEF：标准单元物理抽象视图

cell LEF 仅向布局布线工具暴露标准单元的边界框、可对称翻转属性、输入输出端口几何位置以及内部走线障碍（`OBS`），屏蔽底层晶体管层细节以加速物理求解。以下为 sky130 反相器 `sky130_fd_sc_hd__inv_1` 的真实 LEF 定义（省略天线效应参数）：

    MACRO sky130_fd_sc_hd__inv_1
      CLASS CORE ;
      ORIGIN  0.000000  0.000000 ;
      SIZE  1.380000 BY  2.720000 ;
      SYMMETRY X Y R90 ;
      SITE unithd ;
      PIN A
        DIRECTION INPUT ;
        USE SIGNAL ;
        PORT
          LAYER li1 ;
            RECT 0.320000 1.075000 0.650000 1.315000 ;
        END
      END A
      PIN Y
        DIRECTION OUTPUT ;
        USE SIGNAL ;
        PORT
          LAYER li1 ;
            RECT 0.720000 0.255000 1.050000 0.885000 ;
            RECT 0.720000 1.485000 1.050000 2.465000 ;
            RECT 0.820000 0.885000 1.050000 1.485000 ;
        END
      END Y
      PIN VGND
        DIRECTION INOUT ;
        SHAPE ABUTMENT ;
        USE GROUND ;
        PORT
          LAYER met1 ;
            RECT 0.000000 -0.240000 1.380000 0.240000 ;
        END
      END VGND
      PIN VPWR
        ...
          LAYER met1 ;
            RECT 0.000000 2.480000 1.380000 2.960000 ;
      END VPWR
    END sky130_fd_sc_hd__inv_1

按上述坐标等比例还原该单元物理抽象图形，如图 9.9 所示：

  - `SIZE 1.38 BY 2.72`：宽度等于 $$3 \times 0.46\,\mu\text{m}$$（占 3 个 site），高度等于 `unithd` 行高；

  - `SYMMETRY X Y R90`：支持水平镜像、垂直翻转及旋转，允许在标准单元行内执行 `N`/`FS` 交替放置；

  - 信号引脚 `A` 与 `Y` 位于 sky130 特有的局部互连层 `li1`（处于 `met1` 下方），布线器需下打通孔连接至对应端口矩形；

  - 电源与地引脚 `VPWR`、`VGND` 标记为 `SHAPE ABUTMENT`，其 `met1` 矩形向单元上下边界外各延伸 $$0.24\,\mu\text{m}$$，实现隔行共享合并供电。

![](assets/s1-03-pdk-files-9.svg)

*图 9.9　`sky130_fd_sc_hd__inv_1` 的 cell LEF 几何抽象图*

## Verilog 门级网表

门级网表以结构化 Verilog 语法描述电路的层次模块接口、信号线网（`wire`）声明及标准单元实例化连接关系。以下为 ORFS 在 ASAP7 工艺下生成的 `6_final.v` 节选：

``` verilog
module fa_recip_iter (busy_o, clk, done_o, rst_n, start_i, l_i, recip_o);
 output busy_o;
 input clk;
 ...
 wire _0000_;
 wire _0001_;
 ...
 NAND2x1_ASAP7_75t_R _0781_ (.A(net25),
    .B(net113),
    .Y(_0301_));
 DFFHQNx1_ASAP7_75t_R \busy_o$_SDFF_PN0_  (.CLK(clknet_3_2__leaf_clk),
    .D(_0275_),
    .QN(_0001_));
 BUFx4_ASAP7_75t_R clkbuf_0_clk (.A(clk),
    .Y(clknet_0_clk));
 BUFx4_ASAP7_75t_R clkbuf_3_0__f_clk (.A(clknet_0_clk),
    .Y(clknet_3_0__leaf_clk));
```

  - <strong>单元实例化</strong>：`NAND2x1_ASAP7_75t_R _0781_ (.A(net25), ...)` 例化一个型号为 `NAND2x1_ASAP7_75t_R`、实例名为 `_0781_` 的标准单元；

  - <strong>综合与保留命名</strong>：`_0001_` 为综合工具生成的内部线网名；转义标识符 `\busy_o$_SDFF_PN0_` 则完整保留了原始寄存器名 `busy_o`，便于后续阶段追溯；

  - <strong>物理阶段网表演化</strong>：以 `clkbuf` 开头的缓冲器实例由 CTS 阶段插入，将顶层时钟端口 `clk` 经分级树状线网（`clknet_0_clk` $$\to$$ `clknet_3___leaf_clk`）分配至触发器时钟端。该小模块最终网表共包含 815 个逻辑/缓冲实例（其中 `INVx1` 136 个、`DFFHQNx1` 105 个、`BUFx3` 93 个）。

## SDC：设计时序与环境约束

<strong>SDC</strong>（Synopsys Design Constraints）是基于 Tcl 的标准时序约束格式，用于向综合、布局布线及 STA 引擎定义时钟频率目标、片外端口延迟边界与特殊路径例外（详见《SDC 时序约束》一章）。

工作区 `eda.toml` 配置文件中的约束指标（时钟端口 `clk_i`、周期 $$1.25\,\text{ns}$$、IO 延迟 $$0.2\,\text{ns}$$）在标准 ns 单位库下对应的 SDC 描述为：

``` SDC
create_clock -name clk -period 1.25 [get_ports clk_i]
set_input_delay  0.2 -clock clk [remove_from_collection [all_inputs] [get_ports clk_i]]
set_output_delay 0.2 -clock clk [all_outputs]
```

工程中极易忽略的关键细节在于 <strong>SDC 的时间单位严格继承自所加载的 `.lib` 时序库</strong>。由于 ASAP7 库声明 `time_unit : "1ps"`，ORFS 导出的 ASAP7 约束文件（`6_final.sdc`）中数值均以皮秒为单位：

``` SDC
create_clock -name core_clock -period 400.0000 [get_ports {clk}]
set_propagated_clock [get_clocks {core_clock}]
set_input_delay 80.0000 -clock [get_clocks {vclk}] -add_delay [get_ports {l_i[0]}]
```

此处 `-period 400.0000` 代表 $$400\,\text{ps}$$（对应 $$2.5\,\text{GHz}$$ 时钟频率），而非 $$400\,\text{ns}$$。命令 `set_propagated_clock` 在 CTS 完成后启用，  
指示 STA 引擎依据真实时钟缓冲器树计算时钟到达延迟，取代 CTS 前的理想零偏斜假设。

## DEF：物理布局与布线交换格式

<strong>DEF</strong>（Design Exchange Format）与 LEF 构成物理实现工具的标准数据对：LEF 定义工艺与标准单元模板，DEF 记录具体芯片设计在各阶段的实例坐标、行划分与金属走线几何。以下节选自 ORFS 最终输出的 `6_final.def`：

    VERSION 5.8 ;
    DESIGN fa_recip_iter ;
    UNITS DISTANCE MICRONS 1000 ;
    DIEAREA ( 0 0 ) ( 14760 14760 ) ;
    ROW ROW_0 asap7sc7p5t 1026 1080 N DO 235 BY 1 STEP 54 0 ;
    ROW ROW_1 asap7sc7p5t 1026 1350 FS DO 235 BY 1 STEP 54 0 ;
    ROW ROW_2 asap7sc7p5t 1026 1620 N DO 235 BY 1 STEP 54 0 ;
    ...
    COMPONENTS 1757 ;
        - _0781_ NAND2x1_ASAP7_75t_R + PLACED ( 9666 8370 ) FS ;
        - clkbuf_0_clk BUFx4_ASAP7_75t_R + SOURCE TIMING + PLACED ( 6858 7020 ) N ;
        ...
    NETS 887 ;
        - _0000_ ( dead$_DFFE_PP_ QN ) ( _1269_ A1 ) ( _0970_ B ) + USE SIGNAL
          + ROUTED M3 ( 9297 4509 ) ( * 4635 )
          NEW M2 ( 9045 4473 ) ( 9297 * )
          NEW M1 ( 9045 4473 ) VIA12
          ...

字段解析：

  - `UNITS DISTANCE MICRONS 1000`：换算比例为 1000 整数单位 $$= 1\,\mu\text{m}$$；`DIEAREA` 表明芯片外框为 $$14.76\,\mu\text{m} \times 14.76\,\mu\text{m}$$；

  - `ROW_0 ... N DO 235 BY 1 STEP 54 0`：第 0 行起点位于 $$(1.026, 1.080)\,\mu\text{m}$$，方向正放（`N`），沿 X 轴步进 $$54\,\text{nm}$$（1 个 CPP site）共排列 235 个 site；相邻行 Y 坐标步进 $$270\,\text{nm}$$（$$0.27\,\mu\text{m}$$，即单元高度），方向按 `N` / `FS` 交替；

  - `COMPONENTS 1757`：包含 1757 个物理单元实例。多出网表 815 个单元的实例主要为填充单元（filler cell）、去耦电容单元（decap）及阱接触单元（tapcell），用于保持 N 阱与 M1 电源轨的物理连续性；

  - `+ SOURCE TIMING`：标识该缓冲器由物理优化或 CTS 引擎因时序需求动态插入；

  - `NETS`：以曼哈顿正交路径编码走线形状。`ROUTED M3 (9297 4509) (* 4635)` 表示在 M3 层自 $$(9.297, 4.509)\,\mu\text{m}$$ 垂直布线至 $$y = 4.635\,\mu\text{m}$$（星号 `*` 沿用前点对应坐标），`VIA12` 表示在指定坐标处放置 M1-M2 通孔。

## SPEF：互连线寄生 RC 提取格式

详细布线完成后，寄生参数提取工具基于三维介质叠层模型与 DEF 几何图形计算每条线网的分段电阻 $$R$$、对地电容 $$C_g$$ 以及邻线耦合电容 $$C_c$$，导出为符合 IEEE 1481 标准的 <strong>SPEF</strong>（Standard Parasitic Exchange Format）文件：

    *SPEF "ieee 1481-1999"
    *DESIGN "fa_recip_iter"
    *PROGRAM "OpenROAD"
    *T_UNIT 1 NS
    *C_UNIT 1 PF
    *R_UNIT 1 OHM
    
    *NAME_MAP
    *1 _0000_
    *2 _0001_
    ...
    *D_NET *2 3.76559e-05
    *CONN
    *I *1765:A I *D BUFx3_ASAP7_75t_R
    *I *1187:A I *D NAND2x1_ASAP7_75t_R
    *I *1529:QN O *D DFFHQNx1_ASAP7_75t_R
    *CAP
    1 *1765:A 0
    2 *1187:A 0
    3 *1529:QN 1.7496e-06
    4 *2:14 1.10104e-05
    5 *2:6 1.276e-05
    6 *2:6 *338:14 8.87763e-06
    7 *2:6 *864:8 1.26378e-06
    8 *2:14 *324:28 1.99448e-06
    9 *2:14 *822:56 0
    *RES
    1 *1529:QN *2:6 19.8741
    2 *2:6 *2:14 41.1013
    3 *2:14 *1187:A 17.2
    4 *2:6 *1765:A 17.2
    *END

字段解析与等效电路（图 9.10）：

  - `*NAME_MAP`：采用编号别名压缩文件体积，`*2` 映射至线网 `_0001_`；

  - `*D_NET *2 3.76559e-05`：声明线网 `_0001_` 总分布电容为 $$3.766 \times 10^{-5}\,\text{pF} = 0.0377\,\text{fF}$$（注：`*C_UNIT 1 PF`）；

  - `*CONN`：记录驱动端（`O`，此处为触发器 `QN`）及两个负载接收端（`I`）；

  - `*CAP`：包含两类电容记录——仅含单节点名（第 1–5 行）为节点到参考地的寄生电容；含双节点名（第 6–9 行，如 `*2:6 *338:14`）为本线网与邻近线网间的<strong>耦合电容</strong>，是片上串扰噪声（crosstalk）分析的直接输入；

  - `*RES`：记录分布式 RC 树中各中间节点（`*2:6`、`*2:14`）之间的金属及通孔串联电阻（单位 $$\Omega$$）。

![](assets/s1-03-pdk-files-10.svg)

*图 9.10　SPEF 片段 `*D_NET *2` 对应的分布式 RC 树等效电路（电容值已换算为 fF）*

上述短线网总电容仅 $$0.038\,\text{fF}$$，远小于单反相器输入电容（$$0.62\,\text{fF}$$）；而在大尺寸芯片中，长距总线寄生电容可达数十 fF 甚至上百 fF，其 $$RC$$ 延迟主导路径总延迟。

## GDSII：面向掩膜制造的二进制版图格式

<strong>GDSII</strong> 是交由晶圆厂制造光掩膜的工业标准二进制流格式（可用 KLayout 等版图工具可视化查阅）。文件按层次化结构（`STRNAME`）组织设计，每个结构内部包含带有整数工艺层号（`LAYER`）的闭合多边形（`BOUNDARY`）及对子结构的坐标引用（`SREF`）。解析 ORFS 导出的 `6_final.gds` 二进制记录可得如下文本等价视图：

    HEADER [600]
    LIBNAME LIB
    UNITS [0.00025, 2.5e-10]
    ...
    STRNAME INVx1_ASAP7_75t_R
    BOUNDARY
    LAYER [19]
    XY [72, 108, 72, 972, 220, 972, 220, 900, 144, 900, 144, 576,
        312, 576, 312, 504, 144, 504, 144, 180, 220, 180, 220, 108, 72, 108]
    ENDEL
    BOUNDARY
    LAYER [19]
    XY [0, -36, 0, 36, 648, 36, 648, -36, 0, -36]
    ENDEL
    ...
    STRNAME fa_recip_iter
    ...
    SREF
    SNAME NAND2x1_ASAP7_75t_R
    XY [38880, 28080]

  - `UNITS [0.00025, 2.5e-10]`：设定数据库物理分辨率为 $$2.5 \times 10^{-10}\,\text{m} = 0.25\,\text{nm}$$（即 $$1\,\mu\text{m}$$ 对应 4000 个数据库单位）；

  - `INVx1_ASAP7_75t_R` 内部多边形：第 19 层（M1）中第二个矩形 X 范围 $$0\text{--}648$$（即 $$162\,\text{nm}$$）、Y 范围 $$\pm 36$$（即 $$\pm 9\,\text{nm}$$），精确对应单元底边的 VSS 电源轨；除 M1 外，GDSII 还包含前道有源区、栅极、阱与接触孔等制造所需全套图层；

  - `SREF ... XY [38880, 28080]`：在顶层结构中实例化 `NAND2x1_ASAP7_75t_R`，乘以 $$0.25\,\text{nm}$$ 单位即坐标 $$(9.72, 7.02)\,\mu\text{m}$$，与 DEF 中的实例放置指令 `PLACED ( 9720 7020 ) N` 完全吻合。

{% hint style="warning" %}
**关键点**

同一标准单元（如 `INVx1`）在各视图文件中的工程映射必须严格保持版本与参数一致：

| 文件类型       | 对 `INVx1` 的视图表达                                                    |
| :--------- | :----------------------------------------------------------------- |
| `.lib`     | 面积 $$0.04374\,\mu\text{m}^2$$，输入电容 $$0.62\,\text{fF}$$，NLDM 延迟/功耗表 |
| `cell.lef` | 外框 $$0.162 \times 0.27\,\mu\text{m}$$，引脚 M1 矩形与 OBS 障碍区域           |
| `.gds`     | 前道晶体管与后道金属全部工艺层的制造级多边形                                             |
| 网表 `.v`    | 实例化名称与引脚拓扑连接                                                       |
| `.def`     | 实例放置坐标、翻转朝向（`N`/`FS`）                                              |

视图版本或工艺角（PVT）混用是引发 LVS 失败、DRC 大面积报错及 STA 失效的常见根源。

{% endhint %}

{% hint style="info" %}
**案例：ASAP7 7 nm FinFET 预测型工艺设计包**

ASAP7 由亚利桑那州立大学与 ARM 合作开发（Clark 等，<em>Microelectronics Journal</em>，2016），设定 FinFET 晶体管栅极间距 $$\mathrm{CPP} = 54\,\text{nm}$$，M1–M3 采用 EUV 光刻规格（$$\mathrm{MMP} = 36\,\text{nm}$$），并构建 7.5-track 与 6-track 标准单元库。尽管 ASAP7 不对应特定商业晶圆厂（不可流片），但由于其几何尺度、FinFET 规则及文件格式（`.lib`、`.lef`、`.gds`）高度贴近工业界 7 nm 节点，且采用 BSD 开源许可，已成为 ORFS 及学术界研究先进工艺物理实现算法的标准基准。工作区 `rtl/impl/asic/` 下即包含处理 ASAP7 库特征的脚本 `asap7_liberty.py` 与 `tech/asap7_sram_tech.json`。

{% endhint %}

{% hint style="info" %}
**案例：Nangate45 / FreePDK45 开放基准单元库**

FreePDK45 是北卡州立大学开发的 45 nm 平面体硅 CMOS 开放 PDK（Apache 2.0 许可），配套 Nangate Open Cell Library 提供 38 类基础逻辑与时序功能、逾百个多驱动强度标准单元及完整 `.lib`/`.lef`/`.gds` 视图（来源：NCSU FreePDK 文档）。由于其不包含 FinFET 量化宽度及多重曝光规则，文件结构简洁清晰，ORFS 内置 `nangate45` 平台适合作为初学者解析 EDA 文件格式的入门对照库。

{% endhint %}

{% hint style="danger" %}
**常见误区**

  - <strong>误区一：认为门延迟是固定常数</strong>。NLDM 延迟随输入 slew 与输出负载电容动态变化，同一门在不同扇出与布线长度下的延迟差异可达数倍。

  - <strong>误区二：忽略文件单位差异</strong>。ASAP7 `.lib` 采用 ps/fF，多数商用库采用 ns/pF；DEF 整数坐标须除以 `UNITS`；SPEF 常用 pF。编写 SDC 约束前务必首先核实目标 `.lib` 时间单位。

  - <strong>误区三：全芯片无差别使用 LVT 单元</strong>。由于亚阈值漏电随 $$V_t$$ 呈指数攀升，滥用 LVT 会导致静态功耗与芯片温升失控；仅应在负裕量关键路径局部启用 LVT。

  - <strong>误区四：将 LEF 视为完整制造版图</strong>。cell LEF 仅包含布线外框与端口抽象；合并交付流片时必须读入标准单元的完整 GDSII 几何图形。

  - <strong>误区五：混用不同 PVT 工艺角或库版本</strong>。例如将 TT 工艺角 `.lib` 与 SS 约束混配，或加载不匹配的 LEF 与 GDS 版本，会导致签核阶段 LVS 或时序结果失真。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  PDK 整合 SPICE 模型、DRM、DRC/LVS/PEX 验证规则及工艺层定义，配合标准单元库共同支撑物理实现。

2.  标准单元采用等高变宽、整数倍 site 宽度及隔行镜像翻转（`N`/`FS`）设计，实现 M1 电源/地轨连续共享；单元高度以参考金属层轨道（track）数衡量。

3.  多阈值电压单元（HVT/RVT/LVT/SLVT）保持相同物理封装尺寸，降低 $$V_t$$ 增大 $$I_{\text{on}}$$ 以减小延迟，但引起亚阈值漏电流 $$I_{\text{sub}} \propto e^{-V_t/(nV_T)}$$ 指数上升。

4.  `.lib` 采用输入 slew $$\times$$ 输出电容二维 NLDM 查找表及双线性插值计算延迟与转换时间；tech LEF 定义布线层规则，cell LEF 定义单元几何抽象。

5.  `.v`（拓扑）、`.sdc`（约束）、`.def`（坐标与走线）、`.spef`（分布式 RC）与 `.gds`（制造多边形）必须在单元引脚、尺寸和单位制上保持严格一致。

{% endhint %}

## 练习

1.  某标准单元库单元高度为 $$1.2\,\mu\text{m}$$，参考金属层布线间距为 $$0.1\,\mu\text{m}$$。计算该库为多少 track 高度？若在保持金属间距不变的前提下改用 9-track 高密度库，单元物理高度变为多少？单元面积近似发生多大比例变化？

2.  利用本章给出的 ASAP7 `INVx1` `cell_rise` 查找表，计算输入 slew $$= 10\,\text{ps}$$、总输出负载电容 $$= 4.32\,\text{fF}$$ 时的输出上升传播延迟。

3.  已知一个 `INVx1` 驱动 10 个相同的 `INVx1` 输入端，互连导线寄生电容为 $$1.5\,\text{fF}$$，输入 slew 为 $$40\,\text{ps}$$。(a) 计算总负载电容；(b) 通过 NLDM 表插值估算 `cell_rise` 延迟；(c) 若扇出缩减为 2 个（导线电容仍按 $$1.5\,\text{fF}$$ 计），重新计算延迟并定量说明扇出负载对门延迟的影响。

4.  某关键时序路径存在 $$15\,\text{ps}$$ setup 违例，路径包含 6 级 RVT 标准单元。评估将这 6 个单元原地替换为同尺寸 LVT 单元的时序收益、静态功耗代价，以及为何无需重做周围信号布线。

5.  解析以下 DEF 实例放置语句：  
    `- _0781_ NAND2x1_ASAP7_75t_R + PLACED ( 9666 8370 ) FS ;`  
    （已知 `UNITS DISTANCE MICRONS 1000`，标准单元行起点 $$x = 1026$$，行高 $$270$$，第 0 行 $$y = 1080$$，site 宽 $$54$$）。计算该单元的微米坐标、所在行号及行内 site 索引，并说明朝向 `FS` 的物理意义。

6.  判断正误并给出工程解释：(a) cell LEF 文件包含晶体管有源区与栅极多边形；(b) SPEF 文件中列出两个节点名称的 `*CAP` 记录代表对地寄生电容；(c) ORFS 生成的 ASAP7 SDC 约束中 `-period 400` 表示时钟周期为 $$400\,\text{ns}$$。

## 练习答案与讲解

<strong>第 1 题</strong>

track 数 $$= 1.2 / 0.1 = 12$$ track。改用 9-track 库后单元高度为 $$9 \times 0.1 = 0.9\,\mu\text{m}$$。假设同等逻辑功能单元水平宽度相近，单元面积约缩减至 $$0.9 / 1.2 = 75\%$$（面积降幅约 25%）。

工程补充：实际 9-track 库由于沟道宽度减小导致单级驱动电流下降，复杂多输入单元有时需横向展宽晶体管或拆分结构，且内部可布线轨道减少会加剧局部布线拥塞，因此全芯片实际面积缩减通常略小于 25%。

<strong>第 2 题</strong>

输入 slew $$= 10\,\text{ps}$$ 精确落在表第 2 行（无需沿 slew 维度插值），对应负载 $$[0.72, 1.44, 2.88, 5.76]\,\text{fF}$$ 的延迟依次为 $$[8.69936, 11.6159, 17.3129, 28.738]\,\text{ps}$$。

输出负载 $$4.32\,\text{fF}$$ 恰好位于 $$2.88\,\text{fF}$$ 与 $$5.76\,\text{fF}$$ 中点（$$t = (4.32 - 2.88)/(5.76 - 2.88) = 0.5$$）： 

$$
\text{delay} = 17.3129 + 0.5 \times (28.738 - 17.3129) \approx 23.03\ \text{ps}.
$$

 当某一查询维度命中查找表索引值时，双线性插值简化为单线性插值。

<strong>第 3 题</strong>

(a) 扇出为 10 时总负载电容：$$C_{\text{load}} = 10 \times 0.62 + 1.5 = 7.7\,\text{fF}$$。

(b) slew $$= 40\,\text{ps}$$ 对应查找表第 4 行：$$[15.6899, 20.6986, 28.2361, 39.9619, 62.513]\,\text{ps}$$（对应负载 $$[0.72, 1.44, 2.88, 5.76, 11.52]\,\text{fF}$$）。$$7.7\,\text{fF}$$ 位于 $$[5.76, 11.52]$$ 之间，插值因子 $$t = (7.7 - 5.76)/(11.52 - 5.76) \approx 0.337$$： 

$$
\text{delay}_{10} = 39.9619 + 0.337 \times (62.513 - 39.9619) \approx 47.56\ \text{ps}.
$$

(c) 扇出减至 2 时总负载电容：$$C_{\text{load}} = 2 \times 0.62 + 1.5 = 2.74\,\text{fF}$$，位于 $$[1.44, 2.88]$$ 之间，$$t = (2.74 - 1.44)/(2.88 - 1.44) \approx 0.903$$： 

$$
\text{delay}_{2} = 20.6986 + 0.903 \times (28.2361 - 20.6986) \approx 27.50\ \text{ps}.
$$

 分析：扇出从 2 增至 10 使该级延迟增加约 73%（若计入大扇出伴随的线网长度增加，延迟增幅将进一步扩大）。物理实现中对高扇出线网通常采用缓冲器树拆分或单元驱动上调（upsizing）。

<strong>第 4 题</strong>

时序收益：LVT 器件拥有更高的饱和导通电流 $$I_{\text{on}}$$，6 级单元延迟总和下降通常可轻松覆盖 $$15\,\text{ps}$$ 裕量缺口；且因保持原尺寸与原输入电容，不会加重前级驱动负担或引发新增硅面积开销。

静态功耗代价：LVT 器件亚阈值漏电远高于 RVT，全路径替换会导致该局部电路静态漏电功耗成倍增加，同时对工艺波动更为敏感。工程上应优先仅替换路径中延迟贡献最大的 1–2 级单元，满足时序后立即停止。

无需重新布线原因：同一功能及驱动强度的 HVT、RVT 与 LVT 单元具有一致的 cell LEF 边界框、引脚几何形状及电源轨位置，仅前道 $$V_t$$ 注入掩膜层不同，支持物理原地替换（in-place swap）。

<strong>第 5 题</strong>

物理放置原点坐标为 $$(9666/1000, 8370/1000) = (9.666, 8.370)\,\mu\text{m}$$。所在行号为 $$(8370 - 1080)/270 = 27$$（第 27 行起点位于 $$(1.026, 8.370)\,\mu\text{m}$$）；横向 site 索引为 $$(9666 - 1026)/54 = 160$$，严格对齐整数倍 site 格点。朝向 `FS`（flipped south）对应第 27 奇数行的垂直镜像翻转放置，使单元 VDD 轨朝下、VSS 轨朝上，与第 26 行和第 28 行实现电源轨共享。

<strong>第 6 题</strong>

(a) 错误。cell LEF 仅包含单元边界、端口矩形及金属障碍（`OBS`）的物理抽象；晶体管有源区与多晶硅栅极等制造图形保存在 GDSII 版图中。

(b) 错误。单节点 `*CAP` 记录表示对地寄生电容；包含两个节点名的记录表示两个网络节点之间的邻线耦合电容。

(c) 错误。SDC 单位继承自目标 `.lib`。ASAP7 `.lib` 声明 `time_unit : "1ps"`，故 `-period 400` 表示 $$400\,\text{ps}$$（$$2.5\,\text{GHz}$$）；若误判为 $$400\,\text{ns}$$ 将导致约束失效。

## 延伸阅读

  - L. T. Clark 等, <em>ASAP7: A 7-nm finFET predictive process design kit</em>, <em>Microelectronics Journal</em>, vol. 53, 2016；项目仓库：<https://github.com/The-OpenROAD-Project/asap7>。

  - SkyWater SKY130 PDK 文档：skywater-pdk.readthedocs.io（含 `sky130_fd_sc_hd` 规范）。

  - IHP Open PDK：<https://github.com/IHP-GmbH/IHP-Open-PDK>；NCSU FreePDK45：eda.ncsu.edu/freepdk/freepdk45。

  - Synopsys, <em>Liberty User Guides and Reference Manual</em>（Liberty 开放技术规范）。

  - Cadence, <em>LEF/DEF Language Reference</em>（物理库与设计交换格式参考手册）。

  - IEEE Std 1481（集成电路延迟与功耗计算系统及 SPEF 格式标准）。
