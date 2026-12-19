# 实战进阶：中等规模 RTL 到 GDS 全流程（AES 与带 SRAM 宏的 Rocket 核）

{% hint style="info" %}
**本课目标**

  - 掌握中等规模纯标准单元模块（`aes_cipher_top`，约 1.5 万门）在 ORFS 上从 RTL 到 GDS 的全阶段演进特征，理解面积、线长、拥塞与详细布线 DRC 的耦合权衡；

  - 掌握包含硬宏单元的处理器核（`tinyRocket`，含 2 个 `fakeram45_64x32` SRAM 宏）的宏规划、PDN 绕宏与 SRAM 接口时序路径分析方法；

  - 能够横向对比玩具示例（`gcd`）、中等规模全流程模块（`aes`、`tinyRocket`）与开源 GPU（`Vortex VX_core_top` 与 `VX_tcu_fedp_tfr`）的工程定位与收敛策略。

{% endhint %}

在《第一次跑通 RTL 到 GDS》一章中，我们用只有几百个门的小电路 `gcd` 跑通了 ORFS 的六个阶段；在上一章的开源 GPU Vortex 案例中，我们跑通了张量点积核 `VX_tcu_fedp_tfr` 的全流程，并对 159 667 个单元的单核 `VX_core_top` 做了分层综合与 OpenSTA 评估。为了进一步补齐纯逻辑拥塞控制与带硬宏处理器物理实现之间的实战环节，本章在开源 45 nm 工艺（Nangate45）下演练两个经典中等规模 RTL$$\to$$GDS 案例：高互连密度的数据通路模块 `aes_cipher_top`，以及带有真实 SRAM 宏单元的 RISC-V 处理器核 `tinyRocket`（`RocketTile`）。本章全部数据、报告摘录与版图图片均由 `examples/03_aes_pnr/` 与 `examples/04_tinyrocket_sram_pnr/` 实测产出。

## 案例一：`aes_cipher_top`（Nangate45）——高密度数据通路的拥塞与收敛

高级加密标准（AES）核内部包含大量轮密钥加、字节代换（S-Box）查找表与列混合异或网络，具有极高的局部扇出交叉度与数据总线互连密度，是检验布局拥塞控制与布线收敛能力的经典基准电路。

### 配置剖析与全流程六阶段实测数据

ORFS 仓库在 `flow/designs/nangate45/aes/config.mk` 中为 `aes_cipher_top` 配置了如下关键策略：

  - <strong>时序约束</strong>（`constraint.sdc`）：主时钟 `clk` 周期设为 <strong>0.82 ns</strong>（约 1.22 GHz），外部 IO 延迟取周期的 20%（0.164 ns），并设置虚拟时钟 `vclk_clk` 与 0.210 ns 的统一时钟网络延迟；

  - <strong>固定布局规划与层次化保留</strong>：默认指定了 `FLOORPLAN_DEF = aes_ng45_fp.def`（Core 面积 $$52\,785\,\mu\text{m}^2$$，Die 面积 $$62\,612.4\,\mu\text{m}^2$$），并启用 `OPENROAD_HIERARCHICAL = 1` 与 `SWAP_ARITH_OPERATORS = 1`；

  - <strong>拥塞与收敛策略</strong>：设置 `PLACE_DENSITY_LB_ADDON = 0.20`、`TNS_END_PERCENT = 100` 与 `SETUP_REPAIR_PHASES = PARALLEL_EVAL`。

在 32 核容器环境中运行 `bash examples/03_aes_pnr/run.sh`（基准组 `FLOW_VARIANT=base`，全流程总耗时 215 秒、峰值内存 1253 MB），记录六个阶段的核心指标演进如表 30.1（详见 `examples/results/03_aes_pnr/stage_summary.txt`）。

<div id="s8-04:tab-aes-stages">

| 阶段              | 逻辑单元数  | 逻辑面积 ($$\mu\text{m}^2$$) |  利用率  |  WNS (ns)  |  TNS (ns)  | 线长 / 特殊指标                                               |
| :-------------- | :----: | :----------------------: | :---: | :--------: | :--------: | :------------------------------------------------------ |
| `1_synth`       | 11 406 |         15 351.4         |   —   |     —      |     —      | —                                                       |
| `2_1_floorplan` | 11 406 |         15 690.0         | 29.7% | $$-0.674$$ | $$-76.98$$ | 仅线负载模型                                                  |
| `3_3_place_gp`  | 14 605 |         18 633.6         | 35.3% | $$+0.005$$ |    0.00    | 估算 HPWL 188 787 $$\mu\text{m}$$                         |
| `3_5_place_dp`  | 14 605 |         18 633.6         | 35.3% | $$+0.001$$ |    0.00    | 合法化 HPWL 193 529 $$\mu\text{m}$$                        |
| `4_1_cts`       | 14 801 |         18 858.1         | 35.7% | $$+0.001$$ |    0.00    | setup skew 15.0 ps                                      |
| `5_1_grt`       | 14 801 |         18 858.1         | 35.7% | $$-0.011$$ | $$-0.024$$ | GRT 线长 319 524 $$\mu\text{m}$$                          |
| `5_2_route`     | 14 801 |         18 858.1         | 35.7% |     —      |     —      | DRT 线长 222 950 $$\mu\text{m}$$，DRC = <strong>0</strong> |
| `6_report`      | 14 801 |         18 858.1         | 35.7% | $$-0.019$$ | $$-0.071$$ | 功耗 47.3 mW，IR drop 11.5 mV                              |

Nangate45 `aes_cipher_top`（`base` 基准组）全流程六阶段实测指标

</div>

从表 30.1 可清晰追踪后端各阶段对时序与面积的真实影响：

1.  <strong>全局布局与尺寸优化消除百倍负裕量</strong>：`2_1_floorplan` 阶段由于尚未物理摆放且采用初期估算，setup WNS 高达 $$-0.674$$ ns、TNS 达 $$-76.98$$ ns；进入 `3_3_place_gp` 阶段后，时序驱动布局与 Resizer 插入约 3200 个缓冲/放大单元（逻辑单元由 11 406 增至 14 605，面积增至 $$18\,633.6\,\mu\text{m}^2$$），成功将 WNS 拉回 $$+0.005$$ ns。

2.  <strong>物理精化带来的真实寄生回退</strong>：从 `3_3_place_gp` 到 `3_5_place_dp`（合法化位移导致 HPWL 由 188 787 $$\mu\text{m}$$ 增至 193 529 $$\mu\text{m}$$），再到 `5_1_grt`（引入真实三维全局布线绕线寄生）、`6_report`（OpenRCX 提取真实三维 `6_final.spef` 耦合电容），WNS 依次由 $$+0.005$$ ns 缓慢回落至 $$+0.001$$ ns、$$-0.011$$ ns，最终签核报告为 $$-0.019$$ ns（TNS $$-0.071$$ ns，已非常接近 1.22 GHz 收敛极限）。

3.  <strong>填充单元与最终统计差异</strong>：`6_report` 统计逻辑单元为 14 801 个（含 10 738 个组合门、562 个触发器、194 个时钟缓冲/反相器、2790 个时序修复缓冲器、411 个 tap cell），若计入 `5_3_fillcell` 插入的 17 223 个物理填充单元（`FILLCELL`），芯片版图总实例数达 32 024 个。

图 30.1 展示了在 OpenROAD GUI 离屏模式下导出的 `aes_cipher_top` 最终真实布线版图（`6_final.odb`）。

![](assets/s8-04-aes-layout.jpg)

*图 30.1　Nangate45 `aes_cipher_top`（`base` 基准组）完成详细布线后的真实 OpenROAD 版图视图（隐藏电源网络，可见标准单元行与多层正交信号金属连线）*

### 密度收紧与 DRC 收敛对照实验

默认 `base` 组在固定 `FLOORPLAN_DEF` 下利用率仅为 35.7%，虽然 5 轮详细布线即可清零 DRC，但硅片面积较浪费。我们在 `examples/03_aes_pnr/run.sh` 中清空 `FLOORPLAN_DEF`，分别以 `balanced_adj`（`CORE_UTILIZATION=55`、`PLACE_DENSITY=0.68`）和 `dense_noadj`（`CORE_UTILIZATION=70`、`PLACE_DENSITY=0.82`）重新运行至详细布线完成，实测对比如图 30.2 所示：

  - <strong>利用率从 35.7% 提至 66.8%（`balanced_adj`）</strong>：Core 面积由 $$52\,785\,\mu\text{m}^2$$ 缩小至 $$27\,558.7\,\mu\text{m}^2$$（节省 47.8%），详细布线总长由 $$222\,950\,\mu\text{m}$$ 缩至 $$195\,932\,\mu\text{m}$$，在 `5_1_grt` 阶段甚至取得了 $$+0.0036$$ ns 的正时序裕量，且 TritonRoute 同样在 5 轮迭代内将 8686 个初始 DRC 清零。

  - <strong>利用率进一步拉高至 83.3%（`dense_noadj`）</strong>：Core 面积继续压缩至 $$21\,729.5\,\mu\text{m}^2$$，但过高的单元堆积密度使详细布线第 0 轮初始 DRC 违例暴涨至 20 871 个（为 `base` 组的 2.87 倍），总通孔数升至 123 437 个，详细布线耗时剧增，共需 9 轮迭代才勉强归零，全流程总运行时间由 215 秒飙升至 515 秒。

![](assets/s8-04-aes-stages.svg)

*图 30.2　Nangate45 `aes_cipher_top` 在不同利用率设置下的面积—拥塞权衡（左）与详细布线 DRC 迭代收敛轨迹（右）*

## 案例二：`tinyRocket`（Nangate45）——带 SRAM 宏单元的处理器物理实现

相比纯标准单元电路，真实 SoC 与处理器核往往包含 SRAM 硬宏（hard macro）。硬宏不仅具有固定矩形尺寸与内部金属布线阻挡（OBS），还要求后端流程处理宏单元 LEF/LIB 引入、宏摆放与通道预留、跨宏电源环网及接口时序约束。ORFS 中的 `nangate45/tinyRocket`（`RocketTile`，Chisel 生成的 32 位 RISC-V 处理器核）完整演示了这一流程。

### SRAM 宏单元引入与物理规划特征

核查 `designs/nangate45/tinyRocket/config.mk` 可见其三项专门配置：

1.  <strong>外挂宏库</strong>：通过 `ADDITIONAL_LEFS` 与 `ADDITIONAL_LIBS` 显式引入 `fakeram45_64x32` 和 `fakeram45_1024x32` 的物理抽象与时序模型；

2.  <strong>层次化综合保留</strong>：设置 `SYNTH_HIERARCHICAL = 1` 与 `SYNTH_MINIMUM_KEEP_SIZE = 5000`，避免 Yosys 过度拍平处理器核心流水线与缓存接口层次；

3.  <strong>高密度布局与通道约束</strong>：设置 `CORE_UTILIZATION = 60`、`PLACE_DENSITY = 0.75`，并沿用 Nangate45 平台的宏间最小通道参数（`RTLMP_MIN_CHANNEL_SIZE = 44.8 30.24`）及 `grid_strategy-M1-M4-M7.tcl` 中的宏单元专用 `metal5/metal6` 电源环网。

在 32 核下运行 `bash examples/04_tinyrocket_sram_pnr/run.sh`（完整 6 阶段耗时约 4.6 分钟、峰值内存 2486 MB），实际版图面积 $$302.40 \times 302.40\,\mu\text{m}$$（Core 面积 $$88\,535.4\,\mu\text{m}^2$$）。版图中实例化了 2 个 `fakeram45_64x32` SRAM 宏（单个尺寸 $$20.14 \times 61.60\,\mu\text{m}$$，分别服务于数据缓存 `dcache` 与指令缓存 `frontend/icache`），两者分别以 `MX` 镜像放置在左下角 $$(24.49, 3.04)$$ 与以 `R0` 放置在左上角 $$(24.49, 237.90)$$，宏外围自动保留了 $$2.0\,\mu\text{m}$$ halo 与标准单元隔离带，引脚统一朝向右侧中央标准单元逻辑区，避免边缘死角。

<div id="s8-04:tab-rocket-stages">

| 阶段              | 标准单元数  | 总面积 ($$\mu\text{m}^2$$) |  利用率  |  WNS (ns)  |  TNS (ns)  | 关键物理与时序特征                                               |
| :-------------- | :----: | :---------------------: | :---: | :--------: | :--------: | :------------------------------------------------------ |
| `2_1_floorplan` | 27 712 |        53 750.9         | 60.7% |     —      |     —      | 含 2 宏（2 481.3 $$\mu\text{m}^2$$）                        |
| `3_3_place_gp`  | 28 467 |        54 150.2         | 61.2% | $$-0.111$$ | $$-14.88$$ | HPWL 395 359 $$\mu\text{m}$$                            |
| `3_5_place_dp`  | 28 485 |        54 179.2         | 61.2% | $$-0.121$$ | $$-17.10$$ | HPWL 419 826 $$\mu\text{m}$$                            |
| `4_1_cts`       | 29 589 |        55 489.0         | 62.7% | $$-0.103$$ | $$-4.07$$  | setup skew 20.3 ps                                      |
| `5_1_grt`       | 29 600 |        55 534.2         | 62.7% | $$-0.111$$ | $$-4.24$$  | GRT 线长 687 143 $$\mu\text{m}$$                          |
| `5_2_route`     | 29 600 |        55 534.2         | 62.7% |     —      |     —      | DRT 线长 502 546 $$\mu\text{m}$$，DRC = <strong>0</strong> |
| `6_report`      | 29 600 |        55 534.2         | 62.7% | $$-0.112$$ | $$-6.57$$  | 功耗 60.6 mW，IR drop 9.18 mV                              |

Nangate45 `tinyRocket`（含 2 个 SRAM 宏）全流程六阶段实测指标

</div>

图 30.3 展示了 `tinyRocket` 的真实布线版图，左侧上下两枚矩形硬宏清晰可见，右侧由近 3 万个标准单元与约 $$50.3\,\text{cm}$$ 信号导线填满，详细布线经过 4 轮优化迭代即实现零 DRC 违例。

![](assets/s8-04-tinyrocket-layout.jpg)

*图 30.3　Nangate45 `tinyRocket` 最终真实 OpenROAD 版图视图（左侧上下分别为 `dcache` 与 `frontend/icache` 的 `fakeram45_64x32` 宏单元）*

### 真实 SRAM 接口关键路径与全芯最差路径剖析

在包含硬宏的处理器设计中，工程师既要关注纯逻辑算术关键路径，也要单独核查穿越 SRAM 接口的读写路径。从 `examples/results/04_tinyrocket_sram_pnr/sram_path.rpt` 提取两条真实签核报告（目标时钟周期 1.200 ns，对应 833 MHz）：

<strong>1. 全设计最差 setup 路径（整数除法器内部迭代链，slack $$= -0.112$$ ns）</strong>：

  - <strong>起点与终点</strong>：`core/div/remainder[1]$_DFFE_PP_`  
    驱动至 `core/div/remainder[64]$_SDFFE_PP0P_`；

  - <strong>路径瓶颈拆解</strong>：在 1.200 ns 周期内，发射时钟延迟为 0.294 ns、捕获时钟延迟为 0.295 ns（skew 仅 1 ps），但数据路径连续穿过 5 级全加器（`FA_X1`，单级约 0.10 ns）、1 级半加器（`HA_X1`）及 10 级复杂复合门/多路选择器，数据到达时间为 1.566 ns（纯逻辑+互连耗时 1.272 ns），减去建立时间与时钟要求后违例 $$-0.112$$ ns（对应有效最高频率 $$F_{\max} \approx 762.5\,\text{MHz}$$）。此类违例属于 RTL 算法级逻辑深度过大，需通过前端拆分除法器流水线解决。

<strong>2. 穿越 SRAM 宏接口的关键路径（`dcache` 触发器 $$\to$$ `icache` 地址端口，slack $$= +0.091$$ ns）</strong>：

    Startpoint: dcache/s2_req_cmd[4]$_DFF_P_ (clocked by core_clock)
    Endpoint:   frontend/icache.data_arrays_0.data_arrays_0_0_ext.mem/addr_in[5]
    ---------------------------------------------------------------------------
      0.000   0.000   clock core_clock (rise edge)
      0.300   0.300   clock network delay (5-stage CLKBUF_X3 tree)
      0.102   0.402   dcache/s2_req_cmd[4]$_DFF_P_/Q (DFF_X1)
      ...             (21 stages of logic across dcache -> core -> frontend, 0.938 ns)
              1.340   frontend/icache.../addr_in[5] (fakeram45_64x32)
      1.200   1.200   clock core_clock (rise edge)
      0.281   1.481   clock network delay to SRAM clk pin (useful latency from delaybuf)
     -0.050   1.431   library setup time (fakeram45_64x32)
    ---------------------------------------------------------------------------
              0.091   slack (MET)

注意该报告中的两处硬宏特征：(1) 硬宏内部时钟—建立时间（`library setup time`）为 50 ps；(2) 由于 `icache` 位于芯片左上角而前级逻辑跨越芯片中部，TritonCTS 在捕获端插入了多级时钟缓冲器（`delaybuf_0..5` + `clkbuf`），将到达 SRAM `clk` 引脚的时钟延迟延后至 0.281 ns（相对于 1.200 ns 为 1.481 ns），恰好为数据留足余量并使该条跨区接口路径以 $$+0.091$$ ns 收敛（详见第 19 章的 PDN 对照与第 21 章的有用偏斜原理）。

## 全书四个实战设计的横向对比

将本书前两章与本章涉及的四个典型设计汇总对比（表 30.3），可以明确各自在后端学习与工程实践中的定位。

<div id="s8-04:tab-compare">

| 对比维度     | `gcd`（第 28 章）              | `aes`（本章）             | `tinyRocket`（本章）        | `Vortex VX_core_top`（第 29 章） |
| :------- | :------------------------- | :-------------------- | :---------------------- | :--------------------------- |
| 设计类型     | 最大公约数控制电路                  | 高交叉度密码数据通路            | 32 位 RISC-V 处理器核        | 开源 RISC-V GPU 单核（RV32IM）     |
| 工艺库      | Sky130 / Nangate45 / ASAP7 | Nangate45（45 nm）      | Nangate45（45 nm）        | Nangate45 / ASAP7            |
| 逻辑单元规模   | 数百门                        | 14 801 个              | 29 600 个                | 159 667 个（另配 TCU 全流程）        |
| 是否含硬宏    | 无                          | 无                     | 2 个 `fakeram45_64x32`   | 9 个 SRAM 黑盒（20 KiB）          |
| 时钟频率目标   | 0.25–1.1 ns                | 0.82 ns（1.22 GHz）     | 1.20 ns（833 MHz）        | 5.0 ns（200 MHz）/ 1.25 ns 对照  |
| 流程覆盖阶段   | RTL $$\to$$ GDS 全流程        | RTL $$\to$$ GDS + ECO | RTL $$\to$$ GDS + IR 对照 | `read_slang` 综合 + OpenSTA    |
| 主要工程瓶颈   | 流程入门与约束理解                  | 密度提高引发的布线拥塞           | 除法器深逻辑与宏周边通道            | 大容量存储与 ABC 顺序优化              |
| 32 核单次耗时 | 约 10 秒                     | 约 3.6 分钟（`base`）      | 约 4.6 分钟（`base`）        | 约 2 分钟（综合 + STA）             |

全书四个实战设计的规模、流程覆盖与工程特征对比

</div>

{% hint style="danger" %}
**常见误区**

  - <strong>仅凭 `gcd` 的经验外推大设计</strong>：`gcd` 只有几百门，利用率调到 75% 可能依然毫无波澜；而在 `aes` 等高交叉度设计中，利用率提高至 83% 会使 Iter-0 初始 DRC 翻倍以上、布线时间成倍增长。

  - <strong>只看逻辑综合或 floorplan 阶段的负 slack</strong>：在 `aes` 中，floorplan 阶段 $$-0.674$$ ns 的违例在布局与 Resizer 阶段即被彻底消化；相反，在 `tinyRocket` 中，除法器 $$-0.112$$ ns 的深组合链历经 CTS 与布线仍无法消除，必须学会区分哪些违例靠物理优化可修、哪些需回退改 RTL。

  - <strong>忽略硬宏的时钟树到达时间与物理通道</strong>：硬宏时钟引脚负载较大、内部 setup 较严格，若四周未留足 halo 与标准单元缓冲区，极易在宏接口引发不可修复的时序违例或 DRC 堆积。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  `aes_cipher_top` 代表高密度纯逻辑模块：适当提高利用率可大幅缩减面积与线长（`balanced_adj` 相对 `base` 省地 47.8% 且时序收敛），但过度挤压会令初始 DRC 与布线迭代时间剧增。

2.  `tinyRocket` 代表含 SRAM 宏的处理器模块：需配合 `ADDITIONAL_LEFS/LIBS`、层次化综合、宏周围 halo 与跨宏 PDN 网格，在 62.7% 利用率下实现了 0 DRC 与跨区 SRAM 路径收敛。

3.  从 `gcd` 到 `aes`、`tinyRocket` 再到 `Vortex` 的层次化评估，构成了由浅入深的完整后端工程训练梯度。

{% endhint %}

## 练习

1.  在表 30.1 中，`aes_cipher_top` 在 `4_1_cts` 时 WNS 为 $$+0.001$$ ns，为何到了 `6_report` 变成 $$-0.019$$ ns？这两步之间发生了什么变化？

2.  结合 `aes` 案例中的三组利用率实验，解释为何 `dense_noadj`（83.3% 利用率）的详细布线总长比 `base`（35.7% 利用率）短了约 20%，但运行时间却延长了一倍以上？

3.  在 `tinyRocket` 的 SRAM 接口路径报告中，发射端触发器时钟延迟为 0.300 ns，捕获端 SRAM 的 `clk` 引脚延迟为 0.281 ns（且经过了 6 级 `delaybuf`）。若没有这串延迟缓冲器使捕获时钟提前至 0.150 ns，该路径的 slack 会变成多少？这会造成什么后果？

## 练习答案与讲解

1.  <strong>答</strong>：`4_1_cts` 阶段尚未进行真实三维布线，寄生电容/电阻来自基于估算 Steiner 树的模型；进入 `5_2_route` 完成真实金属绕线后，`6_report` 调用 OpenRCX 基于最终几何版图提取了包含邻近导线耦合电容的 `6_final.spef`，真实绕线绕行与耦合效应使关键路径额外增加了约 20 ps 延迟，导致 WNS 从 $$+0.001$$ ns 转为 $$-0.019$$ ns。

2.  <strong>答</strong>：更高利用率把所有关联单元拉近，直接缩短了曼哈顿距离与最终绕线总长（$$222\,950 \to 178\,373\,\mu\text{m}$$）；但单位面积内的引脚密度与过孔需求暴增，使相邻线网在底层金属轨道上频繁冲突，Iter-0 初始 DRC 由 7 276 个升至 20 871 个，TritonRoute 需要执行 9 轮（而非 5 轮）高计算量迷宫重布线来消除冲突，因此运行时间成倍增长。

3.  <strong>答</strong>：原报告中数据到达时间 1.340 ns，捕获时钟到达时间 $$1.200 + 0.281 = 1.481$$ ns，扣除 0.050 ns 建立时间后要求时间 1.431 ns，slack $$= +0.091$$ ns。若捕获时钟提前至 $$1.200 + 0.150 = 1.350$$ ns，则要求时间降至 $$1.350 - 0.050 = 1.300$$ ns，slack 将恶化为 $$1.300 - 1.340 = \mathbf{-0.040\,\text{ns}}$$（由通过变为违例）。这说明 CTS 插入合适树延迟对匹配 SRAM 接口时序至关重要。

## 延伸阅读

  - OpenROAD-flow-scripts `nangate45/aes` 与 `nangate45/tinyRocket` 设计配置：<https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts/tree/master/flow/designs/nangate45>

  - 本书配套可复现实验目录：`examples/03_aes_pnr/` 与 `examples/04_tinyrocket_sram_pnr/`（含完整运行脚本与指标摘要）
