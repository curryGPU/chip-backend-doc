# 示意：布局后按 GCell 统计的布线需求/容量比（拥塞图）。数据为人工构造，仅用于说明热点常出现的位置
import numpy as np, matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import font_manager
from matplotlib.patches import Rectangle
font_manager.fontManager.addfont("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc")
plt.rcParams["font.family"] = "Noto Sans CJK JP"

W, H = 40, 30
y, x = np.mgrid[0:H, 0:W] + 0.5
rng = np.random.default_rng(1)
d = 0.55 + 0.08 * rng.standard_normal((H, W))
def blob(cx, cy, s, a):
    return a * np.exp(-((x - cx) ** 2 + (y - cy) ** 2) / (2 * s ** 2))
macros = [(0, 0, 12, 10), (0, 12, 12, 10), (28, 20, 12, 10)]   # (x, y, w, h)，单位 GCell
d += blob(6, 11, 2.2, 0.55)      # 两块宏单元之间的窄通道
d += blob(12.5, 22, 2.0, 0.45)   # 宏单元拐角
d += blob(27.5, 20, 2.0, 0.4)    # 宏单元拐角/引脚
d += blob(21, 8, 3.0, 0.45)      # 一团连线密集的逻辑（如 ROM、交叉开关）
for mx, my, mw, mh in macros:
    d[my:my + mh, mx:mx + mw] = np.nan
d[22:30, 0:12] = 0.5 + 0.05 * rng.standard_normal((8, 12))
fig, ax = plt.subplots(figsize=(7.2, 4.6), constrained_layout=True)
cmap = plt.get_cmap("RdYlGn_r").copy(); cmap.set_bad("#d9c2d9")
im = ax.imshow(d, origin="lower", cmap=cmap, vmin=0.3, vmax=1.3, extent=(0, W, 0, H))
for mx, my, mw, mh in macros:
    ax.add_patch(Rectangle((mx, my), mw, mh, fill=False, lw=1.2, ec="purple"))
    ax.text(mx + mw / 2, my + mh / 2, "SRAM", ha="center", va="center", fontsize=9, color="purple")
for (tx, ty), (px, py), t in [((15, 15), (7, 11), "①窄通道"), ((16, 26), (12.5, 22), "②拐角"),
                               ((19, 17.5), (27.5, 20), "③引脚密集"), ((27, 4), (21, 8), "④密集逻辑")]:
    ax.annotate(t, xy=(px, py), xytext=(tx, ty), fontsize=9, ha="left", va="center",
                arrowprops=dict(arrowstyle="->", color="k", lw=1),
                bbox=dict(boxstyle="round,pad=0.2", fc="white", ec="gray", alpha=0.95))
ax.set_xticks([]); ax.set_yticks([])
cb = fig.colorbar(im, ax=ax, shrink=0.9)
cb.set_label("布线需求 / 布线容量（示意）")
cb.ax.axhline(1.0, color="k", lw=1.5)
from pathlib import Path
fig.savefig(Path(__file__).resolve().parent.parent / "s5-01-congestion.pdf")
