# ============================================================================
# build.sh — 从零构建离线审计沙箱镜像（不依赖本机任何未入库的二进制）
# ============================================================================
# 用法：
#   ./build.sh              # 下载 + 校验哈希 + 构建镜像
#   ./build.sh --no-cache   # 忽略已下载的缓存，重新下载
#
# 需要网络（仅限构建阶段）。产出镜像运行时不需网络（--network none）。
#
# 校验的固定版本与哈希（写死，防止被替换）：
#   forge tarball  : foundry_v1.10.1_linux_amd64.tar.gz
#                    sha256 577ba5548f74748c7e75bd324a98084b8812b1a34001b5c9527c832975ad06bc
#   forge 二进制   : sha256 69cd4a23d3d04692d0b101df0b7a9a9d7bc29339bdf24f8fdcad9afd0e1656ac
#   solc 0.8.26    : solc-linux-amd64-v0.8.26+commit.8a97fa7a
#                    sha256 d5f23436f443edb85d8e76906d12f0a86ce0490e7663a9e608efeb7a93f149ef
# ============================================================================
set -euo pipefail

FORGE_VERSION="1.10.1"
SOLC_VERSION="0.8.26"
SOLC_LONG="0.8.26+commit.8a97fa7a"

FORGE_TARBALL_SHA256="577ba5548f74748c7e75bd324a98084b8812b1a34001b5c9527c832975ad06bc"
FORGE_BIN_SHA256="69cd4a23d3d04692d0b101df0b7a9a9d7bc29339bdf24f8fdcad9afd0e1656ac"
SOLC_SHA256="d5f23436f443edb85d8e76906d12f0a86ce0490e7663a9e608efeb7a93f149ef"

FORGE_TARBALL_URL="https://github.com/foundry-rs/foundry/releases/download/v${FORGE_VERSION}/foundry_v${FORGE_VERSION}_linux_amd64.tar.gz"
SOLC_URL="https://binaries.soliditylang.org/linux-amd64/solc-linux-amd64-v${SOLC_LONG}"

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/audit-lab"
mkdir -p "$CACHE_DIR"

cd "$(dirname "$0")"

NO_CACHE=0
[ "${1:-}" = "--no-cache" ] && NO_CACHE=1

# --- 依赖检查 -------------------------------------------------------------
for cmd in curl sha256sum tar docker; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "ERROR: 缺少命令 $cmd" >&2; exit 1; }
done

# --- 下载并校验 forge -----------------------------------------------------
FORGE_TARBALL="$CACHE_DIR/foundry_v${FORGE_VERSION}_linux_amd64.tar.gz"
if [ "$NO_CACHE" = "1" ] || [ ! -f "$FORGE_TARBALL" ]; then
  echo ">> 下载 forge v${FORGE_VERSION}"
  curl -fsSL -o "$FORGE_TARBALL" "$FORGE_TARBALL_URL"
fi
echo ">> 校验 forge tarball sha256"
echo "${FORGE_TARBALL_SHA256}  ${FORGE_TARBALL}" | sha256sum -c - >/dev/null \
  || { echo "ERROR: forge tarball 哈希不匹配" >&2; exit 1; }

EXTRACT_DIR="$CACHE_DIR/foundry-v${FORGE_VERSION}"
rm -rf "$EXTRACT_DIR"; mkdir -p "$EXTRACT_DIR"
tar xzf "$FORGE_TARBALL" -C "$EXTRACT_DIR"

echo ">> 校验 forge 二进制 sha256"
echo "${FORGE_BIN_SHA256}  ${EXTRACT_DIR}/forge" | sha256sum -c - >/dev/null \
  || { echo "ERROR: forge 二进制哈希不匹配" >&2; exit 1; }

# --- 下载并校验 solc ------------------------------------------------------
SOLC_BIN="$CACHE_DIR/solc-${SOLC_VERSION}"
if [ "$NO_CACHE" = "1" ] || [ ! -f "$SOLC_BIN" ]; then
  echo ">> 下载 solc ${SOLC_LONG}"
  curl -fsSL -o "$SOLC_BIN" "$SOLC_URL"
fi
echo ">> 校验 solc sha256"
echo "${SOLC_SHA256}  ${SOLC_BIN}" | sha256sum -c - >/dev/null \
  || { echo "ERROR: solc 哈希不匹配" >&2; exit 1; }
chmod +x "$SOLC_BIN"

# --- 组装构建上下文 -------------------------------------------------------
CTX="$CACHE_DIR/build-ctx"
rm -rf "$CTX"; mkdir -p "$CTX/svm/${SOLC_VERSION}"
cp "$EXTRACT_DIR/forge" "$CTX/forge"
cp "$SOLC_BIN" "$CTX/svm/${SOLC_VERSION}/solc-${SOLC_VERSION}"
cp Dockerfile "$CTX/Dockerfile"

echo ">> 构建镜像 audit-foundry:${FORGE_VERSION}"
docker build -t "audit-foundry:${FORGE_VERSION}" "$CTX"
rm -rf "$CTX"

# --- 冒烟测试（断网运行） -------------------------------------------------
echo ">> 冒烟测试：--network none 下运行 forge --version"
docker run --rm --network none audit-foundry:${FORGE_VERSION} forge --version

echo ""
echo "完成：audit-foundry:${FORGE_VERSION}"
echo "运行方式："
echo "  docker run --rm --network none --memory 2g --cpus 1 --pids-limit 512 \\"
echo "    -v <audit-workdir>:/work -w /work audit-foundry:${FORGE_VERSION} forge test -vvv"
