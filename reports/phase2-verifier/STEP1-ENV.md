# 阶段 2 · 步骤 1：环境与基线（已完成）

## 资源检查（开工前）

- 内存：15984 MB 总 / 11948 MB 可用
- 磁盘：`/` 25G 可用（49% 使用），`/tmp/tmpfs` 7.2G 可用
- CPU：4 核（容器限 1 核，符合红线）

结论：不紧张，继续。

## 依赖（提前下载，随工作副本带入容器）

上游仓库 `lib/` 是空目录（git submodule 未初始化）。依赖在**宿主机联网一次性下载**后，
随工作副本以 bind mount 方式带入，容器内**无网络**。

| 依赖 | 版本 | 来源 |
|---|---|---|
| openzeppelin-contracts | v5.1.0 (`69c8def5`) | github.com/OpenZeppelin/openzeppelin-contracts |
| openzeppelin-contracts-upgradeable | v5.1.0 | github.com/OpenZeppelin/openzeppelin-contracts-upgradeable |
| forge-std | v1.9.4 (`1eea5bae`) | github.com/foundry-rs/forge-std |

版本选择依据：源码 import 均为 `@openzeppelin/contracts/access/extensions/...` 与
`.../token/ERC20/extensions/ERC20PermitUpgradeable.sol`，这是 OZ 5.x 的目录布局（4.x 无 `access/extensions/`）。

## 隔离配置（照红线）

```
docker run --rm --network none --memory 2g --cpus 1 --pids-limit 512 \
  -v /tmp/verifier-full:/w -w /w audit-foundry:1.10.1
```

- `--network none`：容器内无法解析外网（阶段 0 已验证）
- `ffi = false`：foundry.toml 未开启 ffi，默认 false
- 只挂载 `/tmp/verifier-full`（临时副本，非原始仓库）
- **不挂载**：docker.sock、~/.hermes、任何凭据/私钥
- 未连接任何主网/测试网，未发送任何交易

## 编译

```
Compiling 97 files with Solc 0.8.26
Solc 0.8.26 finished in 76.43s
Compiler run successful!
```

断网容器内编译**通过**。（另有若干 lint warning：`block.timestamp` 比较、
循环内外部调用等，非错误。）

## 现有测试

```
Ran 6 test suites in 53.36ms (51.59ms CPU time): 74 tests passed, 0 failed, 0 skipped (74 total tests)
```

| Suite | 通过 |
|---|---|
| KHYPE.t.sol | 12 |
| OracleManager.t.sol | 13 |
| PauserRegistry.t.sol | 12 |
| StakingAccountant.t.sol | 12 |
| StakingManager.t.sol | 14 |
| ValidatorManager.t.sol | 11 |
| **合计** | **74** |

完整原始输出见 `env-baseline-tests.log`（本目录）。

**结论：环境可用，基线全绿。可以进入步骤 2。**

## 备注

- `clean/` 目录（审计时用的）只有 `src/`，没有 `test/` 和 `lib/`。
  本轮用**完整仓库副本** `/tmp/verifier-full`（含 test/ 与 lib/），基线更有说服力。
- 完整副本由 `repo-src`（含 .git）复制而来，**排除** `.git`、`out`、`cache`，
  再把 vendor 依赖填进 `lib/`。原始 `repo-src` 与 `clean/` 均未改动。
