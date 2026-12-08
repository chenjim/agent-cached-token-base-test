#!/usr/bin/env bash
# 构建三端基准镜像。
#
# 分两步：
#   1) 在宿主机预取镜像依赖（node 包、npm 全局包、Hermes 安装树）；
#      容器内访问 nodejs.org / npm 只有 ~80KB/s，构建时现拉会超时。
#   2) 把凭据经 BuildKit secret 传入，执行 docker build。
#
# 用法：./docker/build.sh
#   IMAGE=agent-bench:v1   镜像名
#   REFRESH=1              强制重新预取（升级版本时用）
#   KEEP_SECRETS=1         保留 docker/.context 里的凭据（默认构建后删除）
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ASSETS="$ROOT/docker/.assets"
SKEL="$ROOT/docker/.hermes-skel"
CTX="$ROOT/docker/.context"
IMAGE=${IMAGE:-agent-bench:latest}
NODE_VERSION=${NODE_VERSION:-22.23.5}
OPENCODE_VERSION=${OPENCODE_VERSION:-2.4.4}
PI_VERSION=${PI_VERSION:-1.4.0}
HERMES_SRC=${HERMES_SRC:-$HOME/.hermes}

mkdir -p "$ASSETS" "$CTX"
chmod 700 "$CTX"

# ---------- 1) 预取依赖 ----------

if [ ! -f "$ASSETS/node.tar.xz" ] || [ "${REFRESH:-0}" = 1 ]; then
  echo "==> 下载 Node v$NODE_VERSION"
  rm -f "$ASSETS/node.tar.xz"
  curl -fSL --retry 5 --retry-all-errors -C - \
    -o "$ASSETS/node.tar.xz" \
    "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.xz"
fi

if [ ! -d "$ASSETS/npm/node_modules" ] || [ "${REFRESH:-0}" = 1 ]; then
  echo "==> 预装 npm 全局包"
  rm -rf "$ASSETS/npm"
  npm install --prefix "$ASSETS/npm" --no-audit --no-fund \
    "@opencode/cli@${OPENCODE_VERSION}" \
    "@earendil-works/pi-coding-agent@${PI_VERSION}"
fi

# 模型目录缓存：含各模型单价，collect.py 估算成本要用（opencode-go 部分）
if [ -f "$HOME/.pi/agent/models-store.json" ]; then
  cp "$HOME/.pi/agent/models-store.json" "$ASSETS/pi-models-store.json"
fi

# pip wheel：镜像内 python 是 3.12，宿主机是 3.11，必须按目标解释器下载
if [ ! -d "$ASSETS/wheels" ] || [ "${REFRESH:-0}" = 1 ]; then
  echo "==> 预下载 Python wheel（cp312）"
  rm -rf "$ASSETS/wheels"
  mkdir -p "$ASSETS/wheels"
  python3 -m pip download -q \
    --dest "$ASSETS/wheels" \
    --only-binary=:all: \
    --python-version 3.12 --implementation cp --abi cp312 \
    --platform manylinux2014_x86_64 --platform manylinux_2_17_x86_64 \
    --platform manylinux_2_28_x86_64 --platform any \
    -r "$ROOT/docker/requirements-bench.txt" pip setuptools wheel
fi

if [ ! -d "$SKEL/hermes-agent" ] || [ "${REFRESH:-0}" = 1 ]; then
  echo "==> 复制 Hermes 安装树（跳过 .git / node_modules / tests / 文档 / 旧依赖环境）"
  rm -rf "$SKEL"
  mkdir -p "$SKEL/hermes-agent" "$SKEL/bin" "$SKEL/tools" "$SKEL/installs"
  rsync -aH \
    --exclude='.git/' --exclude='node_modules/' --exclude='tests/' \
    --exclude='website/' --exclude='docs/' --exclude='__pycache__' \
    --exclude='venv/' \
    "$HERMES_SRC/hermes-agent/" "$SKEL/hermes-agent/"
  rsync -aH "$HERMES_SRC/bin/" "$SKEL/bin/"
  # 工具链：除浏览器/chromium 与 computer-use 驱动外的全部（Hermes 的 pm 会校验，
  # 缺了会判定 "install out of sync" 并在首次启动时联网重建依赖环境，反而更大）
  rsync -aH --exclude='chromium-*' --exclude='cua-driver-*' \
    "$HERMES_SRC/tools/" "$SKEL/tools/"
  # 依赖环境（pm 管理的 venv）在 installs/<id>/environments/ 下，
  # 只保留 facts.json 引用的那一份，其余是历史代次
  rsync -aH --exclude='.install.lock' "$HERMES_SRC/installs/" "$SKEL/installs/"
  python3 - "$SKEL/installs" <<'PY'
import glob, os, re, shutil, sys
root = sys.argv[1]
refs = set()
for facts in glob.glob(os.path.join(root, '*', 'facts.json')):
    with open(facts) as fh:
        refs |= set(re.findall(r'/environments/([0-9a-f]{32})', fh.read()))
dropped = 0
for env in glob.glob(os.path.join(root, '*', 'environments', '*')):
    if os.path.basename(env) not in refs:
        shutil.rmtree(env, ignore_errors=True)
        dropped += 1
print(f'    保留 {len(refs)} 个依赖环境，清理 {dropped} 个旧代次')
PY
fi

# ---------- 2) 凭据 ----------

python3 - "$CTX" <<'PY'
import json, os, pathlib, sys
ctx = pathlib.Path(sys.argv[1])
src = json.load(open(os.path.expanduser('~/.pi/agent/auth.json')))
entry = src.get('opencode-go')
if not entry:
    raise SystemExit('~/.pi/agent/auth.json 里没有 opencode-go 凭据')
(ctx / 'pi_auth.json').write_text(json.dumps({'opencode-go': entry}))
key = entry.get('key') if isinstance(entry, dict) else None
if not key:
    raise SystemExit('opencode-go 凭据里没有 key 字段')
(ctx / 'opencode_go_key').write_text(key)
PY

opencode auth export \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print(json.dumps([e for e in d if e.get("integrationID")=="opencode-go"]))' \
  > "$CTX/opencode_auth.json"
chmod 600 "$CTX"/*

# ---------- 3) 构建 ----------

echo "==> 构建镜像 $IMAGE"
docker build \
  --secret id=pi_auth,src="$CTX/pi_auth.json" \
  --secret id=opencode_auth,src="$CTX/opencode_auth.json" \
  --secret id=opencode_go_key,src="$CTX/opencode_go_key" \
  --build-context assets="$ASSETS" \
  --build-context hermes="$SKEL" \
  -f "$ROOT/docker/Dockerfile" \
  -t "$IMAGE" \
  "$ROOT"

if [ "${KEEP_SECRETS:-0}" != "1" ]; then
  rm -rf "$CTX"
fi
echo "==> 完成：$IMAGE"
