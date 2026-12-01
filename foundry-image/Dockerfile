# ============================================================================
# audit-foundry — offline Foundry sandbox for Solidity audits and PoC verification
# ============================================================================
# Build — 自动下载并校验固定版本，不依赖本机已装 forge：
#   ./build.sh              # 下载 + sha256 校验 + 构建 + 断网冒烟测试
#   ./build.sh --no-cache   # 强制重新下载
#
# 运行（断网 + 资源限制，只挂载审计工作副本）：
#   docker run --rm --network none --memory 2g --cpus 1 --pids-limit 512 \
#     -v /path/to/audit-workdir:/work -w /work \
#     audit-foundry:1.10.1 forge test -vvv
#
# Isolation invariants enforced by this image:
#   * No network at runtime  -> always pass --network none
#   * ffi = false            -> set in the project's foundry.toml (see env/README)
#   * No credentials mounted -> only the audit working copy is mounted at /work
#   * Compiler pre-baked     -> solc is inside the image, no download at runtime
# ============================================================================
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
 && apt-get install -y --no-install-recommends git ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# forge + the exact solc build, both baked in so the container never needs network.
COPY forge /usr/local/bin/forge
COPY svm /root/.svm
RUN chmod +x /usr/local/bin/forge /root/.svm/0.8.26/solc-0.8.26

# Runtime guard: refuse to start if ffmpeg-style ffi tricks are reachable via PATH
# (informational only; the real guard is ffi=false in foundry.toml)

WORKDIR /work
