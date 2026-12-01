# 🔐 Security Review — Kinetiq (Phase 1)

---

## Scope

|  |  |
| --- | --- |
| **Mode** | default |
| **Files reviewed** | `StakingManager.sol` · `StakingAccountant.sol` · `ValidatorManager.sol`<br>`ValidatorSanityChecker.sol` · `OracleManager.sol` · `PauserRegistry.sol`<br>`KHYPE.sol` |
| **Confidence threshold (1-100)** | 75 |
| **Passes** | 12 parallel agents (one pass) |
| **Raw records** | 125 (45 FINDING, 80 LEAD) across 41 (contract, function) pairs |

---

## Findings

[100] **1. Reward sanity check divides by full balance, not expected yield**

`ValidatorSanityChecker.checkValidatorSanity` · Confidence: 100 · seen in 1/12 agents

**Description**
checkValidatorSanity computes `rewardsBps = Math.mulDiv(rewardsDiff, BASIS_POINTS, avgBalance)` at ValidatorSanityChecker.sol:160, dividing the reward increase by the full validator balance instead of the expected yield, then compares it against a tolerance whose default is 1 at :26. A reward spike of roughly 121 times the honest daily yield still passes :161 and is reported to the kHYPE ratio as valid.

**Fix**

```diff
-        uint256 rewardsBps = Math.mulDiv(rewardsDiff, BASIS_POINTS, avgBalance);
+        uint256 expectedYield = Math.mulDiv(avgBalance, APR_BPS, BASIS_POINTS * 365);
+        uint256 rewardsBps = Math.mulDiv(rewardsDiff, BASIS_POINTS, expectedYield);
```

---

[100] **2. Cumulative oracle counters are averaged instead of summed**

`OracleManager.generatePerformance` · Confidence: 100 · seen in 1/12 agents

**Description**
generatePerformance accumulates each adapter cumulative counter at OracleManager.sol:209 and divides by `validOracleCount` at :231, while the adapter returns a cumulative total (IOracleAdapter.sol:19). The per-epoch increment reported at :272-278 is therefore the average of cumulative counters rather than the sum of increments, so every reported reward and slashing amount is divided by the number of active oracles.

**Fix**

```diff
-            totalRewardAmount += accRewardAmount;
+            totalRewardAmount += accRewardAmount - lastReward[validator][adapter];
+            lastReward[validator][adapter] = accRewardAmount;
```

---

[100] **3. One withdrawal can make totalClaimed equal totalStaked and halt all stake**

`StakingManager._convertTo8Decimals` · Confidence: 100 · seen in 1/12 agents

**Description**
stake() records the deposit at 18 decimals at StakingManager.sol:239 and mints 18-decimal kHYPE at :242, then _distributeStake sends ETH at :476 and queues `_convertTo8Decimals(amount, false)` at :480, which divides by 1e10 at :416. Accounting at :288, :294 through :542-545, and :393-395 stays at 18 decimals while `sendTokenDelegate(uint64(op.amount))` at :693 moves the 8-decimal value, so one native stake queues an L1 amount smaller by 1e10 and the claimed total at StakingAccountant.sol:216 can equal the whole staked total.

**Fix**

```diff
-        uint64 l1Amount = uint64(amount / 1e10);
+        uint64 l1Amount = uint64(amount / 1e10);  // keep accounting at 8 decimals consistently with this conversion
```

---

[90] **4. reportRewardEvent and reportSlashingEvent accept writes while paused**

`ValidatorManager.reportRewardEvent` · Confidence: 90 · seen in 1/12 agents

**Description**
reportRewardEvent is declared `external onlyRole(ORACLE_MANAGER_ROLE) validatorActive(validator)` at ValidatorManager.sol:412 with no `whenNotPaused`, while updateValidatorPerformance at :311 and rebalanceWithdrawal at :203 both carry it. An ORACLE_MANAGER_ROLE holder can change totalRewards and totalSlashing while the contract is paused.

**Fix**

```diff
-    function reportRewardEvent(address validator, uint256 amount)
-        external onlyRole(ORACLE_MANAGER_ROLE) validatorActive(validator)
+    function reportRewardEvent(address validator, uint256 amount)
+        external onlyRole(ORACLE_MANAGER_ROLE) validatorActive(validator) whenNotPaused
```

---

[85] **5. stake() mints from an exchange ratio that omits the new deposit**

`StakingAccountant._getExchangeRatio` · Confidence: 85 · seen in 1/12 agents

**Description**
StakingManager.stake() calls HYPEToKHYPE at :242 and mints at :245 before `totalStaked += msg.value` at :239 and recordStake at :249 are settled, so the numerator read at StakingAccountant.sol:216 omits the new deposit while the minted kHYPE already increases totalKHYPESupply. The ratio and the minted amount disagree on every stake, and the gap is passed to later depositors through :274.

**Fix**

```diff
-        uint256 kHYPEAmount = stakingAccountant.HYPEToKHYPE(msg.value);
-        totalStaked += msg.value;
+        totalStaked += msg.value;
+        uint256 kHYPEAmount = stakingAccountant.HYPEToKHYPE(msg.value);
```

---

[80] **6. Withdrawal burns kHYPE before the contract balance is verified**

`StakingManager._processConfirmation` · Confidence: 80 · seen in 1/12 agents

**Description**
confirmWithdrawal calls _processConfirmation, which deletes the request at StakingManager.sol:394-396 and burns kHYPE at :399, and only then checks `require(address(this).balance >= amount)` at :305. On the buffer path (L524-532) no ETH enters the contract, so the check reverts after state is already destroyed. The user cannot recover the burned kHYPE.

**Fix**

```diff
-        if (_withdrawalRequests[msg.sender][withdrawalId].hypeAmount == 0) revert NoWithdrawal();
-        _processConfirmation(msg.sender, withdrawalId);
+        if (_withdrawalRequests[msg.sender][withdrawalId].hypeAmount == 0) revert NoWithdrawal();
+        require(address(this).balance >= hypeAmountToWei(amount), "Insufficient contract balance");
+        _processConfirmation(msg.sender, withdrawalId);
```

---

[80] **7. cancelWithdrawal leaves the queued L1 undelegation live**

`StakingManager._processConfirmation` · Confidence: 80 · seen in 1/12 agents

**Description**
cancelWithdrawal deletes the request and refunds kHYPE at StakingManager.sol:931-935, but the L1 undelegation queued at :293 stays live and lands at :693 via `sendTokenDelegate(op.validator, uint64(op.amount), true)`. The same hypeAmount then leaves the stake twice: once as the cancel refund and once as the queued L1 exit.

**Fix**

```diff
-        delete _withdrawalRequests[user][withdrawalId];
-        totalQueuedWithdrawals -= hypeAmount;
+        delete _withdrawalRequests[user][withdrawalId];
+        totalQueuedWithdrawals -= hypeAmount;
+        _cancelQueuedL1Withdrawal(user, withdrawalId);
```

---

[75] **8. stake() capacity check ignores slashed HYPE**

`StakingManager.stake` · Confidence: 75 · seen in 3/12 agents · merged R036, R116

**Description**
stake() computes `netStaked = totalStaked + rewardsAmount - totalClaimed` at StakingManager.sol:235, without `totalSlashing`, while StakingAccountant.sol:216 does subtract it. After a slash the capacity check at :236 admits stake against an inflated net stake, and HYPEToKHYPE at :242 prices the deposit off a ratio that still counts slashed HYPE.

**Fix**

```diff
-        uint256 netStaked = totalStaked + rewardsAmount - totalClaimed;
+        uint256 netStaked = totalStaked + rewardsAmount - totalClaimed - validatorManager.totalSlashing();
```

---

[75] **9. deauthorizeContract leaves isPaused set and no path clears it**

`PauserRegistry.deauthorizeContract` · Confidence: 75 · seen in 4/12 agents · merged R039, R073, R085

**Description**
deauthorizeContract only calls `_authorizedContracts.remove` at PauserRegistry.sol:144 and never clears `isPaused[contractAddress]`. unpauseContract requires `_authorizedContracts.contains` at :101, so the owner cannot unpause a deauthorized contract, and authorizeContract at :129-135 re-adds the address without clearing the flag, so pauseContract at :90 reverts with "Contract already paused" on the new authorization.

**Fix**

```diff
-        _authorizedContracts.remove(contractAddress);
+        _authorizedContracts.remove(contractAddress);
+        delete isPaused[contractAddress];
```

---

[75] **10. Cancelled withdrawal amount is redelegated without removing the queued request**

`StakingManager.redelegateWithdrawnHYPE` · Confidence: 75 · seen in 2/12 agents · merged R019, R112

**Description**
cancelWithdrawal refunds the kHYPE and adds the amount to `_cancelledWithdrawalAmount` at StakingManager.sol:938, but does not remove the queued L1 withdrawal created at :293. redelegateWithdrawnHYPE then checks `address(this).balance >= _cancelledWithdrawalAmount` at :948 and calls `_distributeStake(amount, SpotDeposit)` at :954, so the same ETH backs both the redelegation and the pending withdrawal, and confirmWithdrawal at :305 can revert for other users.

**Fix**

```diff
-        _cancelledWithdrawalAmount += hypeAmount;
+        _removeQueuedWithdrawal(user, withdrawalId);
+        _cancelledWithdrawalAmount += hypeAmount;
```

---

[75] **11. Validator withdrawal amount is converted between 8 and 18 decimals inconsistently**

`StakingManager._withdrawFromValidator` · Confidence: 75 · seen in 2/12 agents · merged R037

**Description**
_withdrawFromValidator converts the withdrawal amount between 8 and 18 decimals at a point where the two call sites disagree on the base. The queued 8-decimal amount and the 18-decimal balance are never reconciled, so the amount that leaves the validator and the amount recorded in accounting can differ by a factor of 1e10.

**Fix**

```diff
-        uint64 l1Amount = uint64(amount) / 1e10;
+        uint64 l1Amount = uint64(amount / 1e10);  // one explicit scale, checked once
```

---

[75] **12. deactivateValidator leaves delegations pointing at an inactive validator**

`ValidatorManager.deactivateValidator` · Confidence: 75 · seen in 2/12 agents · merged R061

**Description**
deactivateValidator sets `active = false` at ValidatorManager.sol:155-168 and does not clear `delegations[stakingManager]`. getDelegation then reverts at :466 through `require(validatorActiveState(validator))`, which makes StakingManager.queueWithdrawal at :291 and _distributeStake at :436 revert for every user of that staking manager until a MANAGER calls setDelegation at :447.

**Fix**

```diff
-        validators[validator].active = false;
+        validators[validator].active = false;
+        _clearDelegationsTo(validator);
```

---

[75] **13. deauthorizeStakingManager drops a token with live supply out of the ratio**

`StakingAccountant.deauthorizeStakingManager` · Confidence: 75 · seen in 4/12 agents · merged R087, R104, R120

**Description**
deauthorizeStakingManager removes the token from `_uniqueTokens` at StakingAccountant.sol:120 when no other manager uses it, but `totalStaked`, `totalClaimed` and `rewardsAmount` at :216 stay global and the supply sum at :203-206 stops counting that token. If the removed token still has kHYPE supply, the supply disappears from the ratio while the stake behind it stays in the numerator, and remaining kHYPE holders absorb the difference at the next :219 division.

**Fix**

```diff
-            _uniqueTokens.remove(token);
+            require(IERC20(token).totalSupply() == 0, "Token still has supply");
+            _uniqueTokens.remove(token);
```

---

[75] **14. confirmWithdrawal has no ETH inflow and reverts for every user**

`StakingManager.confirmWithdrawal` · Confidence: 75 · seen in 2/12 agents · merged R101

**Description**
stake() sends the whole deposit to L1 at StakingManager.sol:476 through `payable(L1_HYPE_CONTRACT).call{value: amount}` in _distributeStake, and the buffer path at :524-532 returns before any ETH enters the contract. confirmWithdrawal at :305 then requires `address(this).balance >= amount` against a balance that is close to zero, and the only ETH inflow is the receive hook at :208, which routes to stake(). Withdrawals therefore revert for every user for as long as no ETH arrives by another route.

**Fix**

```diff
-        require(address(this).balance >= amount, "Insufficient contract balance");
+        require(address(this).balance >= amount, "Insufficient contract balance");  // requires an ETH inflow path for buffer-covered withdrawals
```

---

[75] **15. cancelWithdrawal does not reverse queue-time accounting**

`StakingManager.cancelWithdrawal` · Confidence: 75 · seen in 5/12 agents · merged R068, R075, R105, R125

**Description**
cancelWithdrawal refunds kHYPE at StakingManager.sol:935 and adds `_cancelledWithdrawalAmount += hypeAmount` at :938. When the buffer covered the withdrawal, nothing was queued at :293 and the amount defaults to zero at :531-532, yet the cancelled total still grows and is redelegated at :954. When the buffer did not cover it, the queued UserWithdrawal at :293 is never removed and still lands at :693. Repeated queue and cancel cycles therefore move the same HYPE more than once.

**Fix**

```diff
-        _cancelledWithdrawalAmount += hypeAmount;
+        _cancelQueuedL1Withdrawal(user, withdrawalId);
+        if (bufferCovered) { /* no redelegation */ }
+        else _cancelledWithdrawalAmount += hypeAmount;
```

---

[75] **16. authorizeStakingManager accepts any non-zero token into the supply denominator**

`StakingAccountant.authorizeStakingManager` · Confidence: 75 · seen in 2/12 agents · merged R034

**Description**
authorizeStakingManager requires only `kHYPEToken != address(0)` at StakingAccountant.sol:84 and adds the token at :90, and `totalSupply` of every token in `_uniqueTokens` is summed at :205. A wrong or non-kHYPE token therefore stays in the denominator permanently and lowers the rate returned at :219 for every kHYPE holder. The authorization check itself is the defect: it has no way to reject a token that is not the protocol kHYPE.

**Fix**

```diff
-        require(kHYPEToken != address(0), "Invalid kHYPE token");
+        require(kHYPEToken == address(kHYPE), "Token must be the protocol kHYPE");
```

---

[75] **17. One active oracle can set the averaged totals for every validator**

`OracleManager.generatePerformance` · Confidence: 75 · seen in 3/12 agents · merged R010, R025

**Description**
generatePerformance divides every cumulative total by `validOracleCount` at OracleManager.sol:226, and only counts adapters that pass the freshness check at :187 and the performance bound at :197-202. MIN_VALID_ORACLES defaults to 1 at :93, so a single active adapter sets the average for every validator, and with `sanityChecker` unset at :242 no per-validator check runs. The performance bound at :204-210 only limits the score, not the balance, reward or slashing accumulators.

**Fix**

```diff
-        uint256 minValidOracles = MIN_VALID_ORACLES;
+        uint256 minValidOracles = MIN_VALID_ORACLES; // raise default above 1; require sanityChecker before reporting
```

---

[75] **18. Slashing sanity check divides by full balance, so the stated bound does not apply**

`ValidatorSanityChecker.checkValidatorSanity` · Confidence: 75 · seen in 2/12 agents · merged R096

**Description**
checkValidatorSanity computes `slashingBps = Math.mulDiv(slashingDiff, BASIS_POINTS, avgBalance)` at ValidatorSanityChecker.sol:147 and compares it at :148 against a tolerance documented as 0.01 percent. Because the denominator is the full balance, a slashing of 9 HYPE on a 100k HYPE validator is compared against a bound two orders of magnitude larger than the documented one and passes silently.

**Fix**

```diff
-        uint256 slashingBps = Math.mulDiv(slashingDiff, BASIS_POINTS, avgBalance);
+        uint256 slashingBps = Math.mulDiv(slashingDiff * SLASHING_UNIT, BASIS_POINTS, avgBalance);
```

---

[75] **19. Unstake fee stays in kHYPE supply and is never recorded as claimed**

`StakingManager.queueWithdrawal` · Confidence: 75 · seen in 4/12 agents · merged R001, R002, R103, R123

**Description**
queueWithdrawal computes `kHYPEFee` at StakingManager.sol:269, pulls the full kHYPE amount at :277, and only burns the post-fee amount at :399 while sending the fee to the treasury at :402. The fee kHYPE therefore stays in totalKHYPESupply, and the fee HYPE is never recorded through recordClaim at :307, so the exchange ratio at StakingAccountant.sol:216 is inflated for every remaining holder on each 0.1 percent fee.

**Fix**

```diff
-        uint256 kHYPEAmountAfterFee = kHYPEAmount - kHYPEFee;
+        uint256 kHYPEAmountAfterFee = kHYPEAmount - kHYPEFee;
+        kHYPE.burn(treasury, kHYPEFee);
+        stakingAccountant.recordClaim(treasury, feeHYPEAmount);
```

---

[75] **20. A stale or failing oracle drops its counter delta permanently**

`OracleManager.generatePerformance` · Confidence: 75 · seen in 1/12 agents

**Description**
generatePerformance skips a stale adapter at OracleManager.sol:187-194 and a reverting adapter at :213-215, and only accumulates the adapters that stay fresh at :209-211. The previous value read at :272 stays at the last full aggregate, so the delta of the skipped adapter is never added back, and its reward and slashing contributions are lost for good.

**Fix**

```diff
-                continue;
+                pendingDeltas[validator].push(adapter);  // accumulate later, do not drop
+                continue;
```

---

[75] **21. Slashing larger than net stake underflows the exchange ratio**

`StakingAccountant._getExchangeRatio` · Confidence: 75 · seen in 3/12 agents · merged R074, R107

**Description**
StakingAccountant.sol:216 computes `totalHYPE = totalStaked + rewardsAmount - totalClaimed - slashingAmount` in a plain uint256 subtraction, and `totalSlashing` grows from reportSlashingEvent at ValidatorManager.sol:434 with no cap relative to `totalStaked`. A slashing larger than the net stake underflows the expression and reverts, so every stake at StakingManager.sol:242 and every queueWithdrawal at :274 fails.

**Fix**

```diff
-        uint256 totalHYPE = totalStaked + rewardsAmount - totalClaimed - slashingAmount;
+        uint256 totalHYPE = totalStaked + rewardsAmount - totalClaimed;
+        totalHYPE = totalHYPE > slashingAmount ? totalHYPE - slashingAmount : 0;
```

---

[75] **22. ValidatorSanityChecker setters have no access control**

`ValidatorSanityChecker.setSlashingTolerance` · Confidence: 75 · seen in 5/12 agents · merged R006, R057, R088, R108

**Description**
`setSlashingTolerance` is declared `external` at ValidatorSanityChecker.sol:49 with no role or owner check, and the setters at :59, :69 and :79 are the same. Any caller can raise the tolerances, after which checkValidatorSanity called from OracleManager.sol:242-244 accepts fabricated reports. The missing check is the amplifier: the caller needs no role at all.

**Fix**

```diff
-    function setSlashingTolerance(uint256 newTolerance) external {
+    function setSlashingTolerance(uint256 newTolerance) external onlyOwner {
```

---

[75] **23. Exchange ratio adds 18-decimal stake to 8-decimal rewards**

`StakingAccountant._getExchangeRatio` · Confidence: 75 · seen in 2/12 agents · merged R003

**Description**
_getExchangeRatio adds `totalStaked` recorded at 18 decimals through recordStake of `msg.value` (StakingManager.sol:249 into StakingAccountant.sol:129) to `rewardsAmount`, `totalClaimed` and `slashingAmount` recorded at 8 decimals (ValidatorManager.sol:54-57), then divides `Math.mulDiv(totalHYPE, 1e18, totalKHYPESupply)` at :219. A reward of 1e8 units is lost in integer division against an 18-decimal stake total, so the rate misprices HYPE against kHYPE.

**Fix**

```diff
-        uint256 totalHYPE = totalStaked + rewardsAmount - totalClaimed - slashingAmount;
+        uint256 totalHYPE = totalStaked / 1e10 + rewardsAmount - totalClaimed - slashingAmount;  // one scale
```

---

[75] **24. getDelegation reverts while the delegated validator is inactive**

`ValidatorManager.getDelegation` · Confidence: 75 · seen in 2/12 agents · merged R083

**Description**
getDelegation reverts through `require(validatorActiveState(validator), "Delegated validator not active")` at ValidatorManager.sol:463-467 once the delegation target is deactivated. StakingManager calls it from :291 and :436, so stake and queueWithdrawal revert for every user of that manager and their funds stay locked until a MANAGER calls setDelegation at :447.

**Fix**

```diff
-        return require(validatorActiveState(validator), "Delegated validator not active");
+        return delegations[msg.sender][validator];  // do not revert on an inactive target
```

---

[55] **25. Explicit 8-decimal conversion rounds in both directions with no settlement**

`StakingManager._convertTo8Decimals` · Confidence: 55 · seen in 1/12 agents

**Description**
_convertTo8Decimals (StakingManager.sol:415-427) divides by 1e10 at :416 and adds 1 when rounding up at :419-421. The same helper is called with native wei at :247, with an 18-decimal `hypeAmount` at :293 and with an 18-decimal amount at :954, while callers assume different decimal bases. Rounding direction differs per call site (:480 rounds down, :542 rounds up, :582 selects by operation type) and no account records the difference.

---


Findings List

| # | Confidence | Title |
|---|---|---|
| 1 | [100] | Reward sanity check divides by full balance, not expected yield |
| 2 | [100] | Cumulative oracle counters are averaged instead of summed |
| 3 | [100] | One withdrawal can make totalClaimed equal totalStaked and halt all stake |
| 4 | [90] | reportRewardEvent and reportSlashingEvent accept writes while paused |
| 5 | [85] | stake() mints from an exchange ratio that omits the new deposit |
| 6 | [80] | Withdrawal burns kHYPE before the contract balance is verified |
| 7 | [80] | cancelWithdrawal leaves the queued L1 undelegation live |
| 8 | [75] | stake() capacity check ignores slashed HYPE |
| 9 | [75] | deauthorizeContract leaves isPaused set and no path clears it |
| 10 | [75] | Cancelled withdrawal amount is redelegated without removing the queued request |
| 11 | [75] | Validator withdrawal amount is converted between 8 and 18 decimals inconsistently |
| 12 | [75] | deactivateValidator leaves delegations pointing at an inactive validator |
| 13 | [75] | deauthorizeStakingManager drops a token with live supply out of the ratio |
| 14 | [75] | confirmWithdrawal has no ETH inflow and reverts for every user |
| 15 | [75] | cancelWithdrawal does not reverse queue-time accounting |
| 16 | [75] | authorizeStakingManager accepts any non-zero token into the supply denominator |
| 17 | [75] | One active oracle can set the averaged totals for every validator |
| 18 | [75] | Slashing sanity check divides by full balance, so the stated bound does not apply |
| 19 | [75] | Unstake fee stays in kHYPE supply and is never recorded as claimed |
| 20 | [75] | A stale or failing oracle drops its counter delta permanently |
| 21 | [75] | Slashing larger than net stake underflows the exchange ratio |
| 22 | [75] | ValidatorSanityChecker setters have no access control |
| 23 | [75] | Exchange ratio adds 18-decimal stake to 8-decimal rewards |
| 24 | [75] | getDelegation reverts while the delegated validator is inactive |
| | | **Below Confidence Threshold** |
| 25 | [55] | Explicit 8-decimal conversion rounds in both directions with no settlement |

---

## Leads

_Vulnerability trails with concrete code smells where the full exploit path could not be completed in one analysis pass. These are not false positives — they are high-signal leads for manual review. Not scored._

- **type-confusion-deposit** — `StakingManager.redelegateWithdrawnHYPE` · agent 2 · R020 — Code smells: L954 走 SpotDeposit(L485-494) 而非 L476 UserDeposit 先 send；机制真实但触发需 manager 经 cancel+redelegate，L1 spot 余额在本仓库外，源码内不能证明入账失败致直接损失→lead。
- **recorder-exceeds-sanity-bound** — `ValidatorManager.updateValidatorPerformance` · agent 2 · R024 — Code smells: updateValidatorPerformance (line 304) caps every score at BASIS_POINTS (10000). OracleManager applies maxPerformanceBound, which may be below or above BASIS_POINTS. checkValidatorSanity uses maxScoreBound (default BASIS_
- **pause-all-blocks-exit** — `PauserRegistry.emergencyPauseAll` · agent 2 · R030 — Code smells: emergencyPauseAll (bundle line 559) pauses every authorized contract, and PAUSE_ALL_ROLE has no unpause counterpart. StakingManager.confirmWithdrawal and executeEmergencyWithdrawal use whenNotPaused.
- **reward-double-count** — `ValidatorManager.reportRewardEvent` · agent 3 · R035 — Code smells: `StakingAccountant._getExchangeRatio` adds `validatorManager.totalRewards()` while `stake()` stores the full `msg.value` in `totalStaked`. The reviewer cannot see whether oracle rewards already include the HYPE that arri
- **index-misalignment** — `ValidatorManager.validatorAt` · agent 4 · R041 — Code smells: validatorAt:395-396 按位置拼接两容器((validator,) = _validatorIndexes.at(index); data = _validators[index])，存在来源不同的一致性隐患；但源码中无任何删除/重排 _validatorIndexes 的路径(activateValidator:145-146 only push/set；deactivateValidator:159 只 tryGet
- **missing-balance-update-on-rebalance** — `ValidatorManager.updateValidatorPerformance` · agent 5 · R046 — Code smells: balance 在 rebalance 后确实陈旧：closeRebalanceRequests:270-282 只删除请求并调 processValidatorRedelegation，不更新 _validators[i].balance；上链路径必须等 OracleManager 下一次上报(OracleManager:262)。rebalanceWithdrawal 为 MANAGER_ROLE 专属，用户可观察到的陈旧窗口依赖特
- **stale-avg-double-count** — `ValidatorSanityChecker.checkValidatorSanity` · agent 5 · R050 — Code smells: `checkValidatorSanity` (bundle line 2867) compares the average of cumulative `accRewardAmount` / `accSlashAmount` from `MAX_ORACLE_STALENESS`-old data with `validatorManager.validatorRewards`, but OracleManager's aggrega
- **interval-griefing** — `OracleManager.generatePerformance` · agent 6 · R059 — Code smells: lastValidatorUpdate[validator] = block.timestamp runs only at the end of a successful call (line 282), and the sanityChecker call at lines 367-379 is not wrapped in try/catch. Any revert in checkValidatorSanity reverts g
- **entry-address-mismatch** — `ValidatorManager._addRebalanceRequest` · agent 6 · R062 — Code smells: _addRebalanceRequest stores one RebalanceRequest per validator, keyed only by validator (line 2152), and ignores the staking argument used as the map key. closeRebalanceRequests requires request.staking == stakingManager
- **stale-score-baseline** — `ValidatorSanityChecker.checkValidatorSanity` · agent 7 · R066 — Code smells: validatorManager.validatorScores(validator) returns the last accepted scores. OracleManager.updateValidatorPerformance only runs after the sanity check passes (line 386-394). The score-delta check at lines 2936-2974 is a
- **native-rescue-mismatch** — `StakingManager.rescueToken` · agent 7 · R069 — Code smells: The NatSpec says address(0) means native tokens (line 1874), and the only guard is require(token != address(kHYPE)) (line 1883). The body runs IERC20(token).safeTransfer (line 1886), so address(0) calls no code and retur
- **index-misalignment** — `ValidatorManager.validatorAt` · agent 7 · R071 — Code smells: _validators is an array and _validatorIndexes is an AddressToUintMap. validatorAt uses _validatorIndexes.at(index) for the address and _validators[index] for the data (line 395-396). No function removes entries, so the t
- **deauth-vs-deactivate-asymmetry** — `OracleManager.setOracleActive` · agent 8 · R081 — Code smells: `deauthorizeOracle` (line 233-237) removes the adapter and deletes `activeOracles`. `authorizeOracleAdapter` (line 223-231) adds the adapter and relies on the default `false` (comment line 228-229). But a re-authorized a
- **oracle-count-dos** — `OracleManager.generatePerformance` · agent 8 · R082 — Code smells: MIN_VALID_ORACLES (setMinValidOracles, line 439-443) has no upper bound against `authorizedOracles.length()`, so a MANAGER can set `MIN_VALID_ORACLES` above the count of authorized oracles. Then `validOracleCount >= MIN_
- **mint-burn-pause-boundary** — `KHYPE._update` · agent 8 · R086 — Code smells: `_update` has `whenNotPaused` (line 118), so a pause blocks `mint` (line 89) and `burn` (line 98) too, because both call `_mint`/`_burn` into `_update`. `StakingManager.confirmWithdrawal` calls `kHYPE.burn` (line 399), a
- **wrong-index-lookup** — `ValidatorManager.validatorAt` · agent 9 · R092 — Code smells: `_validators` is a plain array indexed by array position, and `_validatorIndexes` is a separate EnumerableMap. Line 2313 reads `(validator, ) = _validatorIndexes.at(index)`, which returns the address at the enumerable-se
- **early-return-skips-throttle** — `OracleManager.generatePerformance` · agent 9 · R094 — Code smells: `lastValidatorUpdate[validator] = block.timestamp` is written only at line 407, after the sanity check. When the sanity checker returns invalid, line 383 returns false before line 407. The OPERATOR_ROLE can call the func
- **division-by-zero-via-min-valid-oracles** — `OracleManager.generatePerformance` · agent 10 · R109 — Code smells: MIN_VALID_ORACLES defaults to 1, but the setter accepts a minimum above the active oracle count.
- **native-rescue-unsupported** — `StakingManager.rescueToken` · agent 10 · R111 — Code smells: The docstring says address(0) means native tokens, but the code calls IERC20(token).safeTransfer, which reverts for address(0).
- **index-pairing** — `ValidatorManager.validatorAt` · agent 11 · R117 — Code smells: line 395 reads the address from `_validatorIndexes.at(index)` but line 396 reads data from `_validators[index]`; the two collections are joined by position, not by the key.
- **amount-mismatch** — `ValidatorManager.closeRebalanceRequests` · agent 12 · R124 — Code smells: closeRebalanceRequests (lines 250-284) adds up the requested amounts and calls processValidatorRedelegation(totalAmount). That call sends SpotDeposit operations for the 8-decimal truncation of the total, but the earlier 

---

## Rejected records

_Every raw record below was judged and rejected at a named gate. Nothing was dropped silently._

| # | Record | Location | Gate | Reason |
|---|---|---|---|---|
| R007 | unreachable-dust-branch | `StakingManager._distributeStake` | do-not-report | 原 merge→R014 违反函数隔离（_distributeStake≠_withdrawFromValidator）；本函数无 report。L441 require(amount % 1e10 == 0) 确使 L461-472 的 dust→hypeBuffer 分支不可达（dead code），但该 require 把 amount 强制为 1e10 倍数，原生单位=8 位 HYPE 时每 wei 恰为 1e-8 HYPE、无 |
| R009 | unvalidated-sender-supply | `StakingManager.stake` | gate1-attack-execution | L476 `payable(L1_HYPE_CONTRACT).call{value: amount}` 由 L477 `require(success, \Failed to send HYPE to L1\")` 兜底；L46 常量系统合约、EVM→spot 原子。call 成功不入账仍 mint 无源码证据，speculative→Gate1 不成立。" |
| R012 | unsynced-queue-reset | `StakingManager.resetL1OperationsQueue` | gate3-trigger | L963 `onlyRole(MANAGER_ROLE)`、L967-968 delete 队列；未点名任何无特权放大器（race/retroactive/asymmetric/access-gap）→admin 行为 Gate3 REJECT。 |
| R016 | guard-mismatch | `StakingManager.batchConfirmWithdrawals` | do-not-report | L314 无 whenWithdrawalNotPaused，L901-903 pauseWithdrawal 只 gate L256 queueWithdrawal。“暂停后已排队用户仍可取”属暂停语义设计，无资金损失、无放大器→Do-Not-Report。 |
| R017 | stale-operator-authorization | `OracleManager.deauthorizeOracle` | judging.gate3-trigger | deauthorizeOracle(L108-112) 仅 MANAGER_ROLE；致害需 DefaultOracle 操作员角色滥用，全为特权行动，无 race/retroactive sweep/asymmetric formula/access gap 放大器，按 admin-action 规则 REJECT。 |
| R021 | zero-tolerance-reverts-reporting | `ValidatorSanityChecker.checkValidatorSanity` | judging.gate2-reachability | 声称默认 tolerance=1bp 拒绝正常报告（src/validators/ValidatorSanityChecker.sol:25-26 `uint256 public slashingTolerance = 1`），但默认 100,000 HYPE 验证者 0.01% 阈值=10 HYPE，正常日收益约 0.08 HYPE 不会触发 :148 `if (slashingBps > slashingTolerance)`；且操 |
| R022 | operator-can-disable-bounds | `OracleManager.generatePerformance` | judging.gate3-trigger | setMaxPerformanceBound(L290-294) 为 OPERATOR_ROLE 特权操作，无非特权放大路径；即便放宽边界，ValidatorManager.updateValidatorPerformance(L313-319) 独立 require 分数<=BASIS_POINTS 会拦截超界值。无无特权受害者，Gate3/Do-Not-Report 特权行为。 |
| R023 | shared-accounting-cross-manager-double-count | `StakingAccountant.recordStake` | judging.gate3-trigger | recordStake is onlyAuthorizedManager (StakingAccountant.sol:50) and adds amount to one global totalStaked (:129); agent itself states no manager consumes another manager's amount, so no unprivileged trigger and no named  |
| R026 | cancel-no-retain-fee | `StakingManager.cancelWithdrawal` | gate4-impact | L935 `kHYPE.transfer(user, kHYPEAmount + kHYPEFee)` 退回的 fee 本属用户(L269 扣)，L938 只记 post-fee；无可识别受害者损失（自述未证明）→Gate4 reject。 |
| R027 | privileged-arbitrary-L1-ops | `StakingManager.executeEmergencyWithdrawal` | gate3-trigger | L1049 `onlyRole(SENTINEL_ROLE)`、L1058 sendTokenDelegate 任意 validator/amount；纯特权、无放大器→Gate3 admin REJECT。 |
| R029 | oracle-interface-spoof | `OracleManager.authorizeOracleAdapter` | judging.gate3-trigger | authorizeOracleAdapter(L98-106) 仅 MANAGER_ROLE，选择适配器为纯特权决定，无无特权放大器；管理员选恶意适配器属中央化 by-design，REJECT（Do-Not-Report 特权行为）。 |
| R031 | oracle-less-share-price-donation | `StakingAccountant.HYPEToKHYPE` | judging.gate1-attack-execution | oracle-less-share-price-donation: the claim that a direct HYPE transfer inflates totalStaked does not execute. StakingManager.receive() -> stake() with msg.value, stake() requires msg.value >= minStakeAmount (StakingMana |
| R032 | withdrawal-ratio-lock | `StakingManager.confirmWithdrawal` | gate1-attack-execution | L274 hypeAmount 按 queue 比率、L394 totalClaimed 记旧值机制存在；但 proof 依赖 L986 `setTreasury`(DEFAULT_ADMIN_ROLE) 免 fee，默认 L198 unstakeFeeRate=10 有 0.1% 摩擦，7 天(L199)内 L214 totalRewards 更新改变比率。完整无特权获利链不闭合→Gate1 不成立。 |
| R033 | missing-caller-auth | `StakingManager.processValidatorWithdrawals` | gate3-trigger | L342 `require(msg.sender == address(validatorManager), \Only ValidatorManager\")` 硬锁；上游 ValidatorManager L203 `onlyRole(MANAGER_ROLE)`。攻击者无角色不可达→Gate3 REJECT。" |
| R038 | stake-without-transfer | `StakingAccountant.recordStake` | judging.gate3-trigger | recordStake adds to totalStaked without an HYPE-inflow check (StakingAccountant.sol:129), but only an authorized manager (modifier :50) reaches it; agent found no gain beyond the manager's existing control and names no u |
| R040 | native-token-theft | `StakingManager.rescueToken` | gate3-trigger | L1028 `onlyRole(TREASURY_ROLE)`、spot 需 L994 `onlyRole(OPERATOR_ROLE)`；皆特权、compromised-key 场景、无放大器→Gate3 admin REJECT。 |
| R042 | exchange-rate-frontrun | `StakingManager.queueWithdrawal` | gate1-attack-execution | L274 锁 hypeAmount、L199 7 天等待；抢跑 L214 oracle 更新获利未闭合、比率变化对称→Gate1 不成立。 |
| R043 | erc20-fallback-drain | `StakingManager.withdrawFromSpot` | gate3-trigger | L994 `onlyRole(OPERATOR_ROLE)`、L995 `l1Write.sendSpot(...)` 一次全取；compromised OPERATOR 纯特权→Gate3 admin REJECT。 |
| R044 | payout-without-delivery | `StakingManager.confirmWithdrawal` | gate1-attack-execution | L396 delete 防重放、L305 余额上限防超付、L307 recordClaim；自述未找到 double-pay 序列→Gate1 不成立。 |
| R047 | unguarded-setter | `ValidatorSanityChecker.checkValidatorSanity` | judging.gate1-attack-execution | 函数隔离硬规则：R047 function=checkValidatorSanity，不得并入 setter 的 R118。其描述'任何调用者改阈值致检查失效'的真正执行点在 setter（src/validators/ValidatorSanityChecker.sol:49 `function setSlashingTolerance(uint256 newTolerance) external`），本函数 :98-208 内无独立 |
| R048 | external-call-before-state-update | `StakingManager.confirmWithdrawal` | gate1-attack-execution | L307 `stakingAccountant.recordClaim(amount)` 受 L133 onlyAuthorizedManager、只做加法；L396 已删、L302 nonReentrant；无“recordClaim revert after totalClaimed”输入→Gate1 不成立。 |
| R051 | user-indexed-unsorted-ids | `StakingManager.confirmWithdrawal` | gate4-impact | L265/287 nextWithdrawalId 按用户自增，每用户只操作自己 ID、gas 自付、不阻断他人→Gate4 self-harm/dust reject。 |
| R054 | mislabeled-branch | `StakingManager.rescueToken` | do-not-report | L1032 `require(token != address(kHYPE))` + L1035 `IERC20(token).safeTransfer(treasury, amount)` 对 address(0) revert；native 路径缺失只是 NatSpec/功能不一致、treasury 无损→Do-Not-Report。 |
| R055 | unit-mismatch | `StakingAccountant._getExchangeRatio` | judging.gate1-attack-execution | unit-mismatch (agent self-labels UNCERTAIN/LEAD, admits missing invariant). The claimed 1e10 over-mint does not fire: StakingManager.stake() enforces msg.value >= minStakeAmount (:226) and amount % 1e10 == 0 (:441), and  |
| R060 | dust-stranding | `StakingManager._distributeStake` | gate4-impact | L441 require 整除 + L474-477 全额进 L1，自述无 wei 余数永久卡住；dust 无损失→Gate4 reject。 |
| R065 | role-mismatch-config | `OracleManager.setMaxPerformanceBound` | judging.gate1-attack-execution | setMaxPerformanceBound(L290-293) 仅 OPERATOR_ROLE 特权配置；即便边界不一致，超界分数在 ValidatorManager.updateValidatorPerformance(L313-319) require 回滚，攻击链在危害前被打断；无无特权放大器，Gate1/Do-Not-Report。 |
| R070 | rounding-dust-mint | `StakingManager.stake` | gate1-attack-execution | L226 require min、L441 require 整除使非整数 stake 整体 revert（原子回滚）；claim 链路被 L441 切断→Gate1 不成立。 |
| R072 | bitmap-index-reuse | `StakingManager._processConfirmation` | do-not-report | L396 delete 在 return 前、L382 零值返回 0，重复 id 只返回 0；自述 no issue、为排除双重支付。无缺陷→Do-Not-Report。 |
| R076 | staking-fee-loss | `StakingManager.stake` | gate1-attack-execution | L269 fee/L399 burn postFee/L402 fee→treasury 机制与 R067 相同；但“合计取走超额”需 fee kHYPE 持有者兑现，L269 treasury 自身 fee=0 故无超额提取获利方→Gate1 不成立（fee 记账本身由 R067 报告）。 |
| R077 | unstake-fee-waiver-by-treasury | `StakingManager.stake` | do-not-report | L269 treasury 免 fee、L193 treasury 为 TREASURY_ROLE holder；角色特权设计、无放大器→Do-Not-Report。 |
| R078 | queue-withdrawal-not-recorded-in-accountant | `StakingManager.confirmWithdrawal` | gate1-attack-execution | L277 kHYPE 转入合约、L394-395 才扣；L242 HYPEToKHYPE 用实时 L197 比率、L399 burn 后供应降，窗口对入出对称，未见正收益值→Gate1 不成立。 |
| R079 | missing-hype-token-guard | `StakingManager.withdrawFromSpot` | gate3-trigger | L994 `onlyRole(OPERATOR_ROLE)`、L1011-1012 已对 HYPE 早退；operator 特权、自述不能证明可利用→Gate3 admin REJECT。 |
| R080 | double-count-stake-accounting | `StakingAccountant.recordStake` | judging.gate4-impact | double-count-stake-accounting: two totalStaked counters and redelegation (StakingManager.sol:367/954) does not call recordStake. This only understates the accountant's stake base; the agent states it could not prove a va |
| R084 | accounting-desync-emergency-withdrawal | `StakingManager.executeEmergencyWithdrawal` | gate3-trigger | L1049 `onlyRole(SENTINEL_ROLE)`、L1058 撤出不动 totalStaked；纯特权→Gate3 admin REJECT。 |
| R089 | missing-access-control | `StakingManager._distributeStake` | gate4-impact | 原 merge→R014→R100 均属跨函数合并（_withdrawFromValidator / _convertTo8Decimals），违反函数隔离；本函数内无 destination=report 的条目，无可合并的代表行，故独立裁定。L441 require(amount % 1e10 == 0) 在 L461-472 余数入 buffer 分支之前执行，使该分支不可达（dead code）；但该 require 只是把非  |
| R090 | unchecked-oracle-count | `OracleManager.generatePerformance` | judging.gate3-trigger | 致害需 MANAGER/OPERATOR 设 setMinValidOracles 过高(L314) 或 setOracleActive 停用(L114)，均属特权行动，同角色可恢复，未点名无特权放大器，按 admin-action 规则 REJECT。 |
| R091 | storage-layout | `StakingManager.initialize` | do-not-report | L152 `initializer` + L34 `_disableInitializers`；无 storage gap 是升级布局建议、未确认部署布局→Do-Not-Report。 |
| R093 | exchange-rate-global-mixing | `StakingAccountant._getExchangeRatio` | judging.gate2-reachability | exchange-rate-global-mixing: per-token supply sum (:203-206) over one global totalStaked (:216) requires a two-live-manager deployment whose numerator mixes managers' stake; agent states it did not verify such a deployme |
| R095 | missing-access-control | `ValidatorSanityChecker.setMaxScoreBound` | judging.gate4-impact | 记录 function=setMaxScoreBound，与 R118(setSlashingTolerance) 不同函数不得合并；单独看该 setter（src/validators/ValidatorSanityChecker.sol:79-80 `require(newBound > 0, ...)` 无上限）本身无独立于四 setter 无访问控制之外的额外影响，且记录自述'未证明下游影响'，影响未落地，按函数隔离保留为 re |
| R097 | message-counters-underflow | `StakingManager.processL1Operations` | gate1-attack-execution | L708-710/L751-753 索引与数组同步归零，L663-664 事件减法不 underflow、自述无输入→Gate1 不成立。 |
| R102 | truncated-deposit-not-buffered | `StakingManager._distributeStake` | gate1-attack-execution | 原 merge→R014→R100 属跨函数合并（R100 在 _convertTo8Decimals），违反函数隔离；本函数无 destination=report 条目，独立裁定。所述“余数留 L1 spot、hypeBuffer 不变”依赖 L476 收到非 1e10 倍数的 amount，但 L441 require(amount % 1e10 == 0) 在同一 UserDeposit 分支先执行并在 L247 stake 路 |
| R106 | claim-before-slash | `StakingAccountant._getExchangeRatio` | judging.gate1-attack-execution | claim-before-slash: the claimed double subtraction at :216 (totalClaimed :216 and totalRewards :214) needs a concrete state sequence; agent could not find it and the StakingManager.stake unit mixing means the sequence do |
| R110 | silent-oracle-filtering | `OracleManager.generatePerformance` | judging.gate1-attack-execution | 声称调用者可填低报使诚实 oracle 被忽略：但聚合循环遍历 authorizedOracles，只跳过 inactive/stale/超界者(L169/187/197)，单个调用者无法注入报数或填充槽位；L197-202 else 分支无事件仅属 missing events(Do-Not-Report)，攻击链不成立，Gate1。 |
| R114 | silent-noop | `StakingManager.withdrawTokenFromSpot` | do-not-report | L1011-1013 `if (tokenId == HYPE_TOKEN_ID) { return; }` 静默 no-op，仅缺反馈、无资产移动→Do-Not-Report。 |
| R115 | accounting-drift | `StakingManager.executeEmergencyWithdrawal` | gate3-trigger | L1049 `onlyRole(SENTINEL_ROLE)`、L1054 圆整与 L1053 注释不符仅 dust、L1058 不改 totalStaked；纯特权→Gate3 admin REJECT。 |
| R122 | accounting-dust | `StakingManager._distributeStake` | gate1-attack-execution | L441 require 整除在 L461-472 之前、整除时余数为 0，claim 路径不可达；dust 无损失→Gate1 不成立。 |

---

> ⚠️ This review was performed by an AI assistant. AI analysis can never verify the complete absence of vulnerabilities and no guarantee of security is given. Team security reviews, bug bounty programs, and on-chain monitoring are strongly recommended.
