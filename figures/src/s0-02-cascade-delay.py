# 基于 Nangate45 OpenSTA 实测数据 (examples/results/01_stdcell_delay/summary.txt)
# 绘制两级反相器级联在不同驱动组合下的分段延迟对比图
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import font_manager

font_manager.fontManager.addfont("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc")
plt.rcParams["font.family"] = "Noto Sans CJK JP"

fig, axes = plt.subplots(1, 2, figsize=(9.2, 3.8), constrained_layout=True)

# 场景 A: 负载 4 fF
labels_a = ["X1 -> X1", "X1 -> X8", "X1 -> X16", "X2 -> X8"]
u1_a = np.array([17.3, 42.8, 75.0, 28.8])
u2_a = np.array([11.0, 6.9, 3.4, 7.0])

# 场景 B: 负载 15 fF
labels_b = ["X1 -> X1", "X1 -> X8", "X2 -> X8", "X4 -> X8"]
u1_b = np.array([8.8, 42.8, 28.8, 21.4])
u2_b = np.array([43.6, 11.3, 10.6, 9.3])

for ax, labels, u1, u2, title in [
    (axes[0], labels_a, u1_a, u2_a, "(a) 负载 C_L = 4 fF（轻负载）"),
    (axes[1], labels_b, u1_b, u2_b, "(b) 负载 C_L = 15 fF（较重负载）"),
]:
    x = np.arange(len(labels))
    w = 0.52
    ax.bar(x, u1, w, label="门 1 延迟 (u1)", color="#4C78A8")
    ax.bar(x, u2, w, bottom=u1, label="门 2 延迟 (u2)", color="#F58518")
    tot = u1 + u2
    for xi, t in zip(x, tot):
        ax.text(xi, t + 1.5, f"{t:.1f} ps", ha="center", va="bottom", fontsize=8.5, fontweight="bold")
    ax.set_xticks(x)
    ax.set_xticklabels(labels, fontsize=8.5)
    ax.set_ylabel("级联总延迟 (ps)", fontsize=9)
    ax.set_ylim(0, max(tot) * 1.18)
    ax.set_title(title, fontsize=10)
    ax.grid(axis="y", linestyle="--", alpha=0.35)
    ax.legend(fontsize=8, loc="upper left")

from pathlib import Path
fig.savefig(Path(__file__).resolve().parent.parent / "s0-02-cascade-delay.pdf")
print("Generated figures/s0-02-cascade-delay.pdf")
