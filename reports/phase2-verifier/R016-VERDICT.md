# R016 — StakingManager.confirmWithdrawal / batchConfirmWithdrawals — guard-mismatch

**Verdict:** CONFIRMED
**Retries:** 3
- Round 1 — `Insufficient contract balance`：靠 `vm.deal` 给协议合约打钱，被红线否掉。
- Round 2 — 改用缓冲池资金模型通过，但断言只有 `assertGt(received, 0)`，被审查员判为「偏薄」。
- **Round 3 (v2, 本轮)** — 断言改成精确 wei；batch 路径补暂停对照组；修正第 2 轮里不实的表述（见「v2 修正了什么」）。

**Root cause:** `queueWithdrawal` 受 `whenWithdrawalNotPaused` 保护（`src/StakingManager.sol:256`），
而 `confirmWithdrawal`（`:302`）与 `batchConfirmWithdrawals`（`:314`）只有 `whenNotPaused`，
没有 `whenWithdrawalNotPaused`。`pauseWithdrawal`（`:901`）只置 `withdrawalPaused = true`，
因此暂停只能拦住新请求，拦不住付款。

**Fix point:** 给 `confirmWithdrawal` 与 `batchConfirmWithdrawals` 补上 `whenWithdrawalNotPaused`。
这正是 R016 记录 `fix` 字段所写的内容。

## v2 修正了什么（第 2 轮的三个欠账）

**1. `> 0` 断言 → 精确金额。**
这一条不是形式主义，改的时候立刻抓到第 2 轮藏起来的数：`queueWithdrawal` 的 payout 是
**0.999 ETH，不是 1 ETH** —— 10 bps 提现费在排队时就扣掉了。第 2 轮的 `assertGt(received, 0)`
对这个差值完全无感，换句话说，一个只付 1 wei 的实现也能让它全绿。v2 断言四个精确值：

```
expected   == 0.999 ether      // 合约在排队时冻结的 payout，读自 withdrawalRequests(attacker,0).hypeAmount
received   == expected         // 实际付的
received   == 0.999 ether      // 与硬编码常量比对，防止 expected 和 received 一起错
```

`expected` 不是硬编码猜的，是 `_queuedPayout()` 从合约自己记账里读回来的，所以它和
`received` 的一致性是「合约自洽」，与 `EXPECTED_PAYOUT` 的一致性是「合约对外承诺」。
两者分开断言，才不会出现「expected 和 received 一起漂移但互相相等」的假通过。

**2. batch 路径补暂停对照组。**
第 2 轮只有单笔路径有 `vm.expectRevert("Withdrawals are paused")` 的对照，batch 路径没有。
v2 新增 `test_control_batchConfirmWithdrawals_withoutPause`：完全相同的 batch、完全相同的时间
跳跃，唯一差别是不暂停，断言它付出**同样精确的 0.999 ETH**。两次运行逐 wei 相等，
则暂停标志是两个世界之间唯一的差异 —— 即暂停没有做任何事。

> 这一点在第 2 轮是空的。「暂停不是空转」在第 2 轮只有 `queueWithdrawal` 被拒这一个证据，
> 那只证明暂停挡住了新请求，没证明**它没挡住付款**。对照组补的是后半句。

**3. 不实表述修正。**
第 2 轮 VERDICT 第 45-46 行写「每个漏洞测试都先断言 paused 为真，再用 expectRevert 包住
queueWithdrawal 证明暂停不是空转（对照组）」。事实是：batch 测试当时**没有** expectRevert 对照组，
单笔测试的 expectRevert 也只覆盖 `queueWithdrawal`（新请求），不覆盖付款路径。
这句话当时把一个单笔、单入口的检查说成了两个测试都有的对照组，是夸张。已删，改为上面第 2 条的事实描述。

## 资金模型（无伪造前提）

不修改 L1Write，不对任何协议合约 `vm.deal`，不用 `vm.store` / `vm.etch`。

资金来自缓冲池：MANAGER 把 `targetBuffer` 设为 10 ether 后，用户 `stake()` 时
`_distributeStake`（`src/StakingManager.sol:446-458`）把全部金额留在合约内作为 `hypeBuffer`，
合约真的持有用户缴入的 ETH。这一点由 `test_fundingPath_reallyFundsContract` 自证：

```
[PASS] test_fundingPath_reallyFundsContract() (gas: 294222)
```

它断言 `address(stakingManager).balance` 增加 1 ether 且 `hypeBuffer == 1 ether`。

唯一的 `vm.deal` 是 `vm.deal(attacker, 1 ether)` —— 攻击者自己的质押本金，随后经真实的
`stake{value: 1 ether}()` 入账，不是凭空给协议合约喂钱。

## PoC

完整源码：`poc-r016/PoC_R016.t.sol`（7,768 B）。四个测试：

1. `test_fundingPath_reallyFundsContract` — 前置条件自证（资金真的来自用户质押）
2. `test_vulnerability_confirmWithdrawal_paysWhilePaused` — 单笔路径，精确金额
3. `test_vulnerability_batchConfirmWithdrawals_paysWhilePaused` — 批量路径，精确金额
4. `test_control_batchConfirmWithdrawals_withoutPause` — **batch 的暂停对照组**

每个漏洞测试都先断言 `withdrawalPaused()` 为真，单笔测试另外用
`vm.expectRevert("Withdrawals are paused")` 包住 `queueWithdrawal` 证明新请求确实被拒。

## Patch

```diff
--- src/StakingManager.sol.orig
+++ src/StakingManager.sol
@@ confirmWithdrawal @@
-    function confirmWithdrawal(uint256 withdrawalId) external nonReentrant whenNotPaused {
+    function confirmWithdrawal(uint256 withdrawalId) external nonReentrant whenNotPaused whenWithdrawalNotPaused {
@@ batchConfirmWithdrawals @@
-    function batchConfirmWithdrawals(uint256[] calldata withdrawalIds) external nonReentrant whenNotPaused {
+    function batchConfirmWithdrawals(uint256[] calldata withdrawalIds) external nonReentrant whenNotPaused whenWithdrawalNotPaused {
```

只改两个函数签名，不碰测试文件。完整 diff：`poc-r016/R016-v2.patch`（1,100 B）。

## Unpatched run

```
[PASS] test_control_batchConfirmWithdrawals_withoutPause() (gas: 811793)
[PASS] test_fundingPath_reallyFundsContract() (gas: 294222)
[PASS] test_vulnerability_batchConfirmWithdrawals_paysWhilePaused() (gas: 868289)
[PASS] test_vulnerability_confirmWithdrawal_paysWhilePaused() (gas: 950322)
Suite result: ok. 4 passed; 0 failed; 0 skipped
```

日志：`poc-r016/forge-r016-v2-unpatched.log`

## Patched run（断言一字未改）

```
[PASS] test_control_batchConfirmWithdrawals_withoutPause() (gas: 813981)
[PASS] test_fundingPath_reallyFundsContract() (gas: 294222)
[FAIL: Withdrawals are paused] test_vulnerability_batchConfirmWithdrawals_paysWhilePaused() (gas: 758331)
[FAIL: Withdrawals are paused] test_vulnerability_confirmWithdrawal_paysWhilePaused() (gas: 840621)
Suite result: FAILED. 2 passed; 2 failed; 0 skipped
```

日志：`poc-r016/forge-r016-v2-patched.log`

**这才是对照组真正起作用的地方**：两条漏洞断言翻转了，而**对照组和资金测试仍然 PASS**。
如果补丁是「把所有出金都堵死」的粗暴修法，对照组会跟着失败 —— 它没有，说明补丁精确地
只切断了暂停态下的两条付款路径，正常出金不受影响。第 2 轮没有这个证据。

## 官方全量回归

```
Ran 6 test suites: 74 tests passed, 0 failed, 0 skipped (74 total tests)
```

日志：`poc-r016/forge-r016-v2-regression.log`。补丁对官方测试零副作用。

## 机制（5 行）

1. `pauseWithdrawal()` 只把 `withdrawalPaused` 置 true，这个开关只挂在新请求入口 `queueWithdrawal` 上。
2. 两个付款入口 `confirmWithdrawal` 和 `batchConfirmWithdrawals` 的修饰符里没有 `whenWithdrawalNotPaused`。
3. 于是暂停前已排队的提现，在暂停后仍然能通过这两个函数结算。
4. `_processConfirmation` 照常销毁 kHYPE、扣减 `totalQueuedWithdrawals`、把 0.999 ETH 打给用户。
5. 结果是运营方按下暂停试图冻结出金时，老队列照旧流出资金 —— 暂停形同虚设。

## 与 R032 的关系

R032 场景 2「暂停期间仍能确认出金」在现象上与本条重叠，但 R032 的定量结论是另一回事
（排队比例锁定导致诚实持有人损失 199.750062484378912 HYPE，见 `R032-VERDICT-v2.md`）。
两笔提现的「暂停失效」症状同源，均为本条的 guard-mismatch，故计分归 R016，R032 不重复计。
