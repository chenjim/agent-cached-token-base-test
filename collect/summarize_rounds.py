#!/usr/bin/env python3
"""把多轮 tasks-rN.csv 汇总成 summary，口径与 results/summary-3rounds.csv 一致。

用法：
    python3 collect/summarize_rounds.py --rounds 7 8 9
    python3 collect/summarize_rounds.py --rounds 7 8 9 --out results/summary-r7-9.csv

输出列：
    project, client, rounds,
    total_tokens_rN…, total_tokens_mean, total_tokens_median,
    cost_mean, cost_median, cache_hit_mean, wall_mean, wall_values
成本用 estimated_cost（三端同口径），总 token = prompt + output + reasoning。
"""
import argparse
import csv
import os
import statistics
import sys
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def load(round_no):
    path = os.path.join(ROOT, "results", f"tasks-r{round_no}.csv")
    if not os.path.exists(path) and round_no == 1:
        path = os.path.join(ROOT, "results", "tasks.csv")  # 第 1 轮沿用旧文件名
    if not os.path.exists(path):
        raise SystemExit(f"缺少 {path}")
    with open(path) as fh:
        return [r for r in csv.DictReader(fh)]


def num(row, key):
    v = (row.get(key) or "").strip()
    try:
        return float(v)
    except ValueError:
        return 0.0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rounds", type=int, nargs="+", required=True)
    ap.add_argument("--out", default=None)
    args = ap.parse_args()

    per = {r: defaultdict(dict) for r in args.rounds}  # round -> (proj,client) -> row
    keys = []
    for r in args.rounds:
        for row in load(r):
            if row.get("success") != "True":
                continue
            k = (row["project"], row["client"])
            per[r][k] = row
            if k not in keys:
                keys.append(k)

    out = args.out or os.path.join(
        ROOT, "results", f"summary-r{args.rounds[0]}-{args.rounds[-1]}.csv")
    cols = ["project", "client", "rounds"]
    cols += [f"total_tokens_r{r}" for r in args.rounds]
    cols += ["total_tokens_mean", "total_tokens_median", "cost_mean", "cost_median",
             "cache_hit_mean", "wall_mean", "wall_values"]

    rows = []
    for k in keys:
        present = [per[r][k] for r in args.rounds if k in per[r]]
        if not present:
            continue
        totals = [num(x, "total_tokens") for x in present]
        costs = [num(x, "estimated_cost") for x in present]
        hits = [num(x, "cache_hit_rate") for x in present]
        walls = [int(num(x, "wall_sec")) for x in present]
        row = {"project": k[0], "client": k[1], "rounds": len(present)}
        for r in args.rounds:
            row[f"total_tokens_r{r}"] = (
                int(num(per[r][k], "total_tokens")) if k in per[r] else "")
        row.update(
            total_tokens_mean=int(statistics.mean(totals)),
            total_tokens_median=int(statistics.median(totals)),
            cost_mean=round(statistics.mean(costs), 9),
            cost_median=round(statistics.median(costs), 9),
            cache_hit_mean=round(statistics.mean(hits), 2),
            wall_mean=int(statistics.mean(walls)),
            wall_values="/".join(str(w) for w in walls),
        )
        rows.append(row)

    with open(out, "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=cols)
        w.writeheader()
        w.writerows(rows)
    print(f"写入 {out}（{len(rows)} 行）")


if __name__ == "__main__":
    main()
