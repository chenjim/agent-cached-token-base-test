#!/usr/bin/env bash
# 在镜像里跑一轮（3 端 × 2 项目）并把用量写进 results/evidence。
#
# 用法：ROUND=7 ./docker/run_round.sh [opencode|pi|hermes ...]
#   ROUND   轮次号，决定 work/rN-* 与 results/evidence/rN-* 目录名
#   IMAGE   镜像名，默认 agent-bench:latest
#   KEEP=1  跑完保留容器（便于手工重新采集），默认成功后删除
#
# 采集必须与任务运行在同一个容器里：opencode 的
# ~/.local/share/opencode/opencode.db 与 Hermes 的 ~/.hermes/state.db 都在容器内。
# 所以这里先起一个常驻容器，逐次 docker exec 跑任务，再在里面采集；
# 采集失败时容器会保留，可以再 exec 进去补采。
set -euo pipefail

ROUND=${ROUND:?用法: ROUND=7 ./docker/run_round.sh}
IMAGE=${IMAGE:-agent-bench:latest}
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TASK_TIMEOUT=${TASK_TIMEOUT:-1800}
ARGS=${*:-opencode pi hermes}
# 支持 "client" 或 "client:project"；裸 client 表示两个项目都跑
PAIRS=""
for arg in $ARGS; do
  case "$arg" in
    *:*) PAIRS="$PAIRS $arg" ;;
    *)   for p in werkzeug pytest; do PAIRS="$PAIRS $arg:$p"; done ;;
  esac
done
NAME="bench-r${ROUND}-$(date +%s)"

mkdir -p "$ROOT/results"

echo "==> 启动容器 $NAME"
docker run -d --name "$NAME" \
  -v "$ROOT/results:/workspace/token-cached-pia-diffrent-agent/results" \
  "$IMAGE" sleep infinity >/dev/null

run_inside() {
  # docker exec 不经过 entrypoint，凭据环境要自己加载
  docker exec -e ROUND="$ROUND" -e PAIRS="$PAIRS" -e TASK_TIMEOUT="$TASK_TIMEOUT" "$NAME" bash -lc "
set -a; [ -f \"\$HOME/.config/bench/opencode-go.env\" ] && . \"\$HOME/.config/bench/opencode-go.env\"; set +a
$1"
}

# 采集：从各端库里挑出本次任务对应的记录，统一成扁平/带 models 的 usage.json
COLLECT_FN=$(cat <<'FUNC'
collect_one() {
  client=$1; project=$2; workdir=$3; start=$4; end=$5; ev=$6
  python3 - "$client" "$project" "$workdir" "$start" "$end" "$ev" <<'PY'
import importlib.util, json, os, sys
client, project, workdir, start, end, ev = sys.argv[1:7]
start, end = float(start), float(end)
spec = importlib.util.spec_from_file_location("collect", "collect/collect.py")
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
data = {}
if client == "opencode":
    rows = [r for r in m.collect_opencode(workdir, start) if r["dir"] == workdir]
    if rows:
        data = dict(rows[0]); data.pop("dir", None); data.pop("ts", None)
        data["project"] = project
elif client == "hermes":
    rows = [r for r in m.collect_hermes(workdir, start) if r.get("api_calls")]
    main = [r for r in rows if r.get("model") == "deepseek-v4.1-flash"]
    aux  = [r for r in rows if r.get("model") != "deepseek-v4.1-flash"]
    if main:
        r = main[0]
        data = {"client": "hermes", "project": project, "session": r["session_id"],
                "models": [{"model": r["model"], "api_calls": r["api_calls"],
                            "input": r["input"], "output": r["output"],
                            "reasoning": r["reasoning"],
                            "cache_read": r["cache_read"],
                            "cache_write": r["cache_write"],
                            "estimated_cost": r["estimated_cost"]}]}
        data["models"] += [{"model": a["model"], "api_calls": a["api_calls"],
                            "input": a["input"], "output": a["output"],
                            "reasoning": a["reasoning"],
                            "cache_read": a["cache_read"],
                            "cache_write": a["cache_write"],
                            "estimated_cost": a["estimated_cost"],
                            "task": "title_generation"} for a in aux]
else:  # pi：按会话文件 mtime 落在本次任务时间窗内挑选
    rows = [r for r in m.collect_pi("results/pi-sessions", start)
            if start <= os.path.getmtime(r["file"]) <= end + 5]
    if rows:
        data = dict(rows[0]); data["project"] = project

if data:
    json.dump(data, open(os.path.join(ev, "usage.json"), "w"),
              indent=2, ensure_ascii=False)
    est = data.get("estimated_cost") or sum(m.get("estimated_cost", 0) for m in data.get("models", []))
    calls = data.get("api_calls") or sum(m.get("api_calls", 0) for m in data.get("models", []))
    print("    usage.json -> api_calls=%s estimated_cost=%.6f" % (calls or "-", est or 0))
else:
    print("    !! 没采到用量记录")
PY
}
FUNC
)

FAILED=0
set +e
run_inside "
set -uo pipefail
cd /workspace/token-cached-pia-diffrent-agent
$COLLECT_FN
for pair in $PAIRS; do
  client=\${pair%%:*}; project=\${pair##*:}
  ev=results/evidence/r\${ROUND}-\${client}-\${project}
  workdir=/workspace/token-cached-pia-diffrent-agent/work/r\${ROUND}-\${client}-\${project}
  echo \"=== r\${ROUND} \$client / \$project ===\"
  start=\$(date +%s)
  if ./run/run_task.sh \"\$client\" \"\$project\"; then
    end=\$(date +%s)
    collect_one \"\$client\" \"\$project\" \"\$workdir\" \"\$start\" \"\$end\" \"\$ev\"
  else
    echo \"!! r\${ROUND} \$client / \$project 任务失败，跳过采集\"
    exit 3
  fi
done
"
STATUS=$?
set -e

if [ $STATUS -ne 0 ]; then
  FAILED=1
  echo "!! 运行或采集失败（exit=$STATUS），容器 $NAME 保留，可继续执行："
  echo "   docker exec -e ROUND=$ROUND $NAME bash -lc '<命令>'"
fi

if [ "${KEEP:-0}" = "1" ] || [ $FAILED -ne 0 ]; then
  echo "==> 容器保留：$NAME（用完执行 docker rm -f $NAME）"
else
  docker rm -f "$NAME" >/dev/null
  echo "==> 完成，证据在 results/evidence/r${ROUND}-*"
fi
