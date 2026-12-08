#!/usr/bin/env bash
# 用法: ./run/run_task.sh <opencode|pi|hermes|chyan> <task>
#   task 见 run/common.sh 的 BASE_COMMIT（如 werkzeug / pytest /
#   pytest-doctest-flags / pytest-tmpdir-race / werkzeug-host-validate）
set -euo pipefail
source "$(dirname "$0")/common.sh"

CLIENT=${1:?client: opencode|pi|hermes|chyan}
TASK=${2:?task: 见 run/common.sh 的 BASE_COMMIT}

TEST_CMD=$(test_cmd "$TASK")
PROMPT_FILE="$ROOT/tasks/$TASK-task.md"
[ -f "$PROMPT_FILE" ] || { echo "缺少任务定义: $PROMPT_FILE" >&2; exit 1; }

PROMPT=$(awk '/^## Prompt$/{f=1;next} f&&/^```/{n++;next} f&&n==1{print}' "$PROMPT_FILE")

WORKDIR=$(prepare_workdir "$CLIENT" "$TASK")
EV="$ROOT/results/evidence/${ROUND:+r$ROUND-}$CLIENT-$TASK"
mkdir -p "$EV"
START=$(date +%s)
echo "client=$CLIENT task=$TASK round=${ROUND:-1} start=$START workdir=$WORKDIR"
cd "$WORKDIR"

PROXY_PID=""
cleanup() { [ -n "$PROXY_PID" ] && kill "$PROXY_PID" 2>/dev/null || true; }
trap cleanup EXIT

# 客户端超时：跑飞时兜底（实测 opencode 完成修复后仍可能不退出）
TASK_TIMEOUT=${TASK_TIMEOUT:-1800}
TIMEOUT=0
set +e
case "$CLIENT" in
  opencode)
    timeout -k 30 "$TASK_TIMEOUT" opencode run --standalone --auto \
      --model "$MODEL#$LEVEL" --title "bench-$TASK" "$PROMPT"
    ;;
  pi)
    timeout -k 30 "$TASK_TIMEOUT" pi --provider opencode-go --model "$MODEL:$LEVEL" -p \
      --session-dir "$ROOT/results/pi-sessions" "$PROMPT"
    ;;
  hermes)
    timeout -k 30 "$TASK_TIMEOUT" hermes chat -Q --oneshot --yolo --provider opencode-go \
      --model "$MODEL_ID" --reasoning "$LEVEL" --in "$WORKDIR" -q "$PROMPT"
    ;;
  chyan)
    # chyan 不记录缓存 token：经本地代理转发并补 usage 字段，落在 EV/usage.jsonl
    CHYAN_HOME_DIR="$ROOT/results/chyan-home"
    mkdir -p "$CHYAN_HOME_DIR"
    python3 - "$CHYAN_HOME_DIR/config.toml" "$PROXY_PORT" <<'PY'
import json, sys
path, port = sys.argv[1], sys.argv[2]
key = json.load(open(__import__("os").path.expanduser("~/.pi/agent/auth.json")))["opencode-go"]["key"]
open(path, "w").write(f'''[llm]
base_url = "http://127.0.0.1:{port}/v1"
model = "deepseek-v4.1-flash"
api_key = "{key}"

[review]
mode = "ai"
''')
PY
    rm -f "$EV/usage.jsonl"
    python3 "$ROOT/run/usage_proxy.py" --port "$PROXY_PORT" \
      --target https://opencode.ai/inference/go --log "$EV/usage.jsonl" &
    PROXY_PID=$!
    sleep 1
    CHYAN_HOME="$CHYAN_HOME_DIR" chyan run "$PROMPT" --auto --format json \
      --work-dir "$WORKDIR" --model "$MODEL_ID" > "$EV/chyan-run.json"
    ;;
esac
CLIENT_RC=$?
set -e
[ "$CLIENT_RC" -eq 124 ] && { TIMEOUT=1; echo "!! 客户端超过 ${TASK_TIMEOUT}s 未退出，已强制结束"; }

eval "$TEST_CMD" 2>&1 | tee "$EV/pytest.txt" | tail -8
git -C "$WORKDIR" diff HEAD > "$EV/diff.patch"
git -C "$WORKDIR" status --porcelain > "$EV/git-status.txt"
echo "--- diff stat ---"
git -C "$WORKDIR" diff HEAD --stat | tail -10
echo "evidence: $EV"
echo "round=${ROUND:-1}" > "$EV/meta.txt"
echo "start=$START" >> "$EV/meta.txt"
echo "end=$(date +%s)" >> "$EV/meta.txt"
echo "client=$CLIENT" >> "$EV/meta.txt"
echo "timeout=$TIMEOUT" >> "$EV/meta.txt"
echo "task=$TASK" >> "$EV/meta.txt"
echo "workdir=$WORKDIR" >> "$EV/meta.txt"
echo "END start=$START end=$(date +%s) client=$CLIENT task=$TASK"
