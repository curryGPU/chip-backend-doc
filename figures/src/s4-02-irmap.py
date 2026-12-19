# 示意：均匀耗电的方形电源网格，两种供电方式下的静态 IR drop 分布（数值仅为示意）
import numpy as np, matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import font_manager
font_manager.fontManager.addfont("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc")
plt.rcParams["font.family"] = "Noto Sans CJK JP"

N = 41
def solve(fixed):
    v = np.zeros((N, N))                  # 以“压降”为未知量，供电点压降 = 0
    load = np.ones((N, N))                # 每个节点抽同样的电流（示意）
    for _ in range(6000):
        p = np.pad(v, 1, mode="edge")
        v = (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:] + load) / 4
        v[fixed] = 0
    return v

edge = np.zeros((N, N), bool); edge[0, :] = edge[-1, :] = edge[:, 0] = edge[:, -1] = True
bump = np.zeros((N, N), bool); bump[4::8, 4::8] = True
a, b = solve(edge), solve(bump)
scale = 60 / a.max()                      # 把四周供电时的最大压降定为 60 mV（示意）
fig, ax = plt.subplots(1, 2, figsize=(8.2, 3.6), constrained_layout=True)
for x, d, t in [(ax[0], a, "(a) 只从四周电源环供电"), (ax[1], b, "(b) 倒装凸点（三角）均匀分布在芯片表面")]:
    im = x.imshow(d * scale, cmap="inferno_r", vmin=0, vmax=60, origin="lower")
    x.set_title(t, fontsize=10); x.set_xticks([]); x.set_yticks([])
ys, xs = np.nonzero(bump)
ax[1].plot(xs, ys, "c^", ms=5, label="供电凸点")

cb = fig.colorbar(im, ax=ax, shrink=0.9); cb.set_label("静态 IR drop / mV（示意）")
from pathlib import Path
fig.savefig(Path(__file__).resolve().parent.parent / "s4-02-irmap.pdf")
print(a.max()*scale, b.max()*scale)
