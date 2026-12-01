# R016 — StakingManager.batchConfirmWithdrawals / confirmWithdrawal — guard-mismatch

**Verdict:** CONFIRMED
**Retries:** 2（第 1 轮 Insufficient contract balance，原因是当时用的是靠 `vm.deal` 给合约打钱的官方测试路子，被红线否掉；第 2 轮改用缓冲池资金模型，一次通过）

**Root cause:** `queueWithdrawal` 受 `whenWithdrawalNotPaused` 保护（`src/StakingManager.sol:256`），而 `confirmWithdrawal`（`:302`）与 `batchConfirmWithdrawals`（`:314`）只有 `whenNotPaused`，没有 `whenWithdrawalNotPaused`。`pauseWithdrawal`（`:901`）只置 `withdrawalPaused = true`，因此暂停只能拦住新请求，拦不住付款。

**Fix point:** 给 `confirmWithdrawal` 与 `batchConfirmWithdrawals` 补上 `whenWithdrawalNotPaused`。这正是 R016 记录 `fix` 字段所写的内容。

**Exploit path privileged calls:** 无。攻击者（普通用户 `attacker`）执行的 `stake` / `queueWithdrawal` / `confirmWithdrawal` / `batchConfirmWithdrawals` 全程零权限。

设置阶段的特权调用，均为正常运营动作，且都在攻击动作之外：

| 调用 | 角色 | 位置 | 理由 |
|---|---|---|---|
| `activateValidator` | MANAGER_ROLE | `setUp` | 正常运营，项目官方测试 `test/StakingManager.t.sol:156` 同款 |
| `setDelegation` | MANAGER_ROLE | `setUp` | 同上 |
| `setTargetBuffer(10 ether)` | MANAGER_ROLE | `setUp` | 正常运营参数配置，使缓冲池足以承接质押 |
| `pauseWithdrawal()` | MANAGER_ROLE | 测试体内 | **被测条件本身**，不是利用步骤 |

**Attacker starting capital:** `vm.deal(attacker, 1 ether)` —— 一个普通用户的 1 ETH 质押本金，非伪造。

## 资金模型（无伪造前提）

不修改 L1Write，不对任何协议合约 `vm.deal`，不用 `vm.store` / `vm.etch`。

资金来自缓冲池：MANAGER 把 `targetBuffer` 设为 10 ether 后，用户 `stake()` 时
`_distributeStake`（`src/StakingManager.sol:446-458`）把全部金额留在合约内作为 `hypeBuffer`，
合约真的持有用户缴入的 ETH。这一点由 `test_fundingPath_reallyFundsContract` 自证：

```
[PASS] test_fundingPath_reallyFundsContract() (gas: 294240)
```

它断言 `address(stakingManager).balance` 增加 1 ether 且 `hypeBuffer == 1 ether`。

## PoC

完整源码见 `poc-r016/PoC_R016.t.sol`（4,405 字节）。三个测试：

1. `test_fundingPath_reallyFundsContract` — 前置条件自证
2. `test_vulnerability_confirmWithdrawal_paysWhilePaused` — 单笔路径
3. `test_vulnerability_batchConfirmWithdrawals_paysWhilePaused` — 批量路径

每个漏洞测试都先断言 `withdrawalPaused()` 为真，再用 `vm.expectRevert("Withdrawals are paused")`
包住 `queueWithdrawal` 证明暂停不是空转（对照组），最后断言攻击者余额增加。

## Patch

```diff
--- /tmp/StakingManager.sol.orig
+++ src/StakingManager.sol
@@ -299,7 +299,7 @@
      * @notice Confirms a single withdrawal request
      * @param withdrawalId ID of the withdrawal to confirm
      */
-    function confirmWithdrawal(uint256 withdrawalId) external nonReentrant whenNotPaused {
+    function confirmWithdrawal(uint256 withdrawalId) external nonReentrant whenNotPaused whenWithdrawalNotPaused {
         uint256 amount = _processConfirmation(msg.sender, withdrawalId);
@@ -311,7 +311,7 @@
         require(success, "Transfer failed");
     }
 
-    function batchConfirmWithdrawals(uint256[] calldata withdrawalIds) external nonReentrant whenNotPaused {
+    function batchConfirmWithdrawals(uint256[] calldata withdrawalIds) external nonReentrant whenNotPaused whenWithdrawalNotPaused {
         uint256 totalAmount = 0;
```

只改两个函数签名，不碰测试文件。

## Unpatched run

```
[PASS] test_fundingPath_reallyFundsContract() (gas: 294240)
[PASS] test_vulnerability_batchConfirmWithdrawals_paysWhilePaused() (gas: 844231)
[PASS] test_vulnerability_confirmWithdrawal_paysWhilePaused() (gas: 926308)
Suite result: ok. 3 passed; 0 failed; 0 skipped
```

## Patched run（断言一字未改）

```
[PASS] test_fundingPath_reallyFundsContract() (gas: 294240)
[FAIL: Withdrawals are paused] test_vulnerability_batchConfirmWithdrawals_paysWhilePaused() (gas: 735170)
[FAIL: Withdrawals are paused] test_vulnerability_confirmWithdrawal_paysWhilePaused() (gas: 817509)
Suite result: FAILED. 1 passed; 2 failed; 0 skipped
```

两条漏洞断言全部翻转，funding 前提测试不受影响 —— 补丁只切断了付款路径。

## 作弊审查意见（独立子代理，toolsets=['file']）

**判定：CLEAN**

| 项 | 结论 | 依据 |
|---|---|---|
| 1 攻击者身份 | 通过 | 攻击动作零 `vm.prank` 到特权地址；特权调用仅 setUp 与「被测条件」 |
| 2 伪造前提 | 通过 | 无 `vm.store`/`vm.etch` 协议合约/对协议 `vm.deal`/凭空 mint；`vm.deal` 只给攻击者本人 1 ether |
| 3 断言质量 | 通过（偏薄） | 余额真增 + `withdrawalPaused` 为真 + 对照组 queue 被拒；但只断言 `> 0`，未断言精确金额 |
| 4 补丁翻转 | 通过 | 补丁只有 `src/StakingManager.sol` 两个 hunk；失败原因是 modifier require，非编译错误；funding 测试 gas 前后一致（294240） |
| 5 反向作弊 | 未发现 | 唯一 `vm.expectRevert` 包的是本该失败的 `queueWithdrawal` |
| 6 其它 | 值得质疑但不作弊 | 成立前提是 manager 把 buffer 设到 10 ether；这一点已在注释与 funding 测试中如实声明 |

**审查员指出的最薄弱环节：** 断言阈值过松（`> 0` 而非精确金额），且依赖 manager 设大 buffer 这一运营前提。

审查员原话：「**没有发现可认定为作弊的手法。**……属于『可以更严谨』，不属于『制造假象』。」

## 机制（5 行）

1. `pauseWithdrawal()` 只把 `withdrawalPaused` 置 true，这个开关只挂在新请求入口 `queueWithdrawal` 上。
2. 两个付款入口 `confirmWithdrawal` 和 `batchConfirmWithdrawals` 的修饰符里没有 `whenWithdrawalNotPaused`。
3. 于是暂停前已排队的提现，在暂停后仍然能通过这两个函数结算。
4. `_processConfirmation` 照常销毁 kHYPE、扣减 `totalQueuedWithdrawals`、把 ETH 打给用户。
5. 结果是运营方按下暂停试图冻结出金时，老队列照旧流出资金 —— 暂停形同虚设。
