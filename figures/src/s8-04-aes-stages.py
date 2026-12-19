# 基于 Nangate45 AES 实测数据 (examples/results/03_aes_pnr/) 绘制布局利用率对照与 DRC 收敛曲线图
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import font_manager

font_manager.fontManager.addfont("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc")
plt.rcParams["font.family"] = "Noto Sans CJK JP"

fig, axes = plt.subplots(1, 2, figsize=(9.6, 3.9), constrained_layout=True)

# 子图 (a): 三种利用率方案的 Core 面积、详细布线线长与 Iter-0 初始 DRC 对比（归一化或双轴）
labels = ["base\n(利用率 35.7%)", "balanced\n(利用率 66.8%)", "dense\n(利用率 83.3%)"]
x = np.arange(len(labels))
core_area_k = [52.79, 27.56, 21.73]      # 10^3 um^2
drt_wl_k = [222.95, 195.93, 178.37]      # 10^3 um
iter0_drc_k = [7.28, 8.69, 20.87]        # 10^3 个初始 DRC

ax1 = axes[0]
w = 0.28
b1 = ax1.bar(x - w/2, core_area_k, w, label="Core 面积 ($10^3\\,\\mu\\mathrm{m}^2$)", color="#4C78A8")
ax1_r = ax1.twinx()
b2 = ax1_r.bar(x + w/2, iter0_drc_k, w, label="详细布线 Iter-0 初始 DRC ($10^3$)", color="#E45756")

for bar, val in zip(b1, core_area_k):
    ax1.text(bar.get_x() + bar.get_width()/2, val + 1.0, f"{val:.1f}k", ha="center", va="bottom", fontsize=8)
for bar, val in zip(b2, iter0_drc_k):
    ax1_r.text(bar.get_x() + bar.get_width()/2, val + 0.4, f"{val:.1f}k", ha="center", va="bottom", fontsize=8)

ax1.set_xticks(x)
ax1.set_xticklabels(labels, fontsize=8.5)
ax1.set_ylabel("Core 面积 ($10^3\\,\\mu\\mathrm{m}^2$)", fontsize=9, color="#4C78A8")
ax1_r.set_ylabel("Iter-0 初始 DRC 违例数 ($10^3$)", fontsize=9, color="#E45756")
ax1.set_ylim(0, 65)
ax1_r.set_ylim(0, 25)
ax1.set_title("(a) 利用率提升：面积缩减与初始布线拥塞代价", fontsize=9.8)
ax1.grid(axis="y", linestyle="--", alpha=0.35)
lines1, labs1 = ax1.get_legend_handles_labels()
lines2, labs2 = ax1_r.get_legend_handles_labels()
ax1.legend(lines1 + lines2, labs1 + labs2, fontsize=7.8, loc="upper center")

# 子图 (b): 详细布线各迭代轮次残余 DRC 违例收敛曲线
ax2 = axes[1]
it_base = [0, 1, 2, 3, 4, 5]
drc_base = [7276, 3644, 3412, 195, 1, 0]
it_bal = [0, 1, 2, 3, 4, 5]
drc_bal = [8686, 4781, 4265, 573, 21, 0]
it_den = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
drc_den = [20871, 13829, 13099, 2941, 873, 225, 38, 19, 19, 0]

ax2.plot(it_base, drc_base, "o-", lw=1.8, color="#4C78A8", label="base (35.7% 利用率, 5轮归零)")
ax2.plot(it_bal, drc_bal, "s--", lw=1.8, color="#54A24B", label="balanced (66.8% 利用率, 5轮归零)")
ax2.plot(it_den, drc_den, "^-", lw=1.8, color="#E45756", label="dense (83.3% 利用率, 9轮归零)")
ax2.set_xlabel("TritonRoute 详细布线优化轮次", fontsize=9)
ax2.set_ylabel("残余 DRC 违例数", fontsize=9)
ax2.set_xticks(range(0, 10))
ax2.set_title("(b) 详细布线 DRC 违例收敛轨迹（实测）", fontsize=9.8)
ax2.grid(True, linestyle="--", alpha=0.35)
ax2.legend(fontsize=7.8, loc="upper right")

from pathlib import Path
fig.savefig(Path(__file__).resolve().parent.parent / "s8-04-aes-stages.pdf")
print("Generated figures/s8-04-aes-stages.pdf")
