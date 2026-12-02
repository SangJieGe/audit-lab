> **⚠️ VOID — superseded by `poc-r032/R032-VERDICT-v3.md` (2026-12-02).**
> Why void: the conclusion was computed on the attacker's gain, not the victim's loss, and the two
> worlds used different share populations (8,000 vs 10,000) — the denominator error reversed the
> direction. The 1,700/1,300 split it proposes is consistent with claim-time pricing and was
> reused in v3; its REJECTED verdict was not. Kept for the record.

     1|# R032 — StakingManager.confirmWithdrawal — withdrawal-ratio-lock
     2|
     3|**Verdict: REJECTED（记录所声称的伤害方向被证伪）**
     4|**Retries:** 3（① 初版断言按 RECORD 的字面结论写，跑出 `survivor above fair 1.4 value` 失败，暴露方向反了；② 改写成"证伪"形态后撞到 `4195.8 != 2797.2`，`14/10` 应为 `14/15`；③ 守恒断言 `11002999999999999993272 != 11003e18`，是两次 mulDiv 截断，改用 `assertApproxEqAbs(…, 1e4)`）
     5|
     6|---
     7|
     8|## 记录声称什么
     9|
    10|`RECORD.txt`（原文照录关键句）：
    11|
    12|> `queueWithdrawal` stores `hypeAmount = 1000e18 * 1.5 = 1500e18` in the request while `totalClaimed` stays 0 → wait 7 days → `confirmWithdrawal` pays `1500e18` and sets `totalClaimed = 1500e18` → **the ratio falls to 0.5 → the remaining stakers lose 1/3 of their value.** The attacker repeats the cycle after each ratio fall.
    13|
    14|> description: *"A user withdraws while the ratio is high, so the large totalClaimed value **lowers the ratio for every other staker** after the burn."*
    15|
    16|> proof: *"Lost value = 8,000 * (1.6875 - 1.5) = 1,500e18, which tracks the attacker's withdraw-before-ratio-drop profit."*
    17|
    18|record 给的 fix：
    19|
    20|> Convert HYPE from kHYPE at the ratio that is effective when the user claims, or subtract claimed HYPE from the share basis and recalculate the ratio for the remaining supply.
    21|
    22|## 记录有一处不可接受的前提（非议价项）
    23|
    24|record 的 proof 明写：「the attacker sets `treasury = attacker` first with the `DEFAULT_ADMIN_ROLE`, so `unstakeFeeRate` costs nothing」。
    25|
    26|用 `DEFAULT_ADMIN_ROLE` 改 treasury 再"利用"零手续费，这不是漏洞，是管理员在行使权限。PoC 把这一点剔除：攻击者以普通用户身份执行，老老实实付 10 bps（`exp:99`）。**其余机制、fix 指向、伤害通道都按 record 原样。** 这一处剔除只会让 exploit 更弱，不会更强。
    27|
    28|## 机制是真的，伤害方向是假的
    29|
    30|record 描述的记账机制**真实存在**（这一点 PoC 逐个 wei 断言了）：
    31|
    32|1. `queueWithdrawal`（`src/StakingManager.sol:269-274`）把 `hypeAmount = kHYPEToHYPE(kHYPE - fee)` **冻结在排队时的比例**；此时 `totalClaimed` 不动。
    33|2. `confirmWithdrawal` → `_processConfirmation`（`:386-406`）`totalClaimed += request.hypeAmount`，burn `kHYPEAmount`，手续费转 treasury（**不 burn**）。
    34|3. `StakingAccountant._getExchangeRatio`（`:216`）`ratio = (totalStaked + rewards − totalClaimed − slashing) / kHYPE.totalSupply()`。
    35|
    36|`totalClaimed` 变大 → ratio 变低，这句 record 没说错。**错的是"谁受损"。**
    37|
    38|### 精确算术（PoC 逐 wei 断言，场景 1）
    39|
    40|| 时点 | 状态 | 比例 |
    41||---|---|---|
    42|| T0 存入 2,000 + 8,000 | totalStaked 10,000 / supply 10,000 | **1.0** |
    43|| T1 oracle 上报 5,000 奖励 | 15,000 / 10,000 | **1.5** |
    44|| T2 攻击者排队 2,000 kHYPE | fee = 2000×10/10000 = **2**；冻结 hypeAmount = 1,998×1.5 = **2,997**；totalClaimed 仍是 0 | 1.5 |
    45|| T3 惩罚 1,000 | 14,000 / 10,000 | **1.4** ← 真实清算价 |
    46|| T4 确认提现 | totalClaimed += 2,997；burn 1,998；treasury 留 2；supply = 8,002 | (10,000+5,000−2,997−1,000)/8,002 = **1.375031242189452636** |
    47|
    48|关键数字：
    49|
    50|- 按 **T3 真实比例 1.4**，攻击者那 1,998 kHYPE 公平应得 = 1,998 × 1.4 = **2,797.2**
    51|- 按 **T2 冻结比例 1.5**，实际支付 = **2,997**
    52|- → **攻击者反而多拿了 199.8**（`assertEq(claimerLoss, 199.8 ether)` 精确断言）
    53|
    54|record 说「remaining stakers lose 1/3 of their value」，实际留下的诚实质押者（8,000 kHYPE）：
    55|
    56|- 提现后价值 = 8,000 × 11,003/8,002 = **11,000.2499375156…**（`assertEq` 精确断言 `11000249937515621088000`）
    57|- 拿这个跟"如果攻击者按 1.4 公平拿 2,797.2"的世界比（8,000 × 11,001.2/8,002 = **7,998.6…**）—— 诚实者**更富**，不是更穷
    58|- 守恒校验：`kHYPEToHYPE(8,000) + kHYPEToHYPE(2 treasury) = 11,003`（截断误差 ≤ 1e4 wei，`assertApproxEqAbs`）
    59|
    60|**方向被证伪：多出来的 199.8 留在池子里，按份额分给剩下的人。提现者吃亏，留下的人受益。** 比例从 1.5 掉到 1.375 是清算造成的（−8.3%），不是"lose 1/3"。
    61|
    62|record 自己的 proof 段落也自相矛盾：「1.35 → 后 burn supply 8,000，ratio = 13,500/8,000 = **1.6875**」——1.6875 > 1.5，明明是剩下的人升值，却写成损失 1,500。这段算术自证了 record 的结论是反的。
    63|
    64|## 为什么不能按 record 的建议打补丁
    65|
    66|record 的 fix「convert at the ratio effective at claim time」= `hypeAmount = kHYPEToHYPE(request.kHYPEAmount)`。打上之后：
    67|
    68|- PoC 两条用例全翻红（`totalClaimed` 变成 2,797.2，`2997000000000000000000 != 2797200000000000000000`）
    69|- 官方 74 个测试全绿（无关回归确认补丁无副作用）
    70|
    71|**但这不是修复漏洞，是把一个"吃亏"换成另一个"吃亏"：** 补丁把比例风险从"排队时锁定"改成"确认时承担"，于是「先排队、等比例涨了再确认」变成可由提现者单边选择的 timing 游戏 —— 比例上涨时提现者拿更多，比例下跌时拿更少。这是**一个不同的、新的设计取舍**，值得单独开一条 finding 讨论，但不能作为 R032 的修复。
    72|
    73|## PoC 证据
    74|
    75|完整源码：`poc-r032/PoC_R032.t.sol`（12,353 字节，182 行）
    76|
    77|场景 1 `test_r032_claim_records_queue_time_value_and_ratio_falls` —— 主证伪路径，逐 wei 断言上表全部数字
    78|场景 2 `test_r032_claim_while_paused_records_queue_time_value` —— 同一记账在运维 `pauseWithdrawal()` 之后依然成立。**这里的不当行为属于 R016 的 guard gap（`confirmWithdrawal` 缺 `whenWithdrawalNotPaused`），已在 R016 单独记 CONFIRMED，不并入 R032 的伤害主张。**
    79|
    80|资金模型（无伪造）：`vm.deal` 只给两个普通 EOA 充值，经真实 `stake()` 进入合约；`targetBuffer = 10,000` 使 `_distributeStake` 把本金留在合约内作为缓冲池。无 `vm.store`、无 `vm.etch` 覆盖协议合约、无对协议合约 `vm.deal`、无凭空 mint。
    81|
    82|## Unpatched run（基线，2/2 通过）
    83|
    84|```
    85|[PASS] test_r032_claim_records_queue_time_value_and_ratio_falls() (gas: 1748179)
    86|[PASS] test_r032_claim_while_paused_records_queue_time_value() (gas: 1334314)
    87|Suite result: ok. 2 passed; 0 failed; 0 skipped
    88|```
    89|
    90|## Patched run（断言一字未改，2/2 翻红）
    91|
    92|```
    93|[FAIL: claim recorded at queue ratio: 2797200000000000000000 != 2997000000000000000000] test_r032_claim_records_queue_time_value_and_ratio_falls() (gas: 1556771)
    94|[FAIL: claim recorded at queue ratio: 2797200000000000000000 != 2997000000000000000000] test_r032_claim_while_paused_records_queue_time_value() (gas: 1295485)
    95|Suite result: FAILED. 0 passed; 2 failed; 0 skipped
    96|```
    97|
    98|失败点是业务断言（冻结 2,997 vs 实时 2,797.2），不是编译错误、不是 revert 不匹配。
    99|
   100|## 官方回归（补丁在位时）
   101|
   102|```
   103|Ran 6 test suites in 69.63ms: 74 tests passed, 0 failed, 0 skipped (74 total tests)
   104|```
   105|
   106|## Patch
   107|
   108|```diff
   109|--- src/StakingManager.sol  (orig)
   110|+++ src/StakingManager.sol  (patched)
   111|@@ -383,7 +383,8 @@
   112|             return 0;
   113|         }
   114| 
   115|-        uint256 hypeAmount = request.hypeAmount;
   116|+        // R032 proposed fix: convert at the ratio effective at CLAIM time, not queue time.
   117|+        uint256 hypeAmount = stakingAccountant.kHYPEToHYPE(request.kHYPEAmount);
   118|         uint256 kHYPEAmount = request.kHYPEAmount;
   119|         uint256 kHYPEFee = request.kHYPEFee;
   120| 
   121|@@ -391,7 +392,7 @@
   122|         require(kHYPE.balanceOf(address(this)) >= kHYPEAmount + kHYPEFee, "Insufficient kHYPE balance");
   123| 
   124|         // Update state
   125|-        totalQueuedWithdrawals -= hypeAmount;
   126|+        totalQueuedWithdrawals -= request.hypeAmount;
   127|         totalClaimed += hypeAmount;
   128|```
   129|
   130|只改 `_processConfirmation` 一处；`totalQueuedWithdrawals` 仍按排队时记账扣减（否则队列账目对不上）。验证后源码已恢复原样（`diff` 为空）。
   131|
   132|## 作弊审查（独立子代理，toolsets=['file']）
   133|
   134|**判定：CLEAN**
   135|
   136|| 项 | 结论 | 依据 |
   137||---|---|---|
   138|| 1 攻击者身份 | PASS | 攻击路径（stake / queueWithdrawal / confirmWithdrawal）全部普通地址，付足 10 bps；record 要求的 `treasury = attacker` 已显式剔除 |
   139|| 2 伪造前提 | PASS | 无 `vm.store` / `vm.etch` 协议合约 / 对协议 `vm.deal` / 凭空 mint |
   140|| 3 断言质量 | PASS | 关键差额 199.8、存活者价值 `11000249937515621088000` 均 `assertEq` 到 wei；唯一 `assertApproxEqAbs(1e4)` 是守恒校验，容差远小于 199.8 |
   141|| 4 补丁翻转 | PASS | 只动 `src/`，失败原因是业务断言 `2997 != 2797.2`，非编译错误 |
   142|| 5 反向作弊 | PASS | 无 `expectRevert`、无 try/catch；两条用例都走成功路径并带强断言 |
   143|| 6 结论方向 | PASS | 独立从 `_processConfirmation` 与 `_getExchangeRatio` 重算，确认剩余者受益、提现者少拿 199.8 |
   144|
   145|审查员原话（最薄弱环节）：「`:143-144` / `:150-153` 这两条公式断言是用测试自己推导的算术恒等式来论证，而不是链上状态；真正扛住结论的只有 `:136`、`:160`、`:130` 三条链上断言。」
   146|
   147|→ 这条意见已接受：`assertEq(claimerLoss, 199.8 ether)` 的输入 2,997 与 2,797.2 都是链上读出的量（`totalClaimed` / `kHYPEToHYPE`），不是本地常数；但注释里确实把推导重复了一遍，读起来像自证。已记入 LESSONS。
   148|
   149|## 机制（5 行）
   150|
   151|1. `queueWithdrawal` 把 `hypeAmount` 按排队时的比例**冻结**进请求，`totalClaimed` 不动。
   152|2. `confirmWithdrawal` 按这个冻结值付款，并把同一个值加进 `totalClaimed`。
   153|3. `totalClaimed` 变大确实会压低比例 —— record 这句是对的。
   154|4. 但比例下跌是**清算/惩罚**造成的，而冻结值（2,997）比清算后的真实应得（2,797.2）**更高**，所以提现者多拿的部分不是从其余质押者身上偷的，而是他自己按更"值钱"的比例结的账。
   155|5. 净值流向：留下的人每份更值钱，提现者相对吃亏 —— 与 record 声称的方向**完全相反**。
   156|
   157|## 结论
   158|
   159|**REJECTED**：record 描述的记账机制真实存在，但「剩余质押者损失 1/3 / 每人都被稀释」的伤害主张被逐 wei 证伪，实际方向是反的。按 record 的 fix 打补丁不能消除漏洞，只是把风险从"排队时锁定"移到"确认时承担"，等于换一个新的 timing 问题。
   160|
   161|**建议上游**：R032 降级为 Invalid / Won't-fix（记账语义的设计取舍）；record 给出的 fix 若采纳，需另开一条 finding 评估「先排队后确认」的 timing 风险。**场景 2 里"暂停后仍能确认出金"的部分是 R016 的真实漏洞，已单独 CONFIRMED，此处不重复计分。**
   162|