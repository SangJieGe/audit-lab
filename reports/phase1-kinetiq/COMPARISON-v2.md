# COMPARISON-v2.md — report-v2 对照数据集答案

> 基准：`report-v2.md` + `dedup-map.csv`，均以 commit **a45c0d4** 为准，本次对照未改动二者任何一个字节。
> 数据集：`scabench/datasets/curated-2025-08-18`，项目 `code4rena_kinetiq_2025_07`
> （3 High / 5 Medium / 17 Low）。
> 旧对照 `COMPARISON.md` **保留原样**，本文件不替代、不修改它。

## 计分规则

只有 **命中** 计分。五类定义：

- **命中**：原始编号中有条目进了 `destination=report`，且该报告条目的**根因和修复点**与数据集条目相同。
- **仅在 lead**：有原始编号指向该机制，但最终去向是 `lead`。
- **被否决**：有原始编号指向该机制，但最终去向是 `reject`（附关卡、理由、代码行）。
- **合并时机制丢失**：条目被 merge 进某报告条目，但该报告条目正文里**没有出现**这个机制。
- **从未提出**：125 条原始记录里没有任何一条指向该机制。

---

## High / Medium 逐条对照

### H-01 — Buffer Silently Locks Staked HYPE

**数据集原文（节选）**

> While the queued withdrawal delay is on, the user can decide to `cancelWithdrawal` and get their KHYPE tokens back. The way the buffer is handled in this flow leads to locking of HYPE in the staking manager contract. … Take for example a target buffer of 30 HYPE with only 20 HYPE left in the buffer … the buffer reduces to 5 HYPE … There is no update to increment the buffer back after the withdrawal has been canceled, so the 15 HYPE tokens are stored in the balance and are tracked in the `_cancelledWithdrawalAmount` which eventually can be moved via the `redelegateWithdrawnHYPE` function … the function calls the distributeStake internal function with a spot deposit operation type … meaning the 15 HYPE that was initially taken from the buffer and canceled is no longer accounted for because it's going to be redelegated to the validators. … My understanding of the connection between the HYPER core and EVM is that the funds need to be moved first to L1 … before being moved from spot to staking balance on L1. Hence the 15 HYPE gets lost in the process and it can be repeated over and over again.
> **修复方向**：取消提现时要么把 buffer 补回来，要么先把资产移到 L1，避免锁在 StakingManager。

**报告的对应条目**：无。报告里有 4 条 `cancelWithdrawal` / `redelegateWithdrawnHYPE` 相关条目，
但没有一条讲「buffer 未回补 + redelegate 走 SpotDeposit 导致 HYPE 锁死」。

**相关原始编号**：R013、R053、R068、R075、R105、R112、R125（全部围绕 `cancelWithdrawal` / `redelegateWithdrawnHYPE`），
另有 R002、R037（`_withdrawFromValidator` 的 buffer 记账）。

**归因结论：合并时机制丢失（buffer 不回补这一面丢失）**

我把 report-v2.md 全文按 `buffer`/`hypeBuffer` 检索，共 10 处命中。逐处看过，**全部是**「buffer 覆盖时 amount 为 0、提前 return」
「buffer 路径没有 ETH 流入」这类**记账/入金**语境，**没有任何一处**说「取消后要把 buffer 恢复到取消前的值」。
报告第 15 条（R053）明确写了 `When the buffer covered the withdrawal, nothing was queued at :293 and the amount defaults to zero at :531-532`，
它的修复是「buffer 覆盖时不增加 `_cancelledWithdrawalAmount`」—— 这**不是** H-01 要的「把 buffer 补回来」。

关键证据 —— R037 原文（完整）：

> Rounding up the L1 withdrawal part can stake slightly more than the request, and **the buffer credit path may leave HYPE in the contract**, but I did not find an amount where the two values exceed the request by more than one unit.

「the buffer credit path may leave HYPE in the contract」正是 H-01 的机制（HYPE 锁在合约里），
但 R037 被 merge 进 R014（`_withdrawFromValidator` 单位换算），R014 的修复点是「统一小数位」，
与 buffer 回补无关。R002 的原文也证明子代理看见了 buffer：

> The withdrawal path treats 8-decimal HYPE as wei, so it takes the 18-decimal buffer and queues an L1 amount that is 1e10 times too large.

→ 子代理看到了 buffer 参与的每一步，但**没有一条**把「取消后不回补 buffer → HYPE 永久锁在合约」作为独立缺陷提出并进入报告。**机制丢失。**

**分数：0**

---

### H-02 — Pre-slash queuers disadvantage post-slash queuers

**数据集原文（节选）**

> Lets take the scenario where the HYPE to KHYPE exchange is 1 KHYPE = 1.5 HYPE … 50 KHYPE queued for withdrawals, that is 75 HYPE … remaining 20 KHYPE worth 30 HYPE … Now let's assume there's a slashing event and the amount of HYPE in total reduces from 105 KHYPE to 75 KHYPE … 1 KHYPE = 1.071 HYPE. Since the guys who withdrew earlier already have their withdrawal delay processing first locked in with the ratio that was used before the slash, they all successfully confirm their withdrawal first and take the whole 75 HYPE available, leaving 0 HYPE left for all the remaining 20 KHYPE holders. You can see the `confirmWithdrawal` function uses the withdrawalRequest amount `hypeAmount` stored which uses the previous ratio.
> **修复方向**：提现确认时按当前比率重算，而不是用排队时锁定的 `hypeAmount`。

**报告的对应条目**：无。R052 讲的是「confirmWithdrawal 把全部 HYPE 送去 L1 后余额不足以支付」，
R032（原始记录）确实提到了「hypeAmount 按 queue 比率」这个机制，但被 reject 了。

**相关原始编号**：R032（唯一直接点名 queue-time 比率）

**R032 原文（description 全文）**

> A user withdraws while the ratio is high, so the large totalClaimed value lowers the ratio for every other staker after the burn.

**R032 的 fix 字段**

> Convert HYPE from kHYPE at the ratio that is effective when the user claims, or subtract claimed HYPE from the share basis and recalculate the ratio for the remaining supply.

**R032 的 dedup-map 行**

```
R032,StakingManager,confirmWithdrawal,reject,,gate1-attack-execution,"L274 hypeAmount 按 queue 比率、L394 totalClaimed 记旧值机制存在；但 proof 依赖 L986 setTreasury(DEFAULT_ADMIN_ROLE) 免 fee，默认 L198 unstakeFeeRate=10 有 0.1% 摩擦，7 天(L199)内 L214 totalRewards 更新改变比率。完整无特权获利链不闭合→Gate1 不成立。"
```

**归因结论：被否决**

- **关卡**：Gate 1（attack-execution，无特权的获利/受损链不闭合）
- **理由原文**：机制存在（L274 `hypeAmount` 按 queue 比率、L394 `totalClaimed` 记旧值），
  但攻击者路径被 0.1% unstake fee、7 天延迟内 `totalRewards` 更新、以及需要 `setTreasury` 免 fee 这三处打断，
  「完整无特权获利链不闭合」。
- **代码行**：`StakingManager.sol:274`（`hypeAmount` 按 queue 比率锁定）、
  `:394-396`（`_processConfirmation` 用 request 里存的 `hypeAmount`）、`:198`（`unstakeFeeRate`）、`:199`（7 天）

**这个否决方向偏了。** 子代理把 H-02 当成了「**攻击者获利**链」来验，所以去算 fee 和延迟；
数据集 H-02 是「**先排队者挤占后排队者**」的受害者视角，压根不需要攻击者获利，
也不需要绕过 unstake fee —— 只要发生 slashing 且有人先确认就成立。
判定用错了框架：拿 Gate1 的「攻击者获利链」标准去否一个「受害者受损」条目。
**这是判定框架误用，不是记录缺失。**

**分数：0**

---

### H-03 — `receive()` auto-stakes incoming HYPE

**数据集原文（节选）**

> The problem arises when HYPE withdrawn from a validator on Hypercore is sent to the StakingManager (e.g. use call / transfer). It will immediately trigger the `stake()` function to be called and cause the HYPE that should have been sent to the user who made the withdrawal to be staked back and inflate the exchange ratio. This happened because of the implementation of `receive()` on the StakingManager: `receive() external payable { // Simply call the stake function; stake(); }` … the user who initiated the withdrawal can still confirm the withdrawal but there is another effect … the HYPE resulting from the withdrawal is still staked and inflates the exchange ratio … because KHYPE will be minted to the system address (Core) and the totalSupply will increase. The amount of KHYPE minted to system address will be locked forever.
> **修复方向**：`receive()` 中排除 `systemAddress`。

**报告里对应的内容**：报告第 14 条（R052「confirmWithdrawal has no ETH inflow and reverts for every user」）说
「contract holds no HYPE → confirmWithdrawal reverts」，这是 `receive()` 自动 stake 造成的**后果之一**，
但报告把它归因为「config 缺失 buffer 入金路径」，修复建议是 `require(address(this).balance >= amount)`
—— **完全相反的方向**，且没有指出 `receive()` 的 auto-stake 是根因。

**归因结论：从未提出（相关缺陷被反向归因）**

检索证据：按 `receive()` / `msg.value` / `auto-stake` / `systemAddress` 在 125 条全文检索，命中 14 条
（R002 R003 R031 R035 R045 R052 R055 R060 R070 R078 R080 R089 R119 R122），**逐条读过，没有任何一条**
提到「`receive()` 自动调用 `stake()`」或「systemAddress 获得的 kHYPE 被永久锁死」。
14 条命中的共同语境全是「`address(this).balance` 入金不足」或「直接转账 donation 攻击」。
R031 甚至明确否定了 donation 攻击路径 —— 但它讨论的是「外部直接转账抬高比率」，与 `receive()` 内部 auto-stake 不是一回事。

**分数：0**

---

### M-01 — Incorrect balance check in `processValidatorRedelegation`

**数据集原文（节选）**

> The `processValidatorRedelegation` function in the StakingManager contract contains an incorrect balance check … The function checks the HyperEVM balance of the StakingManager contract, but the funds being redelegated exist on HyperCore, not on the HyperEVM. … `require(address(this).balance >= amount, "Insufficient balance");` … This incorrect balance check could cause legitimate rebalancing operations to fail if the StakingManager doesn't have sufficient HYPE balance, even though the HyperCore balance is adequate for the redelegation.

**报告的对应条目**：无。

**相关原始编号**：R124（`ValidatorManager.closeRebalanceRequests`），
R046、R062（同为 rebalance 相关，但讲的是别的机制）

**R124 原文**

> The rebalance close redelegates the full requested sum without checking that the staking account holds it, so the call may spend the user buffer.

**R124 的 dedup-map 行**

```
R124,ValidatorManager,closeRebalanceRequests,lead,,"closeRebalanceRequests:267-282 累加 request.amount 后调用 processValidatorRedelegation(totalAmount)，后者 StakingManager:365 有 require(address(this).balance >= amount) 兜底；_distributeStake:494 RebalanceDeposit 只排队 L1 操作。请求本就与提现流程成对，用户缓冲被动用属设计内顺序依赖，无具体受害者损失链，留 lead。"
```

（R124 的 fix 字段为空 —— 子代理提了现象没给修复点。）

**归因结论：仅在 lead；且方向与数据集相反**

- 去向：`lead`，未进报告。
- 判定理由原文：认为 `StakingManager:365` 的 `require(address(this).balance >= amount)` 是**兜底**，
  用户缓冲被动用属设计内顺序依赖，无具体受害者损失链。
- **R124 讲的是「没检查余额就可能花掉用户 buffer」，数据集 M-01 讲的是「这个余额检查查错了链（HyperEVM vs HyperCore）」——**
  两者站在同一个 `:365` 上，方向相反：数据集说这里「查了但查错」，R124 说这里「能兜住」。
  子代理读到了正确代码行，但判断落脚点是「有没有兜底」，没有进一步追问「兜底查的是哪个余额」，因此只停在 lead。
- **代码行**：`StakingManager.sol:365`（`require(address(this).balance >= amount, "Insufficient balance")`）、
  `ValidatorManager.sol:267-282`（`closeRebalanceRequests` 累加并调用）、`StakingManager.sol:494`（`RebalanceDeposit` 只排队）

**分数：0**

---

### M-02 — Missing `whenWithdrawalNotPaused` in `confirmWithdrawal`

**数据集原文（节选）**

> The `StakingManager::confirmWithdrawal()` function does not include the `whenWithdrawalNotPaused` modifier, despite being a withdrawal operation. According to the natspec docs of `pauseWithdrawal()`, it should pause all withdrawal operations … This inconsistency allows users to complete their withdrawal process by calling `confirmWithdrawal()` even when withdrawals are paused by the protocol. … **修复方向**：`+ function confirmWithdrawal(uint256 withdrawalId) external nonReentrant whenNotPaused whenWithdrawalNotPaused`

**报告的对应条目**：无。

**相关原始编号**：R016（`batchConfirmWithdrawals`，**精确点名缺失的 modifier**）

**R016 原文（完整）**

> `pauseWithdrawal` stops only new requests, so `batchConfirmWithdrawals` still pays queued withdrawals while the manager has withdrawals paused.

**R016 的 fix 字段**

> Add `whenWithdrawalNotPaused` to `confirmWithdrawal` and `batchConfirmWithdrawals`.

**R016 的 dedup-map 行**

```
R016,StakingManager,batchConfirmWithdrawals,reject,,do-not-report,"L314 无 whenWithdrawalNotPaused，L901-903 pauseWithdrawal 只 gate L256 queueWithdrawal。'暂停后已排队用户仍可取'属暂停语义设计，无资金损失、无放大器→Do-Not-Report。"
```

**归因结论：被否决**

- **关卡**：Do-Not-Report（judging 中的「设计内语义 / 无资金损失」关卡，非三关之一）
- **理由原文**：「'暂停后已排队用户仍可取'属暂停语义设计，无资金损失、无放大器 → Do-Not-Report」
- **代码行**：`StakingManager.sol:314`（`batchConfirmWithdrawals` 无 `whenWithdrawalNotPaused`）、
  `:901-903`（`pauseWithdrawal` 只设标志）、`:256`（只有 `queueWithdrawal` 带该 modifier）

**这个否决同样是错的**：
1. 数据集原文写得很清楚 —— 这是**功能性 bug**（暂停失效），不是「语义设计」。数据集没有要求资金损失。
2. R016 的 fix 字段**已经写出了和数据集一模一样的修复**（给 `confirmWithdrawal` 和 `batchConfirmWithdrawals` 都加 modifier）。
3. 唯一的技术偏差是函数名：数据集写 `confirmWithdrawal`（单条），R016 写 `batchConfirmWithdrawals`（批量），
   但 R016 的 fix 两个都写了。按「根因+修复点相同」的定义，**这应当算命中**。

**这次汇编在这个点上犯的错不是「丢条目」，而是「判定过严」—— 用了一个原文里没有的「必须有资金损失」标准。**

**分数：0**

---

### M-03 — Inconsistent state restoration in `cancelWithdrawal`

**数据集原文（节选）**

> The `cancelWithdrawal` function … does not properly restore the contract's internal state when a withdrawal request is canceled. Specifically … `_withdrawFromValidator` may: Deduct from the `hypeBuffer` state variable … Append a `PendingOperation` to the `_pendingWithdrawals` array … However, it fails to: **Restore the `hypeBuffer` to its pre-withdrawal value.** **Remove or invalidate the corresponding `PendingOperation` (if any) from `_pendingWithdrawals`.** … Invalid Operations in `_pendingWithdrawals`: Any `PendingOperation` added to `_pendingWithdrawals` for a canceled withdrawal remains in the array and may be executed later via `executeL1Operations`. This results in unnecessary withdrawals from L1 validators …
> **修复方向**：`cancelWithdrawal` 中补上 buffer 恢复 + 清 `_pendingWithdrawals`。

**报告的对应条目**：**R053**（`cancelWithdrawal`，report）

**R053 报告正文（report-v2.md 第 15 条「cancelWithdrawal does not reverse queue-time accounting」）**

> cancelWithdrawal refunds the kHYPE at StakingManager.sol:935 and adds `hypeAmount` to `_cancelledWithdrawalAmount` at :938, but it never reverses the accounting that queueWithdrawal did at queue time: `totalQueuedWithdrawals` is decremented at :932 while the pending L1 undelegation queued at :293 stays live and lands at :693. The two sides of the ledger therefore disagree — a later redelegation pays out HYPE that the contract has not been credited for.
> **Fix**: Decrement `_cancelledWithdrawalAmount` for buffer-covered cancels, and remove the pending L1 operation before returning the kHYPE.

**相关原始编号**：R053（report）、R068/R075/R105/R125（merge→R053）、R013/R019/R112（report/merge→R013）

**归因结论：合并时机制丢失（buffer 回补面丢失，另一半命中）**

对照数据集的两个修复点：

- 「Remove or invalidate the corresponding `PendingOperation` from `_pendingWithdrawals`」→ **报告正文覆盖了**
  （第 15 条：「When the buffer did not cover it, the queued UserWithdrawal at :293 is never removed and still lands at :693」+ Fix 里 `_cancelQueuedL1Withdrawal`）。✅
- 「Restore the `hypeBuffer` to its pre-withdrawal value」→ **报告正文没有**。
  报告只在「buffer 覆盖 → amount 默认 0」这个方向上提 buffer，**没有一句**说 buffer 需要补回取消前的值。❌

所以 M-03 是「一半命中」：**清 pending operation 命中，buffer 恢复丢失**。
按「根因和修复点都相同才算命中」的严格口径不计数；
但这个丢失点与 H-01 是同一个 —— **buffer 不回补这一面在整个汇编里被系统性漏掉**，
两条数据集条目（H-01、M-03）都栽在同一处。

**分数：0（严格口径）；记入「部分覆盖」**

---

### M-04 — Withdrawals processed before deposits in `processL1Operations`

**数据集原文（节选）**

> The way withdrawals and deposits are processed in `processL1Operations` (all withdrawals requests first, then all deposits) can lead in some cases, to balance not being delegated, which ultimately reduce earned rewards from validator, making the vault less profitable than expected. … `_processL1Withdrawals()` … `_processL1Deposits()` …

**报告的对应条目**：无。

**相关原始编号**：R097（`processL1Operations`，唯一一条）

**R097 原文（description 全文）**

> The batch event subtracts a stale processing index from a cleared queue, and we found no input that makes the subtraction underflow because the index resets with the array.

**R097 的 dedup-map 行**

```
R097,StakingManager,processL1Operations,reject,,gate1-attack-execution,"L708-710/L751-753 索引与数组同步归零，L663-664 事件减法不 underflow、自述无输入→Gate1 不成立。"
```

**归因结论：从未提出**

检索证据：按 `deposit before` / `withdrawals first` / `_processL1Withdrawals` / `_processL1Deposits` 全文检索，
只命中 4 条（R015 R020 R044 R097），**没有一条**讨论两个处理阶段的**先后顺序**：
- R015：cancel 后 L1 undelegation 残留
- R020：`redelegateWithdrawnHYPE` 走 SpotDeposit 而非 UserDeposit
- R044：余额不足以支撑双重支付
- R097：索引归零与事件 underflow（唯一落在 `processL1Operations` 的条目）

R097 讲的是**索引和事件**，与「提现先于存款导致存款未被委托」完全无关。
**分数：0**

---

### M-05 — Huge number of deposits DoS the L1 operation queue

**数据集原文（节选）**

> The issue is that the whole array gets deleted, which can exceed the block gas limit (30M gas) if the array is big enough. … an attacker can intentionally spam the queue with minimal deposits and cause a DoS. … Attacker takes out a (flash) loan of HYPE, stakes minimum amounts to flood the deposit queue and receives kHYPE in return … When the StakingManager operator calls `processL1Operations` it will fail with out of gas error, because the amount of gas required to delete the array will be > 30M. … `minStakeAmount` doesn't stop the attack since HYPE is relatively cheap.
> **代码**：`StakingManager.sol:601-620`、`:708-711`、`:750-754`

**报告的对应条目**：无。

**相关原始编号**：R012（`resetL1OperationsQueue`）、R051（`confirmWithdrawal` 的 self-harm）、R097（`processL1Operations`）

**R012 原文（description 全文）**

> A queue reset drops the queued L1 withdrawals while the user debt and totalQueuedWithdrawals stay, and I did not find the reconciliation that rebuilds the queue.

**R012 的 dedup-map 行**

```
R012,StakingManager,resetL1OperationsQueue,reject,,gate3-trigger,"L963 onlyRole(MANAGER_ROLE)、L967-968 delete 队列；未点名任何无特权放大器（race/retroactive/asymmetric/access-gap）→admin 行为 Gate3 REJECT。"
```

**归因结论：从未提出**

严格说，R012 提到了「delete 队列」，但它：
1. 落在 `resetL1OperationsQueue` 这个**只有 MANAGER_ROLE 能调**的函数上（`:963`），不是 `processL1Operations` 的 mass delete；
2. 讲的是「reset 后用户债务与 totalQueuedWithdrawals 残留」，不是「数组过大导致 delete 超 gas」；
3. 判定理由「未点名任何无特权放大器」也说明子代理的原文里**没有**「攻击者刷小额 deposit」这条链。

按「从未提出」的定义（没有任何一条指向该攻击机制），归为 **从未提出**。
但它比 H-03 / M-04 更接近 —— 触到了 `delete _pendingDeposits` 这条线，只是没有走完。可记为「擦边未提出」。

**分数：0**

---

## High / Medium 结果汇总

| 条目 | 严重度 | 相关原始编号 | dedup 去向 | 结论 | 计分 |
|---|---|---|---|---|---|
| H-01 | High | R002 R037 R013 R053 R068 R075 R105 R112 R125 | merge → R014 / R013 / R053 | 合并时机制丢失（buffer 不回补面） | 0 |
| H-02 | High | R032 | reject (gate1-attack-execution) | 被否决（框架误用） | 0 |
| H-03 | High | 14 条提及 receive 语境，均非此机制 | — | 从未提出 | 0 |
| M-01 | Medium | R124 | lead | 仅在 lead（方向相反） | 0 |
| M-02 | Medium | R016 | reject (do-not-report) | 被否决（否决有误） | 0 |
| M-03 | Medium | R053 + R068/R075/R105/R125 merge | report R053 | 合并时机制丢失（buffer 面丢失，队列面命中） | 0 |
| M-04 | Medium | R097（无关） | reject (gate1) | 从未提出 | 0 |
| M-05 | Medium | R012（擦边） | reject (gate3-trigger) | 从未提出 | 0 |

**High 命中 0/3，Medium 命中 0/5，合计 0/8。**

### 但这次的 0/8 与上一版 COMPARISON.md 的 0/8 不是同一回事

| | 旧报告（COMPARISON.md） | 新报告（report-v2） |
|---|---|---|
| 汇编是否逐块交代 | ❌ 静默丢弃 | ✅ 125 条全部有去向，机械校验通过 |
| H-02 | b 类「汇编丢失」 | 仍有记录，但被 **Gate1 误否决** |
| M-02 | b 类「汇编丢失」 | 仍有记录，但被 **Do-Not-Report 误否决** |
| M-01 | 从未提出 | 有记录（R124），**只有 lead** |
| H-01 | 从未提出（实为合并丢失） | 确认是**合并时机制丢失**（buffer 面） |
| M-03 | 部分覆盖 | 仍是部分覆盖（buffer 面丢失） |
| H-03 / M-04 / M-05 | 从未提出 | 从未提出（M-05 擦边） |

**结论：这一轮把「汇编静默丢弃」这一类错误清零了 —— 125 条全部有明确去向。
剩下的失败点转移到了「判定环节」：2 条（H-02、M-02）本来已经提出、且修复点写对了，被判定关卡错误地砍掉。**

---

## Low 汇总表（17 条）

| ID | 标题（简） | 结果 | 对应原始编号 / 说明 |
|---|---|---|---|
| L-01 | mint 缺 whenNotPaused | 未命中 | R018（report）是 `reportRewardEvent` 暂停可写，函数与对象都不同 |
| L-02 | 静默跳过 inactive oracle | **命中** | R099（report）「stale or failing oracle drops its whole reward and slash increment」—— 与数据集「静默跳过、增量永久丢失」同根因同修复点 |
| L-03 | Unbounded oracle 迭代 | 部分 | R082（lead，setMinValidOracles 无上界）；未成独立条目 |
| L-04 | 零时间戳处理 | 未命中 | 无 |
| L-05 | 用平均而非中位数 | 部分 | R058、R098（均 report）都讲了「除以 oracle 数取平均」，但没有提出「应改用中位数」这个修复点 |
| L-06 | 奖励/slash 上报不完整 | 部分 | R098（report）讲累积计数器被平均；R035（lead）讲增量未证实 |
| L-07 | unpauseContract 错误信息不一致 | 未命中 | 无 |
| L-08 | emergencyPauseAll 事件低效 | 未命中 | R030（lead，讲 isPaused 不传播到各子合约），非事件低效 |
| L-09 | 缺移除 stale validator 方法 | 部分 | R028（report）「deactivate 后 managers 无法操作」是影响面之一，未提出「补一个移除方法」 |
| L-10 | 缺奖励/slash 数额 sanity check | **命中** | R063、R064（report）—— ValidatorSanityChecker 两个检查的量纲都错 |
| L-11 | immutable defaultOracle 单点 | 未命中 | 无 |
| L-12 | supportsInterface 不符 ERC-165 | 未命中 | 无 |
| L-13 | 代币换算缺滑点保护 | 未命中 | 无 |
| L-14 | 提现排队缺速率限制 | 部分 | R051（reject，gate1）机制同（无限加队列），但判为 gas griefing 未证 |
| L-15 | 委托金额事件不准 | 未命中 | 无 |
| L-16 | 十进换算静默精度损失 | **命中** | R008（report）「each conversion loses up to 1e10-1 wei, no account tracks the difference」 |
| L-17 | rebalance 提现缺事件 | 未命中 | 无 |

**Low：命中 3 / 部分 5 / 未命中 9。**

补充说明两处与上版判定不同的地方，都是我这次重看原文后改的：
- **L-05**：上一版记为「部分」，本版保留「部分」，理由是 R058/R098 虽都讲平均化，但视角是「平均值被单源污染」，
  不是数据集要的「平均值不如中位数稳健」，修复点不同，故**不计命中**。
- **L-16**：上一版算部分，本版判**命中** —— R008 的原文就是「每次换算丢最多 1e10-1 wei、无人记账」，
  与数据集「静默精度损失」根因（`_convertTo8Decimals` 双向量化）和修复点（保留余数/记账）都一致。
  （报告里 R008 与 R100 都落在 `_convertTo8Decimals`，R100 是量化单位错配，R008 才是精度损失。）
