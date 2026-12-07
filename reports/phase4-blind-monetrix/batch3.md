## Batch 3 (first-principles, numerical-gap, asymmetry)

### first-principles
FINDING | MonetrixVault | deposit | redeem-shortfall-unaccounted
proof: 1e12 USDM all redeemed, USDC on L1, Vault holds 0 USDC, shortfall=1e12. New user deposit(1000e6): checks min/max/TVL only, ignores shortfall. 1000 USDC in, 1000 USDM minted. Later claimRedeem spends that 1000 USDC on the old request; new depositor's USDM has no backing.
description: deposit mints USDM without reserving existing redemption shortfall, so new USDC backs older redeems and the last claimer meets an empty escrow.
fix: Reject deposit when redeemEscrow.shortfall() > 0, or require a deposit to first cover the shortfall.
FINDING | MonetrixVault | settle | settlement-without-backing-increase
proof: Gate 3 reads distributableSurplus()=totalBackingSigned()-totalSupply-shortfall. A price spike can inflate it; operator settles 1000 USDC while actual realized gain is 0. No on-chain check compares post-settle backing delta against proposedYield.
description: settle pays yield from Vault USDC on the operator's assertion alone, so an overstated proposal lowers backing below supply.
fix: Require totalBackingSigned()-totalSupply after settle to grow by at least remaining undistributed yield.
FINDING | MonetrixVault | distributeYield | empty-supply-yield-to-foundation
proof: staker cooldownShares all -> totalSupply 0, assets to escrow. distributeYield: totalYield=1000e6, userYieldBps=7000, userShare=700e6; guard userShare>0 && susdm.totalSupply()==0 sets userShare=0; foundationShare=1000e6-0-100e6=900e6 to foundation. 700e6 that belonged to stakers leaves as foundation USDC.
description: distributeYield sends the whole user share to foundation when no sUSDM is staked, so stakers who re-enter lose their settled yield.
fix: Hold user share in YieldEscrow until sUSDM.totalSupply()>0.
FINDING | sUSDM | cooldownAssets | escrow-underfund-rounding
proof: totalAssets=1_000_000e6, totalSupply=999_999e6. cooldown assets=1e6 -> previewWithdraw rounds shares up to 1_000_001 -> _burn 1_000_001 shares worth ~1_000_002e6 but escrow.deposit(1e6) moves less; totalPendingClaims+=1e6, requester loses ~2. Extra stays in totalAssets; repeats compound.
description: cooldownAssets burns shares worth more than the assets it escrows.
fix: Use convertToShares(assets) round down and escrow exact burned-share value, or escrow convertToAssets(shares).
FINDING | sUSDM | escrow | escrow-balance-unaccounted
proof: totalAssets()=balanceOf(this) excludes escrowed USDM. Inject yield while amounts escrowed raises totalAssets for reduced supply; claimUnstake pays fixed usdmAmount without changing rate. Rate and pendingClaims diverge after any injection during an open cooldown.
description: totalAssets ignores escrowed USDM, so yield injected during a cooldown skews the exchange rate for the locked staker.
fix: Include totalPendingClaims in the rate basis, or forbid injectYield while totalPendingClaims>0.
FINDING | USDM | _update | pause-freezes-unstake-burn
proof: sUSDM.claimUnstake -> escrow.release -> USDM._update(sUSDMescrow,user,amount) whenNotPaused reverts if USDM paused. Vault.claimRedeem -> usdm.burn -> _burn -> _update reverts. A guardian pause (no timelock) stops claimUnstake and claimRedeem.
description: USDM pause blocks _update, so guardian stops claimUnstake and claimRedeem and every user waits.
fix: Make burn/transfer-out of settled claims skip whenNotPaused.
FINDING | RedeemEscrow | payOut | obligation-underflow-order
proof: totalOwed -= amount before transfer; if totalOwed already reduced elsewhere, underflows -> Solidity panic 0x11 reverts; Vault.claimRedeem deletes request before payOut, revert rolls back delete, every later claim reverts same way.
description: payOut subtracts totalOwed before it sends USDC without check, so a mismatched obligation locks the claim.
fix: Saturating subtract, or require(totalOwed>=amount).
LEAD | MonetrixVault | bridgeYieldFromL1 | double-count-yield-bridge
LEAD | MonetrixVault | executeHedge | pm-registration-stale
LEAD | MonetrixAccountant | settleDailyPnL | elapsed-cap-first-settle
LEAD | MonetrixConfig | setYieldBps | foundation-share-unbounded
LEAD | sUSDM | injectYield | injection-vs-escrow-rate
LEAD | MonetrixVault | fundRedemptions | vault-balance-double-reserve
TOTAL: 7 FINDING, 6 LEADS

### numerical-gap
FINDING | MonetrixVault | distributeYield | cap-scale-mismatch
proof: userYieldBps=7000, maxYieldPerInjection=1_000_000e6; any single totalYield>1_428_571e6 USDC makes userShare exceed cap. injectYield reverts on usdmAmount<=maxYieldPerInjection; distribution is one tx so insurance & foundation shares revert too.
description: A single distribution above the per-injection cap makes injectYield revert, so no share reaches any recipient.
fix: Compare userShare against maxYieldPerInjection before injectYield, or raise the cap in step with userYieldBps.
LEAD | MonetrixVault | supplyToBlp | silent-uint-truncation
LEAD | TokenMath | spotNotionalUsdcFromPerpPx | floor-to-zero-undercount
LEAD | MonetrixVault | yieldShortfall | reserve-scale-asymmetry
LEAD | sUSDM | cooldownShares | rounding-direction-dust
TOTAL: 1 FINDING, 4 LEADS

### asymmetry
LEAD | MonetrixVault | closeHedge | registry-write-not-mirrored (executeHedge notifies, closeHedge/withdrawFromBlp do not)
LEAD | MonetrixVault | distributeYield | asymmetric-injection-cap
LEAD | MonetrixVault | settle | reserve-set-divergence (settle reserves shortfall only; netBridgeable/yieldShortfall reserve shortfall+retention)
LEAD | sUSDM | cooldownShares | rounding-asymmetry (floor vs ceil, <=1 wei)
LEAD | MonetrixVault | setMultisigVaultEnabled | missing-emit
TOTAL: 0 FINDING, 5 LEADS
