# 对照报告 — kinetiq 数据集 vs 自产审计报告

- **被审项目**: `code-423n4/2025-04-kinetiq` @ `7f29c917c09341672e73be2f7917edf920ea2adb`
- **自产报告**: `reports/phase1-kinetiq/full-report.md`（commit `c5d256e`，**未修改，一字未动**）
- **对照依据**: `scabench/datasets/curated-2025-08-18` → `code4rena_kinetiq_2025_07`（3 High / 5 Medium / 17 Low = 25 条）
- **对照时机**: 报告 commit 并 push 之后才打开答案文件
- **判定口径**: 根因 + 攻击路径一致才算命中；仅方向相近标"部分命中"；同函数但不同缺陷不命中。
- **本轮修正**: 上一轮汇报中 H-01 命中、M-03 命中、H-02 部分命中三项判定有误，本文件为准。

## 判定口径更正说明

上一轮我把三条判错了，原因是我当时把「同一个函数」当成「同一个漏洞」。逐条纠正：

| 上一轮结论 | 本轮更正 | 依据 |
|---|---|---|
| H-01 命中 → 我的 H-02 | **H-01 漏报** | 答案根因是 cancelWithdrawal 后 **hypeBuffer 不补回 → HYPE 锁死**；我的 H-02 是 **L1 排队未撤销 → 重复委托**。两者都在 cancelWithdrawal，但缺陷不同。 |
| H-02 部分命中 → 我的 H-04 | **H-02 漏报** | 答案根因是 **确认提款时沿用排队时的 hypeAmount**（比例锁定 / 先撤者掏空后撤者）；我的 H-04 是 `_getExchangeRatio` **下溢回滚**。完全不同。 |
| M-03 命中 → 我的 H-02 | **M-03 漏报** | 答案根因是 cancelWithdrawal **状态恢复不一致**（buffer 已扣未还）；我的 M-03 是 `deauthorizeStakingManager` **供应量分母变化**。毫不相干。 |

---

## 一、High 对照（3 条）

### H-01 — Buffer Silently Locks Staked HYPE ｜ **判定：漏报**
- **答案根因**：`queueWithdrawal` 走 buffer 全额满足时不建 L1 操作，`_withdrawFromValidator` 已把 `hypeBuffer` 减掉；`cancelWithdrawal` 只退回 kHYPE、`totalQueuedWithdrawals -= hypeAmount`，**不把 hypeAmount 加回 hypeBuffer**，也不建 L1 操作 → 这部分 HYPE 永久锁在合约，后续提款拿不到，也无函数可取出。
- **我的报告**：H-02 讲的是 cancel 后 **L1 排队操作未撤销导致重复委托**；H-05 讲的是 confirmWithdrawal 从合约余额付款动他人 buffer。都不是"buffer 未补回导致锁仓"。
- **结论**：漏报。

### H-02 — 排队早的人在 slashing 后占便宜，最终后撤者受损 ｜ **判定：漏报**
- **答案根因**：`queueWithdrawal` 在排队时把 `hypeAmount` 写进 request（按当时的兑换比例换算并锁定）；之后发生 slashing 使比例下降，确认时仍按排队时那个偏大的 `hypeAmount` 付款 → 早排队的人按旧高价拿走 HYPE，后排队的人承担全部 slashing 损失。
- **我的报告**：H-04 讲 `_getExchangeRatio` 的减法下溢导致 stake/withdraw 全停；H-05 讲余额付款；H-06 讲 rounding 方向。**没有任何一条指出"排队时锁定 hypeAmount、确认时沿用"这个根因**。
- **补充**：a3 的 `withdrawal-ratio-lock`（见第二节 b 类）**确实提出了这个根因**，但在去重汇编时被我整条丢失。
- **结论**：漏报（且属可避免的汇编遗漏）。

### H-03 — `receive()` 自动 stake，用户无法 confirm 且汇率被抬高 ｜ **判定：漏报**
- **答案根因**：`receive()` 直接调用 `stake()`，L1 退款/转账进来的 HYPE 被自动 stake 成 kHYPE 记到合约名下；用户无法通过 confirm 拿回，同时合约持仓被计入使汇率异常。
- **我的报告**：没有任何一条以 `receive()`→`stake()` 自动入账为核心根因。
- **结论**：漏报。

**High 小结：0 / 3 命中**（上一轮误报为 1 命中 1 部分，已更正）。

---

## 二、Medium 对照（5 条）

### M-01 — `processValidatorRedelegation` 余额检查查错链 ｜ **判定：漏报**
- **答案根因**：该函数检查的是 StakingManager 在 **HyperEVM** 上的余额，而待重委托资金在 **HyperCore** 上，检查对象错误 → 合法 rebalance 被阻塞或绕过。
- **我的报告**：无对应条目。a12 的 `closeRebalanceRequests/amount-mismatch` 讲的是"重委托总额未校验是否在账上、可能动用 buffer"，与"查错链"不同。
- **结论**：漏报。

### M-02 — `confirmWithdrawal` 缺 `whenWithdrawalNotPaused` ｜ **判定：漏报（实为 b 类，见下）**
- **答案根因**：`pauseWithdrawal` 只挡新增排队，`confirmWithdrawal`/`batchConfirmWithdrawals` 没有 `whenWithdrawalNotPaused` → 暂停期间仍可确认提款。
- **我的报告**：L-01（在报告 Lows 里）讲的是 `ValidatorManager.reportRewardEvent` 缺 whenNotPaused，不是这条。
- **补充**：a2 的 `batchConfirmWithdrawals/guard-mismatch`（FINDING）**精确提出了这条**，且在原文里写明 "confirmWithdrawal (line 302) ... has no whenWithdrawalNotPaused either"，但在汇编时被合并/丢弃。
- **结论**：漏报（b 类：提出了但汇编丢失）。

### M-03 — `cancelWithdrawal` 状态恢复不一致 ｜ **判定：漏报**
- **答案根因**：cancel 时若 buffer 已扣、或已排 L1，取消后状态不回滚 → 内部账与实际不符。
- **我的报告**：我的 M-03 是 `deauthorizeStakingManager` 供应量分母问题，与本题无关。
- **补充**：a6 的 `cancelWithdrawal/accounting-mismatch`（FINDING）与 a8 的 `double-count-cancelled-withdrawal`（FINDING）**方向就是这条**，但汇编时被并入了我自己的 H-02 叙述里（"重复委托"角度），根因侧重点偏离了答案的"状态恢复不一致"。
- **结论**：漏报（c 类：提出了但被我的汇编改写了侧重点）。

### M-04 — 先处理全部提款导致部分存款未委托 ｜ **判定：漏报**
- **答案根因**：`processL1Operations` 先处理所有 withdrawal 再处理所有 deposit，某些情况下余额不足使部分 deposit 不被 delegate，收益减少。
- **我的报告**：无对应条目。a9 的 `message-counters-underflow` 是 LEAD 且自我否定了（"we found no input that makes the subtraction underflow"）。
- **结论**：漏报。

### M-05 — 海量 deposit 部分 DoS L1 操作 ｜ **判定：漏报**
- **答案根因**：`_pendingDeposits` 处理完用 `delete` 清空整数组，数组过大时超区块 gas 上限 → 攻击者用海量小额 deposit 塞爆队列，使 processL1Operations 失败。
- **我的报告**：无对应条目。a9 的 processL1Operations LEAD 提到 delete/索引重置，但结论是"找不到可利用输入"，未给出 DoS 路径。
- **结论**：漏报。

**Medium 小结：0 / 5 命中**（上一轮误报 1 命中，已更正）。

---

## 三、Low 对照（17 条）

| # | 数据集 Low | 判定 | 对应我的条目 / 说明 |
|---|---|---|---|
| L-01 | KHYPE.mint 缺 whenNotPaused | **部分命中** | 我的 **L-05**（KHYPE._update whenNotPaused 冻结 mint/burn）；a8 LEAD `mint-burn-pause-boundary` 直接指出 mint 被 pause 影响。方向一致但我的表述侧重 _update，未点明 mint 缺修饰符本身。 |
| L-02 | 静默跳过 inactive oracle 不事件 | **命中（b 类）** | a10 FINDING `silent-oracle-filtering` + a10 FINDING `stale-skip-drops-counter-delta`（同一函数同一静默跳过根因）。但**该条未进 full-report** → 汇编丢失。 |
| L-03 | oracle 数组无上限迭代 | **部分命中** | a2 LEAD `unbounded-staleness-trust`、a6 LEAD `unbounded-averaging`、a8 LEAD `oracle-count-dos` 均提到无上限/可被单点操纵，但都以 LEAD 收尾且没写 gas 爆表 DoS。我的 M-05（MIN_VALID_ORACLES 超上限）不是同一根因。 |
| L-04 | 零时间戳未校验 | **漏报（a 类）** | 全量 12 份输出搜 `timestamp == 0` / zero timestamp 零命中。 |
| L-05 | 用平均而非中位数 | **漏报（a 类）** | 搜 median 零命中。我报了"平均的错"（M-01 average-of-averages），但不是"该用中位数"这条。 |
| L-06 | 事件仅在严格大于时发 | **漏报（a 类）** | 零命中。 |
| L-07 | unpauseContract 错误信息不一致 | **漏报（a 类）** | 搜到的是 `deauthorizeContract/frozen-pause-state`（pause 标志残留），不同缺陷。（数据集自己也标了 [07] invalid） |
| L-08 | emergencyPauseAll 循环发事件低效 | **漏报（a 类）** | a2 LEAD `emergencyPauseAll/pause-all-blocks-exit` 是"暂停阻断退出"，不是 gas 低效。 |
| L-09 | 缺移除失效 validator 的方法 | **漏报（a 类）** | 搜到的是 validatorAt 索引错配，不同缺陷。 |
| L-10 | reward/slashing 金额缺 sanity 边界 | **命中（重叠）** | 我的 **H-03 + M-04**（ValidatorSanityChecker 阈值可改写/可设为拒绝一切）覆盖了"sanity 边界缺失"这一族；a2 `operator-can-disable-bounds`、a6 `maxPerformanceBound only limits scores` 都在。 |
| L-11 | immutable defaultOracle 单点 | **漏报（a 类）** | a2 `stale-operator-authorization` 是授权残留，不是 immutable 单点。 |
| L-12 | supportsInterface 不符合 ERC-165 | **漏报（a 类）** | a2 `oracle-interface-spoof` 是接口伪造，不是 ERC-165 返回值。 |
| L-13 | stake 缺滑点保护 | **漏报（a 类）** | 搜 slippage / minKHYPEOut 零命中。 |
| L-14 | queueWithdrawal 无限流 | **部分命中** | a5 LEAD `user-indexed-unsorted-ids`（提到 grief）、a9 `early-return-skips-throttle`（提到节流失效）沾边，但没有"无频率限制可刷 mapping"这条。 |
| L-15 | Delegate 事件在截断前发出 | **漏报（a 类）** | 零命中。 |
| L-16 | 18→8 位转换静默归零 | **命中** | 我的 **M-08**（_convertTo8Decimals/_distributeStake 截断留 HYPE 未记账）+ L-07（withdrawTokenFromSpot 对 HYPE 无操作）。 |
| L-17 | rebalance 提款无专属事件 | **漏报（a 类）** | 零命中。 |

**Low 小结：命中 3（L-02 属 b 类、L-10、L-16）、部分命中 3（L-01、L-03、L-14）、漏报 11。**

---

## 四、总命中统计

| 严重度 | 数据集条数 | 命中 | 部分 | 漏报 |
|---|---|---|---|---|
| High | 3 | 0 | 0 | 3 |
| Medium | 5 | 0 | 0 | 5 |
| Low | 17 | 3 | 3 | 11 |
| **合计** | **25** | **3** | **3** | **19** |

**High/Critical 命中率: 0 / 3 = 0%。** 若把"部分命中"按半条计，Low 有效覆盖 4.5/17。

**我的报告共 22 条（6H/8M/8L）**，与数据集对上的仅 5 条（L-02、L-10、L-16 命中，L-01、L-03 部分），其余 17 条**未匹配**——按你的要求一律标「待验证」，不当作误报（数据集本身只收录了裁判认可的条目，不等于其余发现是错的）。

---

## 五、漏报归因（6 条 High/Medium 深挖）

分类：**a** = 12 份原始输出里从未提出；**b** = 提出了但汇编去重时丢失；**c** = 提出了但被判定关降级或改写否决。

### H-02 — **b 类（提出了，汇编丢失）**
- **来源**：**a3 FINDING `StakingManager.confirmWithdrawal / withdrawal-ratio-lock`**
- **原文**（节选）：
  > path: user → queueWithdrawal(1000e18 kHYPE) → StakingAccountant.kHYPEToHYPE **stores hypeAmount = 1000e18 * 1.5 = 1500e18 in the request** while totalClaimed stays 0 → wait 7 days → confirmWithdrawal pays 1500e18 and sets totalClaimed = 1500e18 → the ratio falls to (totalStaked - totalClaimed)/supply = 0.5 → the remaining stakers lose 1/3 of their value.
  > description: A user withdraws while the ratio is high, so the large totalClaimed value lowers the ratio for every other staker after the burn.
- **丢失原因**：该块 `group_key: StakingManager | confirmWithdrawal | withdrawal-ratio-lock` 与其他 confirmWithdrawal 块 group_key 不同，我的去重脚本按 group_key 聚类后把它当独立条目，但后续"按根因手动合并"时漏掉了，最终 22 条里没有它。**这是我的汇编 bug，不是代理没发现。**

### H-03 — **a 类（从未提出）**
- **核查**：全量搜 `receive()` 共 3 处块（a3、a6、a9），逐条读原文：a3 是"HYPEToKHYPE 无预言机",a6 是"confirmWithdrawal 资金流断",a9 是"_distributeStake 缺校验"。**没有任何一条把 `receive()→stake()` 自动入账当根因。**
- 原因推断：`receive()` 行为涉及 L1 退款语义，子代理在本地无法验证，均未展开。

### M-01 — **a 类（从未提出）**
- **核查**：全量搜 `processValidatorRedelegation` 命中 a2/a3/a5/a6/a8/a12，逐条读：全是"重委托记账/余额复用/type confusion"，**无一条指出"检查的是 HyperEVM 余额而资金在 HyperCore"**。
- 原因推断：跨环境（HyperEVM vs HyperCore）语义区分，代理没有建立这个模型。

### M-02 — **b 类（提出了，汇编丢失）**
- **来源**：**a2 FINDING `StakingManager.batchConfirmWithdrawals / guard-mismatch`**
- **原文**（节选）：
  > proof: **confirmWithdrawal (line 302) uses nonReentrant whenNotPaused and has no whenWithdrawalNotPaused either, so neither confirm path has the guard.** pauseWithdrawal (lines 901-907) only sets withdrawalPaused, which gates queueWithdrawal (line 256). A paused protocol still pays every queued withdrawal through batchConfirmWithdrawals (line 314).
  > fix: Add whenWithdrawalNotPaused to confirmWithdrawal and batchConfirmWithdrawals.
- **丢失原因**：与答案几乎逐字一致，但汇编时我把它归入"pause 相关"簇后，最终 22 条里没有落成一个独立条目（只在 L-01 中留了 ValidatorManager 的另一处 pause 缺失）。

### M-04 — **a 类（从未提出）**
- **核查**：搜 `processL1Operations` 命中 a1/a2/a4/a5/a9，无一提出"先处理全部 withdrawal 导致部分 deposit 未 delegate"。
- 原因推断：该缺陷需要同时理解批量处理顺序 + HyperCore 余额语义，代理未触及。

### M-05 — **a 类（从未提出）**
- **核查**：搜 `_pendingDeposits` / grief / DoS：a5、a6、a8 有 LEAD 提到 grieffing/DoS，但分别是"confirmWithdrawal 用户索引"、"oracle 间隔"、"oracle 数量"，**没有一条是"海量 deposit 塞爆 _pendingDeposits 使 delete 超 gas"**。a9 的 processL1Operations LEAD 甚至明确写 "we found no input that makes the subtraction underflow"——方向相反，自我否决。

**归因小结：a 类 4 条（H-03、M-01、M-04、M-05）、b 类 2 条（H-02、M-02）、c 类 0 条。**
即：12 个代理实际覆盖到了 6 条中的 2 条，但这 2 条都死在**我的汇编环节**，不是模型能力问题。

---

## 六、命中条目原文附录

### 与数据集 H-01/M-03 相关的自产报告条目（H-02 原文，用于说明"为何不构成命中"）

> ## H-02 — `cancelWithdrawal` leaves the L1 withdrawal queued, so the same HYPE is redelegated twice
>
> - **Contract**: `StakingManager` / `cancelWithdrawal` → `redelegateWithdrawnHYPE` (also `_processConfirmation`)
> - **Agents**: a2, a10, a12 (FINDING)
> - **Root cause**: `queueWithdrawal` pushes an L1 `UserWithdrawal` op for `hypeAmount` (line 293) and `_withdrawFromValidator` may pay from `hypeBuffer` and queue nothing. `cancelWithdrawal` returns the kHYPE and adds `hypeAmount` to `_cancelledWithdrawalAmount` (line 938) without removing or cancelling the matching L1 op.
> - **Attack / impact path**: 1) User queues `q` and the L1 op is created. 2) Manager calls `cancelWithdrawal`, user gets kHYPE back, `_cancelledWithdrawalAmount += q`. 3) The original L1 withdrawal still executes and delivers `q`. 4) `redelegateWithdrawnHYPE` calls `_distributeStake(q, SpotDeposit)` → `sendCDeposit` + `RebalanceDeposit` for the same `q`. The same HYPE is counted as delegated twice while only one unit exists.
> - **Impact**: Insolvency — `totalStaked` exceeds real backing; later withdrawals cannot be honoured.
> - **Recommendation**: Remove or mark the matching `_pendingWithdrawals` entry inside `cancelWithdrawal`; do not credit `_cancelledWithdrawalAmount` when the buffer satisfied the request.

### 关于"H-01 与 M-03 由同一条报告发现覆盖"的说明
你要求注明这一点，但经原文核对，**该前提不成立**，我据实说明：

- 数据集 **H-01** 根因 = cancelWithdrawal 不把 buffer 补回 → HYPE 锁死；
- 数据集 **M-03** 根因 = cancelWithdrawal 状态恢复不一致（buffer 已扣 / L1 已排，取消后不回滚）。

这两条**确实同源**（都出在 cancelWithdrawal 的状态处理），但在我的报告里**没有一条同时覆盖它们**：
- 我的 **H-02** 覆盖的是"L1 排队未撤销 → 重复委托"，属于 M-03 的一个子情形（L1 已排的分支），**不覆盖 buffer 已扣的分支，更不覆盖"锁死"后果**；
- 我的 **H-05** 覆盖"confirmWithdrawal 从余额付款动 buffer"，与 H-01 的"buffer 未补回"路径相反。

因此上一轮「H-01 命中 = 我的 H-02」「M-03 命中 = 我的 H-02」两句均**撤回**。如果要把我的 H-02 算作对 **M-03 的部分覆盖**（仅 L1 分支），可以接受为"部分命中"，但它**不构成 H-01 的命中**——H-01 的锁仓后果我完全没有提出。

---

## 七、方法与可信度声明

- 本次对照**未修改** `c5d256e` 中的 `full-report.md`，也**未改任何提示词**（12 份 agent bundle 保持原样）。
- 归因核查基于 `reports/phase1-kinetiq/raw/agent-*.txt` 原始输出，共 125 个块（45 FINDING + 80 LEAD），全文检索 + 逐块人工判读。
- 局限：数据集为 Code4rena 裁判结果集，只收录被裁定的条目；我的 17 条未匹配发现不等于误报，统一标"待验证"。
- 上一轮汇报的命中统计（High 1/3、Medium 1/5）**作废**，以本文件为准（High 0/3、Medium 0/5、Low 3+3部分/17）。
