# 环境搭建脚本 (setup.sh)

一次性搭建审计运行环境。目标机器需可联网（仅限搭建阶段），**审计阶段全程断网**。

## 1. 安装工具链

```bash
# git
sudo apt-get update && sudo apt-get install -y git ca-certificates curl

# Foundry (固定在 1.10.1，与版本记录一致)
curl -L https://foundry.paradigm.xyz | bash
source ~/.bashrc
foundryup --install 1.10.1

# 确认 solc 0.8.26 就位
forge use 0.8.26 || (forge build --help >/dev/null; echo "若缺 solc 请让某次 forge build 触发下载")
ls ~/.svm/0.8.26/solc-0.8.26
```

## 2. 构建离线沙箱镜像

```bash
cd ~/audit-lab
chmod +x build.sh
./build.sh
docker images audit-foundry
```

## 3. 预置依赖（断网前必须完成）

审计工作副本必须自带 `lib/` 依赖（forge-std 等），因为容器内无法联网 `forge install`：

```bash
# 在联网机器上把依赖装进项目再复制进隔离目录
git clone --depth 1 https://github.com/foundry-rs/forge-std /tmp/forge-std
# 然后 cp -r /tmp/forge-std <audit-workdir>/lib/forge-std && rm -rf <audit-workdir>/lib/forge-std/.git
```

## 4. 每次审计的强制运行方式

```bash
docker run --rm --network none \
  -v "$AUDIT_WORKDIR":/work -w /work \
  audit-foundry:1.10.1 forge test -vvv
```

- `--network none`：容器无任何网卡，DNS/HTTP 全不可用。
- 只挂载被审项目的临时副本，不挂载 `$HOME`、`~/.hermes`、任何凭据目录。
- 项目的 `foundry.toml` 必须含 `ffi = false`。
