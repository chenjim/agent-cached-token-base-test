#!/usr/bin/env bash
# 公共变量与工作副本准备：每客户端独立副本，避免互相污染
set -euo pipefail

# 以脚本所在目录定位仓库根，避免硬编码绝对路径
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
MODEL_ID=deepseek-v4.1-flash
MODEL=opencode-go/$MODEL_ID
LEVEL=${LEVEL:-max}
# chyan 采集代理端口（本机固定）
PROXY_PORT=${PROXY_PORT:-38471}

# 任务定义：task -> base commit
# 任务 id 形如 <project>-<slug>；历史任务沿用裸项目名（werkzeug / pytest）
declare -A BASE_COMMIT=(
  [werkzeug]=efa80bff0ac50824ea4f7d848a10001cc614c893
  [pytest]=59200df778adf8079df6125d60662908ac0a0646
  # 难度更高的试点任务
  [pytest-doctest-flags]=6a9ba0f02f827a54cff6ab4da0dddecd65444ff6
  [pytest-tmpdir-race]=72c941a553140a946a4fe08cf49b3372a30cea86
  [werkzeug-host-validate]=ef10b724f500f9c3f28f117a4f2a62ca273ff6fb
)

# task -> 目标测试命令（在 work 目录下执行）
test_cmd() {
  case "$1" in
    werkzeug)
      echo "PYTHONPATH=\$PWD/src $ROOT/.venv/bin/python -m pytest tests/test_http.py tests/test_wrappers.py -q" ;;
    pytest)
      echo "PYTHONPATH=\$PWD/src $ROOT/.venv/bin/python -m pytest testing/test_junitxml.py -q" ;;
    pytest-doctest-flags)
      echo "PYTHONPATH=\$PWD/src $ROOT/.venv/bin/python -m pytest testing/test_doctest.py -q" ;;
    pytest-tmpdir-race)
      echo "PYTHONPATH=\$PWD/src $ROOT/.venv/bin/python -m pytest testing/test_pathlib.py testing/test_tmpdir.py -q" ;;
    werkzeug-host-validate)
      echo "PYTHONPATH=\$PWD/src $ROOT/.venv/bin/python -m pytest tests/sansio/test_utils.py -q" ;;
    *) echo "未知任务: $1" >&2; return 1 ;;
  esac
}

# task -> 所属基线仓库
task_project() {
  case "$1" in
    werkzeug*) echo werkzeug ;;
    pytest*)   echo pytest ;;
    *) echo "无法从任务名推断项目: $1" >&2; return 1 ;;
  esac
}

# 准备干净工作副本：work/<name>-<project>
# 1) 从 base 仓库本地克隆（保留 .git，便于 git diff）
# 2) 检出任务 base commit
# 3) 应用 tests-only patch（让测试先失败）
prepare_workdir() {
  local name=$1 task=$2
  local project
  project=$(task_project "$task")
  local src="$ROOT/projects/base/$project"
  local dst="$ROOT/work/${ROUND:+r$ROUND-}$name-$task"
  local commit="${BASE_COMMIT[$task]:-}"
  local patch="$ROOT/tasks/patches/$task-tests.patch"

  [ -d "$src" ] || { echo "缺少基线仓库: $src" >&2; exit 1; }
  rm -rf "$dst"
  mkdir -p "$ROOT/work"

  git clone -q --local --no-hardlinks "$src" "$dst"
  if [ -n "$commit" ]; then
    git -C "$dst" checkout -q "$commit"
  fi
  # 抹掉上游历史与 PR 引用，防止 agent 直接 checkout 官方修复
  rm -rf "$dst/.git"
  git -C "$dst" init -q
  git -C "$dst" add -A
  git -C "$dst" -c user.name=bench -c user.email=bench@local commit -q -m "bench: base state"
  # setuptools-scm 构建产物：测试需要 _pytest._version
  local vfile="$dst/src/_pytest/_version.py"
  if [ -d "$dst/src/_pytest" ] && [ ! -f "$vfile" ]; then
    cat > "$vfile" <<'VER'
# bench: 代替 setuptools-scm 生成
version = "9.9.9.dev0"
__version__ = version
version_tuple = (9, 9, 9, "dev0")
VER
  fi

  if [ -f "$patch" ]; then
    git -C "$dst" apply "$patch" || { echo "tests patch 应用失败: $patch" >&2; exit 1; }
    git -C "$dst" add -A
    git -C "$dst" -c user.name=bench -c user.email=bench@local commit -q -m "bench: apply failing tests"
  fi
  echo "$dst"
}
