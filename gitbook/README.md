# 芯片后端设计入门讲义

<img src="assets/currygpu-logo.svg" width="240">

从零基础到跑通完整数字芯片后端流程（RTL → GDSII）的开源中文讲义。PDF 版见 [Releases](https://github.com/curryGPU/chip-backend-doc/releases/latest)。

## 学习路线

从零基础到能跑通一个完整的后端流程（RTL $$\to$$ GDSII）。按每周 8–10 小时估算，约 4 个月。

| 阶段                       | 内容                                              | 时长    |
| :----------------------- | :---------------------------------------------- | :---- |
| 0\. 前置基础                 | 数字电路、Verilog、Linux、Tcl                          | 1–2 周 |
| 1\. 全景认识                 | 流程、PDK、标准单元、各类文件                                | 1 周   |
| 2\. 静态时序分析 STA $$\star$$ | setup/hold、slack、SDC、corner/OCV                 | 3 周   |
| 3\. 逻辑综合                 | RTL $$\to$$ 门级网表，读报告                            | 2 周   |
| 4\. 布局规划与电源              | floorplan、macro、电源网络、IR drop                    | 2 周   |
| 5\. 布局与时钟树               | placement、拥塞、CTS                                | 2 周   |
| 6\. 布线                   | global/detail route、DRC、串扰                      | 1–2 周 |
| 7\. 签核                   | signoff STA、DRC/LVS、IR/EM、ECO                   | 2 周   |
| 8\. 综合实战                 | OpenROAD 跑通 gcd/AES/tinyRocket；Vortex 开源 GPU 实战 | 2–3 周 |

$$\star$$ STA 是后端最核心的部分，后面每个阶段做的事几乎都是为了让时序收敛。
