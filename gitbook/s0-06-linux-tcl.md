# Linux 与 Tcl：后端工程师的日常工具

{% hint style="info" %}
**本课目标**

1.  熟练使用 Linux 命令行浏览工程目录、查看日志，掌握标准文件描述符重定向（`>`、`2>&1`）与管道（`|`）；

2.  掌握 `grep`、`awk`、`sed`、`sort`、`uniq` 组合命令，快速从数万行综合日志与 STA 报告中提取违例统计与网表实例分布；

3.  理解标准后端工程目录结构与 Makefile 增量依赖调度机制；

4.  掌握 Tcl 核心求值规则（`$`、`[]`、`{}`、`""`、列表、控制流与过程）；

5.  掌握 EDA Tcl 设计对象模型（`port`/`cell`/`pin`/`net`）、Synopsys collection 与 OpenSTA 列表差异，以及 `report_checks`/`report_timing` 常用选项。

{% endhint %}

后端工程任务（长耗时综合、静态时序分析、报告后处理与约束迭代）主要在 Linux 命令行环境中执行，核心工具链由两部分构成：

  - <strong>Linux shell</strong>：管理文件目录、后台调度与批处理文本流；

  - <strong>Tcl</strong>：主流 EDA 工具（Synopsys DC/PrimeTime、Cadence Innovus、OpenROAD/OpenSTA、Yosys）内置的统一控制与 SDC 约束脚本语言。

## Linux 与 Tcl 在后端流程中的协同架构

后端工程迭代遵循如下闭环执行模型（图 6.1）：

  - <strong>Linux shell</strong>：负责环境初始化、目录组织、后台进程管理与文本流过滤；

  - <strong>Makefile</strong>：基于文件时间戳自动判定并调度需要重新执行的流程阶段；

  - <strong>Tcl 脚本</strong>：驱动 EDA 工具内置解释器读入网表、库文件与 SDC 约束并执行核心算法；

  - <strong>文本分析工具链</strong>：利用 `grep`、`awk`、`sort` 等提取报告中的时序违例与警告汇总。

![](assets/s0-06-linux-tcl-1.svg)

*图 6.1　后端工作闭环：在 shell 中通过 make 调用 EDA 工具执行 Tcl 脚本，生成报告后返回 shell 进行文本筛选分析*

## Linux 基础：目录和文件

### 目录树

Linux 的所有文件都挂在一棵以 `/`（根目录）开头的树上。几个必须认识的概念：

  - <strong>绝对路径</strong>：从 `/` 开始写，比如 `/home/duanzhenwei/currygpu/rtl`；

  - <strong>相对路径</strong>：以当前工作目录为起点，例如当前位于 `currygpu` 时，`rtl/Makefile` 即指向 `currygpu/rtl/Makefile`；

  - `.` 是当前目录，`..` 是上一级目录，`~` 是你的家目录（`/home/用户名`）。

### 最常用的命令

| 命令                        | 作用和后端里的典型用法                                          |
| :------------------------ | :--------------------------------------------------- |
| `pwd`                     | 显示当前在哪个目录                                            |
| `ls -l`、`ls -lt`          | 列出文件（`-l` 详细信息，`-t` 按修改时间排序，看哪个报告是最新的）               |
| `cd rtl`、`cd ..`、`cd -`   | 进入目录、回上一级、回到上一次所在的目录                                 |
| `mkdir -p run/sta`        | 建目录，`-p` 表示中间缺的目录一起建                                 |
| `cp`、`mv`、`rm`            | 复制、移动（改名）、删除。`rm -r` 删整个目录，<strong>不进回收站</strong>，慎用 |
| `cat`、`less`              | 看文件。小文件用 `cat`，大报告一定用 `less`（可以翻页、搜索）                |
| `head -n 20`、`tail -n 20` | 查看前/后 20 行。`tail -f run.log` 实时追踪持续写入的日志文件           |
| `wc -l`                   | 数行数                                                  |
| `find . -name "*.sdc"`    | 在当前目录下递归查找文件                                         |
| `du -sh results/`、`df -h` | 看目录占多少空间、磁盘还剩多少（后端的数据库动辄几十 GB）                       |
| `zcat`、`zgrep`            | 直接查看、搜索 `.gz` 压缩文件，不用先解压                             |
| `ln -s 源 链接名`             | 创建符号链接（软链接），常用于指向工艺库或最新一次运行的输出目录                     |

### 用 less 看大报告

几万行的报告用 `cat` 打出来会瞬间刷屏，什么也看不到。`less timing.rpt` 打开后：

  - 空格往下翻一页，`b` 往上翻一页，`g`/`G` 跳到开头/结尾；

  - 输入 `/VIOLATED` 回车检索 `VIOLATED`，按 `n` 跳转至下一匹配项，`N` 返回上一匹配项；

  - `q` 退出。

## 管道和重定向：进程文件描述符与数据流

Linux shell 可将多个单功能命令串联为无临时文件的流式处理链路。

### 标准流与文件描述符（fd 0/1/2）

每个 Linux 进程启动时由内核默认打开三个标准文件描述符（file descriptor, fd）：

  - <strong>fd 0（标准输入，stdin）</strong>：进程读取输入数据的默认通道（默认绑定终端键盘）；

  - <strong>fd 1（标准输出，stdout）</strong>：进程输出正常计算结果的通道（默认绑定终端屏幕）；

  - <strong>fd 2（标准错误，stderr）</strong>：进程输出报错与诊断信息的独立通道（默认绑定终端屏幕）。

<strong>重定向</strong>由 shell 在启动子进程前修改文件描述符表指向目标文件或管道实现（图 6.2）：

| 重定向语法                | 文件描述符操作语义                                            |
| :------------------- | :--------------------------------------------------- |
| `cmd > out.txt`      | 将 fd 1 重定向至 `out.txt`（截断并覆盖原内容）                      |
| `cmd >> out.txt`     | 将 fd 1 重定向至 `out.txt`（追加到文件末尾）                       |
| `cmd 2> err.txt`     | 将 fd 2 重定向至 `err.txt`                                |
| `cmd > run.log 2>&1` | 先将 fd 1 指向 `run.log`，再将 fd 2 复制指向 fd 1 的当前目标（顺序不可颠倒） |
| `cmd < in.txt`       | 将 fd 0 重定向为从 `in.txt` 读取                             |
| `cmd \| tee run.log` | 通过管道同时输出至屏幕并写入文件                                     |

![](assets/s0-06-linux-tcl-2.svg)

*图 6.2　Linux 进程文件描述符与管道/重定向机制：shell 在执行命令前修改 fd 0/1/2 的绑定目标，`2>&1` 表示将 fd 2 复制指向 fd 1 当前绑定的文件或管道*

在服务器上跑一个很久的任务，标准做法是：

``` bash
nohup make synth > synth.log 2>&1 &
tail -f synth.log
```

`&` 让任务在后台跑，`nohup` 让你退出登录后任务也不会被杀掉，所有输出都进 `synth.log`，再用 `tail -f` 盯着它。这一点不是小题大做：curryGPU 的 `tensor_slice` 模块用 DC 综合，`summary.json` 里记录跑了 17400.9 秒（将近 5 小时）后超时。

### 管道：上一个命令的输出，是下一个命令的输入

`cmd1 | cmd2` 把 `cmd1` 的标准输出直接接到 `cmd2` 的标准输入上，中间不落盘。比如：

``` bash
grep 'slack (VIOLATED)' timing.rpt | wc -l
```

`grep` 挑出所有违例行，`wc -l` 数一数有几行。每个命令只干一件小事，串起来就能干大事。

## 文本处理五件套：grep、awk、sed、sort、uniq

### 示例时序报告结构

为了让你真的能动手，我们用一个 Python 脚本生成了一份<strong>示意</strong>时序报告 `timing.rpt`。它的格式仿照 OpenSTA 的 `report_checks` 输出（格式依据 OpenSTA 官方示例），但里面的模块名、单元、延迟数字<strong>都是随机生成的示意数据</strong>，不对应任何真实芯片。周期 1.25ns，共 2400 条路径、89408 行。其中一条路径长这样：

    Startpoint: u_rf/st_q_reg_3_ (rising edge-triggered flip-flop clocked by clk)
    Endpoint: u_dec/res_q_reg_0_ (rising edge-triggered flip-flop clocked by clk)
    Path Group: clk
    Path Type: max
    
      Delay    Time   Description
    ---------------------------------------------------------
       0.00    0.00   clock clk (rise edge)
       0.00    0.00   clock network delay (ideal)
       0.00    0.00 ^ u_rf/st_q_reg_3_/CK (DFF_X1)
       0.09    0.09 ^ u_rf/st_q_reg_3_/Q (DFF_X1)
       0.03    0.12 v u_dec/_196_/ZN (XOR2_X1)
       0.05    0.17 ^ u_dec/_619_/ZN (INV_X1)
       ...（中间几级省略）...
       0.06    0.38 ^ u_dec/_745_/ZN (NAND2_X1)
       0.00    0.38 ^ u_dec/res_q_reg_0_/D (DFF_X1)
               0.38   data arrival time
    
       1.25    1.25   clock clk (rise edge)
       0.00    1.25   clock network delay (ideal)
       0.00    1.25   clock reconvergence pessimism
      -0.04    1.21   library setup time
               1.21   data required time
    ---------------------------------------------------------
               1.21   data required time
              -0.38   data arrival time
    ---------------------------------------------------------
               0.83   slack (MET)

先不用全看懂（《读懂时序报告》一章会细讲），只要知道：每条路径以 `Startpoint:` 开头，有一行 `Endpoint:` 写着终点，最后一行是 `slack`，后面括号里写着 `MET`（满足）或 `VIOLATED`（违例）。`^` 表示上升沿，`v` 表示下降沿。

下面所有命令和输出，都是在这份文件上<strong>实际运行</strong>得到的。

### grep：按关键字挑行

    $ wc -l timing.rpt
    89408 timing.rpt
    $ grep -c 'VIOLATED' timing.rpt
    115
    $ grep 'slack (VIOLATED)' timing.rpt | sort -n | head -3
               -0.32   slack (VIOLATED)
               -0.26   slack (VIOLATED)
               -0.24   slack (VIOLATED)

几秒钟就知道：2400 条路径里有 115 条违例，最差的是 $$-0.32\,\text{ns}$$。`grep` 的常用选项：

| 选项            | 作用                                      |
| :------------ | :-------------------------------------- |
| `-c`          | 只输出匹配的行数                                |
| `-n`          | 显示行号（方便接着用 `less +行号` 或 `sed -n` 跳过去看）  |
| `-i`          | 不区分大小写                                  |
| `-v`          | 反选：输出<strong>不</strong>匹配的行             |
| `-A 5`、`-B 5` | 同时输出匹配行之后（After）/之前（Before）的 5 行        |
| `-E`          | 使用扩展正则表达式，比如 `grep -E ’Error\|Warning’` |
| `-r`、`-l`     | 递归搜索整个目录；只列出包含匹配的文件名                    |

### awk：按列处理

只知道 slack 还不够，我们还想知道<strong>是哪个终点</strong>违例。可是 slack 和终点不在同一行。这就要用 `awk`。

`awk` 会把每一行按空白切成一个个<strong>字段</strong>（field），`$1` 是第一个，`$2` 是第二个，`$NF` 是最后一个：

![](assets/s0-06-linux-tcl-3.svg)

*图 6.3　awk 把每一行按空白切成字段。行首的空格会被忽略*

`awk` 程序由若干 `模式 {动作}` 规则组成，逐行匹配执行。借此可先暂存终点名，待读取到 slack 行时联合输出：

    $ awk '/^Endpoint:/ {ep = $2} /slack \(VIOLATED\)/ {print $1, ep}' timing.rpt \
        | sort -n | head -5
    -0.32 u_fpu/res_q_reg_48_
    -0.26 u_fpu/res_q_reg_507_
    -0.24 u_fpu/res_q_reg_213_
    -0.24 u_fpu/res_q_reg_371_
    -0.23 u_fpu/res_q_reg_287_

拆开看：

  - `/^Endpoint:/ {ep = $2}`：遇到以 `Endpoint:` 开头的行（`^` 表示行首），把第 2 个字段存进变量 `ep`；

  - `/slack \(VIOLATED\)/ {print $1, ep}`：遇到违例的 slack 行，打印 slack 值和刚才记住的终点。括号在正则表达式里有特殊含义，要用 `\` 转义；

  - `sort -n`：按数值从小到大排序，最差的排最前；`head -5` 只要前 5 条；

  - 行末的 `\` 表示命令没写完，下一行接着写。

`awk` 还能做加法。算一下<strong>总负 slack</strong>（TNS，total negative slack，所有违例 slack 之和）：

    $ awk '/slack \(VIOLATED\)/ {n++; tns += $1}
           END {printf "violated: %d  TNS: %.2f ns\n", n, tns}' timing.rpt
    violated: 115  TNS: -11.07 ns

`END {...}` 里的动作在读完全部行之后执行一次。也可以按区间分类计数：

    $ awk '/slack \(/ { if ($1 < -0.2) a++; else if ($1 < -0.1) b++;
                        else if ($1 < 0) c++; else d++ }
           END { print "< -0.2:", a; print "-0.2 ~ -0.1:", b;
                 print "-0.1 ~ 0:", c; print ">= 0:", d }' timing.rpt
    < -0.2: 9
    -0.2 ~ -0.1: 31
    -0.1 ~ 0: 75
    >= 0: 2285

![](assets/s0-06-linux-tcl-4.svg)

*图 6.4　用 awk 统计的示意报告的 slack 分布。红色是违例路径（115 条），只占一小部分，而且集中在 0 附近，这种情况通常换单元、插缓冲器就能修掉；如果红色一路拖到很负的地方，就要考虑改 RTL 了*

### sort、uniq、cut：分组统计

违例集中在哪个模块？终点名的第一段（第一个 `/` 之前）就是模块的实例名：

    $ awk '/^Endpoint:/ {ep = $2} /slack \(VIOLATED\)/ {print ep}' timing.rpt \
        | cut -d/ -f1 | sort | uniq -c | sort -rn
        114 u_fpu
          1 u_lsu

  - `cut -d/ -f1`：以 `/` 为分隔符（delimiter），取第 1 个字段；

  - `sort | uniq -c`：先排序让相同的行挨在一起，再用 `uniq -c` 数每种出现几次（`uniq` 只合并<strong>相邻</strong>的重复行，所以前面一定要先 `sort`）；

  - `sort -rn`：按数字从大到小排。

结论一目了然：115 条违例里 114 条在 `u_fpu`。这就是该去找前端聊的地方。

![](assets/s0-06-linux-tcl-5.svg)

*图 6.5　一条管道把 89408 行的报告压缩成两行结论。每一步只做一件小事*

### sed：替换和截取

`sed` 最常用的两件事：

``` bash
sed -n '9020,9060p' timing.rpt                 # 只打印第 9020~9060 行
sed 's/set clk_period 1.25/set clk_period 1.40/' constraint.sdc   # 替换后输出到屏幕
sed -i 's/set clk_period 1.25/set clk_period 1.40/' constraint.sdc  # -i：直接改文件
```

`s/旧/新/` 是替换，默认每行只替换第一处，末尾加 `g`（`s/旧/新/g`）替换所有。`-i` 会直接改原文件，建议先不加 `-i` 看看效果，或者用 `-i.bak` 先留一个备份。

### 真实案例：一份两万行的 DC 综合日志

上面用的是示意报告。现在换成项目里真实存在的文件：curryGPU `tensor_slice` 模块的 DC 综合日志 `.eda_staging/tensor_slice_out/dc/dc.log`。以下命令和输出都是实际运行的结果：

    $ wc -l dc.log
    20429 dc.log
    $ grep -c '^Error' dc.log
    0
    $ grep '^Warning' dc.log | awk '{print $NF}' | sort | uniq -c | sort -rn
        289 (VER-318)
          1 (UISN-40)
          1 (ELAB-311)
    $ grep -m1 'VER-318' dc.log
    Warning:  /job/work/src/rtl/tensor_constants.vh:221: signed to unsigned
              conversion occurs. (VER-318)
    $ grep -n 'Latch' dc.log | cut -c1-60
    2176:|  GATE_GEN.en_l_reg  | Latch |   1   |  N  | N  | N  |

（`grep -m1` 那条输出原本是一行，这里为排版折行。）

DC 每条警告末尾均附带括号编号，故 `$NF`（最后字段）即为警告码。由此立即获知：零错误；291 条警告中 289 条为有符号转无符号提示（VER-318）；全设计仅推断出 1 个锁存器，即第 5 章分析的时钟门控专用锁存器。

再看日志结尾：

    $ tail -n 3 dc.log
        4:26:16 2020076.4      0.00      -0.0    1064.5                           14016.4062
      Global Optimization (Phase 38)
      Global Optimization (Phase 39)

日志截断在优化阶段中间，无正常结束标志，与 `summary.json` 中的 `"timed_out": true` 吻合：任务因超时被终止，日志末行数据仅为中间优化进度，不可作为最终面积或时序签核依据。

{% hint style="warning" %}
**关键点**

看日志的顺序：<strong>先看结尾</strong>（正常结束了吗？），<strong>再数 Error</strong>（有没有致命错误），<strong>再按编号统计 Warning</strong>（哪类警告最多），最后才去逐条细看。

{% endhint %}

### 真实案例：统计网表里的单元

OpenSTA 的源码仓库里带有一个公开的示例网表 `examples/gcd_sky130hd.v.gz`：一个 GCD（最大公约数）电路用 SkyWater 130nm 开源库（sky130）综合后的门级网表。网表里每个单元实例都长这样：

``` verilog
sky130_fd_sc_hd__xnor2_1 _197_ (.A(\dpath.a_lt_b$in1[14] ),
    .B(\dpath.a_lt_b$in0[14] ),
    .Y(_035_));
```

第一个字段为标准单元库单元名（ref\_name），第二个字段为网表实例名。执行统计命令：

    $ zcat gcd_sky130hd.v.gz | awk '$1 ~ /^sky130_fd_sc_hd__/ {print $1}' | wc -l
    1292
    $ zcat gcd_sky130hd.v.gz | awk '$1 ~ /^sky130_fd_sc_hd__/ {print $1}' \
        | sort | uniq -c | sort -rn | head -5
       1040 sky130_fd_sc_hd__tapvpwrvgnd_1
         29 sky130_fd_sc_hd__nand2_1
         28 sky130_fd_sc_hd__a22oi_1
         22 sky130_fd_sc_hd__dfxtp_1
         16 sky130_fd_sc_hd__o21ai_0

1292 个实例中包含 1040 个 `tapvpwrvgnd_1`。该单元为<strong>阱接触单元</strong>（tap cell），是在布局阶段按设计规则周期性插入的纯物理单元，不承担布尔逻辑（详见 Placement 章节）。统计逻辑单元规模时应将其剔除：

    $ zcat gcd_sky130hd.v.gz | awk '$1 ~ /^sky130_fd_sc_hd__/ {print $1}' \
        | grep -v tapvpwrvgnd | wc -l
    252
    $ zcat gcd_sky130hd.v.gz | awk '$1 ~ /^sky130_fd_sc_hd__df/' | wc -l
    35

逻辑单元共计 252 个，其中触发器（sky130 库中单元名以 `df` 开头，如 `dfxtp`）占 35 个。`awk | sort | uniq -c | sort -rn` 为最常用的网表与日志分组统计范式。

{% hint style="danger" %}
**常见误区**

  - <strong>慎用 `grep -c 单元名` 统计实例数</strong>：该方式统计的是包含目标子串的所有行（易误计注释或网络名），通过 `awk` 精确匹配首字段更为准确。

  - <strong>`uniq` 前面忘了 `sort`</strong>：结果会把同一种东西分成好几行。

  - <strong>`>` 写成了覆盖</strong>：`grep ... > important.rpt` 会把原文件清空再写。想追加用 `>>`。

  - <strong>按 slack 排序忘了加 `-n`</strong>：`sort -n` 按数值排，负号会被正确处理；不带 `-n` 的 `sort` 按字符串逐个字符比较，`-0.32`、`-0.04`、`0.83` 之间的先后就不再是数值大小的顺序了。

{% endhint %}

## 环境变量

<strong>环境变量</strong>是 shell 进程维护的全局配置参数，子进程启动时自动继承。后端常见环境变量包括：

  - `PATH`：以冒号分隔的可执行文件检索目录列表。执行 `sta` 时 shell 按序检索各目录，`which sta` 可确认实际调用的二进制路径；出现 command not found 报错通常由 `PATH` 配置缺失引起；

  - `LD_LIBRARY_PATH`：程序运行时去哪些目录找动态库；

  - 工具和流程自己的变量：比如 OpenROAD-flow-scripts 的 `PLATFORM`、`DESIGN_CONFIG`，许可证服务器地址等。

<!-- end list -->

``` bash
echo $PATH                      # 查看
export PDK_ROOT=/opt/pdk        # 设置，并让之后启动的程序都能看到
which sta                       # 看实际调用的是哪个 sta
source env.sh                   # 在当前 shell 里执行一个脚本，常用来一次设好一堆变量
```

`source` 和直接运行脚本的区别：直接运行（`./env.sh`）会开一个新的子 shell，里面设的变量在脚本结束时就没了；`source` 是在<strong>当前</strong> shell 里执行，变量会留下来。所以设置环境的脚本一定要 `source`。curryGPU 仓库根目录的 `env.sh` 开头就注明了用法：

``` bash
# Usage: source /home/duanzhenwei/currygpu/env.sh
```

OpenROAD-flow-scripts 的文档也是先 `source ./env.sh` 再 `make`。

## 后端项目的目录结构

各团队与流程工具的目录命名虽有差异，但普遍遵循输入（RTL、约束、工艺库）、控制脚本与输出产物（日志、报告、数据库）分离原则。以下以开源 OpenROAD-flow-scripts（ORFS）仓库结构为例：

![](assets/s0-06-linux-tcl-6.svg)

*图 6.6　OpenROAD-flow-scripts 的目录结构（节选）。输出目录按平台/设计/变体分层，`base` 为默认流程变体名 `FLOW_VARIANT`*

工程目录管理规范：

  - <strong>输入与输出分离</strong>：RTL、Tcl 脚本与 SDC 约束纳入 Git 版本控制，日志、报告及大型版图数据库排除在版本库外；

  - <strong>每次运行一个目录</strong>：比如 `runs/2026-12-18_period1p25/`，方便对比不同版本的结果；

  - <strong>文件名带上步骤编号</strong>：ORFS 的 `1_synth`、`2_floorplan`、`3_place`、`4_cts`、`5_route` 一看就知道先后顺序。

## Makefile：增量依赖调度机制

### 规则语法

后端实现包含综合 $$\to$$ 布局规划 $$\to$$ 布局 $$\to$$ 时钟树 $$\to$$ 布线等串联步骤，各步输入依赖上一步输出。`make` 工具通过<strong>依赖规则</strong>管理此类多阶段构建流程：

    目标: 依赖1 依赖2 ...
    <Tab>命令

规则语义：生成<strong>目标</strong>文件前先递归确保所有<strong>依赖</strong>处于最新状态；仅当目标不存在或任一依赖的修改时间戳晚于目标时，才执行后续<strong>命令</strong>重建目标。

{% hint style="danger" %}
**常见误区**

命令行前面必须是一个 <strong>Tab 字符</strong>，不能是空格。用空格的话，GNU Make 会报 `Makefile:7: *** missing separator. Stop.`（我们把下面例子里的 Tab 换成 4 个空格后实际得到的就是这条错误）。有些编辑器会自动把 Tab 换成空格，要注意。

{% endhint %}

### 一个能跑的小例子

    TOP ?= gcd
    RTL  = rtl/$(TOP).v
    
    all: results/$(TOP).sta.rpt
    
    results/$(TOP).syn.v: $(RTL) scripts/synth.tcl
        mkdir -p results
        @echo "[synth] $(RTL) -> $@"
        cp $(RTL) $@
    
    results/$(TOP).sta.rpt: results/$(TOP).syn.v constraint.sdc
        @echo "[sta] $< -> $@"
        echo "wns 0.00" > $@
    
    clean:
        rm -rf results
    
    .PHONY: all clean

逐行解释：

  - `TOP ?= gcd`：条件赋值，若外部未定义则取默认值 `gcd`，可通过命令行 `make TOP=aes` 覆写；

  - `$(RTL)`：Makefile 变量展开语法（区别于 shell 的 `${...}`）；

  - `$@` 与 `$<`：自动变量，分别指代当前规则的目标与首个依赖；

  - 命令前导 `@`：抑制命令回显；

  - `.PHONY`：声明 `all`、`clean` 为伪目标（动作标签而非磁盘文件名）；

  - 本最小示例使用 `cp` 与 `echo` 模拟构建命令以便脱机运行；实际流程对应调用 `yosys -c scripts/synth.tcl` 与 `sta scripts/sta.tcl` 等 EDA 工具命令。

实际运行（GNU Make 4.3）：

    $ make
    mkdir -p results
    [synth] rtl/gcd.v -> results/gcd.syn.v
    cp rtl/gcd.v results/gcd.syn.v
    [sta] results/gcd.syn.v -> results/gcd.sta.rpt
    echo "wns 0.00" > results/gcd.sta.rpt
    $ make
    make: Nothing to be done for 'all'.
    $ touch constraint.sdc; make
    [sta] results/gcd.syn.v -> results/gcd.sta.rpt
    echo "wns 0.00" > results/gcd.sta.rpt

第二次执行 `make` 无任何重建操作；更新 `constraint.sdc` 时间戳后，`make` 仅增量重跑 STA 阶段而<strong>跳过综合</strong>，从而在数小时级流程中大幅节省迭代时间。

![](assets/s0-06-linux-tcl-7.svg)

*图 6.7　上：例子 Makefile 的依赖图，红框表示改动 `constraint.sdc` 之后需要重做的部分。下：ORFS 的 Makefile 里每个阶段的目标就是一个结果文件（如 `synth: $(RESULTS_DIR)/1_synth.odb`），后一步依赖前一步*

### 项目里的 Makefile

curryGPU 的 `rtl/Makefile` 里有一个 `sm-synth` 目标，开头这样定义参数：

    SYNTH_PERIOD ?= 2.0
    SYNTH_MAX_LEVELS ?= 20
    YOSYS ?= yosys
    OPENSTA ?= sta

它们都用 `?=`，所以可以在命令行上覆盖，比如 `make sm-synth SYNTH_PERIOD=1.25` 就把综合周期改成 1.25ns，不用改文件。同一个 Makefile 还有 `help` 目标，`make help` 会列出可用的目标和变量。拿到一个陌生项目，先 `make help`、再读 Makefile 里的目标名，是摸清流程最快的办法。

## Tcl 语法：一切都是字符串

### Tcl 的基本规则

Tcl（Tool Command Language）语法极为精简，核心求值规则如下：

1.  <strong>一行（或用分号隔开的一段）是一条命令</strong>，第一个词是命令名，后面的词是参数，词之间用空格隔开；

2.  <strong>所有值都是字符串</strong>，数字、列表也都是字符串，需要时再按数字或列表来解释；

3.  在执行命令之前，解释器先对每个词做<strong>一遍替换</strong>：`$变量` 换成变量的值，`[命令]` 换成命令的结果；

4.  `""` 和 `{}` 都能把带空格的内容<strong>组成一个词</strong>，区别在于 `""` 里面照样做替换，`{}` 里面<strong>不做任何替换</strong>。

下面的例子都在 tclsh 8.6 里实际运行过。左边是代码，注释里是输出。

### set 和 $：变量

``` Tcl
set period 1.25          ;# 给变量 period 赋值
puts $period             ;# 输出 1.25
set a 1+2
puts $a                  ;# 输出 1+2  —— 只是字符串，不会自动计算！
```

`set 变量名 值` 赋值；`$变量名` 取值。注意 `set` 后面写的是变量<strong>名</strong>，不带 `$`。第二个例子说明：Tcl 不会自动算数学，`1+2` 就是一个三个字符的字符串。

### \[\]：命令替换

要计算，必须调用 `expr` 命令，并用方括号把命令的<strong>结果</strong>嵌进来：

``` Tcl
puts [expr {1 + 2}]                    ;# 3
set freq [expr {1000.0 / $period}]
puts "freq = $freq MHz"                ;# freq = 800.0 MHz
puts [expr {1 / 3}]                    ;# 0     —— 两个整数相除，结果取整
puts [expr {1 / 3.0}]                  ;# 0.3333333333333333
```

`[...]` 表示命令替换：先求值方括号内的命令，再将其标准返回值作为字符串嵌入当前位置。EDA 脚本中广泛使用此类嵌套（如 `[get_ports clk]`）。

{% hint style="danger" %}
**常见误区**

`expr {1/3}` 按整数除法返回 0 而非 0.333；计算频率或周期时必须保证至少一个操作数为浮点数（如 `1000.0`）。

{% endhint %}

### `""` 和 `{}`：分组与替换控制

这是 Tcl 最核心的词法区分：

``` Tcl
set period 1.25
puts "half = [expr {$period / 2}] ns"   ;# half = 0.625 ns
puts {half = [expr {$period / 2}] ns}   ;# half = [expr {$period / 2}] ns
```

  - 双引号 `""`：将含空白字符的内容组合为单一词元，<strong>内部照常执行 `$` 变量替换与 `[]` 命令替换</strong>，适用于格式化拼装字符串；

  - 花括号 `{}`：将内容组合为单一词元，<strong>禁止一切内部替换并原样传递</strong>，适用于保护代码块、表达式及含方括号的网表名称。

![](assets/s0-06-linux-tcl-8.svg)

*图 6.8　同一段文本分别采用双引号与花括号分组后传递给 `puts` 的参数差异*

#### 为什么 expr 的参数要用 {} 包起来

你可能注意到 `expr` 后面总是跟着 `{}`，比如 `expr {$a * 2}`。原因是：用花括号时，外层解释器不做替换，把整个表达式原样交给 `expr`，由 `expr` 自己去取变量的值，这样更快也更安全。不加花括号多数时候结果一样，但 Tcl 官方文档推荐总是加上。

#### EDA 里最常见的坑：总线名里的方括号

网表里的总线位名字带方括号，比如 `sum_reg[3]`。直接写会出事：

``` Tcl
set name sum_reg[3]        ;# 报错：invalid command name "3"
set name {sum_reg[3]}      ;# 正确：花括号保护方括号
puts "u_alu/$name/D"       ;# u_alu/sum_reg[3]/D  —— 变量里的 [ ] 不会被再次解释
```

Tcl 以为 `[3]` 是一条命令，于是去执行一个叫 `3` 的命令。解决办法是用花括号包起来，或者用反斜杠转义：`sum_reg\[3\]`。OpenSTA 自带的示例约束文件里就有这样的写法：

``` Tcl
set_input_delay $delay -clock clk {req_val reset resp_rdy req_msg[*]}
```

花括号既把四个端口名组成一个列表，又保护了 `req_msg[*]` 里的方括号。

#### 另外两个小坑

``` Tcl
set m u_alu
puts "$m_out"              ;# 报错：can't read "m_out": no such variable
puts "${m}_out"            ;# u_alu_out —— 用 ${} 标出变量名的边界

set y 3 # 注释               ;# 报错：wrong # args —— # 只有在命令开头才是注释
set y 3 ;# 注释              ;# 正确：先用分号结束命令
```

| 符号          | 作用         | 里面做替换吗             | 典型用途                             |
| :---------- | :--------- | :----------------- | :------------------------------- |
| `$x`、`${x}` | 取变量的值      | —                  | `$period`                        |
| `[cmd ...]` | 执行命令，用结果替换 | 是                  | `[get_ports clk]`、`[expr {...}]` |
| `"..."`     | 组成一个词      | 是                  | `puts "slack = $s"`              |
| `{...}`     | 组成一个词      | <strong>否</strong> | 代码块、表达式、带 `[]` 的名字               |
| `\`         | 转义下一个字符    | —                  | `\[`、`\$`                        |
| `;#`        | 行尾注释       | —                  | `set a 1 ;# 注释`                  |

### 列表

Tcl 的<strong>列表</strong>（list）就是用空格分开的一串元素：

``` Tcl
set cells [list INV_X1 NAND2_X1 DFF_X1]
puts [llength $cells]          ;# 3          元素个数
puts [lindex $cells 1]         ;# NAND2_X1   第 1 个元素（从 0 数）
lappend cells BUF_X4           ;# 追加。注意 lappend 后面写变量名，不带 $
puts $cells                    ;# INV_X1 NAND2_X1 DFF_X1 BUF_X4
puts [lsort $cells]            ;# BUF_X4 DFF_X1 INV_X1 NAND2_X1
set l [list core_clk "2.5 ns"]
puts $l                        ;# core_clk {2.5 ns}
puts [llength $l]              ;# 2  —— "2.5 ns" 含空格，但是一个元素
```

最后一个例子说明：用 `list` 命令建列表时，带空格的元素会被自动加上花括号保护起来，所以长度是 2。如果写成 `set l "core_clk 2.5 ns"`，那就是 3 个元素。

### 控制结构：if、foreach

``` Tcl
foreach {name slack} {u1/D -0.12 u2/D 0.05 u3/D -0.03} {
    if {$slack < 0} {
        puts "$name VIOLATED ($slack)"
    } else {
        puts "$name met"
    }
}
```

输出：

    u1/D VIOLATED (-0.12)
    u2/D met
    u3/D VIOLATED (-0.03)

`foreach {name slack} 列表 {...}` 每次从列表里取<strong>两个</strong>元素，分别放进 `name` 和 `slack`。`if` 的条件和代码块都用花括号包着，原因和 `expr` 一样：要原样交给 `if` 自己去求值。

{% hint style="danger" %}
**常见误区**

Tcl 对空格非常敏感。`if {$x>1}{puts yes}`（右花括号和左花括号之间没有空格）会报 `extra characters after close-brace`。`} else {` 两边的空格也不能省，`else` 也不能另起一行单独写。

{% endhint %}

### proc：自定义命令

``` Tcl
proc mhz2ns {f} {
    return [expr {1000.0 / $f}]
}
puts [mhz2ns 800]                        ;# 1.25
puts [format "%.3f" [mhz2ns 700]]        ;# 1.429
```

用 `proc 名字 {参数列表} {函数体}` 可以定义一个新命令，之后用起来和内置命令一模一样。`format` 和 C 语言的 `printf` 类似，用来控制小数位数。

### 字符串处理

后端脚本里大量的工作是处理名字：从层次名里取模块名、判断是不是寄存器等等。

``` Tcl
set pin u_core/u_alu/sum_reg_3_/D
puts [string length $pin]              ;# 25
puts [string match *_reg_* $pin]       ;# 1   通配符匹配：1 表示匹配上了
puts [split $pin /]                    ;# u_core u_alu sum_reg_3_ D
puts [lindex [split $pin /] end]       ;# D   最后一段：引脚名
puts [file dirname $pin]               ;# u_core/u_alu/sum_reg_3_
regexp {(.*)_reg_([0-9]+)_} $pin all base bit
puts "$base bit $bit"                  ;# u_core/u_alu/sum bit 3
puts [join {a b c} ,]                  ;# a,b,c
```

  - `split` 按分隔符切成列表，`join` 反过来把列表拼成字符串；

  - `file dirname` 本来是处理文件路径的，但层次名也用 `/` 分隔，借来去掉最后一段正好合适；

  - `regexp {模式} 字符串 整体 分组1 分组2`：用正则表达式匹配，把括号里匹配到的部分分别存进变量。模式用花括号包住，防止 `[0-9]` 被当成命令。

## EDA 工具里的 Tcl

### 设计对象：port、cell、pin、net

EDA 工具在内存中维护完整的设计数据库，可通过 Tcl 查询指令提取各类对象：

![](assets/s0-06-linux-tcl-9.svg)

*图 6.9　EDA 工具中的四类基本设计对象：在 SDC/Tcl 中 `cell` 指代具体实例（如 `u1`），其对应的标准单元库型号（如 `NAND2_X1`）称为 `lib_cell` 或 `ref_name`*

这几个命令在 OpenSTA 和 Synopsys 工具里名字一样（它们都来自 SDC 标准），常用选项也基本相同。下面是 OpenSTA 源码里 `get_cells` 的参数定义：

    get_cells [-hierarchical] [-hsc separator] [-filter expr]
              [-regexp] [-nocase] [-quiet] [-of_objects objects] [patterns]

  - `patterns`：名字模式，支持通配符 `*`，比如 `u_alu/*`；

  - `-hierarchical`：往层次下面一层层地找，不只在当前层找；

  - `-filter`：按属性过滤，OpenSTA 文档写的基本形式是 `"property==value"`，比如 `-filter "ref_name==DFF_X1"`；

  - `-of_objects`：查询与指定对象存在拓扑关联的目标对象，例如在 OpenSTA 文档中查找某条线网的驱动引脚：

<!-- end list -->

``` Tcl
get_pins -of_objects [get_nets net_name] -filter "direction==output"
```

该命令筛选连接至目标 net 且方向为输出（output）的引脚，即该线网的驱动引脚。

### 列表还是 collection

这些命令返回的是什么？不同工具不一样，这是新手最容易困惑的地方。

<strong>Synopsys 工具</strong>（DC、PrimeTime、ICC2）返回的是 <strong>collection</strong>：一个指向工具内部数据库的二进制句柄（handle），而非可读字符串列表。直接 `puts` 仅打印类似 `_sel1234` 的内部标识符；对其使用标准 Tcl 的 `foreach` 或 `llength` 无法遍历元素，必须调用专用命令：

``` Tcl
# Synopsys 风格（DC / PrimeTime）
set regs [get_cells -hierarchical * -filter "is_sequential == true"]
puts [sizeof_collection $regs]               ;# 有多少个
foreach_in_collection c $regs {               ;# 逐个遍历
    puts [get_object_name $c]                 ;# 取名字
}
set ins [remove_from_collection [all_inputs] [get_ports clk_i]]
```

最后一行的写法在项目的真实日志里就能看到：curryGPU `tensor_slice` 的 DC 日志第 2469 行是

``` Tcl
set_input_delay 0.2 -clock clk [remove_from_collection [all_inputs] [get_ports clk_i]]
```

该约束为除时钟端口 `clk_i` 外的所有输入端口设置 0.2 ns 输入延迟。阅读嵌套方括号时应由内向外解析：先执行 `all_inputs` 与 `get_ports clk_i`，经 `remove_from_collection` 执行集合差运算后，再传入 `set_input_delay`。

![](assets/s0-06-linux-tcl-10.svg)

*图 6.10　嵌套的 `[]` 从里往外执行（取自项目真实 DC 日志中的一条约束）*

<strong>OpenSTA / OpenROAD</strong> 的 `get_cells` 等命令返回标准 Tcl 列表（list），列表元素为指向内部数据库对象的句柄指针，因此可直接配合 `foreach` 与 `llength` 使用，读取对象名称与属性则调用 `get_full_name` 或 `get_property`：

``` Tcl
# OpenSTA 风格
set regs [all_registers -cells]
puts [llength $regs]
foreach r $regs {
    puts "[get_full_name $r]  [get_property $r ref_name]"
}
```

![](assets/s0-06-linux-tcl-11.svg)

*图 6.11　列表和 collection 的区别。OpenSTA 返回的是元素为对象句柄的 Tcl 列表，介于两者之间：能用 `foreach`，但取名字仍要用 `get_full_name`*

| 想做的事   | Synopsys（DC / PrimeTime）                     | OpenSTA / OpenROAD         |
| :----- | :------------------------------------------- | :------------------------- |
| 数一数有几个 | `sizeof_collection`                          | `llength`                  |
| 逐个遍历   | `foreach_in_collection`                      | `foreach`                  |
| 取名字    | `get_object_name`                            | `get_full_name`、`get_name` |
| 取属性    | `get_attribute` 或 `get_property`（视工具）        | `get_property`             |
| 集合加减   | `add_to_collection`、`remove_from_collection` | 用 Tcl 列表命令自己处理             |

### 报告时序：report\_checks 与 report\_timing

报告时序路径的命令，在 OpenSTA/OpenROAD 里叫 `report_checks`，在 Synopsys PrimeTime/DC 里叫 `report_timing`。两者的思路完全一样：<strong>选哪些路径</strong>（起点、经过点、终点、setup 还是 hold、报几条）和<strong>怎么显示</strong>（显示哪些列、几位小数）。

![](assets/s0-06-linux-tcl-12.svg)

*图 6.12　`-from`、`-through`、`-to` 用来从成千上万条路径中挑出你关心的那些。三个都给时，只报从 r2 出发、经过 u7、到达 r5 的路径（红线）*

下面这张对照表里，OpenSTA 一列的选项名都取自 OpenSTA 源码 `search/Search.tcl` 中 `report_checks` 的参数定义；Synopsys 一列是 PrimeTime/DC `report_timing` 的常用选项，具体以你所用版本的手册（`man report_timing`）为准：

| 想做的事                      | OpenSTA `report_checks`                           | Synopsys `report_timing`                                  |
| :------------------------ | :------------------------------------------------ | :-------------------------------------------------------- |
| 看 setup（最大延迟）/ hold（最小延迟） | `-path_delay max` / `min`（还有 `min_max` 等）         | `-delay_type max` / `min`                                 |
| 报多少条                      | `-group_path_count N`（每个路径组 N 条）                  | `-max_paths N`                                            |
| 每个终点报几条                   | `-endpoint_path_count N`                          | `-nworst N`                                               |
| 按起点/经过/终点筛选               | `-from`、`-through`、`-to`                          | `-from`、`-through`、`-to`                                  |
| 只看 slack 小于某值的            | `-slack_max 值`                                    | `-slack_lesser_than 值`                                    |
| 多显示一些列                    | `-fields {slew capacitance fanout input_pin net}` | `-transition_time`、`-capacitance`、`-nets`、`-input_pins` 等 |
| 小数位数                      | `-digits N`                                       | `-significant_digits N`                                   |
| 输出格式                      | `-format`，可选 `full`、`end`、`summary`、`json` 等      | `-path_type`，可选 `full`、`short`、`end` 等                    |
| 写进文件                      | `report_checks ... > file`                        | `report_timing ... > file`                                |

几个常用的组合：

``` Tcl
# OpenSTA：最差的 10 条 setup 路径，显示转换时间、电容、扇出，保留 3 位小数
report_checks -path_delay max -group_path_count 10 \
              -fields {slew capacitance fanout} -digits 3 > setup_top10.rpt
# OpenSTA：最差的 hold 路径
report_checks -path_delay min
# OpenSTA：只看到达某个寄存器 D 端的路径（注意花括号保护方括号）
report_checks -to [get_pins {u_fpu/res_q_reg[48]/D}]
# OpenSTA：总负 slack 和最差 slack
report_tns
report_wns

# PrimeTime：经过某个单元引脚的 5 条最差 setup 路径
report_timing -delay_type max -max_paths 5 -through [get_pins u7/ZN]
```

最后，回到本章开头的循环：在工具里把报告 `>` 写进文件，退出到 shell，用 `grep`/`awk` 去筛。两套工具配合，才是后端工程师的日常。

### 读一段真实的 EDA Tcl：curryGPU 的 sta\_endpoints.tcl

curryGPU 的 `rtl/impl/asic/sta_endpoints.tcl` 是给 OpenSTA 用的脚本，下面是它的第一个过程（原文照录）：

``` Tcl
proc sta_ep_reg {inst} {
  set auto ""
  foreach port {Q QN} {
    set p [$inst find_pin $port]
    if {$p eq "NULL"} { continue }
    set n [$p net]
    if {$n eq "NULL"} { continue }
    set name [get_full_name $n]
    if {![regexp {(^|/)_[0-9]+_(\\?\[[0-9]+\\?\])?$} $name]} { return $name }
    if {$auto eq ""} { set auto $name }
  }
  return $auto
}
```

用本章学到的东西逐行读：

  - `proc sta_ep_reg {inst}`：定义一个命令，参数 `inst` 是一个单元实例（一个寄存器）；

  - `foreach port {Q QN}`：依次看它的 `Q` 和 `QN` 两个输出引脚；

  - `[$inst find_pin $port]`：OpenSTA 对象句柄支持直接作为命令调用实例方法，此处在实例上查找名为 Q 或 QN 的引脚；未找到时返回字符串 `NULL` 并执行 `continue` 跳过；

  - `[$p net]`：取该引脚所连的 net 对象，再用 `get_full_name` 获取其完整层次名；

  - `regexp {...} $name`：判断线网名是否符合综合工具自动生成的 `_123_` 或 `_123_[4]` 命名模式（花括号保护正则中的方括号）；若不匹配（取反 `!`），说明其保留了具可读性的 RTL 信号名，立即 `return`；

  - 否则暂存首个自动命名于 `auto` 中作为兜底返回值。

该过程的作用是为每个触发器提取具可读性的关联信号名，使静态时序报告中的起终点易于反查回 RTL。其全部语法均基于本章前述 Tcl 核心特性：`proc`、`set`、`foreach`、`if`、`[]`、`{}`、`regexp` 与 `return`。

{% hint style="info" %}
**案例：OpenROAD-flow-scripts 的 gcd 设计——Makefile + Tcl 的完整样板**

OpenROAD-flow-scripts（ORFS）是 OpenROAD 项目提供的开源 RTL 到 GDS 流程，用 Makefile 串联各个步骤，每一步调用 OpenROAD 执行 `flow/scripts/` 下对应的 Tcl 脚本（`synth.tcl`、`floorplan.tcl`、`global_place.tcl`、`cts.tcl`、`global_route.tcl`、`detail_route.tcl` 等）。它的 `flow/Makefile` 里默认的设计是 `DESIGN_CONFIG ?= ./designs/nangate45/gcd/config.mk`，同一个文件的注释里还列着 ibex、swerv、ariane133、black\_parrot、tinyRocket 等开源处理器设计可供切换。

gcd 的设计配置 `config.mk`（节选，原文）：

    export DESIGN_NAME = gcd
    export PLATFORM    = nangate45
    export VERILOG_FILES = $(DESIGN_HOME)/src/$(DESIGN_NAME)/gcd.v
    export SDC_FILE      = $(DESIGN_HOME)/$(PLATFORM)/$(DESIGN_NAME)/constraint.sdc
    export CORE_UTILIZATION ?= 55

它的约束文件 `constraint.sdc`（节选，原文）本身就是一段 Tcl：

``` SDC
set clk_name core_clock
set clk_port_name clk
set clk_period 0.25
set clk_io_pct 0.2
set clk_port [get_ports $clk_port_name]
create_clock -name $clk_name -period $clk_period $clk_port
set non_clock_inputs [all_inputs -no_clocks]
set_input_delay [expr { $clk_period * $clk_io_pct }] -clock $clk_io_name $non_clock_inputs
```

你现在应该能读懂每一个符号：`set` 定义变量，`$` 取值，`[get_ports ...]` 取端口对象，`[expr {...}]` 算出输入延迟 $$0.25 \times 0.2 = 0.05$$（时间单位由所用的库决定）。（`clk_io_name` 在原文件中被省略的几行里定义。）按照 ORFS 文档，变量的优先级是：命令行 \> 环境变量 \> Makefile 里的赋值 \> `?=` 的默认值，所以 `make CORE_UTILIZATION=40` 就能临时改利用率。

来源：github.com/The-OpenROAD-Project/OpenROAD-flow-scripts（`flow/Makefile`、`flow/designs/nangate45/gcd/`）；ORFS 文档 Flow Variables 页面（openroad-flow-scripts.readthedocs.io）。

{% endhint %}

{% hint style="info" %}
**案例：香山处理器——用 make 驱动从 Chisel 到 Verilog**

第 5 章提到，香山开源处理器采用 Chisel 编写，通过执行 `make verilog` 在 `build/rtl/` 目录下生成 `.sv` 源文件（如 `build/rtl/XSTop.sv`）。对于第一代雁栖湖（基于台积电 28 nm 工艺，见第 3 章案例）等大型处理器，前端向后端交付 RTL 的标准工程入口同样是基于 Makefile 目标调度的自动化构建产物。后端工程师接手新工程时，首要任务即阅读顶层 Makefile 以确认目标依赖链与输出路径。

来源：github.com/OpenXiangShan/XiangShan（README）。

{% endhint %}

{% hint style="success" %}
**动手试试**

<strong>1. Linux 部分。</strong>把本章的示意报告生成脚本、OpenSTA 的示例网表找来（`gcd_sky130hd.v.gz` 在 OpenSTA 仓库的 `examples/` 目录），依次运行本章的每一条命令，对照输出。然后自己试着回答：违例最严重的那条路径一共经过了几级逻辑？（提示：`grep -n` 找到它的 `Endpoint` 行号，再用 `sed -n ’起,止p’` 打印出来数一数。）

<strong>2. Tcl 部分。</strong>在终端输入 `tclsh` 进入 Tcl 交互环境，逐条执行本章 Tcl 语法小节的示例并验证输出；重点测试 `set name sum_reg[3]` 与 `if {$x>1}{puts yes}` 的报错，确认 Tcl 对方括号与花括号空格的词法约束。输入 `exit` 退出。

<strong>3. Makefile 部分。</strong>编写本章最小 Makefile（命令行前须使用 Tab 缩进），建立 `rtl/gcd.v`、`scripts/synth.tcl` 与 `constraint.sdc` 三个空文件，依次测试初始运行、仅执行 `touch constraint.sdc` 后重跑，以及执行 `touch rtl/gcd.v` 后重跑时的增量构建行为。

{% endhint %}

## 常见误区

{% hint style="danger" %}
**常见误区**

1.  <strong>用 `cat` 看大报告、用编辑器打开几 GB 的文件。</strong>应该用 `less`、`head`、`grep`。

2.  <strong>`cmd 2>&1 > log`</strong>：顺序反了，标准错误还是会打到屏幕上。正确的是 `cmd > log 2>&1`。

3.  <strong>设置环境的脚本直接运行而不是 `source`</strong>：变量设完就消失了。

4.  <strong>在 Tcl 里写 `set a $b+1` 期待得到数字</strong>：Tcl 不会自动计算，要写 `set a [expr {$b + 1}]`。

5.  <strong>总线名不加花括号</strong>：`get_pins u_reg[3]/D` 会把 `[3]` 当命令执行。

6.  <strong>对 Synopsys 的 collection 用 `foreach`、`llength`</strong>：要用 `foreach_in_collection`、`sizeof_collection`。反过来，OpenSTA 里没有必要用 collection 命令。

7.  <strong>以为不同工具的 `report_timing` 选项都一样</strong>：OpenSTA 叫 `report_checks`，选项名也不同（`-path_delay` 对 `-delay_type`），换工具时先查手册。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  Linux 命令行是后端的工作台：`ls`/`cd`/`less`/`head`/`tail -f`/`find`/`zcat` 是每天都用的。

2.  重定向 `>`、`>>`、`2>&1` 修改进程文件描述符 fd 0/1/2 的绑定目标；管道 `|` 将上游 stdout 接入下游 stdin；长任务用 `nohup ... &` 提交后台运行。

3.  `grep` 按关键字挑行，`awk` 按字段处理和计算，`sed` 替换和截取，`sort | uniq -c | sort -rn` 做分组统计。

4.  看日志：先看结尾，再数 Error，再按编号统计 Warning。统计单元时注意排除 tap cell 这类物理单元。

5.  环境变量（`PATH` 等）用 `export` 设置，设置脚本要 `source`。

6.  Makefile 按文件的新旧决定哪些步骤要重做；命令前必须是 Tab；`?=` 的变量可以在命令行覆盖。

7.  Tcl 一切皆字符串：`$` 取值，`[]` 执行命令并替换结果，`""` 分组且替换，`{}` 分组不替换。`expr` 才会计算，参数用 `{}` 包住。

8.  EDA 里用 `get_ports/get_cells/get_pins/get_nets` 取对象；Synopsys 返回 collection，要用 `foreach_in_collection` 等专用命令；OpenSTA 返回列表。时序报告在 OpenSTA 里是 `report_checks`，在 Synopsys 里是 `report_timing`。

{% endhint %}

## 练习

1.  写一条命令，从本章的示意报告 `timing.rpt` 中列出<strong>最差的 10 个</strong>违例终点和它们的 slack，按 slack 从差到好排列。

2.  用一条管道统计 `gcd_sky130hd.v.gz` 中<strong>触发器</strong>的数量，并说明为何统计逻辑单元总数时必须排除 `tapvpwrvgnd_1`。

3.  不运行，写出下面每个 `puts` 的输出，然后用 tclsh 验证：
    
    ``` Tcl
    set clk core_clk
    set p 2.5
    puts "$clk: [expr {$p * 2}]"
    puts {$clk: [expr {$p * 2}]}
    puts [list $clk "$p ns"]
    puts [llength [list $clk "$p ns"]]
    ```

4.  编写 Tcl 过程 `tns_of`，输入形如 `{u1/D -0.12 u2/D 0.05 u3/D -0.03 u4/D -0.20}` 的引脚-slack 成对列表，返回违例路径条数与总负余量（TNS）。

5.  对本章的小 Makefile，执行 `touch rtl/gcd.v` 之后再 `make`，哪些命令会被执行？为什么？如果执行的是 `make TOP=aes`，会发生什么？

6.  分别用 Synopsys 风格和 OpenSTA 风格写一段 Tcl，打印设计里所有寄存器的名字和总数。

## 练习答案与讲解

1.  ``` 
    awk '/^Endpoint:/ {ep = $2} /slack \(VIOLATED\)/ {print $1, ep}' timing.rpt \
        | sort -n | head -10
    ```
    
    思路分三步：(1) 由于 slack 与终点位于不同行，利用 `awk` 在读取 `Endpoint:` 行时将终点名存入变量 `ep`，读取违例 slack 行时联合打印 slack 与 `ep`（合并为单行记录）；(2) `sort -n` 按第一列数值升序排序，最差负余量排在最前（不可省略 `-n`，否则按字典序排列会出错）；(3) `head -10` 提取前 10 条。若需检索 MET 路径中最小正余量，将 `VIOLATED` 替换为 `MET` 即可。

2.  ``` 
    zcat gcd_sky130hd.v.gz | awk '$1 ~ /^sky130_fd_sc_hd__df/' | wc -l
    ```
    
    实际结果为 35。`zcat` 将压缩文件流式解压至标准输出；`awk` 条件 `$1 ~ /模式/` 匹配首字段（省略动作块时默认打印整行）；`wc -l` 统计行数。sky130 库中触发器单元以 `df` 开头（本网表包含 `dfxtp_1`、`dfxtp_2`、`dfxtp_4` 分别 22、10、3 个）；迁移至其他工艺库时须先核查库单元命名规则。
    
    关于 `tapvpwrvgnd_1`：其为阱接触单元，不实现任何逻辑功能，是在布局阶段按设计规则周期性插入的物理辅助单元。本网表中共有 1040 个，占全部 1292 个实例的约 80%；若不剔除，会误将总门数高估为 1292，而实际逻辑单元仅 252 个。同理，填充单元（filler）、去耦电容单元（decap）等物理单元在统计逻辑规模时均须单独过滤。

3.  实际输出：
    
        core_clk: 5.0
        $clk: [expr {$p * 2}]
        core_clk {2.5 ns}
        2
    
    第 1 行：双引号里做替换，`$clk` 换成 `core_clk`，`[expr {$p * 2}]` 换成 `5.0`（`2.5` 是浮点数，所以结果带小数点）。第 2 行：花括号里什么都不替换，原样输出。第 3 行：`list` 生成两个元素的列表，第二个元素 `2.5 ns` 含空格，被自动加上花括号，所以显示为 `{2.5 ns}`。第 4 行：所以长度是 2，不是 3。

4.  ``` Tcl
    proc tns_of {pairs} {
        set n 0
        set tns 0.0
        foreach {name slack} $pairs {
            if {$slack < 0} {
                incr n
                set tns [expr {$tns + $slack}]
            }
        }
        return [list $n $tns]
    }
    set r [tns_of {u1/D -0.12 u2/D 0.05 u3/D -0.03 u4/D -0.20}]
    puts "violated = [lindex $r 0], TNS = [format %.2f [lindex $r 1]]"
    ```
    
    在 tclsh 中运行的输出是 `violated = 3, TNS = -0.35`（$$-0.12 - 0.03 - 0.20 = -0.35$$）。要点：`foreach {name slack}` 一次取两个元素；`incr n` 让 `n` 加 1（和 `lappend` 一样，后面写变量名，不带 `$`）；`tns` 初值写成 `0.0`，保证按浮点数累加；Tcl 的过程只能返回一个值，所以把两个结果放进一个列表返回，调用者用 `lindex` 分别取出；`format %.2f` 控制小数位数，避免浮点累加出现 `-0.35000000000000003` 这样的尾巴。

5.  两个步骤都会重做（实际运行确认，输出和第一次 `make` 完全相同）：
    
      - `results/gcd.syn.v` 依赖 `rtl/gcd.v`，因源码时间戳更新，故重新执行综合步骤；
    
      - `results/gcd.sta.rpt` 依赖 `results/gcd.syn.v`，后者被重新生成后比报告更新，故 STA 同步重跑。
    
    此即依赖链的传递性：修改上游源头会导致所有下游目标失效；而仅更新 SDC 约束时，上游综合结果不受影响。
    
    `make TOP=aes`：命令行参数覆写 `TOP ?= gcd`，使 `RTL` 展开为 `rtl/aes.v`、目标变为  
    `results/aes.sta.rpt`。当 `rtl/aes.v` 不存在时，实际运行报错：
    
        make: *** No rule to make target 'rtl/aes.v', needed by 'results/aes.syn.v'.  Stop.
    
    该报错表明依赖文件 `rtl/aes.v` 既不存在于磁盘，Makefile 中也无生成该文件的规则。

6.  Synopsys 风格（DC/PrimeTime 中运行）：
    
    ``` Tcl
    set regs [all_registers]
    puts "total: [sizeof_collection $regs]"
    foreach_in_collection r $regs {
        puts [get_object_name $r]
    }
    ```
    
    OpenSTA 风格：
    
    ``` Tcl
    set regs [all_registers -cells]
    puts "total: [llength $regs]"
    foreach r $regs {
        puts [get_full_name $r]
    }
    ```
    
    两段脚本结构对称，差异仅在于返回容器类型：Synopsys `all_registers` 返回 collection 句柄，必须使用 `sizeof_collection`、`foreach_in_collection` 与 `get_object_name`；OpenSTA 返回对象句柄 Tcl 列表，可直接用 `llength` 与 `foreach` 遍历，并调用 `get_full_name` 提取名称。OpenSTA 的 `all_registers` 命令默认返回寄存器单元实例（`-cells`），若附加 `-data_pins` 或 `-clock_pins` 选项则返回对应引脚对象。（上述两段命令核对自 OpenSTA 源码命令定义及 Synopsys 公开参考脚本，未在本地离线环境实际调用 DC/OpenSTA 运行。）

## 延伸阅读

  - Tcl 官方文档（Tcl 8.6 命令手册）：<https://www.tcl-lang.org/man/tcl8.6/>

  - OpenSTA 源码（命令定义在 `tcl/`、`search/`、`sdc/` 目录的 `.tcl` 文件中，示例在 `examples/`）：<https://github.com/The-OpenROAD-Project/OpenSTA>

  - OpenROAD-flow-scripts 文档：<https://openroad-flow-scripts.readthedocs.io/>

  - GNU Make 手册：<https://www.gnu.org/software/make/manual/>

  - GNU Awk 用户手册：<https://www.gnu.org/software/gawk/manual/>
