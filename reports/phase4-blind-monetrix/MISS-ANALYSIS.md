# monetrix 官方判定 vs 12-agent 盲测 — 漏报归因

官方来源：code4rena.com/reports/2026-04-monetrix（判定 2026-05-26）
官方结果集：**0 High / 1 Medium（M-01）/ QA Report**（95 QA 条目，其中 7 条被列为 Low：L‑01~L‑07，其余 39 Informational）
盲测来源：本目录 batch1-4.md（31 FINDING + 73 LEAD = 104 条 raw），dedup-map.md（B1–B13 + LEAD-DROP 22 条）。

四类归因口径：
- 从未提出（neither FINDING nor LEAD 触及该机制）
- 提出后被合并丢失（作为 LEAD/FINDING 出现，汇编时 MERGE/并入其他候选后消失）
- 提出后被判定关卡否决（进入 dedup，被 REJECT / LEAD-DROP 明确关掉）
- 能力缺口（12 个角色分工里根本无对应检查视角）

---

## M-01 — PM borrow liabilities omitted from backing → phantom surplus settlement
官方核心：`PrecompileReader.suppliedBalance()` 只解出 0x811 的 supply 字段，丢弃 borrow basis/value；`MonetrixAccountant._readL1Backing()` 把 supplied 当正 backing 计入却从不减 borrow 负债 → `totalBackingSigned()` 高估 → `surplus()`/`distributableSurplus()` 偏高 → Gate 3 放行幽灵盈余结算。

**归因：从未提出（能力缺口）**
证据：对 batch1-4 + dedup-map + report.md 全量 grep `borrow|liabilit|负债|outstanding.*debt|净额|underwater` → **0 命中**。
最接近的两条均未到达"负债/净额/盈余"这一层：
- batch2 boundary `FINDING | PrecompileReader | suppliedBalance | wrong-field-decode (0x811 word-3 vs real layout, unverifiable from source)` — 只说"可能解错字/字段"，且自评"无法从源码证实"，没有提出"同一个 0x811 里有 borrow 负债、backing 应扣减"。
- batch4 periphery `LEAD | PrecompileReader | suppliedBalance | fixed-field-index` — 同样停在"字段索引可能写死"。
两条都只怀疑"读错一个 uint64"，从未把 borrow 侧纳入 backing 的守恒核算。归为能力缺口：12 角色里没有"外部状态机的资产/负债净额守恒"这一视角（invariant 只看链上不变量、economic-security 只看经济攻击面，均未把"读进来的是毛额而应计净额"作为检查项）。

---

## L-01 — CoreWriter 路径不检查 Vault 的 HyperCore 账户是否已存在
官方：executeHedge/depositToHLP/withdrawFromHLP/supplyToBlp/withdrawFromBlp/bridgePrincipalFromL1/bridgeYieldFromL1（7 处）不检查 Vault 的 HyperCore 账户是否已初始化；首次动作可能被拒或同块 init 未生效。

**归因：从未提出**
证据：grep `account.*exist|readiness|first.*bridg|CoreWriter.*exist|hypercore.*init|one-block|initializ.*block` → 无对应条目。现有 LEAD 里 batch4 `totalBackingSigned | same-block-oracle-read` 讲的是"同块预言机读值"不是"账户存在性"。

---

## L-02 — 限价单 TIF 未校验
官方：`ActionEncoder` `uint8 tif` 原样透传，未检查 1<=tif<=3。

**归因：提出后被判定关卡否决（LEAD-DROP）**
证据：batch4 periphery `LEAD | ActionEncoder | _sendLimitOrder | unchecked-tif` → dedup-map LEAD-DROP 名单第 8 项 `tif-unchecked`（判为 verified benign/unproven）。原始 agent 提出了，汇编阶段被丢。

---

## L-03 — deposit 允许在 Vault 未 fully wired 时进行
官方：`deposit` 不用 requireWired，可在 accountant/redeemEscrow/yieldEscrow 配好前铸造 USDM。

**归因：从未提出**
证据：grep `requireWired|before.*wired|deposit.*wired|wiring` → 无。最接近的 batch2 `annual-cap-uninitialized-config` 讲的是"删资产后 config 变了导致 surplus 跳变"，与"wiring 未完成即开放 deposit"不同。

---

## L-04 — TokenMath 指数极端时 revert
官方：`10 ** uint256(weiDecimals - perpSzDecimals)` 只查 `>=` 不封顶指数，极端 metadata 可使 backing 读 revert。

**归因：提出后被判低阶/否（部分命中，同族不同触发点）**
证据：batch1 math-precision `FINDING | TokenMath | spotNotionalUsdcFromPerpPx | reverting-require-dos`（weiDecimals<perpSzDecimals → revert 整条 backing 读），与 L-04 同一个 `10**` 指数、同样是 DoS 症状，只是触发条件是"下界倒挂"而非"上界不封顶"。另有 batch2 `usdcEvmToL1Wei | overflow-revert`（LEAD）与 batch4 `evmToL1Wei | exponent-from-int8`（LEAD）覆盖"指数/溢出会 revert"。
判定：**机制已提出且是 FINDING**（reverting-require-dos），但汇编把它收在主报告之外（B 系列未收录此条为独立 finding，仅 dedup-map 记 math 家族），且触发方向与 L-04 不同 → 记为"提出过、同族、但未作为独立条目保留"。不算完全漏，算**部分覆盖**。

---

## L-05 — emergencyRawAction 缺 action metadata 校验/可观测性
官方：Governor 可发任意 bytes，事件只含 hash 不含 version/actionId；建议 `data.length>=4` 并 emit 解码后的 version/actionId。

**归因：从未提出（该视角缺失）**
证据：emergencyRawAction 被 3 个 agent 提出，但全是"暂停绕过/任意 bytes（admin-only）"角度：batch1 access-control `FINDING ... pause-bypass-privileged`、batch2 boundary `LEAD ... governor-arbitrary-bytes (admin-only)`、batch4 trust 隐含。**没有任何条目**提到 `data.length>=4` 或事件缺 version/actionId 的可观测性问题。L-05 是"可观测性/事件完整性"类，现有角色无此检查项。

---

## L-06 — setMultisigVaultEnabled 不发事件
官方：改状态但无 event。

**归因：提出后被判定关卡否决（LEAD-DROP）**
证据：batch3 asymmetry `LEAD | MonetrixVault | setMultisigVaultEnabled | missing-emit` → dedup-map LEAD-DROP `setMultisigVaultEnabled-missing-emit`。提出了，汇编丢。

---

## L-07 — sUSDM.setConfig 不发事件
官方：config 影响 cooldown/maxYieldInjection 却无 event。

**归因：从未提出**
证据：grep `setConfig` 全量 → 0 命中该函数的事件缺失。batch2 的 config 相关条目是 `annual-cap-uninitialized-config`（删资产），非 setConfig 事件缺失。

---

## 汇总统计（8 条官方）
- 从未提出：M-01、L-01、L-03、L-05、L-07（5 条，其中 M-01/L-05 属视角缺失）
- 提出后 LEAD-DROP：L-02、L-06（2 条）
- 提出但同族未独立保留（部分覆盖）：L-04（1 条）

即：raw 层"碰过" 3/8；"完整命中" 0/8；Medium M-01 完全没有进入任何 agent 的视野（连 LEAD 都没有）。
主报告 4 条独立发现（B1/B2/B4/B12 等）与官方 8 条**无一条正面重合**——盲测的产出全部落在官方 QA 之外的其它方向。
