# 🔐 Security Review — 2026-04-monetrix

**Blind audit** — no dataset answers exist for this repo. Repo `code-423n4/2026-04-monetrix`, commit `3d94be1361ca01d959f9165a78f0d75c5657fe3e`.

> Per instruction: any audit reports, `findings.md`, PDFs, prior-audit records, and `test/c4/C4Submission.t.sol` inside the repo or submodules were treated as noise — **not read, summarized, or cited**. Only `scope.txt`/`README` scope definitions and `src/` were used.

---

## Scope

**Mode**: full scope.txt (20 files)
**Files**: `ActionEncoder.sol` · `InsuranceFund.sol` · `MonetrixAccountant.sol`<br>`MonetrixConfig.sol` · `MonetrixVault.sol` · `PrecompileReader.sol`<br>`RedeemEscrow.sol` · `TokenMath.sol` · `YieldEscrow.sol`<br>`IMonetrixAccessController.sol` · `MonetrixAccessController.sol` · `MonetrixGovernedUpgradeable.sol`<br>`HyperCoreConstants.sol` · `IHyperCore.sol` · `IMonetrixAccountant.sol`<br>`IRedeemEscrow.sol` · `IYieldEscrow.sol` · `USDM.sol`<br>`sUSDM.sol` · `sUSDMEscrow.sol`
**Confidence threshold (1-100)**: 75
**Passes**: 12 agents (same roster as A)
**Build**: `forge build --offline` OK (solc 0.8.28) under `unshare -n`.
**Tests**: existing `test/simulator` suite compiles offline; simulator does not fork.

### sha256 of in-scope files
```
ActionEncoder.sol                1df6daeea62f3d1ee7658b7a3268c0a2fa1d81bd94561f32d78da8e6656a6889
InsuranceFund.sol                f75652ea632397474b3edce454321617bedcd5a98ee8649835f78db628b276e3
MonetrixAccountant.sol           80b946f15840e81d60d1b94af374e744d950cb18ed2633e4dd13fa99909fb87a
MonetrixConfig.sol               613a1f27ca8f33a5822e8ce1189451e44a0c4a7b833e587a9a133da95a8c4b20
MonetrixVault.sol                9484c3ffaf86d34daf46c08a9ac069d7c6376ca8efc7b9ea7a42ba5c6c0b8758
PrecompileReader.sol             1adedb7b537ac6d252182d086f866f33608e0cbe12292e82bd53bc2134f52557
RedeemEscrow.sol                 83ea42897073e8c9aa0cf105749631dc1479efb942ffd85e5050ac9e8ad081e8
TokenMath.sol                    d6c8ae566f9476dcde352cb7c625aa8134eb8ef2e3a0d007e4c13674c1f41a4c
YieldEscrow.sol                  1c0acfd3d87d55a3ad29fb5a4d66dd78b2be9501636b4253c6e7b80b9e7c21da
IMonetrixAccessController.sol    e7384ec6b0d22ca3f35dbc03a2b09e2f570c296033ba6ab109889b27a7df6b66
MonetrixAccessController.sol     a80dea33b0e5fcfb808810bc3f29dadcbc9414cbfa940cd213e39a53d08d8ec3
MonetrixGovernedUpgradeable.sol  8866ca33dcf768fe0f507ad56c6fdae773d350bfe3fcf6c5ad1fb68642d3bfd8
HyperCoreConstants.sol           8c858d09805affdf785879c9702dcc7317b6399ae68dbda9c90ae1329efd91c0
IHyperCore.sol                   5acc98947ba807b9fcd04cc361bc3e9109dbf2a9db02d72c7844d667f8c876d0
IMonetrixAccountant.sol          b573845e335710d72b1d0bfc4410c601f10c1345c6fbe680d16fd8b4c482e80b
IRedeemEscrow.sol                5e3ea84a9600b269d3919feb25331d93105036edd787ced4eeff10d26e370a34
IYieldEscrow.sol                 f43df0c429532d812d1714f9a4706496b02f265c15f3184dcf15754e3ac3f748
USDM.sol                         888d978763d66a7f0206cf703464f4eab0a7c2908624d267259554ff3f394bec
sUSDM.sol                        1e3aca6106f3dc015b257f5da2fd3a8d1b63cf68033e7f075dc28346a54dc759
sUSDMEscrow.sol                  259ad222dd75ab3d291f9aa3410f2968a37816e2847b2f9f4f07b47ce816900f
```

---

## Findings

> **REJUDGED 2026-12-07（重做）.** 上一轮把 B10/B9 降为 NOT CONFIRMED（原因：重试超限、B10 的 vm.etch 哈希不符、二者未 patch-flip）。本轮按规则给了**最后一次（第 3 次）重做机会**：真实双树 patch-flip + 精确 expectRevert + 运行时现读 `address(target).code` 核验 etch 哈希。
> - **B10 → CONFIRMED**：世界A PASS（真实代码，首次即过）、世界B 翻转 FAIL（打补丁后回桥路径能找到资金，精确 revert 不再触发）；etch 现场实测 `1077 bytes / sha256 0xc75d2348…ea8a8`，与记录一致，无 BLOCKER。
> - **B9 → NOT CONFIRMED / LEAD**：revert 可复现，但属运营时序风险（需运营方在赎回前先桥出，且可经 `bridgePrincipalFromL1` 回桥补救），非攻击者可触发的资金损失。
> - 原 #6 "Corrupted constant in SimulatorBase" 与 A 侧 A24 均系**显示层误判**（源码实为正常常量，输出层把 `数字 + **` 渲染成 `***`），已删除；判定前置原始字节核验已写入教训。

[88] **1. bridgePrincipalFromL1 cannot recover funds bridged to the multisig vault** — CONFIRMED

`MonetrixVault.keeperBridge / bridgePrincipalFromL1` · Confidence: 88 · PoC CONFIRMED（vm.etch，双树 patch-flip 已验）

**Description**
`keeperBridge(Multisig)` 通过 `depositFor(recipient=multisigVault,…)` 把 USDC 记到 **multisig 的** L1 spot（语义正确）。但唯一的回桥路径 `_sendL1Bridge` 读的是 `spotBalance(address(this))`——multisig 模式下金库自身 spot 恒为 0，于是回桥永远 revert `"L1 USDC insufficient (unwind hedge or wait for settlement)"`，本金停在 multisig 上无合约内回收路径。

**Verification**
- 世界 A（repo/，真实代码）：MockDepositWallet 忠实按 `depositFor` 语义给**收件人**的 L1 spot 入账；断言 `_readSpot(multisig)==usdcEvmToL1Wei(1_000_000e6)` 且 `_readSpot(vault)==0`，随后 `bridgePrincipalFromL1(500_000e6)` 以精确字符串 revert。**PASS（首次即过，gas 1358754）。**
- 世界 B（repo-flip/，最小补丁）：`_sendL1Bridge` 在 multisig 使能时改读 `multisigVault` 的 spot → 回桥找到资金，精确 revert 断言失败（`next call did not revert as expected`）。**翻转确认 ⇒ CONFIRMED。**
- etch 例外：目标 `0x6B9E773128f453f5c2C60935Ee2DE2CBc5390A24`（CORE_DEPOSIT_WALLET_MAINNET，纯 EVM 无代码）。测试运行时经 `address(target).code` 现读：**length=1077, sha256=0xc75d234878e248ac0adf17542775b829c54d4b5578f67a940b97dcf7600ea8a8**（探针 `EtchProbe.t.sol`，与 PoC 同一份 MockDepositWallet 字节）。现场实测=记录声称，无 BLOCKER；此值取代旧记录的错误 `857/8205eda6…`。

**Fix**

```diff
-        uint256 l1Available = uint256(PrecompileReader.spotBalance(address(this), usdcToken).total);
-        if (pmEnabled) {
-            l1Available += uint256(PrecompileReader.suppliedBalance(address(this), usdcToken));
-        }
+        address holder = (multisigVaultEnabled && multisigVault != address(0)) ? multisigVault : address(this);
+        uint256 l1Available = uint256(PrecompileReader.spotBalance(holder, usdcToken).total);
+        if (pmEnabled) {
+            l1Available += uint256(PrecompileReader.suppliedBalance(holder, usdcToken));
+        }
```

---

[78] **2. deposit does not reserve cash for future redemptions**

`MonetrixVault.deposit / requestRedeem` · Confidence: 78 · static-verified

**Description**
`deposit` mints USDM but retains no USDC obligation for redemptions; funding happens only on request via `fundRedemptions` from current balance, so a fully-bridged vault cannot honour a fresh redeem.

**Fix**

```diff
+        // retain a redemption buffer so a bridged-out vault can still pay claims
+        require(usdc.balanceOf(address(this)) >= config.redemptionBuffer(), "buffer");
```

---

[76] **3. sUSDM cooldownAssets burns more shares than the assets it escrows**

`sUSDM.cooldownAssets` · Confidence: 76 · static-verified

**Description**
`cooldownAssets` burns `previewWithdraw(assets)` (rounded up) shares but escrows only `assets`; the ≤1-share difference is silently donated to remaining holders on every cooldown.

**Fix**

```diff
-        uint256 sharesToBurn = previewWithdraw(assets);
+        uint256 sharesToBurn = previewRedeem(assets);  // round in user's favor
```

---

## Below Confidence Threshold

[70] **4. distributeYield zeroes userShare when supply is dust**
`sUSDM` · With totalSupply()==1 wei, userShare rounds to 0 and foundationShare absorbs the full user portion — griefable by a 1-wei staker, value bounded.

---

Findings List

| # | Confidence | Title |
|---|---|---|
| 1 | [88] | bridgePrincipalFromL1 cannot recover multisig-bridged funds (CONFIRMED) |
| 2 | [78] | deposit does not reserve redeem cash |
| 3 | [76] | cooldownAssets burns more shares than escrowed |
| | | **Below Confidence Threshold** |
| 4 | [70] | distributeYield zeroes userShare under dust supply |

---

## Rejected (with the intercepting code line)

- **redeem totalOwed desync (flow-gap B3)** — `RedeemEscrow.payOut:50` `totalOwed -= amount` is driven 1:1 by `addObligation`; no path decrements without a matching payOut; requests are deleted on claim (`MonetrixVault.sol:207`), so no cross-request desync.
- **settle re-declares same yield (trust-gap)** — settle moves USDC out of the backing set (`totalBackingSigned` excludes YieldEscrow), lowering `surplus()` by the same amount; no double count.
- **1-wei stake bypasses injectYield guard (economic F?)** — `sUSDM.injectYield:238` `require(totalSupply() > 0)`; a 1-wei stake does pass, but that is the dust-dilution Issue #4 (below threshold), not a guard bypass.
- **corrupted constant changes semantics on-chain (numerical)** — struck out: 源码实为正常常量（`USDC_TOKEN=0`、A 侧 `10 ** 8 * 1e18`），此前"corrupted"是输出显示层把 `数字 + **` 打码的假象，非真实缺陷。
- **+9 further leads** dropped as owner-trust/config-bounded (see dedup-map.md).

---

## Leads

- **B9 — netBridgeable reserves only current shortfall** — `MonetrixVault.netBridgeable / keeperBridge` — **NOT CONFIRMED / LEAD.** revert 可复现（世界A PASS：零赎回时全桥出后 `fundRedemptions` revert `"nothing to fund"`；世界B 翻转：保留 10% 现金后 starve 不再发生），但属运营时序风险，可由 `bridgePrincipalFromL1` 回桥补救（Vault 目标时不受 B10 影响），无攻击者获利。
- **withdrawFromHLP unwinds without slippage bound** — `MonetrixVault.withdrawFromHLP` — Code smells: missing min-out; verify a keeper cannot be sandwiched unwinding the HLP position.
- **setMultisigVaultEnabled toggles recipient mid-flight** — `MonetrixVault` — Code smells: state flip changes bridge recipient; check a toggle between bridge and pull-back strands funds.
- **notifyVaultSupply trust in Accountant** — `MonetrixAccountant.notifyVaultSupply` — Code smells: onlyVault assumed; confirm access-control on the mutation of supplied balances.

---

> ⚠️ This review was performed by an AI assistant. AI analysis can never verify the complete absence of vulnerabilities and no guarantee of security is given.
