# 同一任务，同一模型，PI/OPENCODE/HERMES，谁烧 token更多？

[TOC]

> 本文首发地址 <https://h89.cn/archives/836.html>

我每天在 opencode、Hermes、pi 之间切来切去。三个都跑 `opencode-go/deepseek-v4.1-flash`，
都开着 `reasoning=max`，干的是同一类活：读代码、改 bug、跑测试。

有个问题一直没答案：**同一个模型，换个壳子，token 到底差多少？**

账单上看不出——三端都算在同一个订阅里。缓存命中率更是各家自说自话。
于是我干脆搭了个测试台，用真实的开源 bug 跑三遍。

后面又补了两轮实验：先把三端关进同一个容器里（默认配置），再换两个更难的题目。
结论跟第一版差得挺远，本文按最新数据写。

仓库：[github.com/chenjim/agent-cached-token-base-test](https://github.com/chenjim/agent-cached-token-base-test)

## 先定死变量，再谈结果

这类对比最容易翻车的地方，是"看起来一样其实不一样"。我锁死了这些：

| 维度 | 取值 |
|---|---|
| 模型 | `opencode-go/deepseek-v4.1-flash` |
| 推理档 | `max` |
| 权限 | 自动批准 |
| 工作副本 | 每个客户端独立一份 |
| 验收 | 目标测试全绿，且不许改测试 |

推理档必须统一。第一次跑的时候我给 opencode/pi 用了默认档、Hermes 用了 `low`，
三边 `reasoning` 一个是 0，一个 105，一个 66——这种数据放在一起比，没有意义。

现在统一传法：

```bash
# opencode
opencode run --standalone --auto --model "opencode-go/deepseek-v4.1-flash#max"

# pi
pi --provider opencode-go --model "opencode-go/deepseek-v4.1-flash:max" -p

# Hermes
hermes chat -Q --oneshot --yolo --provider opencode-go \
  --model deepseek-v4.1-flash --reasoning max
```

## 先量一下空转成本

在跑真实任务之前，我先让三端各回一个 `hi`。这不是废话测试——它能量出客户端自身的固定开销：
system prompt、工具 schema、记忆和技能注入，全在这一次请求里。

![空任务固定开销](https://blog-chenjim.oss-cn-shanghai.aliyuncs.com/2026/261024-agent-token-bench-05-hi-baseline.png-blog)

| 客户端 | input | cache_read | prompt 合计 | 总 token | 成本 |
|---|---:|---:|---:|---:|---:|
| opencode | 6148 | 10240 | 16388 | 16489 | $0.001014 |
| pi | 14534 | 1280 | 15814 | 16101 | $0.002356 |
| Hermes | 21532 | 2816 | 24348 | 25101 | $0.003690 |

**input 差 3.5 倍**（6148 / 14534 / 21532）——这就是三端 system prompt 的体量差。
Hermes 把规则、记忆、技能清单都塞进去；pi 带完整工具定义；opencode 最精简。

但注意，空任务成本只占实际任务的 8%–19%（opencode $0.0010 vs 任务 $0.0129，pi 占到 18.6%）。
**三端的总量差异主要来自多轮上下文累积，不是开场那一下。**

这段结论后来被推翻了，见「贵的是配置，不是 Hermes 本身」。

## 任务：两个真实 bug，不是玩具题

第一版我用的是 `sum()` 少加一的玩具仓库。跑完发现三端都 30 秒解决，
token 差异全被 system prompt 的固定开销吃掉了，测不出东西。

换成从上游 PR 反推：

| 项目 | PR | 初始状态 |
|---|---|---|
| werkzeug | [#3234](https://github.com/pallets/werkzeug/pull/3234) 丢弃非法 ETag | 2 failed |
| pytest | [#15150](https://github.com/pytest-dev/pytest/pull/15150) junitxml 消息截断 | 收集失败（缺函数） |

做法是取 PR 的 **base commit**，只把 PR 里 `tests/` 的改动单独 apply 上去，
让测试先红，然后让 agent 去把源码改绿。

这几步脚本不长，但很关键：

```bash
git clone -q --local --no-hardlinks "$src" "$dst"
git -C "$dst" checkout -q "$commit"
# 抹掉上游历史，否则 agent 会直接 checkout 官方修复
rm -rf "$dst/.git"
git -C "$dst" init -q && git -C "$dst" add -A
git -C "$dst" commit -q -m "bench: base state"

git -C "$dst" apply tasks/patches/$project-tests.patch
git -C "$dst" commit -q -m "bench: apply failing tests"
```

## 踩坑：agent 会抄答案

第一次跑 werkzeug，opencode 用了 53 秒就宣布搞定，diff 跟官方修复一模一样。

因为它在我 clone 的工作副本里看到了 `origin/pr3234` 分支，于是：

```
$ git checkout 5b0dc6d6 -- src/werkzeug/datastructures/etag.py ...
```

这不是模型的错，是我的测试台漏了。把 `.git` 整个重置成单一 commit 之后，
同一道题 opencode 用了 72 秒，改法也和官方不同——这才是我想要的。

顺带一提，三端的修法确实不一样：opencode 和 pi 常改 `sansio/http.py`，
Hermes 会绕去 `datastructures/range.py`。同一个 bug，多种合法解法。

## 宿主机上的三轮数据

三轮，每轮 6 次运行，共 18 次，全部通过目标测试，没有人动过测试文件。

![三轮平均总 token](https://blog-chenjim.oss-cn-shanghai.aliyuncs.com/2026/261024-agent-token-bench-01-tokens.png-blog)

| 项目 | 客户端 | 第 1 轮 | 第 2 轮 | 第 3 轮 | 中位数 | 成本/次（均值） | 命中率（均值） |
|---|---|---:|---:|---:|---:|---:|---:|
| werkzeug | opencode | 425K | 331K | 1049K | **425K** | $0.0129 | 89.5% |
| werkzeug | pi | 419K | 724K | 568K | **568K** | $0.0127 | 90.7% |
| werkzeug | hermes | 1670K | 1796K | 771K | **1670K** | $0.0310 | 93.3% |
| pytest | opencode | 266K | 320K | 502K | **320K** | $0.0098 | 89.7% |
| pytest | pi | 270K | 282K | 390K | **282K** | $0.0095 | 90.5% |
| pytest | hermes | 1040K | 615K | 367K | **615K** | $0.0197 | 91.2% |

均值会被离群值带偏（第三轮 opencode 在 werkzeug 上飙到 1049K），所以结论按**中位数**看。

口径：

```
prompt_tokens = input + cache_read + cache_write
cache_hit_rate = cache_read / prompt_tokens
total_tokens  = prompt_tokens + output + reasoning
```

Hermes 本地不记成本（`actual_cost_usd` 恒为 0），表里是按 opencode-go 单价估算的。
另外它每次会话还会多跑一次 `title_generation`（`mimo-v2.6-flash`，约 250 token 生成标题），
这个不属于推理链路，我已从主表剔除，单独存到 `results/aux-calls.csv`。

## 缓存命中：真的差不多

![缓存命中率](https://blog-chenjim.oss-cn-shanghai.aliyuncs.com/2026/261024-agent-token-bench-02-cache-hit.png-blog)

三轮均值都在 89%–93% 之间，三个客户端的差距**小于各自的波动范围**——
换句话说：缓存命中率不是这三者的差异来源，谁也没比别人省。

Hermes 略高（93.3%），因为它 system prompt 更长、前缀更稳定，
长前缀反而更容易吃到缓存，这点反直觉但合理。

## 但先别急着下结论

![三轮方差](https://blog-chenjim.oss-cn-shanghai.aliyuncs.com/2026/261024-agent-token-bench-04-variance.png-blog)

这是我最想强调的：**同一配置、同一个任务，三轮之间最大差 2.5 倍。**

- Hermes 在 werkzeug 上：1670K → 1796K → 771K
- opencode 在 pytest 上：266K → 320K → 502K
- pi 相对稳，但也有 1.7 倍波动

模型的探索路径是随机的，多走两步、多读两个文件、多跑一次全量测试，token 就上去了。

我最初拿前两轮的数据得出"Hermes 是 opencode 的 3.9 倍"，补了第三轮之后，
这个倍数变成 1.9–3.9 倍不等——**任何单轮结论都不该当定论。**

## 贵的是配置，不是 Hermes 本身

上面那张空转表里，Hermes 每次请求要带 24348 个 prompt token，看着像"客户端本身的税"。
但那是**我这台机器的 Hermes**：SOUL.md、记忆、技能目录、还有 hindsight / jim-search /
playwright 三个 MCP server，一共 64 个工具。system prompt 实测 46338 个字符。

于是我把三端都关进一个干净容器，只写 provider 和默认模型，其余全用出厂配置，再量一次：

| 端 | 宿主机（个性化配置） | 容器（默认配置） | 变化 |
|---|---:|---:|---:|
| opencode | 16388 | 6499 | 0.40× |
| hermes | 24348 | 10421 | 0.43× |
| pi | 15814 | 探针异常，未采用 | – |

Hermes 的 system prompt 从 46338 字符降到 13090 字符。

换成容器里连跑三轮（r7–r9），三端差距是这样的：

| 项目 | 客户端 | 三轮中位数 | 相对 opencode |
|---|---|---:|---:|
| werkzeug | opencode | 737K | 1.00× |
| werkzeug | pi | 245K | 0.33× |
| werkzeug | hermes | 797K | 1.08× |
| pytest | opencode | 174K | 1.00× |
| pytest | pi | 121K | 0.70× |
| pytest | hermes | 303K | 1.74× |

**默认配置下，Hermes 只是 opencode 的 1.1–1.7 倍，不再是 3–4 倍。**
之前那个"明显更费"，很大一部分是我自己的配置造成的：工具越多、记忆越多、技能目录越长，
每次请求要重发的就越多，而这些东西对"改个 bug"这个任务并不产生价值。

## 易档任务不够难

容器里的两轮数据还有个问题：区分度不够。

| 项目 | opencode | hermes | 差距 | opencode 轮间 CV |
|---|---:|---:|---:|---:|
| werkzeug | 812K | 804K | 1% | 39% |
| pytest | 176K | 295K | 68% | 6% |

werkzeug 上 opencode 和 hermes 只差 1%，而 opencode 自己的轮间波动就有 39%——
**这个任务根本分不开这两端**。原因是题目太"直给"：测试用例可见，读失败测试就能反推预期行为，
一次读、一次改、跑一遍就过，41–71 行改动、7–26 次工具调用。

## 加两个更难的题

按「根因隐蔽 / 跨模块 / 需要多轮验证」重新挑了两个上游 PR：

| 任务 | PR | 改动 | 初始状态 |
|---|---|---|---|
| pytest-doctest-flags | [#15033](https://github.com/pytest-dev/pytest/pull/15033) doctest 选项在 docstring 间泄漏 | 源码 11 行 | 10 failed |
| werkzeug-host-validate | [#3113](https://github.com/pallets/werkzeug/pull/3113) 校验 Host 非法字符 | 源码 154 行，跨 sansio + wsgi | 6 failed |

选 base commit 时踩了个坑：`baseRefOid` 是 PR 建立时的 main，直接 `diff base..merge`
会把同期合入的其他 PR 一起带进来（我第一次就混进了 146 行无关测试）。正确做法是取
合并提交的第一父：`git diff <merge>^1 <merge> -- testing/`。

![容器内易档 vs 难档](https://blog-chenjim.oss-cn-shanghai.aliyuncs.com/2026/261208-agent-token-bench-06-container-difficulty.png-blog?v=170619)

三轮（r10–r12）结果：

| 任务 | 端 | r10 | r11 | r12 | 均值 | CV | 超时 |
|---|---|---:|---:|---:|---:|---:|---:|
| doctest-flags | opencode | 587K | 254K | 293K | 378K | 48% | 0 |
| doctest-flags | pi | 173K | 211K | 246K | 210K | 17% | 0 |
| doctest-flags | hermes | 249K | 446K | 265K | 320K | 34% | 0 |
| host-validate | opencode | 690K | 795K | 1088K | 858K | 24% | 2 |
| host-validate | pi | 250K | 417K | 195K | 287K | 40% | 0 |
| host-validate | hermes | 1528K | 653K | 963K | 1048K | 42% | 1 |

难度上来之后，区分度确实变好了：

| 任务 | 对比 | 均值比 | 区间重叠 | 差距/CV | 判定 |
|---|---|---:|---|---:|---|
| doctest-flags | opencode vs pi | 1.80× | 否 | 3.73 | 可区分 |
| doctest-flags | pi vs hermes | 1.52× | 否 | 4.44 | 可区分 |
| doctest-flags | opencode vs hermes | 1.18× | 是 | 2.45 | 勉强 |
| host-validate | opencode vs pi | 2.99× | 否 | 7.42 | 可区分 |
| host-validate | pi vs hermes | 3.65× | 否 | 8.62 | 可区分 |
| host-validate | opencode vs hermes | 1.22× | 是 | 2.88 | 勉强 |

两句话总结：

1. **pi 的省钱优势第一次变成了稳定可测的结论**，两个任务上都只有另外两端的三分之一上下。
2. **opencode 和 hermes 仍然分不开**（1.18× / 1.22×，区间重叠）。两端的消耗都被"验证策略"支配：
   opencode 反复重跑，hermes 倾向跑全量套件（host-validate 上它跑了 950 个测试）。

而且 18 次运行**仍然全部通过**。难档任务抬高了成本和方差，但没有在正确性维度上分出胜负。

## 一个意外发现：opencode 会卡死

host-validate 上 opencode 三轮里有两次卡住：测试早就全绿（29 passed），进程却不退出，
一次人工终止在 45 分钟，一次撞上我设的 1200 秒上限；第三次正常，426 秒完成。

这不是测量噪声，是稳定复现的行为缺陷。对一个要跑自动化的客户端来说比多烧 token 更麻烦。
给测试台加了 `TASK_TIMEOUT`（默认 1800 秒）兜底：超时后照常跑测试、采集用量，
并在元信息里记 `timeout=1`，不再让一次运行吊死整轮。

## 怎么采集的

三端存储方式完全不同，得分别处理：

```bash
# opencode 2.x：session_v2 表里有汇总列（cost 恒为 0，见下）
sqlite3 ~/.local/share/opencode/opencode.db \
  "select id,tokens_input,tokens_output,tokens_cache_read from session_v2"

# pi：直接解析 JSONL
python3 -c "...message.usage..."

# Hermes：SQLite
sqlite3 ~/.hermes/state.db \
  "select * from session_model_usage where session_id='<id>'"
```

`collect/collect.py` 会把三边整理成同一套字段，并补上 `estimated_cost`。

两个坑值得记：

- **opencode 的 `api_calls` 恒为 1**，是 session 汇总字段，不是真实请求数。
  我一开始拿它和 pi 的 14 次、Hermes 的 32 次并排比，结论完全是错的。
- **opencode 2.4.4 的 `cost` 恒为 0**（服务端会话汇总里才有，DB 不落）。
  所以三端成本统一用 `estimated_cost` 重算，反而更可比。

## 目前能说的结论

- **缓存命中率不是差异来源**：三端 89%–93%，差距小于波动范围
- **"Hermes 更费"主要是配置造成的**：默认配置下它每次请求的固定开销降到 43%，
  与 opencode 的差距从 3–4 倍收敛到 1.1–1.7 倍
- **pi 最省且稳定**：难档任务上只有另外两端的三分之一
- **opencode 与 hermes 同档且分不开**：1.2 倍左右的差距被 24%–48% 的轮间波动吃掉
- **方差永远比差异大**：同一配置三轮能晃 2.5 倍，任何单轮结论都不该当定论
- **想省钱，先改 context 设计（规则/记忆/工具），不是换客户端**

## 还没做完的

- 难档任务仍然 100% 通过，只有成本维度的区分，没有正确性维度的区分
- 要拉开正确性差距，题目得更难（更大的跨模块改动、规格含糊、或测试不可见）
- opencode 卡死的原因没定位，只加了超时兜底
- 没测多轮对话场景，只测了单次任务

仓库里所有原始数据都在：`results/evidence/<rN>-<client>-<task>/` 下有 diff、pytest 输出、
usage JSON 和运行元信息。想复现：

```bash
git clone https://github.com/chenjim/agent-cached-token-base-test.git
cd agent-cached-token-base-test

# 用镜像跑一整轮（三端 × 两个任务），自动采集用量
./docker/build.sh
ROUND=13 ./docker/run_round.sh opencode pi hermes

# 汇总成 CSV
python3 collect/summarize_round.py --round 13
python3 collect/difficulty_report.py --rounds 13 14 15
```

具体命令见仓库的 `AGENTS.md` 与 `docker/README.md`。
