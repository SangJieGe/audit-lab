# LiquidRon — Security Audit Report

**Target:** code4rena liquid-ron (2025-03)  
**Repository:** https://github.com/code-423n4/2025-01-liquid-ron  
**Commit:** `e4b0b7c256bb2fe73b4a9c945415c3dcc935b61d`  
**In scope (scope.txt):** `src/LiquidRon.sol`, `src/LiquidProxy.sol`, `src/ValidatorTracker.sol`, `src/RonHelper.sol`, `src/Escrow.sol`, `src/Pausable.sol`, `script/LiquidRon_saigon.s.sol`

## Scope hashes (sha256)

```
9b30326326989ee8a92a8ca7cc96b1fd92fe68350671e2ad8f6654a60c0ec701  src/Escrow.sol
6f071b0eae6a583f7ff085921af2448dcf6bda9b07faa0d7c0cf5b9a35998c86  src/LiquidProxy.sol
b0c54d4c8b593bc1c197f7644b9acef822570dd7e951a3bd0621a28e41c2882a  src/LiquidRon.sol
31b95a337c543007ca59a01f2248f2bf1df8c7a3b01a5bd2b89cf608d4f05cd0  src/Pausable.sol
18435ceb01e74a272fdce8702daf162b3ab087ad5c38c0739ead85bc8cdc1c58  src/RonHelper.sol
15ddbdb5dfdc142f432de225e7a9c8d1826e862c09ffed69d202157df211a921  src/ValidatorTracker.sol
```

## Build & test (offline)

Compiled with solc 0.8.26 in an airgapped container (`--network none`). `forge build` succeeded, `forge test` 41/41 passed.

## Summary

Raw records: **130** → REPORT **7**, LEAD **62**, DUPLICATE-MERGED **55**, REJECT **6**.

Of the 8 items that reached the verifier (confidence ≥75): **4 CONFIRMED** (A2-01, A5-03, A6-01,
A8-04 — the last as a true dual-tree with named victim FEE), **1 REVIEW-INCOMPLETE** (A3-04, reviewer
18 calls > 15 cap → moved out of REPORT to LEAD), **1 REFUTED** (A10-06), **2 NOT VERIFIED** (A10-05,
A4-06). The other REPORT entries (A1-01, A4-01, A4-05) were never PoC-verified — they are source-level
findings carried by confidence alone. Details in VERIFICATION.md; PoCs, patches and raw forge output in
`verify/`.

**Severity rule (applied below):** Critical is reserved for *direct loss of funds with no privilege
required*. Anything that is only a denial of service, or that needs a privileged role, is capped at
Medium/High. **Design-intent quotes are annotations only** and never downgrade a verdict; to even
weaken one the quote must describe the *same mechanism* (same function, same consequence).

## [A2-01] onlyOperator uses || so it reverts operator and owner calls, bricking harvest/finalise/delegate

**Severity:** High  |  **Confidence:** 96

**Verified:** CONFIRMED — High (PoC). Severity re-derived from the Critical rule: this is a
denial-of-service of the `operator` role (the `owner` path still works and no funds are lost), so it
is capped at High, not Critical. Reviewer CLEAN (9 calls). **Design intent:** no basis — NatSpec at
`src/LiquidRon.sol:89` says onlyOperator is to "restrict access of a function to an operator or
owner"; the code does the opposite. Annotation only, does not change the verdict.

**Description:** The operator check uses `||`, so every registered operator reverts on each `onlyOperator` call.

**Proof:** with `operator[alice] = true` and `alice != owner()`, the expression is `true || false` → true → the modifier reverts, so `alice` cannot call `harvest`, `delegateAmount`, `finaliseRonRewardsForEpoch` or any other `onlyOperator` function. When `alice == owner()`, the expression is `false || ...`; it proceeds only when `operator[owner]` is also true, so the owner is blocked by default. The intended logic is `if (msg.sender != owner() && !operator[msg.sender]) revert`.

**Fix:** Replace `||` with `&&` and negate the operator term in `onlyOperator`.

**Path:** any caller -> onlyOperator evaluates `msg.sender != owner() || operator[msg.sender]` -> reverts when sender is owner or a registered operator -> every onlyOperator function is bricked

## [A5-03] finaliseRonRewardsForEpoch prices locked shares on illiquid staked/reward assets and reverts

**Severity:** High  |  **Confidence:** 88

**Verified:** CONFIRMED (PoC flips, reviewer CLEAN 6 calls). **Design intent: annotation only, verdict unchanged** — `README-sponsor.md:22`: "If not enough liquidity is present at any given time, users can request withdrawal by locking their tokens and an operator will process those amounts once/twice a week." That describes the *normal* path where the operator's payout succeeds; A5-03's PoC shows that exact path **reverting** when the vault is fully staked. Different consequence (quote assumes success, PoC proves it throws) → per the design-intent rule the quote does not downgrade. Severity stays **High**.


**Description:** The finaliser prices the locked shares with staked and reward assets that are not liquid, so the payout transfer reverts and the epoch never advances.

**Proof:** totalAssets() = balance + staked + (rewards − fees). If staked = 1,000,000, balance = 0, rewards = 100,000, totalSupply = 1,000,000 shares, and 500,000 are locked, previewRedeem(500,000) ≈ 550,000 WRON. _withdraw then calls `SafeERC20.safeTransfer(IERC20(asset()), escrow, 550,000)`, and this reverts because the vault holds 0 WRON and staked funds are not in the token balance. The transaction reverts → epoch stuck finalised=false, so withdrawalEpoch never increments and requestWithdrawal and all claims block.

**Fix:** Price locked shares from the liquid vault balance only, or unstake and claim before finalisation so that assets stay ≤ balance.

**Path:** operator -> finaliseRonRewardsForEpoch -> assets=previewRedeem(lockedShares) counts staked+unharvested rewards -> _withdraw safeTransfer of `assets` exceeds vault WRON balance -> finalise reverts, epoch never advances, all withdrawals blocked

## [A6-01] withdraw/redeem priced on staked+reward assets the vault does not hold, reverting exit

**Severity:** High  |  **Confidence:** 86

**Verified:** CONFIRMED (PoC flips, reviewer CLEAN 7 calls). **Design intent: no basis, contrary to stated design** — `README.md:125`: "Concern is making sure funds aren't stuck, that a user cannot withdraw more than intended..." A user whose exit reverts has funds stuck, contradicting the stated concern. The mock is representative on the atomic-return point; see VERIFICATION.md §6 for the reachability caveat (requires a 100%-staked, zero-buffer state).

**Description:** The withdraw function pays rewards that the vault does not hold, so a user whose redemption exceeds the vault WRON balance gets a revert.

**Proof:** totalAssets() includes getTotalRewards() = unclaimed staking rewards that the vault does not hold. Example: vault holds 0 WRON, 1000 RON delegated with 100 RON unclaimed. totalAssets = 1100. User redeems 100 shares worth 110 RON. _withdraw burns shares and safeTransfer(W RON, this, 110) succeeds only up to balance. If the vault balance is lower than 110, the safeTransfer reverts. If the balance is enough for the first caller, the second caller reverts. The function does not check getAssetsInVault() >= _assets and does not harvest first.

**Fix:** Check that getAssetsInVault() covers the request, or harvest rewards to the vault before the burn and transfer.

**Path:** user -> withdraw/redeem -> super.withdraw prices with totalAssets incl. unharvested rewards -> _withdrawRONTo needs WRON balance > available -> safeTransfer/IWRON.withdraw reverts -> user cannot exit

## [A8-04] operatorFeeAmount counted in totalAssets so fee and withdrawers double-claim the same RON

**Severity:** High  |  **Confidence:** 80

**Verified:** CONFIRMED — High. **True dual-tree, named victim = FEE** (the fee recipient). Two source
trees from one base state, byte-identical test file (md5 `d548b80ea7445bdbe756c15cb73c6c0e`), each
freshly compiled: **treeA (as written) FAILS** — BOB's `previewRedeem` =
`1_009_863_013_698_495_999_999` exceeds the fee-free cap `1_009_616_438_356_033_600_000` by
`246_575_342_462_400_000` = exactly fee/2; **treeB (one-line `totalAssets()` fix) PASSES**. Reviewer
CLEAN (6 calls). Evidence in `verify/dual-tree-A8-04/`.

**Design intent: no basis — README.md:32 does not cover this mechanism.** Quote: "I am aware that the
operator fee changing impacts the total assets calculation in the vault. increasing it will reduce the
total, decreasing it will increase the total. I am aware of it and I am okay with the behaviour."
That accepts **fee-rate sensitivity of NAV** (owner changes the fee → totalAssets moves). The PoC shows
something else: **one single fee, booked once, is counted in `totalAssets` while still owed to FEE**, so
holders are priced against and paid out of it. Same theme (the fee sits in totalAssets) but **not the
same mechanism or consequence** (quote = a NAV readout moves; PoC = the fee is double-claimed). Per the
design-intent rule, a quote must match the PoC's function and consequence to weaken it — this one does
not, so it is retained as an annotation only and **A8-04 stands as REPORT, High**.

**Description:** The vault counts the operator fee in totalAssets, so the fee recipient and the withdrawers claim the same RON and the final claimant fails.

**Proof:** harvest (190-191) adds the fee to operatorFeeAmount but LiquidProxy.harvest deposits the full claimedAmount to the vault (772). receive() (515-519) sees msg.sender == asset() and wraps it into the vault WRON balance without going to escrow, so super.totalAssets() includes the fee. finaliseRonRewardsForEpoch (304) takes previewRedeem(lockedShares) from that balance and moves it to escrow. fetchOperatorFee (175-179) then pulls operatorFeeAmount in RON from the WRON contract. When operatorFeeAmount > 0 and lockedShares equals the full supply, the withdrawers and the fee recipient claim the same RON. The WRON contract fails when its RON reserve runs out, so the last claimant reverts.

**Fix:** Move the fee out of the WRON balance when harvest runs, or subtract operatorFeeAmount from totalAssets before finalise.

**Path:** operator -> harvest credits operatorFeeAmount but harvested WRON stays in vault balance counted by totalAssets -> fetchOperatorFee later pays same RON -> withdrawers plus fee recipient claim overlapping assets -> last claimant reverts

## [A4-01] Withdrawal requests priced at finalise-time NAV, not request time

**Severity:** Medium  |  **Confidence:** 78

**Verified:** unverified (verifier budget exhausted)

**Description:** The finalise call prices the locked shares at the full vault NAV, so the claimers keep the reward growth that the escrow snapshot then locks out of later epochs.

**Proof:** Say totalAssets()=1100, totalSupply=1000, lockedShares=100 for epoch 0. previewRedeem(100) = 100*1100/1000 = 110 assets. _withdraw burns 100 shares and transfers 110 WRON to escrow, so totalAssets=990, totalSupply=900. Claimers receive 110 total (the full pre-burn NAV of their shares). The remaining 900 holders now own 990 assets = 1.1 per share, the same ratio. But the 110 held in escrow is not counted by totalAssets(), so if any asset y (rewards, a direct deposit) arrived between the request and the finalise call, that growth is split among the remaining holders in totalAssets while the escrow amount stays fixed at 110. Conversely a loss (undelegate slash, fee accrual) is taken only by the remaining holders. The two cohorts hold different prices for the same underlying.

**Fix:** Snapshot the price when requests lock, or mint/burn escrow shares into totalSupply so the locked cohort tracks the vault value.

**Path:** user -> requestWithdrawal at price P0 -> operator finaliseRonRewardsForEpoch uses live previewRedeem -> requesters priced at finalise-time NAV, not request-time -> later depositors/holders cross-subsidise

## [A4-05] Redelegate validates _amounts by src-array length after the proxy call, reverting on mismatch

**Severity:** Medium  |  **Confidence:** 76

**Verified:** unverified (verifier budget exhausted)

**Description:** The redelegate validation loop walks the source address array while the proxy walks the amount array, so mismatched input lengths revert the only redelegation path.

**Proof:** `redelegateAmount(0, amounts=[100], srcAddrs=[A,B], dstAddrs=[C,D])` calls `LiquidProxy.redelegateAmount(amounts, src, dst)` whose loop is `i < _amounts.length` (length 1), so only src A is redelegated. Back in LiquidRon the validation loop runs `i < _consensusAddrsSrc.length` (length 2) and reads `_amounts[1]` → out-of-bounds panic, reverting the whole tx. No value loss, but the operator cannot know which array the loop trusts: LiquidProxy uses `_amounts.length`, LiquidRon uses `_consensusAddrsSrc.length`, `delegateAmount` uses `_amounts.length`, `undelegateAmount` uses `_amounts.length`, and `harvest` passes `_consensusAddrs` unchecked for length. A caller who supplies a long `src` list makes the only redelegation revert.

**Fix:** Read one length, require all arrays equal to it, and loop that length in both contracts.

**Path:** operator -> redelegateAmount -> proxy.redelegateAmount(amounts,src,dst) executes -> LiquidRon loops i<_consensusAddrsSrc.length reading _amounts[i] -> mismatched src list reverts the only redelegation path (and delegateAmount indexes _consensusAddrs[i] by _amounts.length)

## [A1-01] Per-user epoch claims can sum above finalised assetSupply causing last-claimer revert

**Severity:** Low  |  **Confidence:** 62

**Verified:** unverified (verifier budget exhausted)

**Description:** The per-user claim rounds assets up in total because each claim divides assetSupply by shareSupply, so the escrow can run short by one unit and the last claimant cannot withdraw.

**Proof:** OZ `previewRedeem(shares)` = `convertToAssets` = `shares.mulDiv(totalAssets() + 1, totalSupply() + 1, Floor)`. That is computed per share-amount with a single division on the sum `lockedShares`. The claim uses `_convertToAssets(shares,_assets,_shares) = shares.mulDiv(totalAssets + 1, totalShares + 10**_decimalsOffset(), Floor)`. In a plain ERC4626 `_decimalsOffset()`=0, so claim formula == previewRedeem at same state. But the divisor at claim time is the recorded `shareSupply` (= lockedShares), not the live totalSupply. Take assets=1000, shareSupply=3, three users with 1 share each: previewRedeem(3) = 3*1001/3 = 1001 → but OZ previewRedeem uses totalSupply() which at finalise still includes all holders, while lockedShares is only part. Concretely: totalSupply=3 all locked, priceRedemption shows the aggregate moved as one integer. If assetSupply=100 (from mulDiv of 3 shares at pps=33.33 → 100), per-user 1 share → 1*101/3 = 33 each, three users get 99, one unit stranded in escrow (dust). Reverse case: assetSupply=101, per-user 1*102/3=34 each → 102 > 101, escrow short by 1, last claimant reverts on transferFrom. Numeric: choose shareSupply=7, assetSupply=100; per share = 14.43 → user with 3 shares gets 3*101/7=43, user with 4 shares gets 4*101/7=57, total 100 ok; but shareSupply=3, assetSupply=100 gives 33+33+33=99 and 1 wei stranded, and shareSupply=3, assetSupply=101 gives 34*3=102 over-withdraw. Escrow `IERC20.transferFrom(escrow,address(this),assets)` reverts for the last user when cumulative > assetSupply.

**Fix:** Compute each user's assets with the same denominator used at finalisation and cap the running total so the sum never exceeds lockLog.assetSupply.

**Path:** operator -> finaliseRonRewardsForEpoch -> assets=previewRedeem(lockedShares) -> per-claimant _convertToAssets(shares,assetSupply,shareSupply)+1 numerator -> sum of claims can exceed assetSupply by rounding -> last claimant's transferFrom(escrow) reverts

## Leads (not proven)

- **A1-02** (redeem / rounding-direction): An attacker deposits one share then donates WRON directly to the vault, so the next depositor receives zero shares and the attacker keeps the deposit.
- **A1-06** (undelegateAmount / reward-truncation): `totalUndelegated` sums `_amounts` and deposits that exact total to vault via `_depositRONTo(vault, totalUndelegated)`, but `bulkUndelegate` pays out the undelegated amount plus accrued rewards; the extra rewards stay in the proxy balance and are only recoverable through `harvest`.
- **A1-07** (deposit / share-price-inflation): The user-facing `deposit()` sends to escrow then escrow calls `IVault.deposit(uint256,address)` which is the ERC4626 `deposit(uint256 _assets, address _receiver)` override; that path transfers WRON from escrow to the vault, but the plain ERC4626 `deposit(uint256,address)` is also public and pulls WR
- **A10-02** (redeem / rounding-inconsistency): `withdraw` converts assets→shares with `Math.Rounding.Ceil` (internal ERC4626 `_convertToShares(..., Ceil)`) but the same asset amount routed through `redeem` uses `_convertToAssets`/previewRedeem with `Floor`. `_convertToAssets` for epoch claims uses `mulDiv(_totalAssets + 1, _totalShares + 10 ** _
- **A10-05** (redeem / shared-escrow-double-spend): The escrow holds the WRON of new deposits and of finalised withdrawals in one balance, so a claim from one epoch spends the tokens that back another.
- **A10-07** (redeem / stale-epoch-price-zero-divide): `finaliseRonRewardsForEpoch` sets `lockedPricePerSharePerEpoch[epoch] = (lockedShares, assets)`. If no user called `requestWithdrawal` for an epoch, `lockedShares = 0`, `assets = previewRedeem(0) = 0`, so lock = (0,0). `redeem(epoch)` for that epoch: `_convertToAssets(shares, 0, 0)` = `shares.mulDiv
- **A10-12** (harvest / fee-on-balance-miscount): `harvestedAmount = ILiquidProxy(...).harvest(...)` returns `address(this).balance` of the proxy, which is the entire proxy balance including any RON from an undelegate that already counted toward `totalUndelegated`. `operatorFeeAmount += harvestedAmount * fee / BIPS` with `harvestedAmount` at the bo
- **A10-14** (totalAssets / reward-scaling-per-proxy): `getTotalRewards` sums `_getTotalRewardsInProxy` across proxies then subtracts `operatorFee` once. But `harvest` computes `operatorFeeAmount += harvestedAmount * operatorFee / BIPS` per proxy with truncation per call. Over N proxies the per-call truncation loses at most N wei versus the aggregate fe
- **A11-01** (fetchOperatorFee / fee-recipient-redirects-accrued-fees): The owner can change feeRecipient; the new address then takes every accrued but unpaid fee, so the old recipient gets none.
- **A11-02** (requestWithdrawal / deposit-redeposit-roundtrip-dilutes-withdrawers): A user claims a pending withdrawal, keeps the transferred shares on the vault, and redeems them again at the live price, so the epoch pays the same shares twice.
- **A11-03** (finaliseRonRewardsForEpoch / totalassets-includes-unfinalised-locked-shares): The vault counts shares locked for a pending withdrawal as assets, so a user who redeems inside the epoch gets assets that belong to the locked-share holders.
- **A11-06** (redeem(uint256) / unclaimed-request-shares-stranded): redeem(uint256 _epoch) uses `uint256 epoch = withdrawalEpoch` in the event but reads lockedPricePerSharePerEpoch[_epoch] and does not clear request.shares. finaliseRonRewardsForEpoch pulls assets from the vault into the escrow for the whole lockedShares, but no function sends that amount back for un
- **A11-07** (redelegateAmount / post-call-bounds-check-ineffective): LiquidRon.redelegateAmount calls the proxy first and checks `_amounts[i] == 0` after, and loops to _consensusAddrsSrc.length while the proxy loops to _amounts.length.
- **A12-02** (redeem / late-claimer-dilution): `redeem(_epoch)` pays `assets = _shares.mulDiv(lockLog.assetSupply + 1, lockLog.shareSupply + 10**decimalsOffset)` from live escrow WRON. No epoch-level `paidOut` counter exists, so each claim reads the same locked `assetSupply`. If `assetSupply` is lower than the sum that all locked shares should g
- **A2-02** (redeem(uint256) / unguarded-fund-transfer): The vault pulls escrow WRON with the escrow allowance on any caller's `redeem` call.
- **A2-03** (fetchOperatorFee / unbounded-fee-payout): `fetchOperatorFee` is callable by `feeRecipient` at any time and pays `operatorFeeAmount` in native RON. The amount grows in `harvest` and `harvestAndDelegateRewards`. `operatorFee` is owner-settable up to 999 BIPS. The `harvest` path uses `harvestedAmount * operatorFee`, so the fee accrues from the
- **A2-04** (pruneValidatorList / unguarded-list-mutation): `pruneValidatorList` has no access modifier, so any caller removes entries from `validators` through `_removeValidator` and gets a refund of a failed staking read. Every `onlyOperator` staking function and every `totalAssets` calculation reads this list. A caller can call it repeatedly while `getRew
- **A2-05** (harvest / balance-based-harvest-amount): `harvest` claims rewards, then reads `claimedAmount = address(this).balance` and sends the whole balance to the vault as the harvest result. `receive()` accepts plain RON from any sender because the vault tracks staked and reward balances through the Ronin staking contract, not the proxy balance. Th
- **A2-06** (receive / unguarded-deposit-for-any-receiver): `receive()` and `deposit()` send any `msg.value` to `Escrow.deposit(msg.value, msg.sender)`, which mints shares to `msg.sender`. `Escrow._vault` is set once to the deployer in its constructor and has no setter. There is no check that `msg.sender` is not the escrow or a proxy. A native send from `Esc
- **A3-10** (deposit / donation-inflation): deposit() sends native RON through _depositRONTo(escrow, msg.value) then Escrow.deposit calls the ERC4626 deposit. The ERC4626 vault uses the vault WRON balance for super.totalAssets. A user can send WRON directly to the vault with a plain transfer, which raises super.totalAssets without minting sha
- **A3-11** (deposit / reentrancy): Escrow.deposit calls IVault(payable(_vault)).deposit(_amount, _receiver) with msg.value forwarded. The vault deposit path goes through _depositRONTo, which calls IWRON.deposit and IWRON.transfer. The WRON token is the vector: if it calls back into the escrow or vault during transfer, state can be re
- **A4-02** (redeem(uint256) / stale-epoch-field): The claim pays the lock price of an old epoch and never checks the caller's claim is against a recent epoch, so a claimer takes assets that later claimers cannot get.
- **A4-04** (finaliseRonRewardsForEpoch / reentrancy-transfer): `assets = previewRedeem(lockedShares)` reads totalAssets() (which calls Ronin staking `getRewards`/`getManyStakingAmounts`) and then `_withdraw` calls `SafeERC20.safeTransfer(IERC20(asset()), escrow, assets)` at line 508. `_withdraw` burns before the transfer, which is safe, but the WRON token is th
- **A4-06** (undelegateAmount / value-forwarding-mismatch): The proxy forwards the requested sum instead of the received balance, so a mismatch either reverts the undelegation or leaves RON stranded in the proxy.
- **A4-08** (harvestAndDelegateRewards / stale-balance-sweep): `delegateRewards` returns `claimableAmount`; LiquidRon charges `operatorFeeAmount += harvestedAmount * operatorFee / BIPS` on that return value, but the RON is redelegated and stays in the staking contract, not in the vault. The fee is later paid out of vault balance via `fetchOperatorFee` → `_withd
- **A4-09** (harvest / unvalidated-return): The harvest functions never check the proxy index, so a bad index reverts and harvestAndDelegateRewards first adds a validator to the list.
- **A4-11** (pruneValidatorList / validator-list-readd): `_removeValidator` sets `validatorStakeActive[_validator]=false` and swaps the last validator into the removed slot. `_tryPushValidator` re-adds any validator once `validatorStakeActive` is false. `pruneValidatorList` removes a validator when all rewards and stakes are zero in every proxy, but `rede
- **A4-12** (redeem(uint256) / reentrancy-native): `requestWithdrawal` sets `fulfilled=true`, then `IERC20(asset()).transferFrom(escrow, address(this), assets)`, then `_withdrawRONTo(msg.sender, assets)` which calls `IWRON.withdraw` (mock `WrappedRon` → `msg.sender.call`). The claim's `fulfilled = true` is set before the native send, which is correc
- **A4-13** (withdraw / share-burn-during-transfer): `withdraw`/`redeem` call `super.withdraw(_assets, address(this), _owner)` — receiver set to the vault, then `_withdrawRONTo(_receiver, _assets)` sends WRON-withdrawn native RON. `_withdraw` (override) checks `caller != owner` and spends allowance for `caller = address(this)`. In `withdraw`, `msg.sen
- **A4-14** (deposit / variable-asset-price): `deposit()` and `receive()` route native RON through `_depositRONTo(escrow, msg.value)` → `Escrow.deposit` → `IVault(vault).deposit(amount, receiver)` → `super.deposit`. `totalAssets()` = `super.totalAssets() + getTotalStaked() + getTotalRewards() + balanceOf(this)`, and `super.totalAssets()` is `ba
- **A4-15** (deposit / approval-residual): `Escrow` constructor does `IERC20(_token).approve(msg.sender, type(uint256).max)` for the vault, and `LiquidRon` constructor does `IERC20(_wron).approve(address(this), type(uint256).max)`. `LiquidRon.redeem(uint256)` uses `transferFrom(escrow, address(this), assets)` — the escrow's max approval to t
- **A4-19** (delegateAmount / duplicate-validator-count): `delegateAmount` calls `_tryPushValidator(_consensusAddrs[i])` for each amount; `_tryPushValidator` is idempotent on `validatorStakeActive` but `validatorStakeCount` is never incremented anywhere, and `validatorCount` is the only counter. `pruneValidatorList` removes a validator when rewards and sta
- **A5-04** (redeem(uint256) / cross-epoch-finalise-skips-requesters-during-pause): `requestWithdrawal` is `whenNotPaused` and appends to `withdrawalRequestsPerEpoch[withdrawalEpoch][msg.sender]`, but `finaliseRonRewardsForEpoch` is `whenNotPaused` *and* reads `lockedSharesPerEpoch[epoch]`. Between the last `requestWithdrawal` and the finalisation there is a window where the operat
- **A5-05** (deposit / exchange-rate-share-accounting-vs-escrow): `deposit()` deposits msg.value to escrow and then calls `Escrow.deposit`, which calls back `IVault.deposit(_amount, _receiver)`. That inner call hits the ERC4626 `deposit(uint256,address)` override, which pulls `_amount` WRON from `msg.sender` == escrow (approved max) and mints shares to `_receiver`
- **A5-06** (finaliseRonRewardsForEpoch / rounding-residual-and-offset-mismatch): `_convertToAssets` uses `(_totalAssets + 1) / (_totalShares + 10**_decimalsOffset())` with `Math.Rounding.Floor`, but `previewRedeem(lockedShares)` uses OZ's `_convertToAssets(lockedShares, Math.Rounding.Floor)` internally, which computes `shares * (assets + 1) / (supply + offset)` — the same formul
- **A5-11** (delegateAmount / array-length-mismatch-unchecked): `delegateAmount` loops `_amounts.length` and indexes `_consensusAddrs[i]`; `redelegateAmount` loops `_amounts.length` and indexes both src and dst. The vault's `delegateAmount` loops `_amounts.length` and indexes `_consensusAddrs[i]`; `redelegateAmount` in the vault loops `_consensusAddrsSrc.length`
- **A5-13** (getTotalRewards / fee-deducted-in-view-but-not-accrued): `getTotalRewards()` subtracts `totalFees = totalRewards * operatorFee / BIPS`, and `totalAssets()` includes that net reward. But `operatorFeeAmount` is only incremented inside `harvest`/`harvestAndDelegateRewards`. After a fee change by the owner, `getTotalRewards` uses the *new* fee to net the same
- **A5-15** (redeem(uint256) / request-fulfilled-before-transfer): `redeem(uint256 _epoch)` sets `request.fulfilled = true` *before* `transferFrom(escrow, ...)` and `_withdrawRONTo`. If the transfer or the RON send reverts, the whole tx rolls back, so there is no loss. But the check-then-set order and the external `transferFrom` from a third-party escrow leave a re
- **A5-17** (deposit / share-inflation-across-escrow): Escrow holds deposit WRON; `totalAssets()` does *not* count escrow, only `super.totalAssets()` which is the vault's own balance. But `_withdraw` sends epoch assets to escrow, and `redeem(uint256)` pulls them back. So escrow WRON is invisible to the vault price. Meanwhile the vault pulls escrow WRON 
- **A5-18** (getTotalStaked / validator-list-pruned-but-still-staked): `totalAssets()` sums staked value over `validators` (`_getValidators()`). `pruneValidatorList` removes a validator only when both rewards and staking amounts are zero across all proxies. But `pruneValidatorList` does not handle the case where the validator is in `validators` and later gets a staking
- **A6-05** (deposit / unchecked-return-no-receiver-hook): The receive path wraps RON, then the escrow pulls WRON with a share count that uses the amount before the transfer, so the share price ignores the new WRON.
- **A6-06** (getTotalRewards / oracle-spot-read): totalAssets() adds getTotalStaked() + getTotalRewards(), which both call IRoninValidator with the live getRewards/getManyStakingAmounts. deposit, mint, previewDeposit and previewRedeem use totalAssets(). The validator returns unclaimed rewards that can change inside the same block.
- **A6-10** (delegateAmount / path-count-mismatch): _getTotalStakedInProxy and _getTotalRewardsInProxy build users[i] = proxy and call getManyStakingAmounts/getRewards(_consensusAddrs, users). _getValidators pushes a validator again on every _tryPushValidator after prune. validatorStakeCount is written but never read.
- **A6-11** (redelegateAmount / external-return-ignored): LiquidRon.redelegateAmount calls ILiquidProxy.redelegateAmount, then checks _amounts[i] == 0 after the call and calls _tryPushValidator. LiquidProxy ignores the redelegate return value and checks no zero amount before the loop.
- **A7-04** (redeem(uint256) / price-lock-dilution): `_convertToAssets` divides by `lockLog.shareSupply`, the total locked shares of that epoch. `finaliseRonRewardsForEpoch` sets `assets = previewRedeem(lockedShares)` from current totalAssets. If new deposits or harvests arrive between finalise and claims, nothing re-locks, so the ratio stays fixed — 
- **A7-05** (finaliseRonRewardsForEpoch / empty-epoch-finalise): When `lockedShares == 0`, `previewRedeem(0)` is 0 and the function still finalises the epoch and increments `withdrawalEpoch`. This lets an operator skip an epoch with no requests, leaving it FINALISED with a zero lock. A user cannot later request into that epoch.
- **A7-06** (_checkUserCanReceiveRon / receive-check-workaround): `_checkUserCanReceiveRon` calls the user with `value: 0` and treats a revert as "cannot receive RON". A contract with a payable receive that reverts on 0 value but accepts positive value passes the check and then fails in `_withdrawRONTo`, when the user tries to claim.
- **A7-10** (totalAssets / self-reported-rewards): `totalAssets()` adds `getTotalRewards()` from `IRoninValidator.getRewards` minus the operator fee. If the staking contract reports unclaimed rewards, deposits and redeems price shares against rewards that are not yet collected. If a harvest fails or a validator loses rewards, the price drops after t
- **A7-12** (withdraw / paused-share-lock): `withdraw`, `redeem`, `requestWithdrawal` all carry `whenNotPaused`. A user who requested a withdrawal cannot claim it while paused because `redeem(uint256)` is blocked too. Shares stay locked in the vault with no exit.
- **A8-01** (undelegateAmount / missing-balance-accounting): The operator calls undelegateAmount, and the freed RON enters the vault balance while every depositor after that trade mints shares that include it.
- **A8-03** (redeem / no-asset-movement-withdrawal): The redeem path pays RON from the contract but only burns shares inside the contract, so a redeemer can take the WRON that undelegateAmount left in the vault.
- **A8-06** (pruneValidatorList / stale-index-read): The loop uses `validators[listCount - 1 - i]` and removes validators in the same loop. _removeValidator swaps the last validator into the removed index and pops. After a remove, the index `listCount-1-i` no longer holds the validator that the loop examined, so the loop skips one validator and re-che
- **A8-07** (redelegateAmount / order-of-validation): redelegateAmount calls ILiquidProxy.redelegateAmount (246) before the `_amounts[i] == 0` check loop (248-251). If an amount is zero, the proxy already ran redelegate on chain before the vault reverts, and the whole transaction reverts together, so this is safe on its own. The asymmetry is that deleg
- **A8-08** (harvestAndDelegateRewards / operator-fee-base-mismatch): harvest adds operatorFeeAmount += harvestedAmount*operatorFee/BIPS from the RON that it deposited to the vault. harvestAndDelegateRewards adds the same fee from claimableAmount, but the proxy delegated that amount back to a validator, so the RON never enters the vault. The fee is therefore booked ag
- **A8-09** (finaliseRonRewardsForEpoch / share-transfer-vs-lock-symmetry): requestWithdrawal does _transfer(msg.sender, address(this), _shares) and lockedSharesPerEpoch[epoch] += _shares. finalise burns lockedShares from address(this) via _withdraw(address(this), escrow, address(this), assets, lockedShares). The paid assets come from previewRedeem(lockedShares), which read
- **A9-01** (redeem(uint256 _epoch) / balance-drain-via-epoch-param): A user claims one request in several epochs, so the user takes more RON than their shares are worth.
- **A9-04** (finaliseRonRewardsForEpoch / zero-share-epoch-finalisation): any operator, not only the owner, can call `finaliseRonRewardsForEpoch` at any time, and the code sets `lockedShares = lockedSharesPerEpoch[epoch]` with no check that the value is more than zero. `previewRedeem(0)` returns 0, so `lockedPricePerSharePerEpoch[epoch] = (0, 0)`.
- **A9-05** (requestWithdrawal / share-transfer-no-allowance-check): `_transfer(msg.sender, address(this), _shares)` moves shares from the caller, but the code never checks `balanceOf(msg.sender) >= _shares` first and does not check that `_shares > 0`. The ERC4626 `_transfer` reverts on insufficient balance, but a zero `_shares` request sets `lockedSharesPerEpoch[epo
- **A9-08** (redeem / epoch-mismatch-event): `redeem(uint256 _epoch)` reads `uint256 epoch = withdrawalEpoch;` and then emits `WithdrawalClaimed(msg.sender, epoch, shares, assets)`. The event records the current epoch, not the `_epoch` the user claimed.
- **A9-09** (deposit / native-value-mismatch): `deposit()` payable calls `_depositRONTo(escrow, msg.value)` and then `Escrow(escrow).deposit(msg.value, msg.sender)`. The named function `deposit(uint256 _assets, address _receiver)` of ERC4626 takes WRON with `transferFrom`, and both paths can mint shares in the same block. `receive()` sends to th
- **A9-11** (_depositRONTo / wrapped-token-transfer-return-ignored): `IWRON(wron).transfer(to, amount)` ignores the return value, and the interface declares `transfer` with no `bool` return. If the real WRON returns `false`, the code continues with no revert and the RON is credited to the vault with no WRON moved.

## Rejected (with blocking code line)

- **A10-01**: placeholder self-contradicts; with offset 0 withdraw/redeem roundings converge, no drift
  - Blocking line: `return _shares.mulDiv(_totalAssets + 1, _totalShares + 10 ** _decimalsOffset(), Math.Rounding.Floor);`
- **A10-06**: refuted by PoC: LiquidRon.deposit() flushes WRON to the vault in-tx, escrow WRON == 0, totalAssets counts it, price stays 1:1 (R_A10_06)
  - Blocking line: `src/LiquidRon.sol:340-341  _depositRONTo(escrow, msg.value); Escrow(escrow).deposit(msg.value, msg.sender);  // Escrow.deposit forwards WRON to the vault, so fresh deposits ARE in totalAssets (escrow WRON == 0 in PoC)`
- **A4-16**: self-approval is dead code; _withdraw uses safeTransfer not transferFrom so no path consumes the allowance
  - Blocking line: `SafeERC20.safeTransfer(IERC20(asset()), receiver, assets); (_withdraw)`
- **A4-17**: _convertToAssets(0,..) returns 0 so a zero-share request pays 0 and is harmless
  - Blocking line: `uint256 assets = _convertToAssets(shares, lockLog.assetSupply, lockLog.shareSupply);`
- **A5-10**: bulkUndelegate is declared external returning nothing and does not place funds in a pending pool in the in-scope interface; the claim of a pending-withdrawal balance mismatch is unsupported, and the real revert is already covered by A4-06
  - Blocking line: `function bulkUndelegate(address[] calldata, uint256[] calldata) external; (IRoninValidator interface)`
- **A7-01**: only defect is event/accounting using current epoch local; assets computed from correct _epoch lock, no fund movement
  - Blocking line: `uint256 assets = _convertToAssets(shares, lockLog.assetSupply, lockLog.shareSupply);`