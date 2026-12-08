#!/usr/bin/env python3
"""把某一轮的 evidence 目录汇总成 CSV，口径与 results/tasks-rN.csv 一致。

用法：
    python3 collect/summarize_round.py --round 7
    python3 collect/summarize_round.py --round 7 --out results/tasks-r7.csv

数据来源：results/evidence/rN-<client>-<project>/
    usage.json   各端采集结果（形状见 README / collect.py）
    meta.txt     start / end 秒时间戳
    pytest.txt   最后一条 pytest 汇总行

口径：
    prompt_tokens = input + cache_read + cache_write
    cache_hit_rate = cache_read / prompt_tokens
    total_tokens  = prompt_tokens + output + reasoning
opencode 的 api_calls 在 session 汇总里无意义（恒为 1），这里留空。
"""
import argparse
import csv
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLIENTS = ("opencode", "pi", "hermes")
COLS = ["round", "project", "client", "api_calls", "input", "output", "reasoning",
        "cache_read", "prompt_tokens", "cache_hit_rate", "total_tokens",
        "cost_reported", "estimated_cost", "wall_sec", "tests_passed", "success",
        "timeout"]


def read_usage(path):
    """把三端不同的 usage.json 形状归一成一组字段。"""
    with open(path) as fh:
        d = json.load(fh)
    if not d:
        return None
    if "models" in d:  # hermes：取主模型那一行，mimo 标题生成不计入
        models = d["models"] or []
        main = [m for m in models if m.get("model") == "deepseek-v4.1-flash"]
        if not main:
            return None
        m = main[0]
        return dict(api_calls=m.get("api_calls") or 0,
                    input=m.get("input", 0), output=m.get("output", 0),
                    reasoning=m.get("reasoning", 0),
                    cache_read=m.get("cache_read", 0),
                    cache_write=m.get("cache_write", 0),
                    cost=m.get("cost", m.get("actual_cost", 0)) or 0,
                    estimated=m.get("estimated_cost", 0) or 0)
    return dict(api_calls=d.get("api_calls") or 0,
                input=d.get("input", 0), output=d.get("output", 0),
                reasoning=d.get("reasoning", 0),
                cache_read=d.get("cache_read", 0),
                cache_write=d.get("cache_write", 0),
                cost=d.get("cost", 0) or 0,
                estimated=d.get("estimated_cost", 0) or 0)


def read_meta(path):
    meta = {}
    if not os.path.exists(path):
        return meta
    for line in open(path):
        k, _, v = line.strip().partition("=")
        meta[k] = v
    return meta


def read_pytest(path):
    """返回 (通过数, 是否成功)。"""
    if not os.path.exists(path):
        return 0, False
    text = open(path, errors="replace").read()
    passed = 0
    ok = False
    for m in re.finditer(r"(\d+) passed", text):
        passed = int(m.group(1))
    for line in re.split(r"[\r\n]+", text):
        if re.search(r"\d+ passed", line) and not re.search(r"\d+ (failed|error)", line):
            ok = True
    return passed, ok


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--round", type=int, required=True)
    ap.add_argument("--out", default=None)
    args = ap.parse_args()

    out = args.out or os.path.join(ROOT, "results", f"tasks-r{args.round}.csv")
    ev_root = os.path.join(ROOT, "results", "evidence")
    prefix = f"r{args.round}-"
    # 任务 id 里含连字符，客户端名固定，剩下的都算任务名
    found = []
    for name in sorted(os.listdir(ev_root)):
        if not name.startswith(prefix):
            continue
        rest = name[len(prefix):]
        client = next((c for c in CLIENTS if rest.startswith(c + "-")), None)
        if not client:
            continue
        task = rest[len(client) + 1:]
        found.append((client, task, os.path.join(ev_root, name)))

    rows = []
    for client, project, ev in found:
        usage_path = os.path.join(ev, "usage.json")
        if not os.path.exists(usage_path):
            print(f"跳过（无 usage.json）: r{args.round}-{client}-{project}",
                  file=sys.stderr)
            continue
        u = read_usage(usage_path)
        if not u:
            print(f"跳过（usage 为空）: {ev}", file=sys.stderr)
            continue
        meta = read_meta(os.path.join(ev, "meta.txt"))
        try:
            wall = int(float(meta.get("end", 0)) - float(meta.get("start", 0)))
        except ValueError:
            wall = 0
        passed, ok = read_pytest(os.path.join(ev, "pytest.txt"))
        prompt = u["input"] + u["cache_read"] + u["cache_write"]
        rows.append({
            "round": args.round, "project": project, "client": client,
            # opencode 的调用次数在 session 汇总里没有意义，留空
            "api_calls": "" if client == "opencode" else u["api_calls"],
            "input": u["input"], "output": u["output"],
            "reasoning": u["reasoning"], "cache_read": u["cache_read"],
            "prompt_tokens": prompt,
            "cache_hit_rate": round(u["cache_read"] / prompt * 100, 2) if prompt else 0,
            "total_tokens": prompt + u["output"] + u["reasoning"],
            "cost_reported": round(u["cost"], 9),
            "estimated_cost": round(u["estimated"], 9),
            "wall_sec": wall, "tests_passed": passed, "success": ok,
            "timeout": meta.get("timeout", "0"),
        })

    with open(out, "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=COLS)
        w.writeheader()
        w.writerows(rows)
    print(f"写入 {out}（{len(rows)} 行）")


if __name__ == "__main__":
    main()
