# Summary

* [前言与学习路线](README.md)

## 前置基础

* [从开关到逻辑门](s0-01-gates.md)
* [延迟从哪来，时序违例怎么修](s0-02-delay.md)
* [触发器、时钟与时序逻辑](s0-03-flipflop.md)
* [常用数字电路功能模块](s0-04-building-blocks.md)
* [Verilog 入门：读懂 RTL](s0-05-verilog.md)
* [Linux 与 Tcl：后端工程师的日常工具](s0-06-linux-tcl.md)

## 全景认识

* [芯片是怎么造出来的](s1-01-how-chips-made.md)
* [后端流程全景](s1-02-flow-overview.md)
* [PDK、标准单元库与后端文件](s1-03-pdk-files.md)

## 静态时序分析 STA

* [STA 基础：时序路径与 setup/hold](s2-01-sta-basics.md)
* [时钟：latency、skew、jitter、uncertainty](s2-02-clocks.md)
* [读懂时序报告](s2-03-timing-report.md)
* [SDC 时序约束](s2-04-sdc.md)
* [工艺角、片上偏差与时序修复](s2-05-corners-ocv-fix.md)

## 逻辑综合

* [逻辑综合原理](s3-01-synthesis-principles.md)
* [动手综合：DC、Genus 与 Yosys 流程](s3-02-synthesis-flow.md)
* [读懂综合报告与案例分析](s3-03-synthesis-reports.md)

## 布局规划与电源

* [布局规划 Floorplan](s4-01-floorplan.md)
* [电源网络与 IR drop](s4-02-power-grid.md)

## 布局与时钟树

* [标准单元布局 Placement](s5-01-placement.md)
* [时钟树综合 CTS](s5-02-cts.md)

## 布线

* [布线 Routing 与设计规则](s6-01-routing.md)
* [寄生参数与信号完整性](s6-02-si.md)

## 签核

* [签核时序与 ECO](s7-01-signoff-sta-eco.md)
* [物理验证：DRC、LVS 与形式验证](s7-02-physical-verification.md)
* [功耗、IR/EM 与可靠性签核](s7-03-power-reliability.md)

## 综合实战

* [搭建开源后端环境 OpenROAD](s8-01-openroad-setup.md)
* [第一次跑通 RTL 到 GDS](s8-02-first-flow.md)
* [案例：开源 GPU Vortex 的后端流程与分层实战](s8-03-vortex-case.md)
* [实战进阶：中等规模 RTL 到 GDS 全流程（AES 与带 SRAM 宏的 Rocket 核）](s8-04-medium-pnr-cases.md)

## 附录

* [术语表](appendix-glossary.md)
