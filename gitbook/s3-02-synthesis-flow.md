# 动手综合：Yosys 与 DC 流程

{% hint style="info" %}
**本课目标**

掌握典型逻辑综合脚本的八个标准执行阶段（库配置、RTL 读入、elaborate、link、约束施加、compile、报告生成与网表导出）；能够逐行解析 Synopsys Design Compiler（DC）Tcl 脚本与 Yosys 脚本，并利用 Yosys 完成参数化电路的综合与面积换算。

{% endhint %}

本章解析综合工具的控制脚本与执行流程：以商用工具 Synopsys Design Compiler（DC）与开源工具 Yosys 为例，说明如何配置工艺库、读入 RTL 与 SDC 约束、驱动编译优化并导出下游物理实现与签核所需文件。

## 综合流程的八个标准步骤与产物数据流

无论是商业综合工具（DC、Cadence Genus）还是开源工具（Yosys），综合脚本均遵循同一套由依赖关系决定的执行链路（图 16.1）：

1.  <strong>库环境配置</strong>：声明搜索路径、目标映射库（`target_library`）、链接库（`link_library`）及运算器综合库（`synthetic_library`）；

2.  <strong>RTL 语法读入</strong>（`analyze` / `read_verilog`）：逐文件解析语法并写入工作库；

3.  <strong>参数展开与推断</strong>（`elaborate` / `hierarchy`）：代入参数、展开模块层次并推断触发器/锁存器，构建通用门网表；

4.  <strong>设计链接与规则检查</strong>（`link` + `check_design`）：解析全部实例引用，检查悬空端口、多驱动冲突与组合环路；

5.  <strong>施加约束</strong>（SDC）：定义时钟周期、IO 延迟、输入驱动单元、输出负载电容与设计规则上限；

6.  <strong>编译优化与映射</strong>（`compile_ultra` / `synth + abc`）：执行时序驱动的布尔优化、数据通路选型与库单元覆盖；

7.  <strong>QoR 与违例报告</strong>：输出面积、时序、功耗及约束违例摘要；

8.  <strong>交付产物导出</strong>：写出合法化命名的门级 Verilog 网表、约束文件（SDC）、工具数据库（DDC）与形式验证记录（SVF）。

![](assets/s3-02-synthesis-flow-1.svg)

*图 16.1　综合脚本执行链路与核心输入/输出产物数据流（DC 与 Yosys 对应阶段）*

{% hint style="warning" %}
**关键点**

无论采用 DC、Cadence Genus 还是 Yosys，综合流程都严格遵循库配置 $$\to$$ 翻译与链接 $$\to$$ 约束施加 $$\to$$ 编译映射 $$\to$$ 报告与网表导出的依赖顺序。命令语法随工具而异，但各阶段的数据输入输出与检查门限不变。

{% endhint %}

## 逐步拆解综合脚本

### 第 1 步：设置库

DC 通过四个核心应用变量管理输入库：

| 变量                  | 作用                                                                             |
| :------------------ | :----------------------------------------------------------------------------- |
| `search_path`       | 文件搜索目录列表（作用等同于环境变量 PATH），后续命令引用库与 RTL 文件时可省略完整路径。                              |
| `target_library`    | <strong>映射时可以用的单元库</strong>，compile 只会从这里挑单元。                                  |
| `link_library`      | <strong>解析引用时去查的库</strong>。第一项通常写 `*`，表示优先在内存已加载设计中查找，随后依次检索标准单元库与 SRAM 等宏单元库。 |
| `synthetic_library` | DesignWare 运算单元库（如 `dw_foundation.sldb`），`compile_ultra` 据此为加、乘等算术块选择微架构。      |

![](assets/s3-02-synthesis-flow-2.svg)

{% hint style="danger" %}
**常见误区**

若将 SRAM 宏单元的 `.db` 仅放入 `target_library` 而遗漏在 `link_library` 中，`link` 阶段将无法解析 SRAM 实例并报 `unresolved reference`。规则：<strong>所有被 RTL 例化的模块与宏单元均须位于 `link_library`；仅允许综合工具在映射时自由选用的标准单元库才放入 `target_library`</strong>。SRAM、IO 等硬核仅放 `link_library`，并通常附加 `dont_use`/`dont_touch` 属性。

{% endhint %}

### 第 2、3 步：读 RTL——analyze 和 elaborate

DC 读 RTL 一般分两步：

  - `analyze -format sverilog {a.v b.v ...}`：逐个文件检查语法，把分析结果存进工作库（`define_design_lib WORK -path ./WORK` 指定的目录）。这一步不管层次关系。

  - `elaborate top`：从顶层开始，把参数代进去、把层次展开、推断寄存器和锁存器，生成 GTECH 通用网表。参数不同的同一个模块，会生成不同名字的设计，例如 `my_lzc_LOG_W6`。

也可以用一步到位的 `read_verilog`，但它对参数化模块支持不如 analyze + elaborate 灵活，所以脚本里常见的是后者。

### 第 4 步：link 和 check\_design

`link` 将设计中的每一个子模块例化绑定至具体模块定义或单元库原语。若存在未读入模块、名称拼写错误或缺失 SRAM 库，均在此步报错。

`check_design` 对已链接的通用网表执行静态连通性与结构检查，检测悬空输入、未连接输出、多驱动网络、组合环路及端口位宽不一致等缺陷。在耗时较长的 `compile` 之前运行 `check_design` 并保存报告，可避免将结构性 RTL 错误带入编译阶段。

![](assets/s3-02-synthesis-flow-3.svg)

### 第 5 步：读约束

约束就是《SDC 时序约束》一章学的那些：

``` SDC
create_clock -name clk -period 1.25 [get_ports clk_i]
set_input_delay  0.2 -clock clk [remove_from_collection [all_inputs] [get_ports clk_i]]
set_output_delay 0.2 -clock clk [all_outputs]
set_clock_uncertainty 0.1 [get_clocks clk]
set_driving_cell -lib_cell BUF_X2 [remove_from_collection [all_inputs] [get_ports clk_i]]
set_load 0.005 [all_outputs]
```

这里 `BUF_X2` 和 0.005 只是示意，真实的单元名和数值要按所用的库和上下级模块来定。前三条设定核心时序预算，后三条描述<strong>设计边界物理环境</strong>：时钟不确定度、输入驱动单元与输出负载电容。

![](assets/s3-02-synthesis-flow-4.svg)

{% hint style="danger" %}
**常见误区**

若仅配置 `create_clock` 而缺失 `set_driving_cell` 与 `set_load`，工具将假设输入端口由无限驱动能力的理想源驱动、输出端口零负载悬空，导致端口附近路径延迟被严重低估并在后端阶段才暴露违例。边界环境约束应在综合阶段完整施加。

{% endhint %}

### 第 6 步：compile

DC 有两个主要的综合命令：

  - `compile`：基本综合，可以用 `-map_effort` 调节努力程度；

  - `compile_ultra`：DC Ultra 授权下的高级综合，默认带有自动打平小层次、DesignWare 数据通路优化、更激进的时序优化等。常用选项有 `-no_autoungroup`（保留层次）、`-gate_clock`（自动插时钟门控）、`-retime`（局部 retiming）、`-incremental`（在已有结果上增量优化）、`-spg`（topographical 模式下生成物理指导）。

compile 是整个脚本里<strong>最花时间</strong>的一步。小模块几分钟，几十万到上百万门的设计可能几小时甚至更久。DC 支持多核：`set_host_options -max_cores 8` 让它最多用 8 个核心（受授权限制）。

### 第 7 步：出报告

常用报告（下一章《读懂综合报告与案例分析》会逐个教你读）：

| 命令                                 | 看什么                                              |
| :--------------------------------- | :----------------------------------------------- |
| `report_qor`                       | 一页纸总览：各时钟组的 WNS/TNS、逻辑级数、单元数、面积、编译时间             |
| `report_timing`                    | 最差的若干条路径的逐级延迟（和 STA 报告格式一致）                      |
| `report_area`                      | 组合/时序/缓冲器面积，加 `-hierarchy` 可以按模块拆分               |
| `report_power`                     | 动态功耗和漏电功耗的估计                                     |
| `report_constraint -all_violators` | 所有违反约束的地方（时序、max\_transition、max\_capacitance 等） |
| `check_timing`                     | 约束本身有没有漏洞：未约束的端点、没有时钟的寄存器等                       |

### 第 8 步：写结果

![](assets/s3-02-synthesis-flow-5.svg)

写网表之前通常先执行 `change_names -rules verilog -hierarchy`，把网表里不合 Verilog 规则的名字（比如带特殊字符的）改掉，否则下游工具可能读不进去。SVF 文件要在脚本<strong>一开始</strong>用 `set_svf` 打开，它记录了 DC 做过的各种变换（比如上一章所述的寄存器合并、`Sequential output inversion`），供形式验证工具 Formality 使用。

## 一份逐行注释的 DC 脚本

下面是一份教学用的 DC 脚本。命令和选项按 Synopsys 公开资料与大学课程里常见的写法整理；库名、路径、单元名都是示意，实际使用时换成你的。

``` Tcl
# ================= 0. 准备 =================
set TOP     my_top                        ;# 顶层模块名
set_host_options -max_cores 8             ;# 最多用 8 个 CPU 核心
file mkdir out rpt
set_svf out/$TOP.svf                      ;# 记录优化过程，给形式验证用

# ================= 1. 设置库 =================
set_app_var search_path   [list . ./rtl /path/to/stdcell/db]
set_app_var target_library   stdcell_tt_0p9v_25c.db
set_app_var link_library     [list * stdcell_tt_0p9v_25c.db sram_tt.db]
set_app_var synthetic_library dw_foundation.sldb
set_app_var link_library     [concat $link_library $synthetic_library]

# ================= 2. 读 RTL =================
define_design_lib WORK -path ./WORK       ;# 工作库目录
analyze -format sverilog [glob ./rtl/*.v] ;# 语法分析，存入 WORK

# ================= 3. elaborate =================
elaborate $TOP                            ;# 展开参数与层次，推断寄存器
current_design $TOP                       ;# 之后的命令都对顶层生效

# ================= 4. link + 设计检查 =================
link                                      ;# 解析所有引用
check_design > rpt/check_design.rpt       ;# 悬空端口、多驱动等

# ================= 5. 约束 =================
source ./constraints.sdc                  ;# 也可用 read_sdc
set_max_transition 0.15 [current_design]  ;# 设计规则（示意数值）
check_timing > rpt/check_timing.rpt       ;# 约束有没有漏洞

# ================= 6. 综合 =================
compile_ultra -gate_clock                 ;# 高级综合 + 自动时钟门控
# compile_ultra -no_autoungroup           ;# 想保留全部层次时用这个

# ================= 7. 报告 =================
report_qor                     > rpt/qor.rpt
report_timing -delay_type max -max_paths 20 > rpt/timing.rpt
report_area -hierarchy         > rpt/area.rpt
report_power                   > rpt/power.rpt
report_constraint -all_violators > rpt/violators.rpt

# ================= 8. 写结果 =================
change_names -rules verilog -hierarchy    ;# 名字合法化
write -format verilog -hierarchy -output out/$TOP.v
write -format ddc     -hierarchy -output out/$TOP.ddc
write_sdc out/$TOP.sdc
set_svf -off
quit
```

运行方式一般是：

``` bash
dc_shell -f syn.tcl | tee syn.log           # 普通（线负载模型）模式
dc_shell -topographical_mode -f syn.tcl     # topographical 模式，需要额外的物理库与布局信息
```

{% hint style="success" %}
**动手试试**

对照上面的脚本，回答：如果只希望提前排查 RTL 中的严重结构性问题，不想等待耗时较长的 compile，可以只跑到哪一步？  
答案：运行至第 4 步（`link` + `check_design`）即可，结合 `elaborate` 打印的 Inferred memory devices 表，即可定位意外锁存器、多驱动、悬空端口与超大寄存器阵列等绝大多数结构缺陷，耗时通常仅数分钟。

{% endhint %}

### 对照真实案例：开源 GPU Vortex 的通用 DC 脚本思路

开源 GPU 项目 Vortex 的 `hw/syn/synopsys/project.tcl`（Apache 2.0 许可）提供了一套不绑定特定商业 PDK 的通用 Synopsys DC 综合框架：全部路径与约束均通过环境变量注入，便于在不同工艺库间复用。其核心参数与流程组织如下：

``` Tcl
# 通过环境变量注入设计、库与约束（不包含任何特定商业 PDK 路径）
# TOP, SRC_FILE, LIB_TGT / LIB_ROOT, SDC_FILE, BB_MODULES, CLOCK_FREQ
# 自动扫描 SystemVerilog package 文件（sv_file_has_package）确保先编译
# 对 BB_MODULES（如 VX_dp_ram_asic / VX_sp_ram_asic）设置 dont_touch
# 随后执行 link -> 约束读取 -> check_design -> compile_ultra -> 报告与写出网表
```

对照前面的标准八步流程，工程级可复用 DC 脚本通常包含三类关键设计：

  - <strong>库与设计解耦</strong>：脚本内不写死任何 `.db` 路径，而是通过 `LIB_TGT` / `LIB_ROOT` / `MEM_LIBS` 动态发现标准单元库与 SRAM 宏库；

  - <strong>SystemVerilog 编译顺序管理</strong>：先识别并分析定义 `package` 的源文件，避免模块引用未声明包；

  - <strong>宏单元隔离与检查完备</strong>：对黑盒 SRAM 设 `dont_touch`，并在综合前运行 `check_design`、补充完整时钟不确定度与驱动/负载约束；若缺少这些保护或盲目对大规模扁平设计跑无约束选项的 `compile_ultra`，极易导致运行时暴涨乃至超时。

## Yosys：开源的综合工具

### Yosys 是什么

Yosys（Yosys Open SYnthesis Suite）是最流行的开源 RTL 综合框架。它自己负责读 Verilog、elaborate、做粗粒度优化和寄存器映射，组合逻辑的优化和映射交给另一个开源工具 <strong>ABC</strong>（加州大学伯克利分校开发的逻辑综合与验证工具，Yosys 内置调用它）。OpenROAD-flow-scripts、OpenLane 等开源后端流程的综合都用 Yosys。

### synth 命令里有什么

Yosys 的 `synth` 是一条封装好的通用综合元命令。根据 Yosys 源码 `techlibs/common/synth.cc` 里的帮助信息，它按标签分几段执行：

![](assets/s3-02-synthesis-flow-6.svg)

注意：`synth` 结束时，网表里还是 Yosys <strong>自己的通用门</strong>，没有用到任何工艺库！要映射到真实的标准单元，还需要后面两步：

  - `dfflibmap -liberty <lib>`：把通用触发器（`$_DFF_P_` 等）映射成库里的触发器单元；

  - `abc -liberty <lib>`：把组合逻辑交给 ABC，按库里的单元重新优化和映射。可以加 `-D <ps>` 给一个延迟目标（单位皮秒），让 ABC 按时序来优化（Yosys 文档说明，给了 `-D` 时默认脚本中还会加入 retiming 步骤）。

![](assets/s3-02-synthesis-flow-7.svg)

### 一份逐行注释的 Yosys 脚本

下面的脚本以 Yosys 官方仓库里的示例 `examples/cmos/counter.ys` 为基础，加了注释和几行常用命令：

``` bash
# ---- 读设计 ----
read_verilog counter.v                 # 读 RTL
read_verilog -lib cmos_cells.v         # 读单元的行为模型，只当“黑盒”声明用
# ---- 通用综合 ----
synth -top counter                     # begin/coarse/fine/check 全套
# ---- 映射到单元库 ----
dfflibmap -liberty cmos_cells.lib      # 触发器 -> 库里的 DFF
abc -liberty cmos_cells.lib            # 组合逻辑 -> 库里的门（可加 -D 1250）
opt_clean                              # 清掉悬空的线和单元
# ---- 报告与输出 ----
stat -liberty cmos_cells.lib           # 按库算面积、统计单元个数
write_verilog -noattr synth.v          # 写门级网表（去掉属性，干净一些）
```

和 DC 对照：

| 步骤        | DC                      | Yosys                                   |
| :-------- | :---------------------- | :-------------------------------------- |
| 设置库       | `target_library` 等变量    | 在映射命令里直接给 `-liberty`                    |
| 读 RTL     | `analyze`               | `read_verilog`（`-sv` 读部分 SystemVerilog） |
| elaborate | `elaborate`             | `hierarchy -top`、`proc`（`synth` 里已含）    |
| 检查        | `check_design`          | `check`、`hierarchy -check`              |
| 约束        | SDC                     | 没有完整 SDC；`abc -D`、`abc -constr` 给简单目标   |
| 综合        | `compile_ultra`         | `synth` + `dfflibmap` + `abc`           |
| 报告        | `report_`               | `stat`；时序要另用 OpenSTA 等工具                |
| 输出        | `write -format verilog` | `write_verilog`                         |

{% hint style="warning" %}
**关键点**

Yosys 本身<strong>不是</strong>时序驱动的完整综合工具：它没有完整的 SDC 支持，也不会自己出时序报告。开源流程采用 Yosys 负责综合加上 OpenSTA（或 iEDA 的 iSTA）负责静态时序分析的协同架构。下面两个案例都是这种组合。

{% endhint %}

### 对照真实案例：Vortex 项目的 Yosys + read\_slang 脚本

开源 GPU 项目 Vortex 的 `hw/syn/yosys/run_synth.sh`（Apache 2.0 许可）展示了一套面向现代 SystemVerilog 的工程级 Yosys 综合脚本（核心命令节选）：

``` bash
read_liberty -lib $LIB_TGT
read_slang --top $TOP --ignore-assertions -I ... -D SYNTHESIS -D ASIC \
  --blackboxed-module VX_dp_ram_asic --blackboxed-module VX_sp_ram_asic ...
setparam -unset WSELW t:VX_dp_ram_asic
read_verilog -sv -lib VX_dp_ram_asic.v
hierarchy -check -top $TOP
techmap -map icg/nangate45.v          # VX_clockgate_asic -> CLKGATETST_X1
proc; opt; fsm; opt; memory; opt; memory_map; opt; alumacc; wreduce; opt; share; opt
techmap; opt
dfflibmap -liberty $LIB_TGT
abc -markgroups -D $ABC_PERIOD -liberty $LIB_TGT -script abc_map.script
opt_clean -purge
tee -o stat_lib.rpt stat -liberty $LIB_TGT
```

几点非常值得借鉴的工程细节：

  - 直接使用 Yosys 内置的 `read_slang` 前端解析 SystemVerilog（interface、package、struct 等），无需外部 `sv2v` 转译；

  - 对 SRAM 黑盒（`VX_dp_ram_asic` / `VX_sp_ram_asic`）追加 `read_verilog -sv -lib` 重声明，防止 `read_slang` 把多个不同参数实例的端口位宽折叠到第一个实例的宽度；

  - 时钟门控 `VX_clockgate_asic` 先保留黑盒，再经 `techmap` 精确映射为库内 ICG 单元（如 Nangate45 的 `CLKGATETST_X1`）；

  - `abc` 显式传入<strong>限界映射脚本</strong>（只跑 `strash; &get -n; &nf {D}; &put; buffer; upsize; dnsize; stime -p`），主动避开默认脚本中没有运行时间上界的 `scorr`/`&dch`/`retime`——下一章将专门剖析这一决定背后的真实耗时事故。

{% hint style="info" %}
**案例：lowRISC Ibex 处理器的开源综合流程**

Ibex 是 lowRISC 维护的开源 32 位 RISC-V 小核，也是 OpenTitan 安全芯片使用的处理器核。它的仓库里有一个 `syn/` 目录，提供一套实验性的开源综合流程：先用 <strong>sv2v</strong> 把 SystemVerilog 转成 Yosys 能读的 Verilog，再用 <strong>Yosys</strong> 综合到开源的 <strong>Nangate45</strong> 单元库，最后用 <strong>OpenSTA</strong> 做时序分析。运行 `syn_yosys.sh` 后，输出目录里有：映射前的通用门网表、映射后的门级网表、给 OpenSTA 用的网表、面积和单元统计报告，以及按 reg2reg、in2reg、reg2out、in2out 分组的时序报告。

它的 README 特别声明：这套流程是实验性的，<strong>不能产生可流片质量的网表</strong>，给出的面积和时序数字也不代表流片级流程能达到的水平。这提醒我们：开源流程非常适合<strong>学习和快速评估</strong>（比如比较两种 RTL 写法哪个面积小），但和商用签核流程的结果之间要留有余地。

来源：GitHub 仓库 lowRISC/ibex 的 `syn/README.md`。

{% endhint %}

{% hint style="info" %}
**案例：一生一芯（ysyx）的 yosys-sta 评估流程**

一生一芯（ysyx）是由中国科学院计算技术研究所包云岗团队提出、2019 年在中国科学院大学启动的教学计划，目标是让学生从零设计处理器并流片，其代码托管在 GitHub 的 OSCPU 组织下。该组织维护了一个 <strong>yosys-sta</strong> 项目，用来评估前端 RTL 设计的 PPA（性能、功耗、面积）：用 <strong>Yosys</strong> 综合，用 iEDA 工具集中的 <strong>iSTA</strong> 做静态时序分析、<strong>iPA</strong> 做功耗分析，工艺使用开源的 <strong>icsprout55</strong> PDK。

它的用法就是一条 make 命令，把设计名、SDC、时钟频率、时钟端口和 RTL 文件交进去：

``` bash
make -C /path/to/yosys-sta sta DESIGN=mydesign SDC_FILE=/path/to/my.sdc \
     CLK_FREQ_MHZ=100 CLK_PORT_NAME=clk O=/path/to/pwd \
     RTL_FILES="/path/to/mydesign.v"
```

输出包括网表、综合面积与检查报告、带 WNS/TNS 的时序报告、功耗报告，以及 transition/capacitance/fanout 违例等。和 Ibex 的流程一样，它将逻辑综合与静态时序分析解耦交由不同工具完成——这是开源流程的典型分工。

来源：GitHub 仓库 OSCPU/yosys-sta 的 README（文中命令照录）。

{% endhint %}

## 动手：用 Yosys 综合一个计数器

{% hint style="success" %}
**动手试试**

<strong>第 1 步：安装 Yosys</strong>（任选一种）

  - Ubuntu/Debian 的软件源里有 yosys 包，安装最省事，但版本可能比较旧：
    
    ``` bash
    sudo apt install yosys
    yosys -V          # 看版本
    ```

  - 用 YosysHQ 发布的 <strong>OSS CAD Suite</strong>（预编译好的开源 EDA 工具合集，含 Yosys、nextpnr、Verilator、GTKWave 等），不需要 root 权限，版本新：到 GitHub 上 `YosysHQ/oss-cad-suite-build` 的 Releases 页面下载对应系统的压缩包，解压后：
    
    ``` bash
    tar xzf oss-cad-suite-linux-x64-*.tgz        # 文件名以下载的为准
    source oss-cad-suite/environment             # 或 export PATH=".../oss-cad-suite/bin:$PATH"
    yosys -V
    ```

<strong>第 2 步：准备文件</strong>。从 Yosys 官方仓库的 `examples/cmos/` 目录取三个文件：

``` bash
mkdir syn_demo && cd syn_demo
B=https://raw.githubusercontent.com/YosysHQ/yosys/main/examples/cmos
wget $B/counter.v $B/cmos_cells.lib $B/cmos_cells.v
```

`counter.v` 是一个 3 位带同步复位和使能的计数器；`cmos_cells.lib` 是一个只有 BUF、NOT、NAND、NOR、DFF、DFFSR 几个单元的教学用 liberty 库（面积分别写成 6、3、4、4、18、18，单位无实际意义）。

<strong>第 3 步：写脚本并运行</strong>。把上一节的脚本存成 `counter.ys`，然后：

``` bash
yosys -l synth.log counter.ys      # -l 把完整日志存到文件
```

<strong>第 4 步：看结果</strong>。在 `synth.log` 末尾找到 `stat` 的输出。下面是<strong>示意</strong>（格式参照常见版本，具体数字和排版以你实际跑出的为准；较新的 Yosys 版本 stat 的排版有调整）：

    === counter ===
    
       Number of wires:                 12
       Number of wire bits:             16
       Number of cells:                 13
         DFF                             3
         NAND                            4
         NOR                             3
         NOT                             3
    
       Chip area for module '\counter': 91.000000

再打开 `synth.v`，你会看到形如 `NAND _05_ (.A(...), .B(...), .Y(...));` 的一行行单元例化——这就是门级网表。

<strong>第 5 步：做几个实验</strong>

1.  把 `counter.v` 里的位宽从 3 位改成 16 位，重新综合，DFF 数量和面积怎么变？

2.  去掉 `dfflibmap` 那一行，看 stat 里还剩什么？（提示：触发器没被映射，还是 Yosys 的通用单元。）

3.  在 `synth` 前后各加一条 `stat`（不带 `-liberty`），比较通用门与库单元统计结果的差异。

{% endhint %}

如果用的是 Yosys 自带的示例库，综合结果的结构大致如下（<strong>示意图</strong>：3 个 DFF 加一片由库里的门组成的组合逻辑；具体用了哪些门、各几个，以工具输出为准）：

![](assets/s3-02-synthesis-flow-8.svg)

## 带数字的算例：从单元统计算面积和等效门数

综合完成后，首要指标是电路规模。下面使用上述计数器的<strong>示意</strong>统计结果进行手算推导。

##### 第一步：按单元面积求和

示例库里 DFF 面积 18、NAND 4、NOR 4、NOT 3。示意统计里有 3 个 DFF、4 个 NAND、3 个 NOR、3 个 NOT： 

$$
3\times 18 + 4\times 4 + 3\times 4 + 3\times 3 = 54 + 16 + 12 + 9 = 91
$$

 这正是 `stat -liberty` 报告的 Chip area。可以看到，3 个触发器占了 $$54/91\approx 59\%$$——小设计里触发器往往是面积大头。

##### 第二步：换算成等效门数（GE）

不同库的面积单位、单元大小都不一样，直接比较面积不方便。业界常用<strong>等效门数</strong>（gate equivalent，GE）：用设计面积除以库里最小的二输入 NAND 门的面积。 

$$
\text{GE} = \frac{\text{设计面积}}{\text{NAND2 面积}} = \frac{91}{4} \approx 23\ \text{GE}
$$

 工程文献中的 1.1 MGE 即代表等效于 110 万个最小二输入与非门。切换工艺节点时同步更新分母处的 NAND2 面积，GE 数值仍保持跨工艺可比性，因而常用于架构规模横向对比。

##### 第三步：位宽变大，面积怎么变

如果把计数器改成 16 位：触发器变成 16 个，面积 $$16\times18=288$$；加 1 逻辑大约随位数线性增长，按 3 位时每位约 $$(16+12+9)/3\approx 12.3$$ 估算，16 位约 197。合计约 485，约 121 GE（<strong>估算</strong>，实际以工具输出为准；位数多了，工具可能会换成更快但更大的进位结构）。

##### 第四步：用同样的思路读 DC 结果

DC 的 `report_area` 同样对所有叶单元面积求和并采用工艺库定义单位。读取总面积后，常计算两项归一化比值：除以 NAND2 面积得到 GE，除以触发器数量得到平均每比特寄存器所带组合逻辑面积。若一个 50 万 GE 的模块包含 8 万个触发器，则面积开销大概率主导于寄存器阵列而非组合运算逻辑——这正是大规模存储误用触发器推断时的典型信号。

![](assets/s3-02-synthesis-flow-9.svg)

## 好的运行习惯

综合脚本一跑就是几十分钟到几小时，出了问题再回头找线索会很痛苦。下面几个小习惯成本很低，回报很高：

1.  <strong>每一步打时间戳</strong>。在 Tcl 里写一行 `puts "[clock format [clock seconds]] start compile"`，放在每个大步骤前后；在 Shell 里用辅助函数记录阶段耗时（如 Vortex `run_synth.sh` 的 `stamp` 函数）。

2.  <strong>报告写到文件</strong>。DC 里可以用重定向 `report_qor > rpt/qor.rpt`，也可以用 `redirect -file rpt/qor.rpt {report_qor}`；Yosys 用 `tee -o <file> <cmd>`（如 `tee -o stat_lib.rpt stat -liberty ...`）。

3.  <strong>保存完整日志</strong>。DC 用 `dc_shell -f syn.tcl | tee syn.log`；Yosys 用 `yosys -l synth.log`。日志里的 Warning 和 Information 往往比报告更早暴露问题。

4.  <strong>先小后大</strong>。先拿一个小模块把脚本跑通，再上整个设计；先跑到 link 看警告，再决定要不要跑 compile。

5.  <strong>中间结果落盘</strong>。compile 之后立刻写 `.ddc`，再出报告。哪怕后面某一步出错，也不用从头再来。

## 常见问题

{% hint style="danger" %}
**常见误区**

<strong>问题 1：elaborate 之后模块消失</strong>。DC 默认仅对顶层可达层次执行 elaborate；若目标模块未在顶层例化或 `TOP` 变量指定错误，该模块将被裁剪。Yosys 中 `hierarchy -top` 同样会移除未被引用的孤立模块。

{% endhint %}

{% hint style="danger" %}
**常见误区**

<strong>问题 2：Yosys 读不了 SystemVerilog</strong>。Yosys 自带的前端只支持 Verilog-2005 和一部分 SystemVerilog（`read_verilog -sv`）。遇到 interface、package 等高级语法时，常见办法是先用 <strong>sv2v</strong> 转换（Ibex 的流程就是这样），或者使用带完整 SystemVerilog 前端的插件（例如 yosys-slang）。

{% endhint %}

{% hint style="danger" %}
**常见误区**

<strong>问题 3：DC 脚本里写了 compile，结果全是 GTECH 单元</strong>。说明 `target_library` 没设对（例如路径不在 `search_path` 里，或者变量名拼错），DC 找不到可用的单元。看 `report_reference` 或 `report_area` 的单元名就能发现。

{% endhint %}

{% hint style="danger" %}
**常见误区**

<strong>问题 4：综合运行时间过长未结束</strong>。优先通过日志定位工具当前所处的优化阶段，检查推断的寄存器总量、未黑盒化的存储阵列，以及 ABC 是否执行了无时间上界的顺序优化遍，而非盲目增加 CPU 核心数——下一章以开源 GPU Vortex 为例演示该诊断流程。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  综合脚本八步：设置库 → 读 RTL → elaborate → link/check\_design → 读约束 → compile → 报告 → 写网表、DDC、SDC。

2.  DC 的库变量：`target_library`（映射用）、`link_library`（解析引用用，第一项是 `*`）、`synthetic_library`（DesignWare）。

3.  约束不只有时钟：driving cell、load、uncertainty、设计规则都影响综合结果。

4.  `compile_ultra` 常用选项：`-no_autoungroup`、`-gate_clock`、`-retime`、`-incremental`、`-spg`。

5.  Yosys：`synth` 只得到通用门；`dfflibmap -liberty` 映射触发器，`abc -liberty` 映射组合逻辑，`stat -liberty` 统计面积。

6.  开源流程通常是 Yosys 综合配合 OpenSTA 或 iSTA 进行静态时序分析。

7.  大规模开源 GPU（如 Vortex）的 Yosys 流程：需配合 `read_slang`、SRAM 黑盒隔离与限界 ABC 映射脚本，才能兼顾正确性与可控运行时间。

{% endhint %}

## 练习

1.  一个设计例化了一块 SRAM 宏单元 `sram_1024x64`。下面的设置有什么问题？会在哪一步报错？
    
    ``` Tcl
    set_app_var target_library [list std.db sram_1024x64.db]
    set_app_var link_library   [list * std.db]
    ```

2.  解释 analyze 和 elaborate 的区别。为什么同一个参数化模块（例如 `VX_pending_size`）在综合网表中会针对不同参数值生成多个独立实例名？

3.  在 Yosys 里只执行 `read_verilog counter.v; synth -top counter; stat`，stat 里会出现 `DFF`、`NAND` 这些库单元吗？为什么？

4.  假设一份子模块的 DC 综合脚本只约束了时钟和输入输出延迟。请列出你会补上的至少三条约束或检查命令，并说明各自的作用。

5.  写网表之前为什么要 `change_names -rules verilog -hierarchy`？`set_svf` 为什么要放在脚本开头而不是结尾？

## 练习答案与讲解

### 第 1 题：SRAM 放错了库

问题有两个：

1.  SRAM 的 `.db` 没有放进 `link_library`。在 `link` 阶段 DC 解析实例 `sram_1024x64` 时仅检索 `link_library`，因而会在此阶段报 `unresolved reference`，将 SRAM 视为黑盒。

2.  SRAM 误放入 `target_library`。`target_library` 是工艺映射阶段的候选标准单元库，宏单元不应作为映射目标供工具选取。虽然多数情况下工具不会选用，但该配置不规范，部分流程会产生异常。

正确写法：`target_library` 只放 `std.db`；`link_library` 写成

``` Tcl
set_app_var link_library [list * std.db sram_1024x64.db]
```

### 第 2 题：analyze 与 elaborate

analyze 只看单个文件：检查语法，把每个模块的抽象语法模板存进 WORK 库，此时参数还没有确定的值。elaborate 从顶层出发，按实际例化时传入的参数将模板实例化，展开层次、推断寄存器，生成 GTECH 网表。

同一个模块用不同参数例化时，生成的电路结构不同，工具会为每种参数组合生成独立的特化设计名（如 DC 中的 `<模块名>_<参数名><值>` 或 Yosys `read_slang` 中的 `<模块名>$<实例路径>`），以便分别优化与报告。

### 第 3 题：synth 之后有没有库单元

不会。`synth` 里没有任何 liberty 文件，它只把设计映射到 Yosys 内部的通用单元（`$_DFF_P_`、`$_AND_`、`$_XOR_` 等），`synth` 内部调用的 `abc` 也只是映射到通用门。只有执行了 `dfflibmap -liberty` 和 `abc -liberty` 之后，网表里才会出现库单元名。此时用 `stat -liberty` 才能算出以库面积为单位的总面积。

### 第 4 题：为最小综合脚本补齐约束与检查

可以补的有（数值要按项目实际情况定）：

1.  `set_clock_uncertainty`：给时钟留出抖动和将来时钟树偏斜的余量，否则综合结果在布局布线后容易变差；

2.  `set_driving_cell` / `set_load`：描述输入被什么驱动、输出带多重的负载，让端口附近的路径时序更真实；

3.  `set_max_transition` / `set_max_fanout`：设计规则，防止出现扇出极大、翻转极慢的线；

4.  `check_design` 和 `check_timing`：compile 之前先核查设计连通性与约束完整性，统计各类 lint 告警（未驱动端口、多驱动线网、未约束端点）；

5.  如果确有不需要按单周期检查的路径（比如异步复位或准静态配置寄存器），用 `set_false_path` 或 `set_multicycle_path` 说明，避免工具在不重要的路径上浪费算力。

### 第 5 题：change\_names 与 SVF

DC 内部网表节点名可能包含 Verilog 语法不允许的字符（如生成块下标方括号、与保留字冲突的标识符），直接导出会导致下游布局布线或仿真工具解析失败或命名语义歧义。`change_names -rules verilog -hierarchy` 按 Verilog 标识符规范统一合法化全层次命名。

SVF 记录的是 DC 在综合<strong>过程中</strong>做的变换（寄存器合并、反相、常量删除、打平改名等），只有在这些变换发生<strong>之前</strong>打开记录才能记全。放到结尾就什么都没记下，形式验证时很多寄存器会对不上。

## 延伸阅读

  - Yosys 官方文档：`https://yosyshq.readthedocs.io/projects/yosys/en/latest/`

  - Yosys 示例 `examples/cmos`（counter.v、counter.ys、cmos\_cells.lib）：`https://github.com/YosysHQ/yosys/tree/main/examples/cmos`

  - OSS CAD Suite 安装说明：`https://github.com/YosysHQ/oss-cad-suite-build`

  - lowRISC Ibex 综合流程说明：`https://github.com/lowRISC/ibex/blob/master/syn/README.md`

  - OSCPU/yosys-sta：`https://github.com/OSCPU/yosys-sta`

  - Synopsys Design Compiler 产品页：`https://www.synopsys.com/implementation-and-signoff/rtl-synthesis-test/design-compiler.html`

  - Design Compiler User Guide（Synopsys 随工具提供的用户手册，有授权的读者可在 SolvNetPlus 获取）
