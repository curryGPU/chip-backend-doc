# Verilog 入门：读懂 RTL

{% hint style="info" %}
**本课目标**

1.  读懂常见 Verilog RTL 语法结构：模块、端口、`wire`/`reg`、`assign`、两种 `always` 块、`if`/`case`、参数化与模块实例化；

2.  建立 RTL 语句到硬件门级拓扑的精确映射关系：识别触发器、组合逻辑门与多路选择器；

3.  识别会导致后端 PPA 恶化的 RTL 编码模式：非预期锁存器、过深组合逻辑链、大扇出网络、超宽 MUX 树以及用寄存器堆实现大容量存储；

4.  掌握使用 Verilator 对 RTL 执行静态 lint 检查。

{% endhint %}

大规模数字集成电路包含数千万至上亿逻辑门，前端设计通过硬件描述语言 <strong>Verilog</strong> 编写寄存器传输级（RTL）代码，再由<strong>逻辑综合工具</strong>映射为目标标准单元库的门级网表。

后端工程师虽不负责架构级 RTL 编写，但必须具备精确阅读 RTL 的能力：静态时序分析（STA）报告中的关键路径违例、高扇出网络与面积瓶颈均源于 RTL 结构，读懂代码才能协同前端定位逻辑级数重构或流水线划分方案。

## RTL 在 ASIC 设计流程中的位置

在 ASIC 后端实现流程中，RTL 代码、逻辑综合与物理实现之间存在明确的层次分工（图 5.1）：

  - <strong>RTL 代码</strong>：以周期精确的方式描述寄存器之间的数据传输、存储状态及组合逻辑运算；

  - <strong>标准单元库</strong>：预先完成物理版图与时序表征的基本逻辑门与触发器单元；

  - <strong>逻辑综合</strong>（Yosys / Synopsys DC）：在时序与面积约束下将 RTL 翻译并优化为由标准单元组成的<strong>门级网表</strong>（gate-level netlist）；

  - <strong>布局布线</strong>（OpenROAD / Cadence Innovus）：完成网表单元的物理布局、时钟树综合与金属布线，输出最终 GDS 版图。

![](assets/s0-05-verilog-1.svg)

*图 5.1　RTL 在 ASIC 实现流程中的位置：后端直接处理综合生成的门级网表，网表实例名与拓扑结构均源自 RTL*

### 寄存器传输级（RTL）抽象模型

RTL 即 Register Transfer Level（<strong>寄存器传输级</strong>），其电路模型包含两个基本要素：

  - <strong>状态寄存器</strong>：在时钟有效沿统一采样更新的触发器集合；

  - <strong>组合逻辑云</strong>：位于相邻寄存器级之间的算术、比较与多路选择逻辑。每个时钟周期内，数据从上游寄存器 Q 端发出，穿过组合逻辑并在下一个时钟沿前稳定到达下游寄存器 D 端。

![](assets/s0-05-verilog-2.svg)

*图 5.2　RTL 的寄存器传输视角：寄存器以及寄存器间的组合逻辑路径构成后端静态时序分析的基本对象*

{% hint style="warning" %}
**关键点**

Verilog 描述的是<strong>并发硬件结构</strong>，而非按顺序执行的软件指令流。阅读 RTL 时应始终将其映射为并发互联的组合逻辑网络与边沿触发寄存器。

{% endhint %}

## 模块与端口：先看最小的例子

Verilog 的基本设计单元称为<strong>模块</strong>（module），由外部接口（<strong>端口</strong>，port）与内部逻辑描述构成。以 1 位<strong>半加器</strong>（half adder，$$s = a \oplus b,\; c = a \cdot b$$）为例：

``` verilog
module half_adder (        // 模块名叫 half_adder
    input  wire a,         // 输入端口 a
    input  wire b,         // 输入端口 b
    output wire s,         // 输出端口 s：和
    output wire c          // 输出端口 c：进位
);
    assign s = a ^ b;      // ^ 是异或 XOR
    assign c = a & b;      // & 是与 AND
endmodule
```

逐行看：

  - `module half_adder ( ... );` 到 `endmodule`：一个模块的开头和结尾；

  - 括号里列出端口：`input` 是输入，`output` 是输出（还有双向的 `inout`，主要用在芯片的 IO 上）；

  - `assign s = a ^ b;`：把 `a ^ b` 的结果<strong>连到</strong> `s` 上；

  - `//` 后面是注释，和 C 语言一样。

![](assets/s0-05-verilog-3.svg)

*图 5.3　半加器模块：外部是端口，内部是两个门。两行 `assign` 正好对应两个门*

### 位宽：一根线还是一组线

上面每个端口都是 1 位（1 根线）。实际电路里经常是一组线，比如 8 位的数据：

``` verilog
input  wire [7:0] data_i;   // 8 根线，编号 7 到 0，data_i[7] 是最高位
output wire [3:0] cnt_o;    // 4 根线
```

`[7:0]` 表示位宽为 8 比特（MSB 为 7，LSB 为 0）。`data_i[3]` 索引第 3 比特，`data_i[7:4]` 截取高 4 比特片段。

字面常数的格式为位宽`’`进制与数值：`8’d5` 为 8 位十进制 5，`4’b1010` 为 4 位二进制 1010，`16’hFF00` 为 16 位十六进制。

### 常用运算符一览

| 运算符           | 含义                  | 大致变成什么电路          |
| :------------ | :------------------ | :---------------- |
| `&``\|``^``~` | 按位与、或、异或、非          | 每一位一个门            |
| `&a``\|a`     | 归约（把 a 的所有位与/或起来）   | 一棵与门/或门树          |
| `+``-`        | 加、减                 | 加法器（位数越多越慢）       |
| `*`           | 乘                   | 乘法器（又大又慢，后端要特别关注） |
| `==``!=``<`   | 比较                  | 比较器               |
| `&&``\|\|``!` | 逻辑与、或、非（结果是 1 位）    | 少量门               |
| `a ? b : c`   | 条件选择                | 二选一 MUX           |
| `{a, b}`      | 拼接：把 a、b 并排成一个更宽的信号 | 只是导线，不产生门         |
| `a << 2`      | 左移常数位               | 只是导线重新排列，不产生门     |

最后两行说明：<strong>位拼接与常数移位在物理实现中仅改变信号连线索引</strong>，不消耗任何逻辑门；而单个乘法运算符 `*` 会综合出数千个全加器与部分积压缩单元，代码文本长度与实际硬件面积无关。

## wire 和 reg：语法声明与硬件本质

Verilog 信号主要分为两类声明：

  - `wire`（线网）：表示物理连线，由 `assign` 语句或子模块输出端口连续驱动；

  - `reg`（变量）：语法要求所有在 `always` 过程块左端被赋值的信号必须声明为 `reg`。

{% hint style="danger" %}
**常见误区**

<strong>`reg` 不等价于硬件寄存器。</strong>`reg` 仅表示过程赋值目标的语法属性；其最终综合为边沿触发器还是纯组合逻辑，完全取决于所在 `always` 块的敏感列表与分支完备性。SystemVerilog 引入了统一关键字 `logic` 替代 `wire`/`reg`，以消除此类歧义。

{% endhint %}

### assign：连续赋值

`assign` 定义<strong>连续赋值</strong>（continuous assignment）：右端信号发生任意变化时，左端网络立即经由组合逻辑门重新求值并驱动输出。

``` verilog
wire [7:0] sum;
assign sum = a + b;            // 一个 8 位加法器，输出连到 sum
wire       is_zero;
assign is_zero = (sum == 8'd0); // 一个比较器（本质是一个 8 输入或非）
```

多条 `assign` 语句之间并发存在，文本书写顺序不影响综合电路拓扑。

## RTL 结构到硬件拓扑的映射

### always @(\*)：组合逻辑

``` verilog
always @(*) begin
    if (sel)
        y = a;
    else
        y = b;
end
```

敏感列表 `@(*)` 自动包含块内所有右侧读取信号，语义与连续赋值相同，综合为纯<strong>组合逻辑</strong>（上述代码综合为 2 选 1 MUX，等价于 `assign y = sel ? a : b;`）。多分支条件译码通常采用 `always @(*)` 配合 `if`/`case` 编写。

### always @(posedge clk)：时序逻辑

``` verilog
always @(posedge clk) begin
    q <= d;
end
```

`posedge` 表示上升沿，该块仅在 `clk` 上升沿瞬间采样 `d` 并更新 `q`，其余时间维持原值，直接对应 D 触发器：

{% hint style="warning" %}
**关键点**

  - `always @(posedge clk)` 中左端被赋值的每个比特均综合为一个<strong>边沿触发器</strong>；

  - `always @(*)` 中左端被赋值的信号在分支完备时综合为<strong>组合逻辑</strong>；若存在未覆盖路径，则会推断出电平敏感<strong>锁存器</strong>（第 5.11.1 节）。

{% endhint %}

![](assets/s0-05-verilog-4.svg)

*图 5.4　三类核心 RTL 结构到硬件网表单元的映射关系：`assign` $$\to$$ 组合门电路，`always @(*)` $$\to$$ 组合逻辑/MUX，`always @(posedge clk)` $$\to$$ 触发器*

### 带复位的触发器

真实设计里，触发器一般都带<strong>复位</strong>（reset）：上电时把寄存器清成一个已知的值。常见写法是<strong>异步低有效复位</strong>：

``` verilog
always @(posedge clk or negedge rst_n) begin
    if (!rst_n)          // rst_n 为 0 时：立刻复位
        q <= 1'b0;
    else                 // 否则：上升沿存 d
        q <= d;
end
```

  - `negedge rst_n`：`rst_n` 的下降沿也会触发这个块，所以复位不用等时钟，叫<strong>异步复位</strong>（asynchronous reset）；

  - 名字末尾的 `_n` 表示<strong>低有效</strong>（active low）：等于 0 时起作用。

综合工具看到这种写法，会选用库里<strong>带异步复位端</strong>的触发器单元。后端要关心的是：复位信号要连到成千上万个触发器上，它是一个巨大的扇出网络（第 5.11.3 节会讲）。

## 阻塞赋值与非阻塞赋值

  - `=` 为<strong>阻塞赋值</strong>（blocking assignment）：按语句顺序立即更新左端变量值，后续语句读取更新后的新值；

  - `<=` 为<strong>非阻塞赋值</strong>（non-blocking assignment）：在同一仿真时刻先并行计算所有右端表达式（均读取旧值），待块结束时统一更新所有左端寄存器，精确建模多触发器在同一时钟沿的并发采样行为。

<!-- end list -->

``` verilog
// 写法 A：非阻塞（正确）
always @(posedge clk) begin
    q1 <= d;
    q2 <= q1;
end
```

``` verilog
// 写法 B：阻塞（有坑）
always @(posedge clk) begin
    q1 = d;
    q2 = q1;
end
```

<strong>写法 A</strong>：时钟沿到来时，`q1` 取 `d`，`q2` 取 `q1` 的<strong>旧值</strong>。这是一个两级移位寄存器：数据每拍往后挪一格。

<strong>写法 B</strong>：先执行 `q1 = d`，`q1` 立即更新为新值；再执行 `q2 = q1`，`q2` 读取到的也是 `d`。结果 `q2` 与 `q1` 每拍均等于同一个 `d`，两级移位寄存器退化为一级。

![](assets/s0-05-verilog-5.svg)

*图 5.5　阻塞赋值（`=`）与非阻塞赋值（`<=`）综合出的寄存器链拓扑及波形对比：写法 A 生成两级串行触发器，写法 B 退化为单级并联*

此外，时序块中使用阻塞赋值还会引发仿真器事件调度竞争（race condition），导致前仿真与门级综合后功能不一致。工程编码规范如下：

{% hint style="warning" %}
**关键点**

<strong>时序逻辑（`always @(posedge clk)`）统一使用 `<=`；组合逻辑（`always @(*)`）统一使用 `=`；同一 `always` 块内禁止混用。</strong> lowRISC Verilog 编码规范明确规定了上述约束；Verilator lint 对时序块中使用 `=` 报 `BLKSEQ` 警告，对组合块中使用 `<=` 报 `COMBDLY` 警告。

{% endhint %}

## if 和 case：都会变成 MUX

在软件控制流中 `if` 仅执行命中的单支路径；而在硬件综合结果中，<strong>所有分支对应的组合逻辑电路均实体存在并同时求值</strong>，条件信号仅驱动末级多路选择器（MUX）选通其中一路。

### if-else 变成二选一 MUX

``` verilog
always @(*) begin
    if (sel) y = a + b;
    else     y = a - b;
end
```

该代码将同时综合出<strong>一个加法器、一个减法器与一个二选一 MUX</strong>，总面积为三者之和，路径延迟为较慢分支延迟与 MUX 延迟之和。

![](assets/s0-05-verilog-6.svg)

*图 5.6　`if-else` 的硬件含义：两个分支都算，最后用 MUX 选*

### case 变成多选一 MUX

``` verilog
module mux4 (
    input  wire [1:0] sel,
    input  wire [7:0] d0, d1, d2, d3,
    output reg  [7:0] y
);
    always @(*) begin
        case (sel)
            2'd0:    y = d0;
            2'd1:    y = d1;
            2'd2:    y = d2;
            default: y = d3;    // 其余情况（这里就是 2'd3）
        endcase
    end
endmodule
```

`sel` 是 2 位，有 4 种取值，对应一个 8 位宽的四选一 MUX。综合工具通常用两级二选一 MUX（或者库里现成的四选一单元）来搭它。

### if-else-if 链：带优先级的 MUX

如果写成一长串 `if ... else if ... else if`，含义就变了：<strong>前面的条件优先</strong>。电路上是一串 MUX 首尾相接：

``` verilog
always @(*) begin
    if      (req[0]) grant = 2'd0;
    else if (req[1]) grant = 2'd1;
    else if (req[2]) grant = 2'd2;
    else             grant = 2'd3;
end
```

![](assets/s0-05-verilog-7.svg)

*图 5.7　`if-else-if` 链变成一串 MUX，最后一个条件离输出最远。条件一多，这条链就很长*

对后端实现而言，<strong>`case` 对应并行的均衡多路选择树，而 `if-else-if` 链综合为串行级联优先级链</strong>，分支过多时末端条件将形成深组合逻辑关键路径（现代综合工具虽能做部分结构重组，但代码拓扑仍是优化基准）。

## 参数：同一份代码，不同的大小

模块通常使用 `parameter`（<strong>参数</strong>）实现位宽或深度的可配置性：

``` verilog
module pipe2 #(
    parameter W = 8          // 位宽，默认 8
) (
    input  wire [W-1:0] a,
    ...
);
```

例化时覆盖默认值：`pipe2 #(.W(32)) u_p (...);` 即可生成 32 位实例；模块内部常量使用 `localparam`，不可从外部覆写。

{% hint style="success" %}
**和后端的联系**

参数在<strong>逻辑综合阶段</strong>完成静态求值与展开，不同参数化的实例将生成截然不同的门级电路规模（综合工具常以参数后缀区分生成的网表模块名）。

{% endhint %}

## 模块实例化与层次结构

大型系统通过层级化<strong>实例化</strong>（instantiation）由子模块组装而成。以下用两个半加器例化构建全加器：

``` verilog
module top (
    input  wire x, y, z,
    output wire sum, carry
);
    wire s1, c1, c2;                // 模块内部的连线
    half_adder u_ha0 (.a(x),  .b(y), .s(s1),  .c(c1));
    half_adder u_ha1 (.a(s1), .b(z), .s(sum), .c(c2));
    assign carry = c1 | c2;
endmodule
```

  - `half_adder` 为<strong>模块定义名</strong>（类似单元模板类型），`u_ha0`、`u_ha1` 为同一模块的两个独立<strong>实例名</strong>；

  - `.a(x)` 为<strong>按端口名映射</strong>连接，可避免位置映射错接。

![](assets/s0-05-verilog-8.svg)

*图 5.8　上：两个半加器实例搭成全加器。下：同一设计的层次树（hierarchy）*

### 层次名：时序报告路径解析

综合与 STA 工具采用斜杠 `/` 串联各层实例名构成<strong>层次名</strong>（hierarchical name）。例如时序报告中的引脚名：

    u_core/u_alu/sum_q_reg_3_/D

解析方法为：顶层下实例 `u_core` $$\to$$ 子实例 `u_alu` $$\to$$ 由信号 `sum_q` 第 3 比特综合出的触发器（工具常添加 `_reg` 及位下标后缀）的数据输入端 `D`，据此可反查至 RTL 中 `sum_q` 的赋值源码。

## 三个完整的例子

以下通过三个典型完整模块串联上述语法与硬件电路映射关系。

### 例一：半加器（纯组合逻辑）

就是第 5.3 张图里的那个。要点只有一个：<strong>只有 `assign`、没有时钟的模块，是纯组合逻辑</strong>，在时序报告里不会单独成为路径的起点或终点，它只是路径中间的一段。

### 例二：4 位计数器（时序逻辑）

``` verilog
module counter (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       en,
    output reg  [3:0] cnt
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            cnt <= 4'd0;          // 复位：清零
        else if (en)
            cnt <= cnt + 4'd1;    // 使能：加 1
        // 都不满足：cnt 保持不变
    end
endmodule
```

拆成电路：

1.  `cnt` 在 `posedge clk` 块里赋值，是 4 位 `reg` $$\Rightarrow$$ <strong>4 个带异步复位的触发器</strong>；

2.  `cnt + 4’d1` $$\Rightarrow$$ 一个 <strong>4 位加 1 电路</strong>；

3.  `else if (en)` 省略了 `else`：`en=0` 时保持原值 $$\Rightarrow$$ 在触发器输入端生成 2 选 1 <strong>MUX</strong>，`en=1` 选加 1 结果，`en=0` 反馈回自身原值；

4.  `rst_n` 接到触发器的复位端。

![](assets/s0-05-verilog-9.svg)

*图 5.9　4 位计数器的电路：触发器 + 加 1 + MUX。图中每根粗线都是 4 位宽*

![](assets/s0-05-verilog-10.svg)

*图 5.10　计数器波形：`rst_n` 释放后，每个上升沿加 1；`en=0` 的两个周期里保持不变*

读波形时注意：`cnt` 的变化总是<strong>紧跟在 clk 的上升沿之后</strong>，因为它是触发器的输出。在第一个上升沿处 `rst_n` 仍为 0，所以 `cnt` 保持 0。

这个电路里最长的时序路径是：`cnt` 触发器 $$\to$$ 加 1 电路 $$\to$$ MUX $$\to$$ `cnt` 触发器自己的 `D` 端。起点和终点是同一组触发器，这很常见。

### 例三：两级流水线

将长组合逻辑插入寄存器划分为两个时钟周期执行：

``` verilog
module pipe2 #(
    parameter W = 8
) (
    input  wire         clk,
    input  wire [W-1:0] a,
    input  wire [W-1:0] b,
    input  wire [W-1:0] c,
    output reg  [W-1:0] y
);
    reg [W-1:0] sum_q;     // 第 1 级的结果
    reg [W-1:0] c_q;       // c 也要跟着延迟一拍

    always @(posedge clk) begin
        sum_q <= a + b;            // 第 1 级：做加法
        c_q   <= c;                // c 打一拍，和 sum_q 对齐
        y     <= sum_q ^ c_q;      // 第 2 级：做异或
    end
endmodule
```

三条非阻塞赋值都在同一个 `posedge clk` 块里，所以 `sum_q`、`c_q`、`y` 都是触发器。注意 `y <= sum_q ^ c_q` 用的是 `sum_q` 的<strong>旧值</strong>（上一拍算好的），这正是流水线需要的。

![](assets/s0-05-verilog-11.svg)

*图 5.11　两级流水线：中间的 `sum_q`、`c_q` 把一条长路径切成了两段*

#### 算例：流水线切分前后的时序对比

设时钟周期 $$T = 1.25\,\text{ns}$$（800 MHz，对应 `tensor_slice` 目标频率），各单元延迟取示意数值：$$t_{cq} = 0.10\,\text{ns}$$，$$t_{su} = 0.05\,\text{ns}$$，8 位加法器 $$0.90\,\text{ns}$$，异或门 $$0.40\,\text{ns}$$。

<strong>不切</strong>（`y <= (a + b) ^ c;` 一拍做完）： 

$$
0.10 + 0.90 + 0.40 + 0.05 = 1.45\,\text{ns} > 1.25\,\text{ns},\qquad \text{slack} = 1.25 - 1.45 = -0.20\,\text{ns}\quad\text{✗}
$$

<strong>切成两级</strong>： 

$$
\begin{aligned}
\text{第 1 级：}& 0.10 + 0.90 + 0.05 = 1.05\,\text{ns},\quad \text{slack} = +0.20\,\text{ns}\quad\text{✓}\\
\text{第 2 级：}& 0.10 + 0.40 + 0.05 = 0.55\,\text{ns},\quad \text{slack} = +0.70\,\text{ns}\quad\text{✓}
\end{aligned}
$$

代价：<strong>增加 $$2W = 16$$ 个触发器</strong>（`sum_q` 与 `c_q`），且输出 `y` 延迟一拍，所有下游相关逻辑均须同步调整。因此增加流水线级必须由前端修改 RTL，后端无法直接在门级网表中任意插入寄存器级。

![](assets/s0-05-verilog-12.svg)

*图 5.12　流水线的波形：每拍都能进一组新数据（吞吐不变），但每组的结果要晚两个上升沿才出现在 y 上*

## 可综合与不可综合

Verilog 最初面向行为级仿真设计，部分语法构造仅用于 testbench 激励与调试，无法映射为物理标准单元电路：

| 语法构造                       | 综合工具处理方式                                                  |
| :------------------------- | :-------------------------------------------------------- |
| `#10 a = 1;`（延时控制）         | 直接忽略。真实物理延迟由门特性与互连 RC 决定，不可由 RTL 延时语法指定                   |
| `initial begin ... end`    | ASIC 综合通常忽略或报错（芯片上电状态不确定，必须依赖复位）；部分 FPGA 流程支持初始化 BRAM/寄存器 |
| `$display`、`$finish` 等系统任务 | 仅用于仿真输出与终止控制，综合阶段忽略                                       |
| `real` 浮点类型                | 不可综合（硬件浮点运算须自行按 IEEE-754 位宽拆分逻辑实现）                        |
| 边界非常数的 `while` 循环          | 不可综合；边界为静态常数的 `for` 循环可综合，在综合时空间展开为多份并行或串联电路              |
| `a * b`、`a / b`            | `*` 可综合但消耗大面积乘法器；变量除法 `/` 与取模 `%` 通常禁止或综合出极深组合逻辑          |

{% hint style="danger" %}
**常见误区**

<strong>`for` 循环在硬件综合时执行空间展开，而非时间迭代。</strong> `for (i = 0; i < 32; i = i + 1) sum = sum + x[i];` 会展开为 32 个串联加法器，构成极深的组合逻辑关键路径。

{% endhint %}

## 导致后端 PPA 恶化的 RTL 写法

本节汇总功能仿真正确但会在综合、STA 与布局布线阶段引发严重问题的典型 RTL 编码模式。

### 非预期锁存器推断

``` verilog
always @(*) begin
    if (en)
        q = d;
    // 缺少 else 分支
end
```

当 `en = 0` 时未对 `q` 赋值，按 Verilog 语义必须保持上一状态值。组合逻辑无状态保存能力，因此综合工具被迫推断出<strong>锁存器</strong>（latch）：`en = 1` 时透明，`en = 0` 时保持。

![](assets/s0-05-verilog-13.svg)

*图 5.13　锁存器：en=1 时 q 跟着 d 走，en=0 时保持最后的值*

锁存器对后端流程的主要负面影响：

  - <strong>STA 时序分析复杂度激增</strong>：锁存器在使能有效窗口内允许数据穿越，STA 必须执行时间借用（time borrowing）分析，时序收敛与路径追踪难度远高于边沿触发器；

  - <strong>毛刺敏感与功能隐患</strong>：无意推断的锁存器其使能端 `en` 通常由组合逻辑驱动，易受毛刺干扰导致错误锁存；

  - <strong>DFT 可测性设计受限</strong>：扫描链（scan chain）主要针对触发器插入，非预期锁存器会降低故障覆盖率并增加扫描测试规则违例。

修法很简单：<strong>让每条路径都给它赋值</strong>。要么补上 `else`，要么在块开头先给一个默认值：

``` verilog
always @(*) begin
    q = 8'd0;        // 先给默认值
    if (en)
        q = d;       // 条件满足再覆盖
end
```

`case` 也一样：要么覆盖所有取值，要么写 `default`。

{% hint style="success" %}
**和后端的联系**

定位设计中隐含锁存器的两种方法：

1.  在 RTL 阶段使用静态 lint 工具（如 Verilator）提前检出（见本章动手试试）；

2.  检索综合日志。Synopsys DC 读入 RTL 时会为每个 `always` 块输出 Inferred memory devices 表格，其中 `Type` 列明确标注 `Flip-flop` 或 `Latch`，在日志中执行 `grep Latch` 即可定位（第 6 章详述）。

{% endhint %}

### 过长的组合逻辑链

``` verilog
// 一拍之内把 16 个 32 位数加起来
always @(posedge clk) begin
    total <= x0 + x1 + x2 + x3 + x4 + x5 + x6 + x7
           + x8 + x9 + x10 + x11 + x12 + x13 + x14 + x15;
end
```

该语句综合出 15 个 32 位加法器；即便综合工具按树平衡重组（第 2 章），在两级触发器之间仍串联至少 $$\log_2 16 = 4$$ 层加法器，在 800 MHz 时钟频率下难以满足 setup 约束。

![](assets/s0-05-verilog-14.svg)

*图 5.14　过长的组合逻辑：橙色每块代表一级逻辑。切成两段后，每段都在一个周期以内*

工程上常用<strong>逻辑级数</strong>（logic levels，两个触发器之间串了多少个门）来提前发现这种问题。比如 curryGPU 项目自己的 ASIC 流程里，`impl/asic/sta_modules.py` 有一个 `–max-levels` 选项，用来给每个终点的逻辑级数设预算，超了就报出来；它在脚本里的默认值是 40，而 `rtl/Makefile` 的 `sm-synth` 目标调用流程时传的是 `SYNTH_MAX_LEVELS ?= 20`。

### 大扇出信号

<strong>扇出</strong>（fanout）指单个驱动单元输出端直接连接的负载引脚总数。以下例中的单比特暂停信号 `stall_q` 为例：

``` verilog
reg stall_q;                         // 1 位流水线暂停信号
always @(posedge clk) begin
    for (i = 0; i < 1024; i = i + 1)
        if (!stall_q) data_q[i] <= data_d[i];   // 驱动 1024 个使能负载
end
```

`stall_q` 的单一触发器输出必须同时驱动 1024 个 MUX 选择端。由 RC 延迟模型 $$t_{pd} \approx 0.69\,R_{\text{on}} C_L$$（$$C_L = \sum C_{\text{in}} + C_{\text{wire}}$$），扇出 1024 对应巨大的并联栅极电容与长互连线电容，导致驱动延迟与信号转换时间（slew）急剧恶化。

![](assets/s0-05-verilog-15.svg)

*图 5.15　大扇出网络的缓冲树综合：左为单级高负载直接驱动，右为插入多级缓冲器树分担各级 RC 负载，代价为引入 $$\log_k N$$ 级缓冲延迟与额外面积*

物理实现工具会自动插入缓冲器树（buffer tree）分担负载：若每级缓冲器扇出限制为 $$k=4$$，扇出 $$N=1024$$ 需要 $$\log_4 1024 = 5$$ 级缓冲器。各级缓冲器的本征延迟累加后会直接计入该信号路径的总延迟，导致关键路径时序违例。

RTL 常用缓解措施为<strong>寄存器复制</strong>（register duplication）：将 `stall_q` 在 RTL 中显式复制为 8 个同值触发器副本，每个副本仅驱动 128 个局部负载并就近布局。复位、流水线暂停及全局使能信号是最常见的高扇出网络。

### 超宽 case / MUX 树

``` verilog
// 从 64 个 32 位寄存器中按 6 位地址读出（典型寄存器堆读口）
always @(*) begin
    rdata = regs[raddr];     // raddr 为 6 位
end
```

该单行赋值等价于 32 位宽的 64 选 1 MUX。若按二选一 MUX 树实现，每位需 63 个 MUX2、共 6 级逻辑，32 位合计 $$63 \times 32 = 2016$$ 个 MUX2；同时 `raddr` 的每位地址信号均具有极高扇出。

![](assets/s0-05-verilog-16.svg)

*图 5.16　`regs[raddr]` 综合对应的多路选择树（图中以 8 选 1、1 位宽为例）*

### 用寄存器堆代替 SRAM

若将上述数组扩展至 4096 项 $$\times$$ 128 位：

``` verilog
reg [127:0] mem [0:4095];          // 4096 x 128 位 = 524288 位
always @(posedge clk) begin
    if (we) mem[waddr] <= wdata;   // 写
    rdata_q <= mem[raddr];         // 读
end
```

虽然语法完全合法且仿真正确，但综合工具会将其展开为超过 52 万个触发器，外加 128 位宽 4096 选 1 读 MUX 树与 12-4096 写使能译码器，导致芯片面积与布线拥塞灾难性恶化。大容量片上存储必须例化由存储器编译器生成的 <strong>SRAM 宏单元</strong>（6T 位单元密度远高于二十余管静态触发器）。

![](assets/s0-05-verilog-17.svg)

*图 5.17　大容量存储的两种实现对比：标准单元触发器阵列（左）与全定制版图 SRAM 宏单元（右，非按实际比例）*

{% hint style="success" %}
**和后端的联系**

存储器用寄存器还是 SRAM，对后端影响巨大：面积、功耗、布线拥塞都会差很多；寄存器堆的读 MUX 往往又是关键路径。SRAM 宏单元在布局规划时要单独摆放（见《布局规划 Floorplan》一章）。小容量的（几十到几百位）用寄存器很正常，大容量的就要和前端确认能不能换成 SRAM。具体分界点取决于工艺和库，没有通用数字。

{% endhint %}

## 读懂真实 RTL：curryGPU 里的两个小模块

现在拿项目里的真实代码来练手。下面的代码都来自 curryGPU 仓库里的 RTL 源码目录 `rtl/rtl/src/`（仓库根目录是 `/home/duanzhenwei/currygpu`）。

### 案例一：信用计数器 `credit_counter.v`

该模块用于 GPU 片上总线信用（credit）流控：发送端维护一个初始化为下游缓存深度 `DEPTH` 的信用计数器；每发送一笔请求（`send_i=1`）使可用信用减 1，下游释放一笔缓存并归还信用（`credit_return_i=1`）使计数加 1；计数归零时 `have_credit_o` 拉低，阻止上游继续发送以防止下游队列溢出。

原文件的端口声明包含大量对齐空格，且输出 `cnt_o` 的位宽表达式与 `CNT_W` 相同；以下保留主体逻辑并精简排版：

``` verilog
module credit_counter #(
    parameter [31:0] DEPTH = 1
) (
    input  clk_i,
    input  rst_ni,
    input  send_i,
    input  credit_return_i,
    output wire have_credit_o,
    output wire [/* 与 CNT_W 相同的表达式 */ - 1:0] cnt_o
);
    localparam [31:0] CNT_W = (DEPTH < 1 ? 0 :
        DEPTH < 2 ? 1 :
        DEPTH < 4 ? 2 :
        DEPTH < 8 ? 3 :
        /* ...... 一直写到 ...... */
        DEPTH < 65536 ? 16 : 17);
    localparam [CNT_W - 1:0] FULL_CNT = DEPTH[CNT_W - 1:0];

    reg [CNT_W - 1:0] cnt_q;

    assign have_credit_o = cnt_q != {CNT_W {1'b0}};
    assign cnt_o = cnt_q;

    always @(posedge clk_i or negedge rst_ni)
    begin
        if (!rst_ni)
            cnt_q <= FULL_CNT;
        else
            case ({send_i, credit_return_i})
                2'b10: cnt_q <= cnt_q - 1'b1;
                2'b01: cnt_q <= cnt_q + 1'b1;
                default: cnt_q <= cnt_q;
            endcase
    end

endmodule
```

逐段读：

  - <strong>命名规范</strong>：`_i` 为输入，`_o` 为输出，`rst_ni` 为低有效异步复位输入，`cnt_q` 后缀 `_q` 标识触发器输出（与 lowRISC 编码规范一致）。

  - <strong>参数 `DEPTH`</strong>：下游队列深度 / 初始信用总数，在模块例化时指定。

  - <strong>`CNT_W`</strong>：条件链计算表示 `DEPTH` 所需的最小二进制位宽（如 `DEPTH = 6` 时满足 `DEPTH < 8`，得 3 位，$$6 = 110_2$$）。其为 `localparam`，综合时静态展开求值，不产生硬件电路。

  - <strong>`FULL_CNT`</strong>：异步复位初始值，等于满额信用计数 `DEPTH`。

  - <strong>`assign have_credit_o = cnt_q != 0`</strong>：非零比较器（等价于对 `cnt_q` 所有比特求逻辑或）。

  - <strong>`always` 块</strong>：`posedge clk_i or negedge rst_ni` 综合为 `CNT_W` 个带异步复位的 D 触发器，复位时装载 `FULL_CNT`。

  - <strong>`case ({send_i, credit_return_i})`</strong>：将两位握手信号拼接后分情况处理：仅发送（`10`）减 1；仅归还（`01`）加 1；同时收发（`11`）或均无效（`00`）进入 `default` 分支保持不变。

![](assets/s0-05-verilog-18.svg)

*图 5.18　`credit_counter` 对应的电路：可加可减的计数器与非零比较器*

这个模块在项目里怎么被用？在 `exec_mem_issue.v` 第 1828 行可以找到一次例化：

``` verilog
credit_counter #(.DEPTH(TQ_CREDITS)) u_credit_counter_tq(
    .clk_i           ( clk_i                 ),
    .rst_ni          ( rst_ni                ),
    .send_i          ( tq_send               ),
    .credit_return_i ( tmem_req_io_tq_credit ),
    .have_credit_o   ( tq_have_credit        ),
    .cnt_o           ( tq_credit_cnt         )
);
```

`#(.DEPTH(TQ_CREDITS))` 改掉了参数，`u_credit_counter_tq` 是实例名，后面就是按名字连接的端口。如果将来时序报告里出现 `.../u_credit_counter_tq/cnt_q_reg_...`，你就知道它对应的是这几十行代码。

### 案例二：有意的锁存器 `tensor_clk_gate.v`

尽管普通数据路径应避免锁存器，但时钟门控单元（clock gating）是有意使用电平敏感锁存器的经典结构：

``` verilog
reg en_l;

always @(*)
begin
    if (!clk_i)
        en_l = en_i;      // 时钟为低时透明，为高时保持
end

assign gclk_o = clk_i && en_l;
```

`if` 缺少 `else` 分支，因此综合出锁存器 `en_l`（后缀 `_l` 显式标明 latch）。此处采用低电平透明锁存器在 `clk_i=0` 期间采样 `en_i` 并在 `clk_i=1` 期间保持稳定，防止与门直接门控产生毛刺。实际工艺实现时后端通常期望映射到标准单元库的<strong>集成时钟门控单元</strong>（ICG）。

在项目的综合日志 `.eda_staging/tensor_slice_out/dc/dc.log` 里，DC 为这个模块打印了：

    Inferred memory devices in process
        in routine tensor_clk_gate line 21 in file
            '/job/work/src/rtl/tensor_clk_gate.v'.
    ===========================================================================
    |    Register Name    | Type  | Width | Bus | MB | AR | AS | SR | SS | ST |
    ===========================================================================
    |  GATE_GEN.en_l_reg  | Latch |   1   |  N  | N  | N  | N  | -  | -  | -  |
    ===========================================================================

整个日志里 `Type` 为 `Latch` 的只有这一行，其余全是 `Flip-flop`。这正是我们希望看到的：<strong>唯一的锁存器是设计者有意放的</strong>。

{% hint style="info" %}
**案例：香山处理器与机器生成的 Verilog**

香山（XiangShan）是中国科学院计算技术研究所主导的开源高性能 RISC-V 处理器，采用基于 Scala 的硬件构造语言 Chisel 编写，通过 `make verilog` 在 `build/rtl/` 目录下生成 `.sv` 网表输入文件（例如 `build/rtl/XSTop.sv`）。

公开资料显示，其第一代雁栖湖架构采用台积电 28 nm 工艺（2021 年流片，目标主频 1.3 GHz，2022 年报道运行 Linux），第二代南湖架构采用中芯国际 14 nm 工艺，目标频率 2 GHz。

在大型工业项目（包括自动生成的 RTL）中，代码常包含规整的位宽宏展开与机器命名格式，但本章基于 `always` 块类型、`if`/`case` 控制分支与位宽规模的硬件电路映射分析方法完全通用。

来源：XiangShan GitHub 仓库 README（github.com/OpenXiangShan/XiangShan）；公开技术报道（2021–2022）。

{% endhint %}

{% hint style="info" %}
**案例：lowRISC 编码规范与 Ibex / OpenTitan**

Ibex 是 lowRISC 维护的开源 32 位 RISC-V CPU 核，采用 SystemVerilog 编写，并应用于 OpenTitan 开源安全芯片项目。Ibex 要求代码严格遵循 lowRISC Verilog 编码规范（`VerilogCodingStyle.md`），核心条款与本章直接对应：

  - 禁用非预期锁存器，通用存储统一使用触发器；确有需要时必须使用 SystemVerilog 的 `always_latch` 显式声明；

  - 时序逻辑必须使用非阻塞赋值（`<=`），组合逻辑必须使用阻塞赋值（`=`），禁止在同一过程块内混用；

  - 推荐采用 `always_comb` 与 `always_ff` 替代 `always @(*)`，由工具在编译期强制校验是否意外推断出锁存器或触发器；

  - 信号命名约定：`_i`/`_o` 分别表示输入/输出，`_q` 表示寄存器输出，`_d` 表示寄存器下一状态，`_n` 表示低有效；时钟信号以 `clk` 为前缀。

此类命名与结构规范使后端工程师在阅读综合网表及 STA 报告（如 `*_q_reg*`）时可直接定位对应 RTL 寄存器与数据通路。

来源：github.com/lowRISC/ibex（README）；github.com/lowRISC/style-guides（VerilogCodingStyle.md）。

{% endhint %}

{% hint style="success" %}
**动手试试**

使用 Verilator 对 RTL 执行静态代码检查（lint）：在不执行仿真的前提下，数秒内即可完成可综合隐患排查。

<strong>1.</strong> 将第 5.11.1 节缺少 `else` 分支的代码补全模块端口（输入 `en`、8 位 `d`，输出 8 位 `reg q`）后保存为 `latch_bad.v`，执行：

``` bash
verilator --lint-only -Wall latch_bad.v
```

`–lint-only` 指定仅检查语法与风格而不生成仿真模型，`-Wall` 启用全部警告。在 Verilator 5.026 上的输出节选（长行做排版折行）：

    %Warning-LATCH: latch_bad.v:6:5: Latch inferred for signal 'q'
      (not all control paths of combinational always assign a value)
      : ... Suggest use of always_latch for intentional latches
    %Error: Exiting due to 1 warning(s)

工具精确定位到第 6 行的组合 `always` 块未覆盖全部控制路径。

<strong>2.</strong> 在块首补充默认赋值 `q = 8’d0;` 后重新运行，警告消除。

<strong>3.</strong> 对时序块中使用阻塞赋值的代码执行上述检查，工具将输出 `%Warning-BLKSEQ: ... Blocking assignment ’=’ in sequential logic process`。

<strong>4.</strong> 检查项目实际 RTL 文件：

``` bash
verilator --lint-only -Wall rtl/rtl/src/credit_counter.v    # 无警告通过
verilator --lint-only -Wall rtl/rtl/src/tensor_clk_gate.v   # 报告 LATCH
```

第二个文件报出 `LATCH` 对应案例二中有意设计的时钟门控锁存器；lint 工具仅能定位锁存器推断，是否为预期电路结构仍需结合上下文工程判定。

{% endhint %}

## 常见误区

{% hint style="danger" %}
**常见误区**

1.  <strong>`reg` 声明即生成寄存器</strong>：错误。综合为触发器还是组合逻辑完全取决于所在 `always` 块的敏感列表。

2.  <strong>代码文本简短即硬件面积较小</strong>：错误。`a * b` 仅占一个字符但会综合出数千个门；`{a, b}` 拼接表达式仅改变线网索引，不产生任何逻辑门。

3.  <strong>`if` 语句仅实现单分支硬件</strong>：错误。硬件中所有分支组合逻辑同时存在且并发求值，末级由 MUX 选通。

4.  <strong>`for` 循环在硬件中分拍串行迭代</strong>：错误。可综合的常数边界 `for` 循环在综合时空间展开为多份并行或级联逻辑链。

5.  <strong>功能仿真通过即意味着后端无隐患</strong>：错误。非预期锁存器、过深组合逻辑链、高扇出网络与大容量寄存器堆均可通过行为级仿真，但会在综合、STA 与布局布线阶段导致 PPA 严重恶化。

6.  <strong>网表中的所有锁存器均须消除</strong>：错误。时钟门控（ICG）等专用结构有意使用低电平透明锁存器防止毛刺，需结合具体模块功能区分判定。

{% endhint %}

{% hint style="info" %}
**本章小结**

1.  RTL 描述寄存器及寄存器间的并发组合逻辑网络；阅读 RTL 时须始终将其映射为触发器、组合逻辑门与 MUX 拓扑。

2.  `assign` 与完备的 `always @(*)` 综合为组合逻辑；`always @(posedge clk)` 中赋值的每比特综合为 D 触发器；`reg` 仅是语法声明。

3.  严格遵守时序逻辑用 `<=`、组合逻辑用 `=` 且不混用的规范，避免寄存器链塌缩与仿真竞争。

4.  `if`/`case` 综合为并行多路选择结构，而长 `if-else-if` 链生成串行优先级链；参数化与实例化形成网表层次名。

5.  延时控制、`initial`、系统任务等不可综合语法仅限 testbench 使用；常数 `for` 循环展开为多份实体电路。

6.  后端高危 RTL 模式包括：非预期锁存器、过深组合链、大扇出网络、超宽 MUX 树以及以触发器阵列实现大容量存储。

{% endhint %}

## 练习

1.  画出下面代码对应的电路，并说明它是组合逻辑还是时序逻辑：
    
    ``` verilog
    always @(*) begin
        if (sel) y = a & b;
        else     y = a | b;
    end
    ```

2.  下面的代码会不会生成锁存器？如果会，怎么改？
    
    ``` verilog
    always @(*) begin
        case (op)            // op 是 2 位
            2'b00: r = x + y;
            2'b01: r = x - y;
            2'b10: r = x & y;
        endcase
    end
    ```

3.  下面想写一个三级移位寄存器。实际综合出几个触发器？`q3` 和 `d` 是什么关系？怎么改？
    
    ``` verilog
    always @(posedge clk) begin
        q1 = d;
        q2 = q1;
        q3 = q2;
    end
    ```

4.  （规模与计数）`pipe2` 用参数 `W = 16` 例化时，共生成多少个触发器？`credit_counter` 用参数 `DEPTH = 6` 例化时，`cnt_q` 位宽与复位值各是多少？若 `send_i` 连续为 1 而从不归还信用，经过几个时钟沿后 `have_credit_o` 变为 0？

5.  （时序计算）某路径参数为：触发器 clk$$\to$$Q 延迟 $$0.10\,\text{ns}$$，组合逻辑延迟 $$1.50\,\text{ns}$$，建立时间 $$0.05\,\text{ns}$$，目标频率 800 MHz。(a) 当前 slack 为多少？(b) 若在组合逻辑正中点插入一级流水线寄存器，划分后的两段 slack 各为多少？(c) 插入流水线需付出哪些代价？以上均为示意数字。

6.  时序报告中某条路径的终点引脚为 `u_mem/u_credit_counter_tq/cnt_q_reg_1_/D`。请解析其对应的 RTL 对象及源码查找位置。

## 练习答案与讲解

1.  <strong>组合逻辑</strong>（`always @(*)` 且所有控制路径均对 `y` 赋值）。硬件电路由一个与门计算 `a & b`、一个或门计算 `a | b` 以及一个 2 选 1 MUX 组成，`sel=1` 选通与门输出，`sel=0` 选通或门输出。与门与或门实体并发存在并持续求值（见图 5.6）。该块等价于连续赋值 `assign y = sel ? (a & b) : (a | b);`。

2.  <strong>会生成锁存器</strong>。`op` 为 2 位信号，共有 4 种组合，但 `case` 仅覆盖 3 种情况；当 `op = 2’b11` 时 `r` 未被赋值而须保持原值，综合出锁存器，Verilator 会报 `LATCH` 警告。修复方法如下：
    
      - 在 `case` 末尾补充 `default: r = x | y;`（或清零 `0`）；
    
      - 在 `case` 语句前先赋予默认值 `r = 0;`。
    
    即使系统协议保证了 `op` 不会取到 `2’b11`，综合工具仍严格按 RTL 语义推断电路，因此组合逻辑中的 `case` 必须始终包含 `default` 分支。

3.  由于使用阻塞赋值，`q1 = d` 立即更新 `q1`，导致 `q2 = q1` 与 `q3 = q2` 均直接采样当前周期的 `d`，预期 3 级移位退化为 1 级并联。综合后 `q3` 实现为输入接 `d` 的单级触发器，`q1`、`q2` 若无外部扇出则被优化裁除，每比特仅保留 <strong>1 个</strong>触发器。修复方法为将所有赋值替换为非阻塞赋值 `<=`，形成 3 级串行触发器（Verilator `-Wall` 会对三行阻塞赋值各报一次 `BLKSEQ`）。

4.  `pipe2`（`W=16`）：`sum_q`、`c_q` 与 `y` 三个寄存器各 16 位，共计 $$3 \times 16 = 48$$ 个触发器（`a`、`b`、`c` 为输入端口，不计入触发器）。
    
    `credit_counter`（`DEPTH=6`）：`CNT_W` 条件链中 `6 < 8` 率先成立，故 `CNT_W = 3`，`cnt_q` 为 3 位；复位初值 `FULL_CNT = 6`（二进制 `110`）。复位释放后每拍仅发送不归还，按 `2’b10` 分支逐拍减 1：$$6 \to 5 \to 4 \to 3 \to 2 \to 1 \to 0$$，共经过 <strong>6 个上升沿</strong>后 `cnt_q` 归零，`have_credit_o` 变为 0。（正常流控下发送方检测到 `have_credit_o = 0` 后即停止发送，不会下溢回绕至 7。）

5.  时钟周期 $$T = 1/800\,\text{MHz} = 1.25\,\text{ns}$$。
    
    1.  到达时间 $$0.10 + 1.50 = 1.60\,\text{ns}$$，要求时间 $$1.25 - 0.05 = 1.20\,\text{ns}$$，slack $$= 1.20 - 1.60 = -0.40\,\text{ns}$$，时序违例。
    
    2.  组合逻辑对半划分，每段延迟 $$0.75\,\text{ns}$$。两段各自到达时间均为 $$0.10 + 0.75 = 0.85\,\text{ns}$$，slack $$= 1.20 - 0.85 = +0.35\,\text{ns}$$，均满足时序。新插入的流水线寄存器引入了额外 $$0.10\,\text{ns}$$ 的 clk$$\to$$Q 与 $$0.05\,\text{ns}$$ 的建立时间，使总数据延迟增加 $$0.15\,\text{ns}$$。
    
    3.  主要代价包括：(1) 面积与动态/时钟功耗随寄存器位宽增加而上升；(2) 输出结果延迟增加一个时钟周期，下游接收逻辑须同步修改（若原路径包含反馈环路如计数器，直接插入流水线寄存器会改变算法功能）；(3) 须修改 RTL 并重新执行功能验证。
    
    4.  注：实际电路受限于组合逻辑边界与中间信号位宽，通常无法实现精确等分划分。

6.  按斜杠分层解析：顶层子实例 `u_mem` 内部例化了实例 `u_credit_counter_tq`  
    （对应 `credit_counter` 模块）；`cnt_q_reg_1_` 为综合工具由寄存器信号 `cnt_q` 第 1 比特生成的触发器；`D` 为其数据输入端。该端点直接对应 `credit_counter.v` 中 `cnt_q <= ...` 过程块，输入逻辑为加 1/减 1/保持三选一多路器；进一步在 `u_mem` 对应模块中追踪 `send_i` 与 `credit_return_i` 驱动源即可定位整条路径（题目中 `u_mem` 为示意命名，curryGPU 实际例化位于文件 `exec_mem_issue.v`）。

## 延伸阅读

  - lowRISC Verilog 编码规范：  
    <span><https://github.com/lowRISC/style-guides/blob/master/VerilogCodingStyle.md></span>

  - Verilator 警告说明（LATCH、BLKSEQ、COMBDLY 等）：<https://verilator.org/guide/latest/warnings.html>

  - Ibex RISC-V 核：<https://github.com/lowRISC/ibex>

  - 香山开源处理器：<https://github.com/OpenXiangShan/XiangShan>

  - Clifford E. Cummings, Nonblocking Assignments in Verilog Synthesis, Coding Styles That Kill\!, SNUG 2000（阻塞与非阻塞赋值经典文献）。
