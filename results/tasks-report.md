# 任务测试结果（三轮）

模型：`opencode-go/deepseek-v4.1-flash`，reasoning=`max`
日期：2026-10-24

## 任务来源
| 项目 | PR | Base commit | 目标测试 | 初始状态 |
|---|---|---|---|---|
| werkzeug | pallets/werkzeug #3234 discard invalid ETag values | `efa80bff` | `tests/test_http.py` + `tests/test_wrappers.py` | 2 failed |
| pytest | pytest-dev/pytest #15150 junitxml shorten message | `59200df7` | `testing/test_junitxml.py` | 收集失败（缺 `shorten_message`）|

每端独立工作副本，`.git` 重置为单一 base commit，每轮重新从 base 复制。

## 第 1 轮
| 项目 | client | 调用 | input | output | reasoning | cache_read | 总 token | 命中率 | 成本 | 耗时 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| werkzeug | opencode | 1 | 35557 | 4414 | 2021 | 383488 | 425480 | 91.51% | $0.01035 | 52s |
| werkzeug | pi | 14 | 43109 | 5770 | 1140 | 368512 | 418531 | 89.53% | $0.01103 | 69s |
| werkzeug | hermes | 32 | 95446 | 16210 | 10033 | 1548288 | 1669977 | 94.19% | $0.03471* | 567s |
| pytest | opencode | 1 | 24036 | 2211 | 1266 | 238080 | 265593 | 90.83% | $0.00641 | 76s |
| pytest | pi | 11 | 26397 | 6044 | 3637 | 234112 | 270190 | 89.87% | $0.00829 | 68s |
| pytest | hermes | 25 | 91531 | 13139 | 8202 | 927232 | 1040104 | 91.02% | $0.02932* | 168s |

## 第 2 轮
| 项目 | client | 调用 | input | output | reasoning | cache_read | 总 token | 命中率 | 成本 | 耗时 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| werkzeug | opencode | 1 | 60662 | 4301 | 1726 | 264192 | 330881 | 81.33% | $0.01351 | 72s |
| werkzeug | pi | 25 | 42307 | 4429 | 1171 | 675968 | 723875 | 94.11% | $0.01103 | 222s |
| werkzeug | hermes | 34 | 141504 | 16005 | 9448 | 1629440 | 1796397 | 92.01% | $0.04139* | 702s |
| pytest | opencode | 1 | 50997 | 2427 | 3711 | 262699 | 319834 | 83.74% | $0.01212 | 128s |
| pytest | pi | 11 | 34117 | 3414 | 1171 | 243328 | 282030 | 87.70% | $0.00790 | 112s |
| pytest | hermes | 16 | 45978 | 8707 | 5704 | 554752 | 615141 | 92.35% | $0.01721* | 104s |

## 第 3 轮
| 项目 | client | 调用 | input | output | reasoning | cache_read | 总 token | 命中率 | 成本 | 耗时 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| werkzeug | opencode | 1 | 46719 | 4113 | 4069 | 993664 | 1048565 | 95.51% | $0.01490 | 97s |
| werkzeug | pi | 21 | 64198 | 4380 | 1490 | 497920 | 567988 | 88.58% | $0.01465 | 156s |
| werkzeug | hermes | 20 | 48815 | 8592 | 3760 | 709376 | 770543 | 93.56% | $0.01686* | 535s |
| pytest | opencode | 1 | 26930 | 3260 | 5805 | 466048 | 502043 | 94.54% | $0.01088 | 80s |
| pytest | pi | 14 | 23743 | 5524 | 2251 | 358144 | 389662 | 93.78% | $0.00930 | 142s |
| pytest | hermes | 11 | 35230 | 6555 | 4163 | 320640 | 366588 | 90.10% | $0.01268* | 75s |

## 三轮汇总
| 项目 | client | 总 token 中位数 | 总 token 均值 | 成本均值 | 命中率均值 | 耗时均值 |
|---|---|---:|---:|---:|---:|---:|
| werkzeug | opencode | 425,480 | 601,642 | $0.012917 | 89.45% | 74s |
| werkzeug | pi | 567,988 | 570,131 | $0.012699 | 90.74% | 149s |
| werkzeug | hermes | 1,669,977 | 1,412,306 | $0.030985 | 93.25% | 601s |
| pytest | opencode | 319,834 | 362,490 | $0.009801 | 89.70% | 95s |
| pytest | pi | 282,030 | 313,961 | $0.009457 | 90.45% | 107s |
| pytest | hermes | 615,141 | 673,944 | $0.019734 | 91.16% | 116s |

\* Hermes 本地 `actual_cost_usd=0`，为按 opencode-go 单价估算值。
Hermes 每轮额外一次 `title_generation`（`mimo-v2.6-flash`），已剔除，见 `aux-calls*.csv`。

## 正确性
18 次运行全部通过目标测试（werkzeug 215 passed；pytest 149 passed / 2 skipped），
`tests/` 与 `testing/` 均未被修改，diff 只落在 `src/`。

## 观察
1. **方差主导**：三轮之间最大差 2.5 倍（hermes werkzeug 1796K vs 771K；opencode werkzeug 331K vs 1049K）。
   结论必须看中位数或更多轮次。
2. **缓存命中率三端同档**（89%–93%），差距小于波动范围，不是差异来源。
3. **按中位数，Hermes 是 opencode 的 1.9 倍（pytest）到 3.9 倍（werkzeug）**。
4. **成本排序**：pi ≈ opencode < hermes，两个项目都成立。
5. **opencode `api_calls` 恒为 1**，是 session 汇总字段，不可横向比较。
6. pi 的 `cost` 不含 reasoning 单独计价，跨端比较用 `estimated_cost`。
7. 第三轮 Hermes 明显收敛（pytest 11 次调用、367K），说明其上限高但不是每次都高。

## Hermes token 消耗溯源（2026-12-08）

针对「Hermes 明显比其他 agent 费 token」，按消息级记录逐轮核查（`~/.hermes/state.db` 的
`sessions`/`session_model_usage`/`messages`，`~/.local/share/opencode/opencode.db` 的
`session_message`，对照 `results/evidence/*/usage.json` 与 `results/baseline-hi.csv`）。

### 同任务对照（werkzeug 第 1 轮）

| 指标 | Hermes | opencode |
|---|---:|---:|
| API 调用次数（按 assistant 消息计） | 32 | 16 |
| 工具调用次数 | 42 | 28 |
| 工具输出总字符 | 99,523 | 65,470 |
| prompt 合计（input+cache_read） | 1,643,734 | 419,045 |
| 平均每次调用 prompt | 51,367 | 26,190 |
| 缓存命中率 | 94.19% | 91.51% |
| output+reasoning | 26,243 | 6,435 |
| total_tokens | 1,669,977 | 425,480 |

三点直接观察：

1. **缓存命中率 Hermes 并不低**，所以不是缓存失效，而是被重复发送的上下文总量太大。
2. Hermes 的 prompt 是 opencode 的 3.9 倍，其中 output+reasoning 只占总 token 的 1.6%，不是主因。
3. 三轮平均看，Hermes 每次调用 prompt 47.1K vs opencode 30.6K（werkzeug）、
   36.9K vs 27.1K（pytest）；调用次数 28.7 vs 18.3、17.3 vs 13.0。

### 三个放大因子

**1) 每次调用的固定底价更高（约 1.5 倍）**

`results/baseline-hi.csv` 的单次固定开销：Hermes prompt 24,348，opencode 16,388，pi 15,814。
每次请求都要重发 system prompt + 工具 schema。Hermes 的 system prompt 实测 46,338 字符
（SOUL.md、记忆、技能目录等，cl100k 约 13.5K token），外加完整工具定义；opencode 用
Code Mode，只发精简工具目录，完整 schema 用时才 `search` 加载。

**2) 同一任务用了约 2 倍轮数**

Hermes 平均每轮 1.3 个工具调用，opencode 为 1.75（更倾向批量并行）。轮数对总量的影响近似平方：

```
prompt 总量 ≈ n × 固定底价 F + n(n-1)/2 × 每轮新增上下文 G
```

由实测反推约 F≈24K、G≈1.7K（Hermes），F≈16K、G≈1.4K（opencode）。
n 从 16 翻到 32，二次项约放大 4 倍，这是最大的一项。

**3) 单轮上下文增长更快**

Hermes 累积工具输出为 opencode 的 1.5 倍（多读了文件，且多出 14.7K 字符的网页抓取），
会话末尾上下文约为 opencode 的 3 倍；每多一次调用就整体重发一次。

### 注意事项

- **方差很大，并非每轮都输**：第 3 轮 werkzeug 中 Hermes 20 次调用 / prompt 758K，
  opencode 27 次 / 1,040K，opencode 反而更高。两轮均值会放大差距，单轮不可下结论。
- 每轮新增上下文是由字符数粗估 token 反推，量级可信、精度有限。
- opencode 的 `api_calls` 汇总字段恒为 1，上表调用次数是按消息级记录数出来的。

### 若要压低 Hermes 消耗（按杠杆排序）

1. 减少轮数：提高每轮工具批量（`parallel_tool_call_guidance` 已开，实际批量仍低）。
2. 降低每次固定开销：精简常驻工具集 / MCP server、技能目录按需加载。
3. 控制上下文：收紧 `tool_output.max_bytes`（现 50,000），
   `compression.threshold_tokens`（现 450,000）可更早触发，大文件用定位读取代替整读。

## 第 7 轮：容器内重测（2026-12-08）

用 `docker/run_round.sh` 在自包含镜像 `agent-bench:latest` 里重跑 3 端 × 2 项目（R7）。
镜像内三端版本：opencode 2.4.4、pi 1.4.0、Hermes v0.23.6，同一模型同一档位。

| 项目 | client | 调用 | input | output | reasoning | cache_read | prompt | 总 token | 命中率 | 估算成本 | 耗时 | 测试 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| werkzeug | opencode | – | 66,474 | 5,066 | 2,055 | 663,808 | 730,282 | 737,403 | 90.90% | $0.01624 | 137s | 215 passed |
| werkzeug | pi | 14 | 28,220 | 5,345 | 1,171 | 211,456 | 239,676 | 246,192 | 88.23% | $0.00878 | 86s | 215 passed |
| werkzeug | hermes | 26 | 58,651 | 7,610 | 3,624 | 896,256 | 954,907 | 966,141 | 93.86% | $0.01823 | 382s | 215 passed |
| pytest | opencode | – | 22,859 | 1,818 | 1,258 | 148,096 | 170,955 | 174,031 | 86.63% | $0.00572 | 58s | 149 passed |
| pytest | pi | 7 | 28,003 | 3,411 | 1,667 | 78,208 | 106,211 | 111,289 | 73.63% | $0.00748 | 62s | 149 passed |
| pytest | hermes | 9 | 33,452 | 7,258 | 5,105 | 205,952 | 239,404 | 251,767 | 86.03% | $0.01305 | 103s | 149 passed |

与 r1–r3 中位数相比：opencode werkzeug 1.73 倍、pytest 0.59 倍；pi 0.50 / 0.40 倍；
hermes 0.58 / 0.30 倍。**这一轮多数端反而低于历史中位数**，hermes 在 werkzeug 上只是
opencode 的 1.31 倍（历史中位数口径为 3.9 倍），再次说明单轮方差主导、hermes 的
高消耗是「上不封顶」而非每次都高。

口径变化（本轮起）：

- opencode 2.4.4 的 `session_v2.cost` / 消息级 `cost` 恒为 0，成本一律用
  `estimated_cost`（按 pi 模型目录里的 opencode-go 单价估算）；三端成本因此同口径可比。
- opencode 没有可用的「调用次数」字段，CSV 里留空。
- pi 的 7 次调用里 reasoning 单独计价已并入 `estimated_cost`。

## 第 7–9 轮：容器内连跑三轮（2026-12-08）

同一镜像 `agent-bench:latest`、默认配置连跑三轮（R7–R9），每轮 3 端 × 2 项目，
18 次运行全部通过目标测试（werkzeug 215 passed；pytest 149 passed / 2 skipped）。
逐轮明细见 `results/tasks-r7.csv`～`tasks-r9.csv`，汇总见 `results/summary-r7-9.csv`。

| 项目 | client | r7 | r8 | r9 | 中位数 | 成本均值 | 命中率均值 | 耗时均值 |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| werkzeug | opencode | 737,403 | 540,995 | 1,156,639 | 737,403 | $0.01487 | 92.19% | 127s |
| werkzeug | pi | 246,192 | 245,333 | 198,520 | 245,333 | $0.00815 | 88.14% | 150s |
| werkzeug | hermes | 966,141 | 796,685 | 649,116 | 796,685 | $0.01784 | 93.10% | 410s |
| pytest | opencode | 174,031 | 188,200 | 166,624 | 174,031 | $0.00545 | 87.78% | 52s |
| pytest | pi | 111,289 | 159,643 | 120,651 | 120,651 | $0.00731 | 80.57% | 72s |
| pytest | hermes | 251,767 | 328,704 | 303,243 | 303,243 | $0.01149 | 87.14% | 100s |

与宿主机 r1–r3 中位数相比：opencode 1.73× / 0.59×，pi 0.50× / 0.44×，
hermes 0.48× / 0.37×（werkzeug / pytest）。

### 关键差异：宿主机轮次用的是**个性化配置**，不是默认配置

用 `hi` 空任务量固定开销（system prompt + 工具 schema + 注入内容）：

| 端 | 宿主机 prompt | 容器默认配置 prompt | 变化 |
|---|---:|---:|---:|
| opencode | 16,388 | 6,499 | 0.40× |
| hermes | 24,348 | 10,421 | 0.43× |
| pi | 15,814 | 单次探针结果异常，未采用 | – |

Hermes 的 system prompt 实测：宿主机 46,338 字符（SOUL.md、记忆、技能目录、
MCP 工具），容器默认配置 13,090 字符。

也就是说，宿主机轮次里 Hermes 的「明显更费」有相当一部分来自本地个性化配置：
64 个工具、MCP server（hindsight / jim-search / playwright 等）、技能与记忆注入。
换成默认配置后，每次调用固定开销降到约 43%，三端差距从 3–4 倍收敛到
**1.1 倍（werkzeug）和 1.7 倍（pytest）**——Hermes 仍是最高的，且耗时也最长
（410s vs opencode 127s），但已不再是数量级差异。

### 本轮口径与环境注意

- 三端成本统一用 `estimated_cost`：opencode 2.4.4 的 `session_v2.cost` 与消息级
  `cost` 实测恒为 0，Hermes 的 `actual_cost_usd` 也为 0。
- 容器内没有配代理，opencode 在 R8/R9 尝试 `WebFetch` / `WebSearch` 访问 GitHub
  均失败（宿主机轮次可联网），会略微增加该端 token 与噪声。
- R9 的 `opencode / werkzeug` 一次 `opencode run` 返回非零（网页工具报错），
  但修复已完成、测试通过；本轮从保留下来的容器里补采了证据与用量，未作废。
- pi 的 `hi` 探针在容器内只测到 1,628 prompt token，与宿主机 15,814 差 10 倍，
  怀疑与容器内没有 `~/.agents/AGENTS.md` 有关，未作为结论依据。

## 第 10 轮：难档试点（2026-12-08）

易档两个任务（`werkzeug` / `pytest`）的问题是**区分度不足**：R7–R9 三轮里
opencode 与 hermes 在 werkzeug 上只差 1%（812K vs 804K），而 opencode 自身轮间
波动就有 39%。于是按「根因隐蔽 / 跨模块 / 需多轮验证」补了两个难档任务试点。

| 任务 | 端 | 调用 | prompt | output | reasoning | 总 token | 命中率 | 成本 | 耗时 | 测试 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| pytest-doctest-flags | opencode | – | 577,733 | 3,116 | 6,043 | 586,892 | 93.65% | $0.01262 | 476s | 160 passed |
| pytest-doctest-flags | pi | 12 | 167,346 | 4,143 | 1,996 | 173,485 | 88.11% | $0.00711 | 93s | 160 passed |
| pytest-doctest-flags | hermes | 9 | 241,594 | 4,295 | 2,963 | 248,852 | 84.51% | $0.01058 | 113s | 160 passed |
| werkzeug-host-validate | opencode | – | 681,880 | 5,551 | 2,571 | 690,002 | 93.37% | $0.01356 | 2700s* | 29 passed |
| werkzeug-host-validate | pi | 16 | 242,524 | 4,838 | 2,593 | 249,955 | 90.25% | $0.00866 | 121s | 29 passed |
| werkzeug-host-validate | hermes | 33 | 1,505,042 | 15,597 | 7,228 | 1,527,867 | 95.48% | $0.02820 | 1306s | 29 passed |

\* opencode 在 host-validate 上把测试改到全绿后进程仍不退出，45 分钟后人工终止；
这 69 万 token 里含大量空转，`meta.txt` 记 `timeout=1`。

### 难度确实上来了

与易档任务（r7–r9 中位数）比，同一端的消耗变化：

| 端 | 易档 pytest → doctest-flags | 易档 werkzeug → host-validate |
|---|---|---|
| opencode | 174K → 587K（**3.4×**） | 737K → 690K（0.94×） |
| pi | 121K → 173K（1.4×） | 245K → 250K（1.0×） |
| hermes | 303K → 249K（0.8×） | 797K → 1,528K（**1.9×**） |

端间差距也随之拉开：doctest-flags 上 opencode 是 pi 的 3.4 倍（易档 pytest 只有 1.35 倍），
host-validate 上 hermes 是 pi 的 6.1 倍（易档 werkzeug 只有 3.3 倍）。

### 两个可复现的行为差异

1. **opencode 卡死**：host-validate 测试已全绿，进程仍不退出。已给 `run_task.sh`
   加 `TASK_TIMEOUT`（默认 1800s）兜底，超时记 `timeout=1` 后照常跑测试与采集。
2. **hermes 过度验证**：它不只跑目标文件，还反复跑全量套件（950 passed），并花时间
   排查沙箱里本就失败的 dev-server 用例，最终 33 次调用、1306s、1.53M token。

### 局限

只有 1 轮，无法计算轮间 CV，也还没有失败样本（6/6 通过）。要判断难档任务是否
真正可用，需要再跑 2 轮看稳定性。

## 第 11–12 轮：难档任务的稳定性（2026-12-08）

同一批难档任务再跑两轮（R11 超时上限 1200s、R12 1800s），18 次运行全部通过，
总成本 $0.2241。逐轮明细见 `results/tasks-r10.csv`～`tasks-r12.csv`。

| 任务 | 端 | r10 | r11 | r12 | 均值 | CV | 超时次数 |
|---|---|---:|---:|---:|---:|---:|---:|
| pytest-doctest-flags | opencode | 586,892 | 253,687 | 293,192 | 377,924 | 48.2% | 0 |
| pytest-doctest-flags | pi | 173,485 | 211,049 | 246,106 | 210,213 | 17.3% | 0 |
| pytest-doctest-flags | hermes | 248,852 | 445,903 | 264,560 | 319,772 | 34.2% | 0 |
| werkzeug-host-validate | opencode | 690,002 | 795,165 | 1,087,920 | 857,696 | 24.0% | 2 |
| werkzeug-host-validate | pi | 249,955 | 416,840 | 194,740 | 287,178 | 40.3% | 0 |
| werkzeug-host-validate | hermes | 1,527,867 | 652,889 | 962,543 | 1,047,766 | 42.3% | 1 |

### 区分度（`collect/difficulty_report.py`）

| 任务 | 对比 | 均值比 | 区间重叠 | 差距/CV | 判定 |
|---|---|---:|---|---:|---|
| doctest-flags | opencode vs pi | 1.80× | 否 | 3.73 | 可区分 |
| doctest-flags | pi vs hermes | 1.52× | 否 | 4.44 | 可区分 |
| doctest-flags | opencode vs hermes | 1.18× | 是 | 2.45 | 勉强 |
| host-validate | opencode vs pi | 2.99× | 否 | 7.42 | 可区分 |
| host-validate | pi vs hermes | 3.65× | 否 | 8.62 | 可区分 |
| host-validate | opencode vs hermes | 1.22× | 是 | 2.88 | 勉强 |

结论：

1. **pi 与另外两端的差距已经稳定可分**（区间不重叠，差距是轮间 CV 的 3.7–8.6 倍）；
   易档任务上这个比值只有 1 倍上下，压不出差异。
2. **opencode 与 hermes 仍然分不开**（1.18× / 1.22×，区间重叠）。两端的 token 消耗
   都受「验证策略」支配：opencode 容易反复重跑，hermes 倾向于跑全量套件。
3. **仍然没有失败样本**：18 次全部通过。难档任务抬高了成本与方差，但没有在
   正确性维度上分出胜负。
4. **opencode 在 host-validate 上 2/3 轮卡死**（R10 人工终止于 45 分钟、R11 触发
   1200s 上限；R12 正常 426s 完成）。这是稳定复现的行为缺陷，不是测量噪声。

### 环境说明

- R11 的 hermes / host-validate 被 1200s 上限截断（R10 实测需 1306s），其 653K 是下界；
  R12 已放宽回 1800s。
- 容器内无代理，opencode 反复尝试 `WebFetch` 抓 GitHub 并失败，会额外消耗 token。

## 存档
- 汇总：`results/tasks.csv`(r1)、`results/tasks-r2.csv`、`results/tasks-r3.csv`、`results/summary-3rounds.csv`
- 容器轮次：`results/tasks-r7.csv`～`tasks-r9.csv`、`results/summary-r7-9.csv`
- 难档试点：`results/tasks-r10.csv`～`tasks-r12.csv`（pytest-doctest-flags / werkzeug-host-validate）
- 原始：`results/evidence/[rN-]<client>-<project>/`（usage.json、diff.patch、pytest.txt、meta.txt）
- pi 会话：`results/pi-sessions/`
