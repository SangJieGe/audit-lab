# Static scan findings (Slither)

- Raw JSON: `slither.json` — 110 detector results, 17 detector types
- Severity column = **Slither Impact as reported**; not re-ranked. See `SKILL.md`.

| detector | SWC | impact | confidence | hits |
|---|---|---|---|---|
| `naming-convention` | — | Informational | High | 43 |
| `calls-loop` | — | Low | Medium | 25 |
| `immutable-states` | — | Optimization | High | 6 |
| `missing-zero-check` | — | Low | Medium | 6 |
| `uninitialized-local` | SWC-131 | Medium | Medium | 6 |
| `reentrancy-events` | SWC-107 | Low | Medium | 5 |
| `costly-loop` | — | Informational | Medium | 4 |
| `reentrancy-benign` | SWC-107 | Low | Medium | 3 |
| `arbitrary-send-eth` | SWC-001 | High | Medium | 2 |
| `low-level-calls` | — | Informational | High | 2 |
| `unused-return` | SWC-011 | Medium | Medium | 2 |
| `arbitrary-send-erc20` | SWC-001 | High | High | 1 |
| `erc20-interface` | — | Medium | High | 1 |
| `events-maths` | — | Low | Medium | 1 |
| `missing-inheritance` | — | Informational | High | 1 |
| `reentrancy-eth` | SWC-107 | High | Medium | 1 |
| `unchecked-transfer` | SWC-011 | High | Medium | 1 |

## naming-convention — — — Informational/High

- `src/LiquidProxy.sol:61` — Parameter LiquidProxy.delegateAmount(uint256[],address[])._consensusAddrs (src/LiquidProxy.sol#61) is not in mixedCase
- `src/LiquidProxy.sol:52` — Parameter LiquidProxy.harvestAndDelegateRewards(address[],address)._consensusAddrDst (src/LiquidProxy.sol#52) is not in mixedCase
- `src/LiquidRon.sol:104` — Parameter LiquidRon.updateOperator(address,bool)._operator (src/LiquidRon.sol#104) is not in mixedCase
- `src/LiquidRon.sol:318` — Parameter LiquidRon.redeem(uint256,address,address)._receiver (src/LiquidRon.sol#318) is not in mixedCase
- `src/LiquidRon.sol:97` — Parameter LiquidRon.updateFeeRecipient(address)._feeRecipient (src/LiquidRon.sol#97) is not in mixedCase
- `src/LiquidRon.sol:333` — Parameter LiquidRon.mint(uint256,address)._assets (src/LiquidRon.sol#333) is not in mixedCase
- `src/LiquidRon.sol:164` — Parameter LiquidRon.delegateAmount(uint256,uint256[],address[])._proxyIndex (src/LiquidRon.sol#164) is not in mixedCase
- `src/LiquidRon.sol:165` — Parameter LiquidRon.delegateAmount(uint256,uint256[],address[])._amounts (src/LiquidRon.sol#165) is not in mixedCase
- `src/Escrow.sol:33` — Parameter Escrow.deposit(uint256,address)._receiver (src/Escrow.sol#33) is not in mixedCase
- `src/LiquidProxy.sol:73` — Parameter LiquidProxy.redelegateAmount(uint256[],address[],address[])._consensusAddrsSrc (src/LiquidProxy.sol#73) is not in mixedCase
- `src/LiquidRon.sol:328` — Parameter LiquidRon.deposit(uint256,address)._assets (src/LiquidRon.sol#328) is not in mixedCase
- `src/LiquidProxy.sol:74` — Parameter LiquidProxy.redelegateAmount(uint256[],address[],address[])._consensusAddrsDst (src/LiquidProxy.sol#74) is not in mixedCase
- `src/LiquidRon.sol:305` — Parameter LiquidRon.withdraw(uint256,address,address)._receiver (src/LiquidRon.sol#305) is not in mixedCase
- `src/LiquidRon.sol:188` — Parameter LiquidRon.redelegateAmount(uint256,uint256[],address[],address[])._amounts (src/LiquidRon.sol#188) is not in mixedCase
- `src/LiquidRon.sol:205` — Parameter LiquidRon.undelegateAmount(uint256,uint256[],address[])._proxyIndex (src/LiquidRon.sol#205) is not in mixedCase
- `src/LiquidRon.sol:166` — Parameter LiquidRon.delegateAmount(uint256,uint256[],address[])._consensusAddrs (src/LiquidRon.sol#166) is not in mixedCase
- `src/LiquidProxy.sol:72` — Parameter LiquidProxy.redelegateAmount(uint256[],address[],address[])._amounts (src/LiquidProxy.sol#72) is not in mixedCase
- `src/LiquidRon.sol:317` — Parameter LiquidRon.redeem(uint256,address,address)._shares (src/LiquidRon.sol#317) is not in mixedCase
- `src/LiquidRon.sol:187` — Parameter LiquidRon.redelegateAmount(uint256,uint256[],address[],address[])._proxyIndex (src/LiquidRon.sol#187) is not in mixedCase
- `src/Escrow.sol:33` — Parameter Escrow.deposit(uint256,address)._amount (src/Escrow.sol#33) is not in mixedCase
- `src/LiquidRon.sol:146` — Parameter LiquidRon.harvestAndDelegateRewards(uint256,address[],address)._proxyIndex (src/LiquidRon.sol#146) is not in mixedCase
- `src/LiquidRon.sol:135` — Parameter LiquidRon.harvest(uint256,address[])._consensusAddrs (src/LiquidRon.sol#135) is not in mixedCase
- `src/LiquidRon.sol:148` — Parameter LiquidRon.harvestAndDelegateRewards(uint256,address[],address)._consensusAddrDst (src/LiquidRon.sol#148) is not in mixedCase
- `src/LiquidRon.sol:104` — Parameter LiquidRon.updateOperator(address,bool)._value (src/LiquidRon.sol#104) is not in mixedCase
- `src/LiquidRon.sol:362` — Parameter LiquidRon.redeem(uint256)._epoch (src/LiquidRon.sol#362) is not in mixedCase
- `src/LiquidRon.sol:348` — Parameter LiquidRon.requestWithdrawal(uint256)._shares (src/LiquidRon.sol#348) is not in mixedCase
- `src/LiquidProxy.sol:61` — Parameter LiquidProxy.delegateAmount(uint256[],address[])._amounts (src/LiquidProxy.sol#61) is not in mixedCase
- `src/LiquidRon.sol:304` — Parameter LiquidRon.withdraw(uint256,address,address)._assets (src/LiquidRon.sol#304) is not in mixedCase
- `src/LiquidProxy.sol:51` — Parameter LiquidProxy.harvestAndDelegateRewards(address[],address)._consensusAddrs (src/LiquidProxy.sol#51) is not in mixedCase
- `src/LiquidRon.sol:306` — Parameter LiquidRon.withdraw(uint256,address,address)._owner (src/LiquidRon.sol#306) is not in mixedCase
- `src/LiquidRon.sol:135` — Parameter LiquidRon.harvest(uint256,address[])._proxyIndex (src/LiquidRon.sol#135) is not in mixedCase
- `src/LiquidRon.sol:147` — Parameter LiquidRon.harvestAndDelegateRewards(uint256,address[],address)._consensusAddrs (src/LiquidRon.sol#147) is not in mixedCase
- `src/LiquidProxy.sol:84` — Parameter LiquidProxy.undelegateAmount(uint256[],address[])._amounts (src/LiquidProxy.sol#84) is not in mixedCase
- `src/LiquidRon.sol:206` — Parameter LiquidRon.undelegateAmount(uint256,uint256[],address[])._amounts (src/LiquidRon.sol#206) is not in mixedCase
- `src/LiquidRon.sol:110` — Parameter LiquidRon.setOperatorFee(uint256)._fee (src/LiquidRon.sol#110) is not in mixedCase
- `src/LiquidRon.sol:207` — Parameter LiquidRon.undelegateAmount(uint256,uint256[],address[])._consensusAddrs (src/LiquidRon.sol#207) is not in mixedCase
- `src/LiquidRon.sol:328` — Parameter LiquidRon.deposit(uint256,address)._receiver (src/LiquidRon.sol#328) is not in mixedCase
- `src/LiquidRon.sol:319` — Parameter LiquidRon.redeem(uint256,address,address)._owner (src/LiquidRon.sol#319) is not in mixedCase
- `src/LiquidRon.sol:190` — Parameter LiquidRon.redelegateAmount(uint256,uint256[],address[],address[])._consensusAddrsDst (src/LiquidRon.sol#190) is not in mixedCase
- `src/LiquidProxy.sol:37` — Parameter LiquidProxy.harvest(address[])._consensusAddrs (src/LiquidProxy.sol#37) is not in mixedCase
- `src/LiquidRon.sol:189` — Parameter LiquidRon.redelegateAmount(uint256,uint256[],address[],address[])._consensusAddrsSrc (src/LiquidRon.sol#189) is not in mixedCase
- `src/LiquidRon.sol:333` — Parameter LiquidRon.mint(uint256,address)._receiver (src/LiquidRon.sol#333) is not in mixedCase
- `src/LiquidProxy.sol:84` — Parameter LiquidProxy.undelegateAmount(uint256[],address[])._consensusAddrs (src/LiquidProxy.sol#84) is not in mixedCase

## calls-loop — — — Low/Medium

- `src/LiquidRon.sol:384` — LiquidRon._getTotalRewardsInProxy(uint256,address[]) (src/LiquidRon.sol#384-394) has external calls inside a loop: rewards = IRoninValidator(roninStaking).getRewards(user,_consensusAddrs) (src/LiquidRon.sol#389)
- `src/LiquidRon.sol:384` — LiquidRon._getTotalRewardsInProxy(uint256,address[]) (src/LiquidRon.sol#384-394) has external calls inside a loop: rewards = IRoninValidator(roninStaking).getRewards(user,_consensusAddrs) (src/LiquidRon.sol#389)
- `src/LiquidRon.sol:384` — LiquidRon._getTotalRewardsInProxy(uint256,address[]) (src/LiquidRon.sol#384-394) has external calls inside a loop: rewards = IRoninValidator(roninStaking).getRewards(user,_consensusAddrs) (src/LiquidRon.sol#389)
- `src/LiquidRon.sol:400` — LiquidRon._getTotalStakedInProxy(uint256,address[]) (src/LiquidRon.sol#400-412) has external calls inside a loop: stakedAmounts = IRoninValidator(roninStaking).getManyStakingAmounts(_consensusAddrs,users) (src/LiquidRon.sol#409)
- `src/LiquidRon.sol:384` — LiquidRon._getTotalRewardsInProxy(uint256,address[]) (src/LiquidRon.sol#384-394) has external calls inside a loop: rewards = IRoninValidator(roninStaking).getRewards(user,_consensusAddrs) (src/LiquidRon.sol#389)
- `src/LiquidRon.sol:400` — LiquidRon._getTotalStakedInProxy(uint256,address[]) (src/LiquidRon.sol#400-412) has external calls inside a loop: stakedAmounts = IRoninValidator(roninStaking).getManyStakingAmounts(_consensusAddrs,users) (src/LiquidRon.sol#409)
- `src/LiquidRon.sol:384` — LiquidRon._getTotalRewardsInProxy(uint256,address[]) (src/LiquidRon.sol#384-394) has external calls inside a loop: rewards = IRoninValidator(roninStaking).getRewards(user,_consensusAddrs) (src/LiquidRon.sol#389)
- `src/LiquidRon.sol:400` — LiquidRon._getTotalStakedInProxy(uint256,address[]) (src/LiquidRon.sol#400-412) has external calls inside a loop: stakedAmounts = IRoninValidator(roninStaking).getManyStakingAmounts(_consensusAddrs,users) (src/LiquidRon.sol#409)
- `src/LiquidRon.sol:400` — LiquidRon._getTotalStakedInProxy(uint256,address[]) (src/LiquidRon.sol#400-412) has external calls inside a loop: stakedAmounts = IRoninValidator(roninStaking).getManyStakingAmounts(_consensusAddrs,users) (src/LiquidRon.sol#409)
- `src/LiquidRon.sol:400` — LiquidRon._getTotalStakedInProxy(uint256,address[]) (src/LiquidRon.sol#400-412) has external calls inside a loop: stakedAmounts = IRoninValidator(roninStaking).getManyStakingAmounts(_consensusAddrs,users) (src/LiquidRon.sol#409)
- `src/LiquidRon.sol:400` — LiquidRon._getTotalStakedInProxy(uint256,address[]) (src/LiquidRon.sol#400-412) has external calls inside a loop: stakedAmounts = IRoninValidator(roninStaking).getManyStakingAmounts(_consensusAddrs,users) (src/LiquidRon.sol#409)
- `src/LiquidProxy.sol:61` — LiquidProxy.delegateAmount(uint256[],address[]) (src/LiquidProxy.sol#61-65) has external calls inside a loop: IRoninValidator(roninStaking).delegate{value: _amounts[i]}(_consensusAddrs[i]) (src/LiquidProxy.sol#63)
- `src/LiquidRon.sol:384` — LiquidRon._getTotalRewardsInProxy(uint256,address[]) (src/LiquidRon.sol#384-394) has external calls inside a loop: rewards = IRoninValidator(roninStaking).getRewards(user,_consensusAddrs) (src/LiquidRon.sol#389)
- `src/LiquidRon.sol:384` — LiquidRon._getTotalRewardsInProxy(uint256,address[]) (src/LiquidRon.sol#384-394) has external calls inside a loop: rewards = IRoninValidator(roninStaking).getRewards(user,_consensusAddrs) (src/LiquidRon.sol#389)
- `src/LiquidRon.sol:214` — LiquidRon.pruneValidatorList() (src/LiquidRon.sol#214-236) has external calls inside a loop: rewards[j] = IRoninValidator(roninStaking).getReward(vali,proxies[j]) (src/LiquidRon.sol#224)
- `src/LiquidRon.sol:384` — LiquidRon._getTotalRewardsInProxy(uint256,address[]) (src/LiquidRon.sol#384-394) has external calls inside a loop: rewards = IRoninValidator(roninStaking).getRewards(user,_consensusAddrs) (src/LiquidRon.sol#389)
- `src/LiquidRon.sol:400` — LiquidRon._getTotalStakedInProxy(uint256,address[]) (src/LiquidRon.sol#400-412) has external calls inside a loop: stakedAmounts = IRoninValidator(roninStaking).getManyStakingAmounts(_consensusAddrs,users) (src/LiquidRon.sol#409)
- `src/LiquidProxy.sol:71` — LiquidProxy.redelegateAmount(uint256[],address[],address[]) (src/LiquidProxy.sol#71-79) has external calls inside a loop: IRoninValidator(roninStaking).redelegate(_consensusAddrsSrc[i],_consensusAddrsDst[i],_amounts[i]) (src/LiquidProxy.sol#77)
- `src/LiquidRon.sol:214` — LiquidRon.pruneValidatorList() (src/LiquidRon.sol#214-236) has external calls inside a loop: stakingTotals = IRoninValidator(roninStaking).getManyStakingAmounts(valis,proxies) (src/LiquidRon.sol#227)
- `src/LiquidRon.sol:384` — LiquidRon._getTotalRewardsInProxy(uint256,address[]) (src/LiquidRon.sol#384-394) has external calls inside a loop: rewards = IRoninValidator(roninStaking).getRewards(user,_consensusAddrs) (src/LiquidRon.sol#389)
- `src/LiquidRon.sol:400` — LiquidRon._getTotalStakedInProxy(uint256,address[]) (src/LiquidRon.sol#400-412) has external calls inside a loop: stakedAmounts = IRoninValidator(roninStaking).getManyStakingAmounts(_consensusAddrs,users) (src/LiquidRon.sol#409)
- `src/LiquidProxy.sol:37` — LiquidProxy.harvest(address[]) (src/LiquidProxy.sol#37-44) has external calls inside a loop: IRoninValidator(roninStaking).claimRewards(_consensusAddrs) (src/LiquidProxy.sol#39)
- `src/LiquidRon.sol:400` — LiquidRon._getTotalStakedInProxy(uint256,address[]) (src/LiquidRon.sol#400-412) has external calls inside a loop: stakedAmounts = IRoninValidator(roninStaking).getManyStakingAmounts(_consensusAddrs,users) (src/LiquidRon.sol#409)
- `src/LiquidRon.sol:400` — LiquidRon._getTotalStakedInProxy(uint256,address[]) (src/LiquidRon.sol#400-412) has external calls inside a loop: stakedAmounts = IRoninValidator(roninStaking).getManyStakingAmounts(_consensusAddrs,users) (src/LiquidRon.sol#409)
- `src/LiquidRon.sol:384` — LiquidRon._getTotalRewardsInProxy(uint256,address[]) (src/LiquidRon.sol#384-394) has external calls inside a loop: rewards = IRoninValidator(roninStaking).getRewards(user,_consensusAddrs) (src/LiquidRon.sol#389)

## immutable-states — — — Optimization/High

- `src/LiquidRon.sol:62` — LiquidRon.roninStaking (src/LiquidRon.sol#62) should be immutable
- `src/LiquidRon.sol:61` — LiquidRon.escrow (src/LiquidRon.sol#61) should be immutable
- `src/RonHelper.sol:21` — RonHelper.wron (src/RonHelper.sol#21) should be immutable
- `src/LiquidProxy.sol:21` — LiquidProxy.roninStaking (src/LiquidProxy.sol#21) should be immutable
- `src/LiquidProxy.sol:20` — LiquidProxy.vault (src/LiquidProxy.sol#20) should be immutable
- `src/Escrow.sol:21` — Escrow._vault (src/Escrow.sol#21) should be immutable

## missing-zero-check — — — Low/Medium

- `src/LiquidRon.sol:75` — LiquidRon.constructor(address,address,uint256,address,string,string)._roninStaking (src/LiquidRon.sol#75) lacks a zero-check on :
- `src/LiquidProxy.sol:23` — LiquidProxy.constructor(address,address,address)._roninStaking (src/LiquidProxy.sol#23) lacks a zero-check on :
- `src/LiquidRon.sol:97` — LiquidRon.updateFeeRecipient(address)._feeRecipient (src/LiquidRon.sol#97) lacks a zero-check on :
- `src/LiquidRon.sol:78` — LiquidRon.constructor(address,address,uint256,address,string,string)._feeRecipient (src/LiquidRon.sol#78) lacks a zero-check on :
- `src/LiquidRon.sol:76` — LiquidRon.constructor(address,address,uint256,address,string,string)._wron (src/LiquidRon.sol#76) lacks a zero-check on :
- `src/LiquidProxy.sol:23` — LiquidProxy.constructor(address,address,address)._vault (src/LiquidProxy.sol#23) lacks a zero-check on :

## uninitialized-local — SWC-131 — Medium/Medium

- `src/LiquidProxy.sol:85` — LiquidProxy.undelegateAmount(uint256[],address[]).totalUndelegated (src/LiquidProxy.sol#85) is a local variable never initialized
- `src/LiquidRon.sol:265` — LiquidRon.getTotalStaked().totalStaked (src/LiquidRon.sol#265) is a local variable never initialized
- `src/LiquidRon.sol:169` — LiquidRon.delegateAmount(uint256,uint256[],address[]).total (src/LiquidRon.sol#169) is a local variable never initialized
- `src/LiquidRon.sol:406` — LiquidRon._getTotalStakedInProxy(uint256,address[]).totalStaked (src/LiquidRon.sol#406) is a local variable never initialized
- `src/LiquidRon.sol:279` — LiquidRon.getTotalRewards().totalRewards (src/LiquidRon.sol#279) is a local variable never initialized
- `src/LiquidRon.sol:390` — LiquidRon._getTotalRewardsInProxy(uint256,address[]).totalRewards (src/LiquidRon.sol#390) is a local variable never initialized

## reentrancy-events — SWC-107 — Low/Medium

- `src/LiquidRon.sol:316` — Reentrancy in LiquidRon.redeem(uint256,address,address) (src/LiquidRon.sol#316-325):
- `src/LiquidRon.sol:303` — Reentrancy in LiquidRon.withdraw(uint256,address,address) (src/LiquidRon.sol#303-312):
- `src/LiquidRon.sol:362` — Reentrancy in LiquidRon.redeem(uint256) (src/LiquidRon.sol#362-375):
- `src/LiquidRon.sol:135` — Reentrancy in LiquidRon.harvest(uint256,address[]) (src/LiquidRon.sol#135-139):
- `src/LiquidRon.sol:145` — Reentrancy in LiquidRon.harvestAndDelegateRewards(uint256,address[],address) (src/LiquidRon.sol#145-157):

## costly-loop — — — Informational/Medium

- `src/ValidatorTracker.sol:36` — ValidatorTracker._tryPushValidator(address) (src/ValidatorTracker.sol#36-42) has costly operations inside a loop:
- `src/ValidatorTracker.sol:45` — ValidatorTracker._removeValidator(address) (src/ValidatorTracker.sol#45-54) has costly operations inside a loop:
- `src/ValidatorTracker.sol:36` — ValidatorTracker._tryPushValidator(address) (src/ValidatorTracker.sol#36-42) has costly operations inside a loop:
- `src/ValidatorTracker.sol:45` — ValidatorTracker._removeValidator(address) (src/ValidatorTracker.sol#45-54) has costly operations inside a loop:

## reentrancy-benign — SWC-107 — Low/Medium

- `src/LiquidRon.sol:135` — Reentrancy in LiquidRon.harvest(uint256,address[]) (src/LiquidRon.sol#135-139):
- `src/LiquidRon.sol:186` — Reentrancy in LiquidRon.redelegateAmount(uint256,uint256[],address[],address[]) (src/LiquidRon.sol#186-198):
- `src/LiquidRon.sol:145` — Reentrancy in LiquidRon.harvestAndDelegateRewards(uint256,address[],address) (src/LiquidRon.sol#145-157):

## arbitrary-send-eth — SWC-001 — High/Medium

- `src/LiquidRon.sol:429` — LiquidRon._checkUserCanReceiveRon(address) (src/LiquidRon.sol#429-432) sends eth to arbitrary user
- `src/RonHelper.sol:30` — RonHelper._depositRONTo(address,uint256) (src/RonHelper.sol#30-33) sends eth to arbitrary user

## low-level-calls — — — Informational/High

- `src/LiquidRon.sol:429` — Low level call in LiquidRon._checkUserCanReceiveRon(address) (src/LiquidRon.sol#429-432):
- `src/RonHelper.sol:38` — Low level call in RonHelper._withdrawRONTo(address,uint256) (src/RonHelper.sol#38-42):

## unused-return — SWC-011 — Medium/Medium

- `src/LiquidRon.sol:74` — LiquidRon.constructor(address,address,uint256,address,string,string) (src/LiquidRon.sol#74-87) ignores return value by IERC20(_wron).approve(address(this),type()(uint256).max) (src/LiquidRon.sol#86)
- `src/Escrow.sol:23` — Escrow.constructor(address) (src/Escrow.sol#23-26) ignores return value by IERC20(_token).approve(msg.sender,type()(uint256).max) (src/Escrow.sol#25)

## arbitrary-send-erc20 — SWC-001 — High/High

- `src/LiquidRon.sol:362` — LiquidRon.redeem(uint256) (src/LiquidRon.sol#362-375) uses arbitrary from in transferFrom: IERC20(asset()).transferFrom(escrow,address(this),assets) (src/LiquidRon.sol#372)

## erc20-interface — — — Medium/High

- `src/RonHelper.sol:10` — IWRON (src/RonHelper.sol#10-14) has incorrect ERC20 function interface:IWRON.transfer(address,uint256) (src/RonHelper.sol#13)

## events-maths — — — Low/Medium

- `src/LiquidRon.sol:110` — LiquidRon.setOperatorFee(uint256) (src/LiquidRon.sol#110-113) should emit an event for: 

## missing-inheritance — — — Informational/High

- `src/Escrow.sol:18` — Escrow (src/Escrow.sol#18-37) should inherit from IVault (src/Escrow.sol#12-14)

## reentrancy-eth — SWC-107 — High/Medium

- `src/LiquidRon.sol:348` — Reentrancy in LiquidRon.requestWithdrawal(uint256) (src/LiquidRon.sol#348-357):

## unchecked-transfer — SWC-011 — High/Medium

- `src/LiquidRon.sol:362` — LiquidRon.redeem(uint256) (src/LiquidRon.sol#362-375) ignores return value by IERC20(asset()).transferFrom(escrow,address(this),assets) (src/LiquidRon.sol#372)

