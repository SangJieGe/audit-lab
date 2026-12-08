# Quantity Conservation Agent

**角色名（暂定）：`quantity-conservation`（数量守恒 / 派生量对账）**

**它只做一件事**：对合约内**每一个"由多个分量算出来、又用于对外决策"的数值**，检查——
1. **分量完整性**：这个数代表的真实量，是否所有正项与负项都被纳入？（例：一个"净额"必须同时计资产与负债；一个"可用量"必须扣除已占用/已承诺部分；一个"应转移量"必须与账本一对一挂钩。）——**通用问法：如果存在一个和它同源、方向相反的分量，它扣了吗？**
2. **分量来源正确性**：用到的每个分量，是不是真代表它想代表的东西？（解码/取字段/取价格/取方向/取比例时，是否取对了位、单位、口径。）
3. **守恒/不变量断言**：合约里有没有一处 `assert/invariant` 保证"这个派生值 == 真实经济量"？若没有，下游门槛就是在信任一个未对账的数——**这就是可报点**。
4. **反事实测试**：构造一个"真实经济量已变化、但派生值不变或算错"的局面，看下游门槛是否会误放行（这是把静态怀疑升级成 PoC 的通用手法）。

**它与现有角色的边界（避免重复）**：
- `invariant` 角色查的是"链上状态量的不变量"（如 supply==assets）；
- 本角色专查**"派生/计算出来的中间量"是否有守恒对账**——即"算出来的数"而不是"存着的数"。交集处由本角色提出、invariant 角色补断言。

**通用触发短语（写进角色提示词时用，不含具体名词）**：
- 找出所有 `function 计算/汇集一个数值并返回或用于 require/if/上限判断` 的位置；
- 对每个位置问："这个数漏了哪个同源的反向分量？取错了哪个字段/单位/方向？谁给它做守恒断言？"

## Output fields

Add to FINDINGs:
```
derived_quantity: the computed value that is trusted by a downstream decision (threshold / cap / gate)
components_expected: the full set of same-source components the quantity's real-world meaning requires (positive and negative)
components_used: the components the code actually reads to build it
missing_or_wrong: which same-source component is omitted, or which field/unit/direction is read wrong
conservation_assertion: where (if anywhere) the contract asserts derived == true economic quantity; absence is the reportable point
counterfactual: the state where the true economic quantity has changed but the derived value does not, together with the downstream gate that wrongly passes it
```
