# syntax=docker/dockerfile:1
# 三端编码 Agent（Hermes / opencode / pi）基准运行镜像
# 只用默认配置，额外只写入 LM Provider（opencode-go）与用于对比验证的最小设置。
#
# 外部依赖通过命名构建上下文传入（见 docker/build.sh）：
#   assets: node 安装包 + 预装好的 npm 全局包
#   hermes: 宿主机 Hermes 安装树（hermes-agent / bin / tools）
FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive
ARG BENCH_USER=chenjim
ARG BENCH_UID=1000

# 基础工具：Git、Python（项目测试环境）、ripgrep/ffmpeg（Hermes 常用依赖）
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl git xz-utils jq sqlite3 less sudo \
        ripgrep ffmpeg build-essential locales \
        python3 python3-venv python3-pip \
    && rm -rf /var/lib/apt/lists/* \
    && sed -i 's/^# *\(en_US.UTF-8\)/\1/' /etc/locale.gen && locale-gen

ENV LANG=en_US.UTF-8 LANGUAGE=en_US.UTF-8 LC_ALL=en_US.UTF-8 TZ=Asia/Shanghai

# Node.js：用宿主机预取的官方包，避免构建时依赖外网速度
COPY --from=assets node.tar.xz /tmp/node.tar.xz
RUN tar -xJf /tmp/node.tar.xz -C /usr/local --strip-components=1 \
    && rm -f /tmp/node.tar.xz && node -v && npm -v

# opencode / pi：用宿主机预装好的 npm 全局包，只保留 glibc x64 平台二进制
COPY --from=assets npm/node_modules /usr/local/lib/node_modules
RUN rm -rf /usr/local/lib/node_modules/@opencode/cli-linux-x64-musl \
           /usr/local/lib/node_modules/@opencode/cli-linux-x64-baseline-musl \
           /usr/local/lib/node_modules/@opencode/cli-linux-x64-baseline \
    && chmod -R a+rX /usr/local/lib/node_modules \
    && ln -sf ../lib/node_modules/@opencode/cli/bin/opencode.exe /usr/local/bin/opencode \
    && ln -sf ../lib/node_modules/@earendil-works/pi-coding-agent/dist/bundle/cli.js /usr/local/bin/pi \
    && chmod 755 /usr/local/lib/node_modules/@opencode/cli/bin/opencode.exe \
                /usr/local/lib/node_modules/@earendil-works/pi-coding-agent/dist/bundle/cli.js \
    && opencode --version && pi --version

# Hermes：宿主机安装树（含其运行时 Python 与 venv），路径与 HOME 保持一致
COPY --from=hermes --chown=${BENCH_UID}:${BENCH_UID} . /home/${BENCH_USER}/.hermes

# 非 root 运行用户（uid 与宿主机开发用户对齐；Ubuntu 镜像自带的 ubuntu 用户占着 1000）
RUN userdel -r ubuntu 2>/dev/null || true
RUN useradd -m -u ${BENCH_UID} -s /bin/bash ${BENCH_USER} \
    && echo "${BENCH_USER} ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/${BENCH_USER} \
    && chmod 440 /etc/sudoers.d/${BENCH_USER} \
    && mkdir -p /home/${BENCH_USER}/.local/bin \
    && chown -R ${BENCH_UID}:${BENCH_UID} /home/${BENCH_USER}/.local \
    && ls -d /home/${BENCH_USER}/.hermes/hermes-agent

USER ${BENCH_USER}
ENV HOME=/home/${BENCH_USER}
WORKDIR /home/${BENCH_USER}
ENV PATH=/home/${BENCH_USER}/.local/bin:/usr/local/bin:/usr/bin:/bin

# Hermes 命令入口（官方安装器写入 ~/.local/bin）
RUN ln -sf "$HOME/.hermes/hermes-agent/.hermes/bin/hermes" "$HOME/.local/bin/hermes" \
    && hermes --version

# 凭据：由 build.sh 从宿主机读取，经 BuildKit secret 传入，不进入镜像历史
RUN --mount=type=secret,id=pi_auth \
    --mount=type=secret,id=opencode_auth \
    --mount=type=secret,id=opencode_go_key \
    mkdir -p "$HOME/.pi/agent" "$HOME/.config/opencode" "$HOME/.config/bench" \
    && cp /run/secrets/pi_auth "$HOME/.pi/agent/auth.json" \
    && chmod 600 "$HOME/.pi/agent/auth.json" \
    && opencode auth import /run/secrets/opencode_auth \
    && { printf "export OPENCODE_GO_API_KEY='"; cat /run/secrets/opencode_go_key; printf "'\n"; } \
        > "$HOME/.config/bench/opencode-go.env" \
    && chmod 600 "$HOME/.config/bench/opencode-go.env"

# 其余保持各端默认，只声明 provider 与默认模型
RUN cat > "$HOME/.pi/agent/models.json" <<'EOF'
{
  "$schema": "https://opencode.ai/config.json",
  "providers": {
    "opencode-go": {
      "name": "OpenCode Go",
      "baseUrl": "https://opencode.ai/zen/go/v1",
      "api": "openai-completions"
    }
  }
}
EOF
RUN cat > "$HOME/.pi/agent/settings.json" <<'EOF'
{
  "defaultProvider": "opencode-go",
  "defaultModel": "deepseek-v4.1-flash"
}
EOF
# 模型目录（含单价），供 collect.py 估算成本；离线可用，避免首次运行才去拉取
COPY --from=assets --chmod=644 pi-models-store.json \
     /home/chenjim/.pi/agent/models-store.json
RUN cat > "$HOME/.config/opencode/opencode.json" <<'EOF'
{
  "$schema": "https://opencode.ai/config.json",
  "model": "opencode-go/deepseek-v4.1-flash"
}
EOF
RUN cat > "$HOME/.hermes/config.yaml" <<'EOF'
model:
  default: deepseek-v4.1-flash
  provider: opencode-go
  base_url: https://opencode.ai/zen/go/v1
  api_mode: chat_completions
agent:
  reasoning_effort: max
EOF

# 项目本体：代码、基线仓库、结果证据（work/ 与 .venv/ 由 .dockerignore 排除）
COPY --chown=${BENCH_UID}:${BENCH_UID} . /workspace/token-cached-pia-diffrent-agent
WORKDIR /workspace/token-cached-pia-diffrent-agent

# 统一测试环境（依赖清单见 docker/requirements-bench.txt）
# wheel 由 build.sh 在宿主机预下载，这里离线安装，避免构建时网络抖动
COPY --from=assets --chmod=755 wheels /opt/wheels
COPY --chmod=644 docker/requirements-bench.txt /tmp/requirements-bench.txt
RUN python3 -m venv .venv \
    && .venv/bin/pip install -q --no-index --find-links=/opt/wheels --upgrade pip \
    && .venv/bin/pip install -q --no-index --find-links=/opt/wheels \
        -r /tmp/requirements-bench.txt \
    && .venv/bin/python -c "import pytest, numpy, matplotlib, hypothesis; print('venv ok')"

# 入口：加载 LM Provider 环境变量后执行命令
COPY --chown=${BENCH_UID}:${BENCH_UID} docker/entrypoint.sh /usr/local/bin/bench-entrypoint
RUN sudo chmod 755 /usr/local/bin/bench-entrypoint

ENTRYPOINT ["/usr/local/bin/bench-entrypoint"]
CMD ["bash"]
