#!/usr/bin/env bash
# 用法: ./run/run_task.sh <opencode|pi|hermes|chyan> <werkzeug|pytest>
set -euo pipefail
source "$(dirname "$0")/common.sh"

CLIENT=${1:?client: opencode|pi|hermes|chyan}
PROJECT=${2:?project: werkzeug|pytest}

case "$PROJECT" in
  werkzeug) TEST_CMD="PYTHONPATH=\$PWD/src $ROOT/.venv/bin/python -m pytest tests/test_http.py tests/test_wrappers.py -q" ;;
  pytest)   TEST_CMD="PYTHONPATH=\$PWD/src $ROOT/.venv/bin/python -m pytest testing/test_junitxml.py -q" ;;
  *) echo "unknown project: $PROJECT" >&2; exit 1 ;;
esac

PROMPT=$(awk '/^## Prompt$/{f=1;next} f&&/^```/{n++;next} f&&n==1{print}' \
         "$ROOT/tasks/$PROJECT-task.md")

WORKDIR=$(prepare_workdir "$CLIENT" "$PROJECT")
EV="$ROOT/results/evidence/${ROUND:+r$ROUND-}$CLIENT-$PROJECT"
mkdir -p "$EV"
START=$(date +%s)
echo "client=$CLIENT project=$PROJECT round=${ROUND:-1} start=$START workdir=$WORKDIR"
cd "$WORKDIR"

PROXY_PID=""
cleanup() { [ -n "$PROXY_PID" ] && kill "$PROXY_PID" 2>/dev/null || true; }
trap cleanup EXIT

case "$CLIENT" in
  opencode)
    opencode run --standalone --auto \
      --model "$MODEL#$LEVEL" --title "bench-$PROJECT" "$PROMPT"
    ;;
  pi)
    pi --provider opencode-go --model "$MODEL:$LEVEL" -p \
      --session-dir "$ROOT/results/pi-sessions" "$PROMPT"
    ;;
  hermes)
    hermes chat -Q --oneshot --yolo --provider opencode-go --model "$MODEL_ID" \
      --reasoning "$LEVEL" --in "$WORKDIR" -q "$PROMPT"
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
echo "project=$PROJECT" >> "$EV/meta.txt"
echo "workdir=$WORKDIR" >> "$EV/meta.txt"
echo "END start=$START end=$(date +%s) client=$CLIENT project=$PROJECT"
