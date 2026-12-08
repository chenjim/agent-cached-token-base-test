"""生成容器内两批三轮的对比图（易档 r7-r9、难档 r10-r12）。

数据直接读 results/tasks-rN.csv，避免手抄。
"""
import csv
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import font_manager as fm

FONT = "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc"
fm.fontManager.addfont(FONT)
plt.rcParams["font.family"] = "WenQuanYi Zen Hei"
plt.rcParams["axes.unicode_minus"] = False
plt.rcParams["figure.dpi"] = 150

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "docs", "figures")
C = {"opencode": "#2f6f9f", "pi": "#c46a2f", "hermes": "#6b8f3a"}
CL = ["opencode", "pi", "hermes"]


def load(rounds):
    data = {}
    for r in rounds:
        path = os.path.join(ROOT, "results", f"tasks-r{r}.csv")
        for row in csv.DictReader(open(path)):
            key = (row["project"], row["client"])
            data.setdefault(key, []).append(int(row["total_tokens"]))
    return data


def panel(ax, data, tasks, title):
    width = 0.26
    for i, client in enumerate(CL):
        vals, errs, xs = [], [], []
        for j, task in enumerate(tasks):
            v = data.get((task, client), [])
            if not v:
                continue
            mean = sum(v) / len(v)
            vals.append(mean / 1000)
            errs.append([(mean - min(v)) / 1000, (max(v) - mean) / 1000])
            xs.append(j + (i - 1) * width)
        if not vals:
            continue
        ax.bar(xs, vals, width, label=client, color=C[client],
               yerr=list(zip(*errs)), capsize=3, error_kw={"lw": 1})
    ax.set_xticks(range(len(tasks)))
    ax.set_xticklabels([t.replace("pytest-", "pytest\n").replace("werkzeug-", "werkzeug\n") for t in tasks],
                       fontsize=8)
    ax.set_ylabel("总 token（千）")
    ax.set_title(title, fontsize=10)
    ax.grid(axis="y", alpha=0.25)


def main():
    easy = load([7, 8, 9])
    hard = load([10, 11, 12])
    fig, axes = plt.subplots(1, 2, figsize=(11.5, 4.4))
    panel(axes[0], easy, ["werkzeug", "pytest"], "易档任务（容器内 r7–r9 均值，误差线为范围）")
    panel(axes[1], hard, ["pytest-doctest-flags", "werkzeug-host-validate"],
          "难档任务（r10–r12 均值，误差线为范围）")
    axes[0].legend(fontsize=8)
    fig.tight_layout()
    path = os.path.join(OUT, "06-container-difficulty.png")
    fig.savefig(path, bbox_inches="tight")
    print(path)


if __name__ == "__main__":
    main()
