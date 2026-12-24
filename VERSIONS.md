# 版本记录

构建/验证于 2026-12-01。

## 工具链

- **forge**: 1.10.1
  - commit: `7c15a1dd0ca75f2b4d6d7961ac55aacbe5cf6378`
  - build timestamp: 2026-11-26T19:16:30Z
  - build profile: build
- **solc**: 0.8.26+commit.8a97fa7a.Linux.g++
- **Docker**: 已用于构建/运行离线沙箱
- **git**: 构建机需 ≥2.40

## 上游技能库

- **repo**: https://github.com/pashov/skills
- **commit**: `eacfc09` (main)
- **date**: 2026-10-21
- **license**: MIT（保留原 LICENSE，见仓库根 LICENSE）
- **solidity-auditor VERSION**: 4.1
- 本仓库以该 commit 为基底，remote 原名 `origin` 已改名 `upstream`。

## 校验哈希（build.sh 内置，防止被替换）

- **forge tarball**: `foundry_v1.10.1_linux_amd64.tar.gz`
  - sha256 `577ba5548f74748c7e75bd324a98084b8812b1a34001b5c9527c832975ad06bc`
- **forge 二进制**: sha256 `69cd4a23d3d04692d0b101df0b7a9a9d7bc29339bdf24f8fdcad9afd0e1656ac`
- **solc 0.8.26**: `solc-linux-amd64-v0.8.26+commit.8a97fa7a`
  - sha256 `d5f23436f443edb85d8e76906d12f0a86ce0490e7663a9e608efeb7a93f149ef`
  - keccak256 `0x9d138fc8bb5c20b4aaaa3a868d16eb897584ce8536a5c3a466d718e47ccbafb7`
  - 与官方 `binaries.soliditylang.org/linux-amd64/list.json` 一致（已核）。

以上哈希均已实测核对：官方 tarball 内 forge == 本机曾用 forge == `69cd4a23…`，证明二进制未被篡改。

## 沙箱镜像

- **tag**: `audit-foundry:1.10.1`
- **base**: ubuntu:24.04
- **内容**: git + ca-certificates + forge(1.10.1) + solc(0.8.26) 预烘焙

## 验证记录（阶段 0）

- 离线 `forge test` 通过：`[PASS] testInc() (gas: 205699)`，1 passed 0 failed。
- 断网验证：容器内 `git ls-remote https://github.com` → `Could not resolve host: github.com`。
- `ffi = false` 生效。
- cheatcode 验证：`vm.deal` / `vm.store` 在沙箱内可用（阶段 2 PoC 需要）。

## static-scan（阶段 5，2026-12-24）

- **slither-analyzer**: 0.11.6
  - wheel `slither_analyzer-0.11.6-py3-none-any.whl`
  - sha256 `01f809198d3f171e2d768569c0054c96af5736614e183c64f42c9b51636c33c1`
- **crytic-compile**: 0.4.2
- **solc-select**: 1.2.0
- 依赖集合（venv `pip freeze`，47 个包）以该 sha256 的 wheel 为锚；上游未提供整包哈希。
- detector 数量以 0.11.6 为准（102 个），`static-scan/references/swc-mapping.md` 按此版本编写。
- 运行方式：`python3 -m venv` + `pip install slither-analyzer==0.11.6`（**装包是唯一联网步骤**）；
  扫描阶段离线，读已编译的 Foundry artifacts。
