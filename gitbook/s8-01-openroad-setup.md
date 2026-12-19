# 搭建开源后端环境 OpenROAD

{% hint style="info" %}
**本课目标**

  - 掌握 OpenROAD、OpenROAD-flow-scripts（ORFS）、Yosys 与 KLayout 的架构分层、OpenDB 共享机制及与商业 EDA 工具的对应关系；

  - 掌握 ORFS 的三种部署方式（Docker 容器、预编译二进制包、源码构建）及其验证与排障方法；

  - 熟悉 ORFS 仓库与输出目录结构，能够逐行解析设计级 `config.mk` 与 `constraint.sdc` 中的关键物理实现变量。

{% endhint %}

商业 EDA 工具链（如 Design Compiler/Genus、Innovus/ICC2、PrimeTime、Calibre）受商业授权限制，在教学与个人实验中通常难以直接调用。开源生态中，<strong>Yosys</strong>、<strong>OpenROAD</strong> 与 <strong>KLayout</strong> 分别承担逻辑综合、物理实现（含集成的 OpenSTA 时序引擎）与版图合并验证任务，而 <strong>OpenROAD-flow-scripts（ORFS）</strong> 通过 Makefile 与标准化 Tcl 脚本将各工具及开源 PDK 编排为可重复执行的 RTL-to-GDS 自动化流程。

{% hint style="danger" %}
**常见误区**

本章的所有命令都是<strong>给读者自己执行的指南</strong>。命令格式以 2026 年 12 月 ORFS 官方文档和仓库 master 分支为准（见章末延伸阅读）。开源项目变化很快，如果你看到的官方文档和本书不一样，<strong>以官方文档为准</strong>。

{% endhint %}

## OpenROAD 和 ORFS 是什么

### 一段简短的历史

OpenROAD 项目于 2018 年 6 月在美国 DARPA 的 IDEA 计划下启动，由加州大学圣地亚哥分校（UCSD）的 Andrew Kahng 教授团队牵头。其核心工程目标为<strong>24 小时内无需人工介入（no human in the loop）</strong>地从 RTL 自动生成可制造的物理版图。

这一工程目标决定了 OpenROAD 的架构定位：面向全自动批处理实现，减少人工交互调参，使单条 `make` 命令即可贯穿逻辑综合至 GDS 生成。

### 开源后端工具链的分层架构

一个完整的开源后端环境按流程调度、工具执行与工艺数据分为三层，见图 27.1。

![](assets/s8-01-openroad-setup-1.svg)

*图 27.1　开源后端环境的分层：ORFS 调度工具，工具读取工艺平台文件*

  - <strong>Yosys</strong>：开源的逻辑综合工具。它读入 Verilog/SystemVerilog，做《逻辑综合原理》一章讲的那些事：翻译、优化、映射到标准单元，输出门级网表。ORFS 默认用 Yosys 做综合（其中的工艺映射交给内嵌的 ABC）。另外，OpenROAD 新近内置了一个实验性的综合工具 `syn`，ORFS 用变量 `SYNTH_USE_SYN=1` 切换过去，后面讲 asap7 的 gcd 配置时会碰到它。

  - <strong>OpenROAD</strong>：一个可执行程序，里面装了布局规划、布局、时钟树、布线、时序分析等几乎全部物理实现步骤。它的时序分析引擎就是开源的 <strong>OpenSTA</strong>。

  - <strong>KLayout</strong>：开源的版图查看与编辑工具。ORFS 用它把各单元的 GDS 合并成最终的 `6_final.gds`，也可以用它跑 DRC/LVS 规则，读者可以用它打开 GDS 看版图。

  - <strong>ORFS</strong>：串接上述工具链的自动化流程框架：由顶层 Makefile、分阶段 Tcl 脚本、各工艺平台配置与基准测试设计组成。

### OpenROAD 内部：一个数据库，很多模块

OpenROAD 与传统多独立可执行程序串联架构的最大差异在于：所有核心模块<strong>共享同一个内存中的数据库 OpenDB</strong>。布局模块把单元摆好，时钟树模块直接在同一个数据库上插缓冲器，不需要来回写文件、读文件。见图 27.2。

![](assets/s8-01-openroad-setup-2.svg)

*图 27.2　OpenROAD 的主要模块都读写同一个 OpenDB 数据库（模块缩写取自官方文档目录）*

这些模块缩写在日志里会反复出现，比如日志行开头的 `[INFO GPL-0001]` 就表示这条信息来自全局布局模块 gpl。记住这张图，读日志会轻松很多。

### 和商业工具怎么对应

开源工具与商业工具在物理实现算法、工业标准文件格式（Verilog、SDC、Liberty、LEF/DEF、SPEF、GDSII）及签核约束概念上完全一致，差异主要体现在命令语法、先进工艺规则覆盖度与超大规模优化收敛性上。表 27.1 列出两者按流程阶段的功能对应关系。

<div id="s8-01:tab-map">

| 后端步骤         | 开源（ORFS 里用的）            | 商业工具里做同类事的                                                |
| :----------- | :---------------------- | :-------------------------------------------------------- |
| 逻辑综合         | Yosys（+ ABC）            | Synopsys Design Compiler、Cadence Genus                    |
| 布局布线         | OpenROAD                | Cadence Innovus、Synopsys IC Compiler II / Fusion Compiler |
| 静态时序分析       | OpenSTA（集成在 OpenROAD 内） | Synopsys PrimeTime、Cadence Tempus                         |
| 寄生提取         | OpenRCX（rcx 模块）         | Synopsys StarRC、Cadence Quantus                           |
| 版图查看/DRC/LVS | KLayout                 | Siemens Calibre、Synopsys IC Validator                     |

开源工具和商业工具的角色对应

</div>

{% hint style="warning" %}
**关键点**

OpenROAD 是核心实现引擎，ORFS 是端到端流程编排框架。既可在 `openroad` 交互式环境中执行 Tcl 单步命令，也可通过 ORFS 的 Makefile 自动调度全流程；推荐先运行 ORFS 基准流程并对照日志阅读其底层 Tcl 脚本。

{% endhint %}

## 安装方式选型与硬件需求

ORFS 官方文档目前给出几种安装方式：Docker、预编译包（pre-built binaries）、本地源码构建，以及基于 Bazel 的 bazel-orfs、在 Windows 的 WSL 里安装。最常用的前三种选择路径见图 27.3。

![](assets/s8-01-openroad-setup-3.svg)

*图 27.3　三种安装方式的选择流程（只是建议，三种方式跑出来的流程是一样的）*

### 机器要多大

官方未规定统一的最低硬件配置，资源需求完全取决于设计规模。可参考两个公开数据点：

  - 官方教程表明，在 sky130hd 上运行 `ibex`（小型 RISC-V 核）在 8 核、16 GB 内存主机上耗时约 8 分钟。

  - 下一章用的 `gcd` 比 ibex 小得多，普通笔记本就能跑完。

源码构建时编译 OpenROAD 本身要吃不少内存和时间，内存小的机器可以用 `–threads N` 限制并行编译线程数（见后文）。

## 方式一：Docker 容器部署

### 容器封装与绑定挂载机制

Docker 通过操作系统级容器虚拟化封装完整的运行时环境。官方镜像 `openroad/orfs` 已预编译并集成特定版本的 Ubuntu 基础系统、Yosys、OpenROAD、KLayout 及 Python 依赖环境；通过绑定挂载（bind mount，`-v` 参数）将宿主机的设计目录映射至容器内部路径，实现工具环境隔离与宿主机文件持久化。

图 27.4 展示了绑定挂载机制：宿主机上的一个目录在容器内部映射为指定路径，两者访问的是<strong>同一份底层文件</strong>。因此容器内生成的产物在容器退出后仍持久保留于宿主机。

![](assets/s8-01-openroad-setup-4.svg)

*图 27.4　Docker 挂载示意：`util/docker_shell` 把当前目录挂到容器里的 `/work`*

### 第 1 步：装好 Docker

按 Docker 官方文档在你的系统上安装 Docker Engine（Linux）或 Docker Desktop（Windows/macOS）。Linux 上装好后，通常还要把自己加入 `docker` 组，否则每条命令都要 `sudo`：

``` bash
sudo usermod -aG docker $USER   # 加入 docker 组
# 注销再登录（或重启）后生效，然后验证：
docker run --rm ubuntu:26.04 nproc   # 打印容器能用的 CPU 数
```

最后这条命令来自 ORFS 官方文档，它顺便检查 Docker 能不能正常拉镜像、跑容器，并告诉你容器能用几个 CPU。用 Docker Desktop 时，要在它的设置里给虚拟机分配足够的内存。

### 第 2 步：拿到 ORFS 并运行

ORFS 的 Docker 用法有两种：直接拉取官方发布的镜像 `openroad/orfs`，或者从源码构建本地镜像。标准实践通常直接采用前者。

``` bash
git clone --recursive https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts
cd OpenROAD-flow-scripts

# 写法 A：直接 docker run，把本地的 flow 目录挂进容器
docker run --rm -it -u $(id -u ${USER}):$(id -g ${USER}) \
    -v $(pwd)/flow:/OpenROAD-flow-scripts/flow openroad/orfs

# 进入容器后：
source ./env.sh
yosys -help
yosys -p "slang_version"   # 检查 SystemVerilog 前端插件
openroad -help
cd flow
make                       # 默认设计：nangate45 上的 gcd
```

官方还提供了一个更方便的包装脚本 `util/docker_shell`，它会自动挂载当前目录、映射用户身份，并把 GUI 需要的 X11 设置好：

``` bash
cd OpenROAD-flow-scripts/flow
util/docker_shell make                 # 在容器里跑默认设计
util/docker_shell make gui_final       # 打开最终版图的 GUI
util/docker_shell bash                 # 进入容器的交互 shell
```

`docker_shell` 默认用的镜像是 `openroad/orfs:latest`，可以用环境变量 `OR_IMAGE` 换成别的标签。它把当前目录挂到容器的 `/work`，所以<strong>要在包含你的设计文件的目录下执行</strong>，容器看不到这个目录以外的文件。

### 第 3 步（可选）：从源码构建镜像

如果你想用最新的源码而不是发布的镜像，在仓库根目录执行：

``` bash
./build_openroad.sh              # 不加 --local 时，构建 Docker 镜像
./build_openroad.sh --threads 4  # 内存不够时限制并行线程
```

官方文档列出 Docker 构建支持的基础系统是 `ubuntu26.04` 和 `ubuntu24.04`。

### 在 Docker 里开 GUI

GUI 需将容器内的图形显示输出转发至宿主机 X11 显示服务器。Ubuntu 上官方给的命令是：

``` bash
docker run --rm -it \
    -u $(id -u ${USER}):$(id -g ${USER}) \
    -v $(pwd)/flow:/OpenROAD-flow-scripts/flow \
    -e DISPLAY=${DISPLAY} \
    -v /tmp/.X11-unix:/tmp/.X11-unix \
    -v ${HOME}/.Xauthority:/.Xauthority \
    --network host \
    --security-opt seccomp=unconfined \
    openroad/orfs
```

每个 `-v`、`-e` 参数分别完成 X11 显示环境变量（`DISPLAY`）、Unix 域套接字（`/tmp/.X11-unix`）及认证凭据（`.Xauthority`）的路径与权限映射。使用 可自动完成上述配置。

## 方式二：预编译包

如果你的系统正好是官方支持的 Ubuntu 版本，又不想用 Docker，可以装预编译好的二进制包，这样 OpenROAD 原生运行，省掉容器那一层。官方文档的步骤是：

1.  <strong>OpenROAD</strong>：到官方文档指向的下载站（Precision Innovations 的 VaultLink，<https://vaultlink.precisioninno.com/>）下载与你 Ubuntu 版本匹配的 `.deb` 包（文档写明支持 26.04 和 24.04），然后安装：
    
    ``` bash
    sudo apt install ./openroad_<版本>_amd64-ubuntu-26.04.deb
    ```

2.  <strong>Yosys</strong>：文档要求 Yosys 0.58 或更新，建议从 YosysHQ 的 `oss-cad-suite-build` 发布页下载。

3.  <strong>KLayout</strong>：用 `pip install klayout` 安装它的 Python 模块（ORFS 用它写 GDS）。

4.  <strong>ORFS 本身</strong>：克隆仓库，并告诉 Makefile 工具在哪：
    
    ``` bash
    git clone https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts.git
    export OPENROAD_EXE=$(command -v openroad)
    export YOSYS_EXE=$(command -v yosys)
    openroad -help
    cd OpenROAD-flow-scripts/flow
    make
    make gui_final
    ```

`OPENROAD_EXE` 和 `YOSYS_EXE` 是 `flow/Makefile` 读取的变量，它们告诉 ORFS 用哪个可执行文件。这一点很有用：哪天你想换一个自己编译的 Yosys，只改这个变量即可。

## 方式三：源码构建

源码构建最灵活：你可以改 OpenROAD 源码、加调试信息、跟进最新提交。代价是编译时间长，依赖多。官方文档写明本地构建支持 <strong>Ubuntu 26.04 和 Ubuntu 24.04</strong>。

``` bash
git clone --recursive https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts
cd OpenROAD-flow-scripts
sudo ./setup.sh                 # 安装依赖（需要 sudo）
./build_openroad.sh --local     # 本地编译 Yosys 和 OpenROAD
source ./env.sh                 # 把工具加进 PATH
yosys -help
yosys -p "slang_version"
openroad -help
cd flow
make
make gui_final
```

几个要点：

  - `–recursive` 不能漏。Yosys 和 OpenROAD 的源码是以 git 子模块（submodule）的形式放在 `tools/` 下面的，不加这个选项，`tools/` 是空的。

  - `setup.sh` 会把 ORFS 用的 Python 包（包括写 GDS 用的 `klayout` 模块）装进仓库里的虚拟环境 `.venv`，`env.sh` 会把它放到 `PATH` 最前面。<strong>这些包要求 Python 3.12 或更新</strong>。如果已有的 `.venv` 是旧版 Python 建的，官方建议把它挪开再重跑 `setup.sh`。

  - 每次构建都会在仓库根目录生成 `build_openroad.log`。构建失败时先看它，向官方提 issue 时也要附上它。

  - <strong>每开一个新终端都要重新 `source ./env.sh`</strong>，否则找不到 `yosys` 和 `openroad`。

以后要更新 ORFS，官方 FAQ 的做法是：`git checkout master && git pull`，然后本地安装执行 `./build_openroad.sh –local –clean`，Docker 安装执行 `./build_openroad.sh –clean`，预编译包方式 `git pull` 完就能直接用。

<div id="s8-01:tab-install">

|         | Docker       | 预编译包               | 源码构建               |
| :------ | :----------- | :----------------- | :----------------- |
| 需要的系统   | 能跑 Docker 即可 | Ubuntu 24.04/26.04 | Ubuntu 24.04/26.04 |
| 需要 sudo | 装 Docker 时需要 | 装 `.deb` 时需要       | `setup.sh` 需要      |
| 上手时间    | 拉镜像即可        | 下载几个包              | 要编译，最慢             |
| GUI     | 要额外配置 X11    | 原生                 | 原生                 |
| 能改工具源码  | 不方便          | 不能                 | 能                  |
| 适合人群    | 快速部署与跨平台用户   | 追求原生执行性能用户         | 工具研发与源码调试用户        |

三种安装方式对比

</div>

## ORFS 的目录结构

ORFS 仓库顶层包含两个核心目录：

  - `tools/`：Yosys 和 OpenROAD 的源码（git 子模块），以及 AutoTuner 等辅助工具。

  - `flow/`：Makefile、每一步的脚本、平台文件、示例设计。<strong>日常工作几乎都在这里</strong>。

![](assets/s8-01-openroad-setup-5.svg)

*图 27.5　ORFS 仓库的主要目录（核心目录结构）*

### 运行后生成的四个目录

跑完一个设计，`flow/` 下会生成四个输出目录，层级结构均为 （依次对应目录名、工艺平台、设计名与流程变体）。其中流程变体由变量 `FLOW_VARIANT` 指定，默认值为 `base`。例如在 asap7 上跑 gcd，日志位于 。

![](assets/s8-01-openroad-setup-6.svg)

*图 27.6　运行后生成的四个目录及其用途*

{% hint style="warning" %}
**关键点**

看问题的顺序一般是：先看 `reports/`（报告，结论性的），有疑问再看 `logs/`（日志，过程性的），要打开版图或给下一步用就找 `results/`。`objects/` 一般不用管。

{% endhint %}

## 支持的工艺平台

`flow/platforms/` 下的每个子目录对应一个目标工艺平台，封装了 PDK 文件与 ORFS 平台配置。截至 2026 年 12 月，master 分支包含这些平台目录：`asap7`、`gf180`、`ihp-sg13g2`、`nangate45`、`sky130hd`、`sky130hs`，以及辅助用的 `sky130io`、`sky130ram`、`common` 等。Makefile 里还列着 `gf12`、`intel16`、`intel22` 等设计配置，但这些平台的文件受保密协议约束，不在公开仓库里。

![](assets/s8-01-openroad-setup-7.svg)

*图 27.7　ORFS 主要公开平台的工艺节点。asap7 和 nangate45 为面向教学与研究的预测性/开放单元库，不可流片；sky130、gf180、ihp-sg13g2 为真实可流片工艺的开源 PDK*

<div id="s8-01:tab-platforms">

| 平台            | 节点          | 能否流片 | 说明                                                |
| :------------ | :---------- | :--- | :------------------------------------------------ |
| `asap7`       | 7 nm FinFET | 否    | 亚利桑那州立大学与 ARM 合作的预测性 PDK，2016 年发表，只供学术研究。时间单位是 ps |
| `nangate45`   | 45 nm       | 否    | 基于 FreePDK45 的开放单元库，ORFS 的默认平台                    |
| `sky130hd/hs` | 130 nm      | 是    | SkyWater 开源 PDK；hd 是高密度库，hs 是高速库                  |
| `gf180`       | 180 nm      | 是    | GlobalFoundries 开源 PDK                            |
| `ihp-sg13g2`  | 130 nm      | 是    | IHP 开源 SiGe BiCMOS PDK                            |

常用平台一览（节点信息取自各 PDK 公开资料）

</div>

{% hint style="success" %}
**和后端的联系**

本书后续实验推荐用 <strong>asap7</strong> 和 <strong>nangate45</strong>：前者最接近先进工艺（FinFET、多层金属），开源 GPU 项目 Vortex 的综合流程（`hw/syn/yosys/Makefile`）也默认支持这两种平台（见《案例：开源 GPU Vortex 的后端流程与分层实战》一章）。但要记住它们<strong>不能流片</strong>，结果只用于学习和比较。如果你想做一颗真的芯片，就用 sky130、gf180 或 ihp-sg13g2。

{% endhint %}

{% hint style="danger" %}
**常见误区**

不同平台的时间单位不一样！asap7 的单元库以 <strong>ps</strong> 为单位，所以它的 gcd 约束里写的是 `set clk_period 310`，意思是 310 ps；而 sky130hd 的 gcd 约束写的是 `set clk_period 1.1`，意思是 1.1 ns。把一个平台的 SDC 照搬到另一个平台，周期可能差 1000 倍。

{% endhint %}

## 逐行读懂 config.mk

ORFS 里每个设计由一个 `config.mk` 描述。它是 Makefile 语法：`export VAR = VALUE`。`make` 时用 `DESIGN_CONFIG=` 指定它。下面是 2026 年 12 月 master 分支上 的完整内容：

    export PLATFORM               = asap7
    
    export DESIGN_NAME            = gcd
    
    export VERILOG_FILES          = $(sort $(wildcard $(DESIGN_HOME)/src/$(DESIGN_NAME)/*.v))
    export SDC_FILE               = $(DESIGN_HOME)/$(PLATFORM)/$(DESIGN_NAME)/constraint.sdc
    
    export CORE_UTILIZATION         = 65
    export CORE_ASPECT_RATIO        = 1
    export CORE_MARGIN              = 0.5
    # The goal of this design is to have a smoketest that builds quickly,
    # that said, this design will go through grt with a 0.99 placement density.
    export PLACE_DENSITY          = 0.35
    export GPL_PLACE_IOS          = 1
    
    # a smoketest for this option, there are a
    # few last gasp iterations
    export SKIP_LAST_GASP ?= 1
    
    export SYNTH_USE_SYN = 1
    export SETUP_REPAIR_PHASES = PARALLEL_EVAL
    export REBUFFER_SIZE_DRIVER = 1

我们一行一行看。变量含义取自 ORFS 的变量说明文件 `flow/scripts/variables.yaml`。

### 第一组：设计是谁、用什么工艺

  - `PLATFORM = asap7`：用哪个平台，也就是 `flow/platforms/` 下的哪个子目录。ORFS 会去读那个平台自己的 `config.mk`，拿到单元库、工艺 LEF、布线层范围等。

  - `DESIGN_NAME = gcd`：顶层模块名，必须和 Verilog 里的 `module gcd` 一致。它也决定了输出目录名（除非另设 `DESIGN_NICKNAME`）。

  - `VERILOG_FILES = ...`：RTL 源文件列表。这里用 Makefile 函数 `wildcard` 找出 `src/gcd/` 下所有 `.v` 文件，再 `sort` 排个序。`DESIGN_HOME` 默认指向 `flow/designs`。

  - `SDC_FILE = ...`：时序约束文件，也就是《SDC 时序约束》一章讲的那种文件。

asap7 的 gcd 约束文件内容如下（同样取自 master 分支）：

``` SDC
current_design gcd

set clk_name core_clock
set clk_port_name clk
set clk_period 310
set clk_io_pct 0.2

set clk_port [get_ports $clk_port_name]

create_clock -name $clk_name -period $clk_period $clk_port
set clk_io_name vclk_$clk_name
create_clock -name $clk_io_name -period $clk_period
set_clock_latency 36.225 [get_clocks $clk_name]
set_clock_latency 36.225 [get_clocks $clk_io_name]

set non_clock_inputs [all_inputs -no_clocks]

set_input_delay [expr { $clk_period * $clk_io_pct }] -clock $clk_io_name $non_clock_inputs
set_output_delay [expr { $clk_period * $clk_io_pct }] -clock $clk_io_name [all_outputs]
```

用前面学过的知识翻译一下：时钟周期 310 ps（约 3.2 GHz）；另建一个同周期的<strong>虚拟时钟</strong> `vclk_core_clock` 给输入输出用；两个时钟都设了 36.225 ps 的时钟延迟（latency）；输入、输出延迟各占周期的 20%，即 $$310 \times 0.2 = 62$$ ps。也就是说，从输入端口进来的信号，只剩 $$310 - 62 = 248$$ ps 留给芯片内部的逻辑（还没算建立时间和不确定度）。

### 第二组：芯片多大——布局规划

这一组对应《布局规划 Floorplan》一章。图 27.8 画出了它们的几何意义。

![](assets/s8-01-openroad-setup-8.svg)

*图 27.8　`CORE_UTILIZATION`、`CORE_ASPECT_RATIO`、`CORE_MARGIN` 的几何意义*

  - `CORE_UTILIZATION = 65`：核心利用率，单位是百分比（0–100）。ORFS 按综合后单元总面积除以利用率计算 core 面积，65 表示标准单元占 core 面积的 65%。

  - `CORE_ASPECT_RATIO = 1`：core 的高宽比（高 $$\div$$ 宽），1 就是正方形。只在设了 `CORE_UTILIZATION` 时才用。

  - `CORE_MARGIN = 0.5`：core 边界到 die 边界的距离，单位 m。可指定单一数值（四边等距），或按底、顶、左、右顺序分别指定四个数值。

<strong>算例</strong>：假设综合后 gcd 的单元总面积是 $$A_\text{cell} = 52\,\mu\text{m}^2$$（示意数字），利用率 65%，高宽比 1，边距 0.5 m。那么： 

$$
A_\text{core} = \frac{52}{0.65} = 80\,\mu\text{m}^2,\qquad
W = H = \sqrt{80} \approx 8.94\,\mu\text{m}
$$

 

$$
\text{die 边长} = 8.94 + 2 \times 0.5 = 9.94\,\mu\text{m}
$$

 实际工具还会把 core 尺寸对齐到单元行高和布线网格，所以最终数字会略有出入。

### 第三组：单元摆多密——布局

  - `PLACE_DENSITY = 0.35`：全局布局的目标密度，0 到 1 之间：1.0 表示挤得很紧，0.0 表示摊得很开。官方说明里提醒：太低时布局器可能放不下所有单元（日志里会给出建议的最小值）；太高则可能运行时间过长，甚至导致之后的 CTS、全局布线中时序修复失败。

  - `GPL_PLACE_IOS = 1`：让全局布局把 IO 引脚和单元一起摆（对应 gpl 的 `-place_ios` 选项），不预先固定引脚位置。

注意 `CORE_UTILIZATION` 与 `PLACE_DENSITY` 的物理含义差异（图 27.9）：前者决定 core 区域总面积基准（$$A_\text{core} = A_\text{cell}/U_\text{core}$$），后者控制全局布局（RePlAce）求解静电势场时的局部单元密度上限目标。在 `gcd` 配置中，`CORE_UTILIZATION = 65` 设定了总面积基准，而 `PLACE_DENSITY = 0.35` 引导全局布局器将单元尽可能均匀分散以预留布线通道（受局部拥塞或逻辑聚集约束的区域密度仍会高于 0.35，但总面积不变）。

![](assets/s8-01-openroad-setup-9.svg)

*图 27.9　同样大小的 core，布局密度不同时单元的分布（示意）*

### 第四组：优化选项

  - `SKIP_LAST_GASP ?= 1`：跳过最后阶段高强度时序修复（last gasp）迭代。默认开启；gcd 作为冒烟测试（smoketest）为缩短运行时间将其跳过。注意这里用的是 `?=`：只有在你没在命令行或环境变量里设它时，才取 1。

  - `SYNTH_USE_SYN = 1`：综合改用 OpenROAD 内置的 `syn` 工具，而不是默认的 Yosys 流程。这是 asap7 gcd 配置特有的；sky130hd 和 nangate45 的 gcd 都没设，仍用 Yosys。

  - `SETUP_REPAIR_PHASES = PARALLEL_EVAL`：传给 `repair_timing` 的 `-phases` 选项，启用实验性的并行评估（parallel evaluation）模式修 setup 违例。

  - `REBUFFER_SIZE_DRIVER = 1`：在时序驱动的全局布局中，重新插缓冲器时连驱动单元的尺寸一起调整。

{% hint style="warning" %}
**关键点**

未在 `config.mk` 中显式声明的变量，ORFS 按以下优先级解析：<strong>命令行 $$>$$ 设计的 config.mk $$>$$ 平台的 config.mk $$>$$ 默认值</strong>。默认值与说明均定义于 `flow/scripts/variables.yaml`，官方文档的 Flow Variables 页面亦由其自动生成。见图 27.10。

{% endhint %}

![](assets/s8-01-openroad-setup-10.svg)

*图 27.10　变量取值的优先级（大致顺序；用 `?=` 定义的变量才能被上层覆盖，用 `=` 定义的要在命令行覆盖）*

### 对照：其他平台的 gcd

同一个 gcd，不同平台的配置不一样。比如 sky130hd 的 gcd 设 `CORE_UTILIZATION = 38`，时钟周期 1.1 ns；nangate45 的 gcd 设 `CORE_UTILIZATION ?= 55`，并且 `ABC_AREA = 1`（让 ABC 以面积为优先目标）。这说明：<strong>这些数字不是物理定律，而是官方为每个平台调出来的、能稳定跑通的经验值</strong>。你换一个设计，就得自己重新摸索。

## 验证安装：跑一次默认设计

装好后，最简单的验证就是在 `flow/` 下直接敲 `make`。Makefile 里写着默认设计：

    DESIGN_CONFIG ?= ./designs/nangate45/gcd/config.mk

所以不带参数的 `make` 会在 nangate45 上跑 gcd。跑完最后一步， 下出现 `6_final.gds`，就说明整条流程通了。要跑 asap7 的 gcd，则写：

``` bash
make DESIGN_CONFIG=./designs/asap7/gcd/config.mk
```

下一章会一步一步拆开这条命令到底做了什么。

## 常见安装问题

<div id="s8-01:tab-faq">

| 现象                             | 可能原因                                        | 办法                                                         |
| :----------------------------- | :------------------------------------------ | :--------------------------------------------------------- |
| `tools/` 下是空目录，构建报找不到源码        | 克隆时漏了 `–recursive`                          | `git submodule update –init –recursive`                    |
| `yosys: command not found`     | 新终端没 `source ./env.sh`，或预编译方式没设 `YOSYS_EXE` | 重新 `source ./env.sh`；检查 `OPENROAD_EXE`/`YOSYS_EXE`         |
| `setup.sh` 后 Python 包报错        | `.venv` 是旧版 Python（低于 3.12）建的               | 挪走 `.venv`，确认 `python3` $$\ge$$ 3.12 后重跑 `sudo ./setup.sh` |
| Docker 报 permission denied     | 当前用户不在 `docker` 组                           | `sudo usermod -aG docker $USER` 后重新登录                      |
| 编译到一半被杀                        | 内存不足，并行线程太多                                 | `./build_openroad.sh –threads N`；Docker Desktop 调大内存       |
| Docker 里 GUI 打不开               | 没把 X11 显示转给容器                               | 用 `util/docker_shell`，或按官方 GUI 命令加 `DISPLAY` 等参数           |
| `DESIGN_CONFIG file not found` | `DESIGN_CONFIG` 路径写错（它相对 `flow/` 目录）        | 在 `flow/` 下执行，路径以 `./designs/` 开头                          |
| 上次中断后再跑报奇怪错误                   | 工具被杀时文件写了一半                                 | `make clean_all DESIGN_CONFIG=...` 后重跑                     |
| 容器里找不到自己的设计                    | `docker_shell` 只挂载当前目录                      | 在包含设计文件的目录下执行                                              |

常见安装问题速查（原因和办法来自官方文档、FAQ 与 Makefile 中的报错信息；Docker 组权限是 Docker 的通用做法）

</div>

还有一个好习惯：遇到问题先看 `build_openroad.log`（构建问题）或 `logs/` 下对应步骤的日志（运行问题），把<strong>第一条</strong> `ERROR` 找出来。后面的错误往往只是第一条错误的连锁反应。

## 真实案例

{% hint style="info" %}
**案例：Basilisk——用 Yosys + OpenROAD 做出的 Linux 级 SoC**

苏黎世联邦理工学院（ETH Zürich）的 PULP 团队做了一颗叫 <strong>Basilisk</strong> 的芯片：一个能启动 Linux 的 64 位 RISC-V（RV64GC）SoC，在 IHP 的开源 130 nm 工艺上流片，从 RTL 到版图<strong>全部用开源 EDA 工具</strong>（Yosys + OpenROAD）完成。

他们在 IWLS 2024 的论文《Insights from Basilisk》里报告：通过改进综合脚本、工具间接口和物理设计流程，Basilisk 在典型条件下达到 77 MHz（51 级逻辑），比基线开源流程快 2.3 倍，逻辑面积减小 1.6 倍，工具运行时间缩短 2.5 倍，峰值内存降低 2.9 倍。后续论文称其设计面积 34 mm$$^2$$，实测芯片在 1.2 V 下达到 62 MHz，提高电压到 1.64 V 可到 102 MHz。

对我们的启示：开源工具链已具备处理数百万门级真实芯片的能力；但<strong>默认脚本参数远非全局最优</strong>，深入理解底层物理与时序原理并针对性调优，可将 PPA 与运行效率提升数倍。这正是前面那么多章原理课的意义。

来源：P. Sauter 等，<em>Insights from Basilisk: Are Open-Source EDA Tools Ready for a Multi-Million-Gate, Linux-Booting RV64 SoC Design?</em>，arXiv:2405.04257；<em>Basilisk: A 34 mm$$^2$$ End-to-End Open-Source 64-bit Linux-Capable RISC-V SoC in 130nm BiCMOS</em>，arXiv:2505.10060。

{% endhint %}

{% hint style="info" %}
**案例：Tiny Tapeout 与开源流片生态的变化**

Tiny Tapeout 是一个让个人以很低成本把小设计做成真芯片的项目：许多人的小设计（每个只有很小一块面积）拼在同一颗芯片上，共用一次流片。参与者的设计由基于 OpenROAD 的开源流程自动做成版图。

这个生态也经历过波折：长期为开源流片提供服务的公司 Efabless 在 2025 年初突然停止运营，Tiny Tapeout 随后公开表示会继续，并转向其他代工渠道，比如 IHP 的开源工艺、以及 wafer.space 等新的合作方。

对我们的启示：<strong>EDA 工具与 PDK 可以开源，但物理流片仍依赖真实晶圆代工厂与 MPW 聚合服务商</strong>。这也是本书建议练习时使用 asap7（运行快且贴近先进 FinFET 架构）、真实流片时切换为 sky130、gf180 或 ihp-sg13g2 的原因。

来源：Tiny Tapeout 官网新闻《Efabless shuts down – Tiny Tapeout will continue》（[tinytapeout.com/news/efabless-shutsdown/](tinytapeout.com/news/efabless-shutsdown/)）及其关于 wafer.space 合作的新闻；Tom’s Hardware 2025 年关于 Efabless 关闭的报道。

{% endhint %}

{% hint style="danger" %}
**常见误区**

  - <strong>误区 1：仅安装 OpenROAD 可执行程序即可完成 RTL-to-GDS。</strong> OpenROAD 仅负责物理实现与 STA，还需搭配 Yosys（综合）、KLayout（GDS 合并）、PDK 平台文件与 ORFS 脚本。

  - <strong>误区 2：asap7 的面积与频率代表真实 7 nm 量产工艺水平。</strong> asap7 是预测性学术 PDK，不对应任何代工厂量产线，仅用于架构与流程相对比较。

  - <strong>误区 3：示例设计的 `config.mk` 参数可直接套用于任意设计。</strong> 利用率、布局密度与时钟周期取决于具体设计的逻辑深度、宏单元比例与布线密度，需针对性调优。

  - <strong>误区 4：排查报错从日志末尾看起。</strong> 后续报错多为连锁反应，应定位日志中出现的第一条 `ERROR`。

  - <strong>误区 5：Docker 容器退出后产物全部丢失。</strong> 通过 `-v` 绑定挂载至宿主机的目录文件会持久保留，仅未挂载容器内部路径的数据随容器销毁。

{% endhint %}

{% hint style="info" %}
**本章小结**

  - OpenROAD 基于共享内存数据库 OpenDB 集成布局规划至布线与 OpenSTA；ORFS 通过 Makefile 与 Tcl 串联 Yosys、OpenROAD、KLayout。

  - 部署方式包括 Docker（环境隔离）、预编译包（Ubuntu 24.04/26.04 原生执行）与源码构建（`setup.sh` + `build_openroad.sh –local`）。

  - 运行产物分别输出至 `logs/`、`results/`、`reports/`、`objects/` 下的 `<platform>/<design>/<variant>/`。

  - `config.mk` 核心控制变量包括平台、顶层模块、RTL/SDC 路径、`CORE_UTILIZATION` 与 `PLACE_DENSITY`，且需严格核对平台时间单位（asap7 为 ps）。

{% endhint %}

## 练习

1.  OpenROAD、ORFS、Yosys、KLayout 各自负责什么？如果只装了 OpenROAD，能不能直接从 RTL 跑到 GDS？

2.  你在 `flow/` 目录下用 `make` 跑完了 gcd。最终的 GDS 文件和布局阶段的日志分别在哪个路径？

3.  假设一个设计综合后单元面积是 $$2000\,\mu\text{m}^2$$，`CORE_UTILIZATION = 50`，`CORE_ASPECT_RATIO = 2`，`CORE_MARGIN = 2`。估算 core 和 die 的宽、高。

4.  小王把 sky130hd 上的 gcd 约束（`set clk_period 1.1`）原样复制到自己 asap7 的设计里，跑完发现时序却没有任何违例且裕量极大。可能是什么原因？

5.  一位同学源码构建时，在 `build_openroad.sh –local` 阶段进程被系统杀掉了。你会建议他怎么查、怎么改？

6.  下面两种说法哪种对？（A）`PLACE_DENSITY` 越高，芯片面积越小。（B）`CORE_UTILIZATION` 越高，芯片面积越小。请解释。

## 练习答案与讲解

1.  <strong>答</strong>：Yosys 做逻辑综合（RTL $$\to$$ 门级网表）；OpenROAD 做布局规划、布局、时钟树、布线和时序分析；KLayout 负责合并和查看 GDS，也能跑 DRC/LVS；ORFS 是把它们按顺序串起来的 Makefile 和脚本，外加平台配置和示例设计。
    
    只装 OpenROAD <strong>不能</strong>直接从 RTL 跑到 GDS：OpenROAD 的输入是门级网表，前面还缺综合（Yosys，或者 OpenROAD 新近内置的实验性 `syn`）；最终合并 GDS 在 ORFS 里由 KLayout 完成；而且你还得自己写每一步的 Tcl 脚本。这正是 ORFS 存在的意义。

2.  <strong>答</strong>：`docker_shell` 把当前目录（`flow/`）挂到容器的 `/work`，并把输出根目录设在那里，所以输出就在宿主机的 `flow/` 下。按 `<dir>/<platform>/<design>/<variant>/` 的目录规则，变体默认是 `base`：
    
      - GDS：
    
      - 布局日志： 下以 `3_` 开头的文件，比如 `3_3_place_gp.log`（全局布局）、`3_5_place_dp.log`（详细布局）。
    
    记住编号规则：1 综合、2 布局规划、3 布局、4 时钟树、5 布线、6 收尾。具体文件名随版本可能有变化，用 `ls` 看一眼最可靠。

3.  <strong>答</strong>： 
    
    $$
    A_\text{core} = \frac{2000}{0.50} = 4000\,\mu\text{m}^2
    $$
    

     高宽比 $$H/W = 2$$，所以 $$H = 2W$$，$$W \times 2W = 4000$$，得 $$W = \sqrt{2000} \approx 44.7\,\mu\text{m}$$，$$H \approx 89.4\,\mu\text{m}$$。
    
    四边各留 2 m 边距：die 宽 $$\approx 44.7 + 4 = 48.7\,\mu\text{m}$$，die 高 $$\approx 89.4 + 4 = 93.4\,\mu\text{m}$$。
    
    实际工具会把尺寸对齐到行高和网格，略有出入。这个算例的重点是：<strong>利用率决定面积，高宽比决定形状，边距决定 die 比 core 大多少</strong>。

4.  <strong>答</strong>：asap7 的时间单位是 ps。`set clk_period 1.1` 在 sky130hd 里是 1.1 ns，搬到 asap7 里就变成了 1.1 ps，比 asap7 gcd 默认的 310 ps 还紧几百倍，按理时序应该一塌糊涂才对。
    
    若实际运行后反而未见任何违例，最可能的原因是<strong>SDC 约束根本未生效</strong>：例如端口名或时钟名不匹配导致 `create_clock` 未能绑定目标端口，设计内部缺乏有效时钟定义，所有路径退化为未受约束路径（unconstrained），报告自然不报违例。这在《读懂时序报告》一章讲过：没有违例不等于时序好，要先确认路径被约束了。检查方法：核查综合与 STA 日志中的端口匹配警告，并执行 `report_checks -unconstrained` 或 `check_timing` 确认约束覆盖率。
    
    结论：换平台时一定要<strong>先确认时间单位</strong>，再重写 SDC。

5.  <strong>答</strong>：进程被系统杀掉，最常见的原因是<strong>内存不足</strong>（Linux 的 OOM killer）。排查步骤：
    
    1.  看仓库根目录的 `build_openroad.log`，找第一条错误或被中断的位置；
    
    2.  用 `free -h` 看机器内存，用 `dmesg` 之类的系统日志确认是否是 OOM；
    
    3.  用 `./build_openroad.sh –local –threads N` 减少并行编译线程，比如 N 取 2 或 4，编译慢一些但内存峰值低很多；
    
    4.  实在不行，改用 Docker 镜像或预编译包，不用自己编译。

6.  <strong>答</strong>：<strong>（B）对，（A）不对</strong>。
    
    `CORE_UTILIZATION` 决定 core 面积：$$A_\text{core} = A_\text{cell} / \text{利用率}$$。利用率越高，core 越小，芯片越小（但太高会布不通）。
    
    `PLACE_DENSITY` 控制在<strong>已确定几何尺寸的 core 区域内</strong>标准单元的分布紧密度。它不改变 core 面积，仅调整单元在 core 内的疏密分布：密度高时单元集中、互连缩短但局部易拥塞；密度低时单元分散、布线通道充裕但总线长增加。简言之，`CORE_UTILIZATION` 决定芯片核心区的几何总面积，而 `PLACE_DENSITY` 决定单元在该面积内的空间分布密度。

## 延伸阅读

  - ORFS 官方文档（安装、教程、变量说明）：<https://openroad-flow-scripts.readthedocs.io/>

  - ORFS 仓库：<https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts>（本章引用的 `config.mk`、`constraint.sdc`、`Makefile` 均来自 master 分支）

  - OpenROAD 官方文档（各模块命令手册）：<https://openroad.readthedocs.io/>

  - ASAP7 PDK：L. T. Clark 等，<em>ASAP7: A 7-nm finFET predictive process design kit</em>，Microelectronics Journal，第 53 卷，2016。

  - P. Sauter 等，<em>Insights from Basilisk</em>，arXiv:2405.04257。
