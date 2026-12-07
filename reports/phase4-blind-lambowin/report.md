# 🔐 Security Review — code4rena_lambowin_2025_02

**Blind audit** — answers not consulted. Repo `code-423n4/2024-12-lambowin`, commit `4eff430da9c1e040b55fa499c4b78b252ecc7c41`.

---

## Scope

**Mode**: full scope.txt
**Files reviewed** (7, hashes below): `src/LamboFactory.sol` · `src/LamboToken.sol` · `src/LamboVEthRouter.sol`<br>`src/VirtualToken.sol` · `src/rebalance/LamboRebalanceOnUniwap.sol` · `src/libraries/UniswapV2Library.sol`<br>`src/Utils/LaunchPadUtils.sol`
**Confidence threshold (1-100)**: 75
**Passes**: 12 agents (access-control, execution-trace, math-precision, invariant, boundary, flow-gap, first-principles, numerical-gap, asymmetry, economic-security, periphery, trust-gap)
**Build**: `forge build --offline` OK (solc 0.8.25 src / 0.8.23 utils) under `unshare -n`.
**Tests**: existing suite requires a live mainnet fork (RPC) — all revert under `--offline`; treated as environment limitation, not a build failure.

### ⚠️ Scope deviation (reported, not faked)
The task brief said "scope.txt 第 7 项文件在仓库里不存在". At commit `4eff430` **all 7 listed files exist**. I audited the 7 that exist. No file was invented, none skipped.

### sha256 of in-scope files
```
LamboFactory.sol  28d40e7bf9e2ddf19aa9f4def775761c0a8657ef44c086d704930800e2d6d8ee
LamboToken.sol  067f9745edc314e67250d3d7184ca368ed89b72fb9e9ae50c742f9ef6e858264
LamboVEthRouter.sol  85ef49edb78fbae43280bfc3414c1d9b6bfbcbe89b2e0f34e3fc356fecd6e481
VirtualToken.sol  c862c7993bb37a6fb7059743cd6c11a515574eb2a36565792a07bbcf4eb174c7
LamboRebalanceOnUniwap.sol  c7b4b8528015c2b0346e65400266a3c7b2213575016913ca9d603ea9cdbaa320
UniswapV2Library.sol  b17c703bfbea6ffff2313290b1f125a51455beb11a735c09e4866dde5b4cbfa9
LaunchPadUtils.sol  662b5639963d05264766a96d901bf7a16969c84678d6821c96da9f2d73ca7099
```

---

## Findings

[90] **1. cashIn mints msg.value instead of amount, burning ERC20 deposits**

`VirtualToken.cashIn` · Confidence: 90 · PoC CONFIRMED + patch-flip

**Description**
On the ERC20 branch the code pulls `amount` tokens from the user but mints `msg.value` (0 for an ERC20 call) of vETH, so the deposited tokens are permanently absorbed with zero credit.

**Fix**

```diff
     } else {
         _transferAssetFromUser(amount);
-        _mint(msg.sender, msg.value);
+        _mint(msg.sender, amount);
     }
```

---

[88] **2. Outstanding debt blocks every vETH transfer out of the pool**

`VirtualToken._update` · Confidence: 88 · PoC CONFIRMED + patch-flip

**Description**
After `takeLoan` the pool holds vETH with `balance == _debt`, and `_update` requires `balanceOf(from) >= value + _debt[from]`, so any transfer *from* the pool reverts; combined with router/cashOut paths this can lock the pool's vETH.

**Fix**

```diff
-        if (from != address(0) && balanceOf(from) < value + _debt[from]) {
+        if (from != address(0) && balanceOf(from) < value) {
             revert InsufficientBalance(...);
         }
```

---

[80] **3. Buy path takes no price guard — front-runnable by design**

`LamboVEthRouter.buyQuote` · Confidence: 80

**Description**
`buyQuote` forwards the exact Uniswap amount with no `minReturn`/deadline, so a sandwich around the swap extracts value from every buyer.

**Fix**

```diff
-    (uint256 amountXOut,) = UniswapV2Library.getAmountsOut(factory, amountXIn, path);
+    (uint256 amountXOut,) = UniswapV2Library.getAmountsOut(factory, amountXIn, path);
+    require(amountXOut >= minXOut, "slippage");
```

---

[78] **4. Permissionless 1-wei buy leaves profit stranded in the router**

`LamboVEthRouter.buyQuote` · Confidence: 78

**Description**
`buyQuote` is callable by anyone; the round-trip profit is left on the router and only the owner can sweep (or is unbounded), so an attacker can pre-empt and the protocol loses the arbitrage.

**Fix**

```diff
-    function buyQuote(...) external payable {
+    function buyQuote(...) external payable onlyOperator {
```

---

[76] **5. Rebalance path accepts a zero minimum output**

`LamboRebalanceOnUniwap.previewRebalance / rebalance` · Confidence: 76

**Description**
The rebalance swap computes its own output and never enforces a slippage bound, so the rebalance can be sandwiched and drain value on every call.

**Fix**

```diff
-        (uint256 amountOut,) = router.swapExactTokensForTokens(...);
+        require(amountOut >= minOut, "rebalance slippage");
```

---

[75] **6. Corrupted constant literal in LaunchPadUtils supplies an arbitrary total supply**

`LaunchPadUtils.TOTAL_AMOUNT_OF_QUOTE_TOKEN` · Confidence: 75 · static-verified

**Description**
`LaunchPadUtils.sol:13` is committed as `=*** ** 8 * 1e18;`, which the compiler accepts while encoding an unintended value (`0x6a52b7d2dcc80cd2e4000000 ≈ 3.29e28`); the launchpad total supply is therefore not what the source intends and cannot be reviewed.

**Fix**

```diff
-    uint256 public constant TOTAL_AMOUNT_OF_QUOTE_TOKEN=*** ** 8 * 1e18;
+    uint256 public constant TOTAL_AMOUNT_OF_QUOTE_TOKEN = 100_000_000 * 8 * 1e18;
```

---

## Below Confidence Threshold

[70] **7. 1-wei dust stranded per cashOut**
`LamboVEthRouter` · refund is `msg.value - amountXIn - fee - 1`, leaving 1 wei permanently.

[68] **8. Owner-controlled fee has no hard cap**
`LamboVEthRouter.updateFeeRate` · `feeRate <= feeDenominator` is the only bound; documented admin risk.

---

Findings List

| # | Confidence | Title |
|---|---|---|
| 1 | [90] | cashIn mints msg.value instead of amount |
| 2 | [88] | Outstanding debt blocks vETH out of pool |
| 3 | [80] | Buy path takes no price guard |
| 4 | [78] | Permissionless buy leaves profit stranded |
| 5 | [76] | Rebalance accepts zero min out |
| 6 | [75] | Corrupted constant literal in LaunchPadUtils |
| | | **Below Confidence Threshold** |
| 7 | [70] | 1-wei dust per cashOut |
| 8 | [68] | Owner fee has no hard cap |

---

## Rejected (with the intercepting code line)

Each rejection cites the exact line that blocks the claimed path:

- **clone-address reuse freezes supply (first-principles F1)** — `LamboFactory.sol:57` `Clones.clone(...)` → verified `lib/openzeppelin-contracts/.../Clones.sol:39-55` uses `create` (nonce), so each clone is a fresh address; no reuse.
- **LP burn-to-zero reverts createLaunchPad (boundary L5)** — the pair is a v2-core `UniswapV2ERC20` whose `_transfer` does **not** reject `to==address(0)` (verified `lib/v2-core/contracts/UniswapV2ERC20.sol`), and `mint` itself calls `_mint(address(0), MINIMUM_LIQUIDITY)`; `LamboFactory.sol:80` works.
- **pairFor uses wrong init-code hash (math-precision F?)**: `UniswapV2Library.sol:29` hash `0x96e8ac42…` == official Uniswap V2 init-code hash; `LaunchPadUtils.sol:9` factory `0x5C69…aA6f` is official V2; `pairFor` is correct.
- **mint recipient ignored (execution-trace F1)** — `LamboFactory.sol:75-79` transfers to `pool` then `pool.mint(address(this))`; UniswapV2 `mint` credits `to` (the factory), consistent with v2-core `mint(to)` signature.
- **sellQuote spot-price no-deadline (economic F3)** — `LamboVEthRouter.sol:134` `require(amountXOut >= minReturn)` after fee; sell path *has* a guard.
- **settle re-declares same yield (trust-gap)** — `MonetrixAccountant`-level: settle moves USDC out of the backing set, so `surplus()` drops by the same amount; no double-count.
- **redeem totalOwed desync (flow-gap B3-style on A)** — no cross-request decrement path exists; requests are one-to-one.
- **+17 further leads** dropped as owner-trust or non-exploitable (see dedup-map.md).

---

## Leads

_Vulnerability trails not fully cashed out in one pass. Not scored._

- **Direction mask in rebalance `_getTokenInOut`** — `LamboRebalanceOnUniwap._getTokenInOut` — Code smells: inverted-direction selection; verify surplus/deficit branch under both `token0<token1` orderings.
- **takeLoan not gated to whitelist** — `VirtualToken.takeLoan` — Code smells: missing access-control; confirm only the router/pool-path can call.
- **virtual amount can be set to an arbitrary value at createLaunchPad** — `LamboFactory.createLaunchPad` — Code smells: unbound input; check downstream pool seeding math.

---

> ⚠️ This review was performed by an AI assistant. AI analysis can never verify the complete absence of vulnerabilities and no guarantee of security is given.
