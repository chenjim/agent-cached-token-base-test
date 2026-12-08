# Docker 镜像：三端 Agent 基准环境

自包含的对比验证环境：预装 **Hermes / opencode / pi** 三端，只写入 LM Provider
（opencode-go）与默认模型，其余保持各端默认配置；同时带上本项目代码、基线仓库和
Python 测试环境。镜像名默认 `agent-bench:latest`（约 5.4 GB）。

## 构建

```bash
./docker/build.sh
```

构建分两步：

1. **宿主机预取依赖**（容器内访问 nodejs.org / npm 只有 ~80 KB/s，现拉会超时）
   落到 `docker/.assets/`：Node 安装包、npm 全局包（opencode + pi）、cp312 的 pip
   wheel、pi 的模型目录（含单价）。
2. **组装 Hermes 安装树**到 `docker/.hermes-skel/`：从 `~/.hermes` 复制
   `hermes-agent` / `bin` / `tools` / `installs`，跳过 `.git`、`node_modules`、`tests`、
   `venv`、chromium 与 computer-use 驱动；`installs/*/environments` 只保留
   `facts.json` 引用的那一份。`rsync -aH` 保留硬链接，否则依赖 venv 会从 0.5 G 涨到 3.4 G。
3. **docker build**：依赖与凭据就位，两个目录通过命名构建上下文
   （`--build-context assets=` / `hermes=`）传入，不进主上下文。

- 凭据从宿主机 `~/.pi/agent/auth.json` 与 `opencode auth export` 读取，经 BuildKit
  secret 传入，`docker history` 里查不到明文。
- 构建完删除 `docker/.context/`（含密钥）；要保留设 `KEEP_SECRETS=1`。
- 升级版本：`REFRESH=1 ./docker/build.sh`（重新预取），或改 `build.sh` 顶部的版本变量。
- 可覆盖镜像名：`IMAGE=agent-bench:v1 ./docker/build.sh`。

## 运行

```bash
# 交互使用（结果目录挂出来才留得住）
docker run --rm -it \
  -v "$PWD/results:/workspace/token-cached-pia-diffrent-agent/results" \
  agent-bench:latest
```

容器内三端都已配置到 `opencode-go/deepseek-v4.1-flash`：

```bash
opencode run --standalone --auto --model opencode-go/deepseek-v4.1-flash#max "…"
pi --provider opencode-go --model opencode-go/deepseek-v4.1-flash:max -p "…"
hermes chat -Q --oneshot --yolo --provider opencode-go --model deepseek-v4.1-flash --reasoning max -q "…"
```

重跑基准（第 N 轮，脚本与宿主机一致）：

```bash
cd /workspace/token-cached-pia-diffrent-agent
ROUND=4 ./run/run_task.sh opencode werkzeug
ROUND=4 ./run/run_task.sh pi pytest
ROUND=4 ./run/run_task.sh hermes werkzeug
```

## 整轮重测（推荐）

宿主机一条命令跑完「3 端 × 2 项目」并采集用量：

```bash
ROUND=7 ./docker/run_round.sh              # 全部 6 次
ROUND=7 ./docker/run_round.sh opencode pi  # 只跑指定端
KEEP=1 ROUND=7 ./docker/run_round.sh       # 跑完保留容器
```

它先起一个常驻容器，再逐次 `docker exec` 跑任务，最后在同一容器里采集
`usage.json`——因为 opencode 的 `~/.local/share/opencode/opencode.db` 与 Hermes 的
`~/.hermes/state.db` 都在容器内，容器退出就没了。运行或采集失败时容器会保留，
可以继续 `docker exec -e ROUND=7 <容器名> bash -lc '<命令>'` 补采。

- `TASK_TIMEOUT`（默认 1800s）传给容器内的 `run_task.sh`：客户端跑飞时强制结束，
  仍照常跑测试与采集，`meta.txt` 记 `timeout=1`。实测 opencode 有「测试全绿但进程
  不退出」的情况，建议难档任务设 1200s。
- 任务用 `client:task` 精确指定，例如
  `ROUND=11 ./docker/run_round.sh opencode:pytest-doctest-flags pi:werkzeug-host-validate`。

汇总成 CSV（口径与 `results/tasks-rN.csv` 一致）：

```bash
python3 collect/summarize_round.py --round 7
```

采集用量（必须与那几次运行在同一个容器实例里，否则 DB 随容器消失）：

```bash
python3 collect/collect.py --client all \
  --project "/workspace/token-cached-pia-diffrent-agent/work/r4-hermes-werkzeug" \
  --since "$(date -d '-30 min' +%s)"
```

## 注意

- **密钥被烘进镜像**（按要求）。镜像给谁就等于把 `opencode-go` 密钥给了谁；不要推到
  公共仓库，泄漏后去控制台轮换。
- **用量与证据默认不持久**：`work/`、`results/`、opencode 的
  `~/.local/share/opencode/opencode.db`、Hermes 的 `~/.hermes/state.db` 都在容器里。
  要么挂载 `results`，要么在一次 `docker run` 里跑完并采集。
- `hermes --version` 会显示 `Install method: unknown`：镜像里没有 `.git`，属正常现象；
  升级 Hermes 请用 `REFRESH=1 ./docker/build.sh` 重建，不要在容器里 `hermes update`。
- `docker/.assets`（约 5 G）与 `docker/.hermes-skel`（约 2 G）是构建缓存，已 gitignore；
  留着可快速重建，删掉则下次重新预取。
- 镜像不含 chyan（本项目第四端）；需要时另建。
- 项目里 `results/chyan-home` 与 `work/`、`.venv/` 不进构建上下文（见 `.dockerignore`）。
- 首次运行某个客户端时，它的 DB 才创建；`collect.py --client all` 在 hermes 还没跑过时
  会报 `no such table: sessions`，按端分别采集即可。
- **`docker exec` 不经过 entrypoint**，凭据变量不会自动加载。用 `run_round.sh`
  时会自动 source；手工 exec 请先 `. ~/.config/bench/opencode-go.env`。
- opencode 2.4.4 的 `session_v2.cost` 恒为 0（成本由服务端会话汇总，DB 里不落），
  所以成本统一用 `estimated_cost`（按 pi 模型目录的 opencode-go 单价估算）。
- 采集失败不会丢证据：`run_round.sh` 失败时保留容器，可 `docker exec` 进去补采。
