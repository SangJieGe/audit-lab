# 三轮重判去向变更核查

**结论先说：无法完整验证。**

## 为什么无法完整验证

第 2 步的三轮重判过程中，每一轮子代理都是**覆盖写入**同一个文件
（`work/batches/out-<Contract>.csv`），没有保存中间版本。
现有留下的唯一副本是 `/tmp/dedup-map.csv`，经 diff 与最终交付的
`reports/phase1-kinetiq/dedup-map.csv` **完全一致**（`diff` 无输出，126 行）——
它是最终版的副本，不是第一轮的。

因此**第一轮、第二轮的完整去向表已经丢失**，无法逐条 diff 出「哪些编号在轮次间变了」。

## 能证明的部分：从最终 reason 字段反推

子代理在重判时把改判理由写进了 `reason` 字段，这些是**最终版自带的证据**，
可以证明下列编号**发生过改判**（但无法证明它们在第一轮的具体去向）：

| 编号 | 最终去向 | reason 中记录的原去向 | 违规原因 |
|---|---|---|---|
| R007 | reject | merge → R014 | 跨函数（`_distributeStake` ≠ `_withdrawFromValidator`） |
| R008 | **report** | merge → R014 | 跨函数；本函数原无 report，故升为 report 代表 |
| R089 | reject | merge → R014 → R100 | 两次跨函数合并均违规 |
| R100 | **report** | merge（被指向） | 由被合并对象升为本函数 report 代表 |
| R102 | reject | merge → R100 | 跨函数（`_distributeStake` ≠ `_convertTo8Decimals`） |

此外，第 1 轮还有 R082、R109 被判为 `merge → R090`，而 R090 本身是 reject ——
这是**merge 指向非 report 目标**的第二类违规，两者都被打回。

## 变更方向汇总（仅限可证实的 7 条）

- **merge → report**：R008、R100（2 条）。原因：所在函数原本没有 report 条目，
  且这两条是函数内唯一有完整无特权攻击链的。
- **merge → reject**：R007、R089、R102（3 条）。原因：跨函数合并违反「函数隔离」硬约束，
  且本函数内无 report 可依，独立裁定后不成立。
- **merge → reject**：R082、R109（2 条）。原因：merge 的目标 R090 是 reject，
  merge 只能指向 report。

**没有发现任何一种「report/merge → lead」的降级**，也没有发现「reject → report」的反向升级
以外的变化 —— 上表之外的 118 条编号，只能确认最终去向，无法确认轮次间是否变过。

## 校验器原文（第 1 轮失败时）

```
R007 (StakingManager|_distributeStake) -> R014 (StakingManager|_withdrawFromValidator) 合约/函数不同
R008 (StakingManager|_distributeStake) -> R014 ... 
R082 -> R090 (目标是 reject)，但 merge 只能指向 report
R089 (StakingManager|_distributeStake) -> R100 (StakingManager|_convertTo8Decimals) 合约/函数不同
R102 (StakingManager|_distributeStake) -> R100 (StakingManager|_convertTo8Decimals) 合约/函数不同
R109 -> R090 (目标是 reject)，同上
```

（完整原文见当轮终端输出；此处为可复述的部分。）
