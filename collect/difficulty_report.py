#!/usr/bin/env python3
"""评估某个任务对三端的区分度：轮间波动 vs 端间差距。

用法：
    python3 collect/difficulty_report.py --rounds 10 11 12
    python3 collect/difficulty_report.py --rounds 10 11 12 --tasks pytest-doctest-flags

判据（配合 AGENTS.md 的选任务标准）：
    1. 端间差距要明显大于轮间波动：min_gap_ratio / max_cv > 1 才算能分开；
    2. 两端的取值区间不重叠最理想（overlap=False）；
    3. 出现失败或超时，才谈得上正确性维度上的区分。
"""
import argparse
import csv
import os
import statistics as st

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLIENTS = ("opencode", "pi", "hermes")


def load(rounds):
    rows = []
    for r in rounds:
        path = os.path.join(ROOT, "results", f"tasks-r{r}.csv")
        if not os.path.exists(path):
            raise SystemExit(f"缺少 {path}")
        for row in csv.DictReader(open(path)):
            rows.append(row)
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rounds", type=int, nargs="+", required=True)
    ap.add_argument("--tasks", nargs="*", default=None)
    args = ap.parse_args()

    rows = load(args.rounds)
    tasks = args.tasks or sorted({r["project"] for r in rows})

    for task in tasks:
        print(f"\n=== {task}（{len(args.rounds)} 轮：{', '.join('r'+str(r) for r in args.rounds)}）===")
        stats = {}
        for client in CLIENTS:
            rs = [r for r in rows if r["project"] == task and r["client"] == client]
            if not rs:
                continue
            vals = [int(r["total_tokens"]) for r in rs]
            timeouts = sum(1 for r in rs if (r.get("timeout") or "0") == "1")
            fails = sum(1 for r in rs if r.get("success") != "True")
            cv = st.stdev(vals) / st.mean(vals) * 100 if len(vals) > 1 else 0.0
            stats[client] = dict(vals=vals, mean=st.mean(vals), cv=cv,
                                 lo=min(vals), hi=max(vals),
                                 timeouts=timeouts, fails=fails)
            print(f"  {client:9} 值={'/'.join(str(v) for v in vals):>26}  均值={st.mean(vals):>9,.0f}"
                  f"  CV={cv:>5.1f}%  区间=[{min(vals):,} , {max(vals):,}]"
                  f"  超时={timeouts} 失败={fails}")

        if len(stats) >= 2:
            pairs = []
            for i, a in enumerate(CLIENTS):
                for b in CLIENTS[i + 1:]:
                    if a in stats and b in stats:
                        gap = max(stats[a]["mean"], stats[b]["mean"]) / min(
                            stats[a]["mean"], stats[b]["mean"])
                        overlap = not (stats[a]["hi"] < stats[b]["lo"] or stats[b]["hi"] < stats[a]["lo"])
                        maxcv = max(stats[a]["cv"], stats[b]["cv"]) / 100
                        pairs.append((a, b, gap, overlap, gap / maxcv if maxcv else float("inf")))
            print("  端间对比：")
            for a, b, gap, overlap, sep in pairs:
                flag = "可区分" if sep > 1 and not overlap else ("勉强" if sep > 1 else "无法区分")
                print(f"    {a:9} vs {b:9} 均值比={gap:>4.2f}×  区间重叠={'是' if overlap else '否'}"
                      f"  差距/CV={sep:>4.2f}  → {flag}")


if __name__ == "__main__":
    main()
