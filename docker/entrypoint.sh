#!/usr/bin/env bash
# 容器入口：加载 LM Provider 凭据后执行用户命令
set -e
if [ -f "$HOME/.config/bench/opencode-go.env" ]; then
  set -a
  # shellcheck disable=SC1091
  . "$HOME/.config/bench/opencode-go.env"
  set +a
fi
exec "$@"
