## Batch 4 (economic-security, periphery, trust-gap)

### economic-security
FINDING | sUSDM | cooldownAssets | erc4626-state-diff-rounding-drain
proof: previewWithdraw rounds shares up, assets stored verbatim, escrow.deposit(assets) pulls full assets after burning rounded-up shares; looping thousands of cooldownAssets calls accumulates rounding profit.
description: An attacker splits an unstake into many cooldownAssets calls and keeps the rounding difference between shares burned and assets recorded.
fix: Store burned shares and payout convertToAssets(shares) at claim, or reject requests where previewWithdraw rounds up beyond assets.
FINDING | MonetrixVault | distributeYield | accounting-vs-transfer-mismatch
proof: settle(100) moves 100 USDC into YieldEscrow; surplus falls by 100 because YieldEscrow is excluded. distributeYield mints userShare=70 USDM; backing excludes the 100 that funded it, so surplus falls again by 70. Declared+minted USDM exceeds backing by escrow amount.
description: The Vault moves yield USDC out of backing before it mints the matching USDM, so surplus drops twice for one yield amount.
fix: Count YieldEscrow USDC in totalBackingSigned, or mint USDM inside settle.
FINDING | MonetrixVault | distributeYield | empty-vault-yield-reroute-grief
proof: attacker deposits 1 USDM (1 share, offset 6). susdm.totalSupply()>0. Any distributeYield with userShare=70% injects USDM to sUSDM; attacker owns ~100% of supply, cashes out 70% of every yield split. Cost 1 wei, gain full userShare.
description: A one-wei stake bypasses the empty-vault guard, so a dust staker captures the whole user yield share.
fix: Reroute user share to foundation when sUSDM supply is negligible, or require a minimum sUSDM supply before injection.
LEAD | sUSDM | cooldownShares | share-price-donation-front-run
LEAD | MonetrixVault | settle | phantom-yield-sandwich
LEAD | RedeemEscrow | reclaimTo | capacity-starvation
LEAD | InsuranceFund | deposit | fee-on-transfer-underaccounting (USDC no fee)
LEAD | MonetrixVault | deposit | tvl-cap-supply-mismatch
LEAD | MonetrixAccountant | settleDailyPnL | annualized-cap-elasticity
LEAD | MonetrixVault | withdrawFromHLP | oracle-equity-lag
LEAD | MonetrixAccountant | totalBackingSigned | double-count-supplied-and-spot (unverified)
LEAD | sUSDMEscrow | deposit | shared-pool-frontrun
LEAD | MonetrixVault | requestRedeem | unbounded-cooldown-cast
LEAD | MonetrixVault | bridgeYieldFromL1 | yield-shortfall-unbounded
TOTAL: 3 FINDING, 9 LEADS

### periphery
FINDING | ActionEncoder | sendSpotSend | unit-mismatch-truncation
proof: sendSpotSend scales amount*100 via usdcEvmToL1Wei; siblings sendSupply/sendWithdrawSupply/sendVaultDeposit take raw L1 8-dp amounts. A caller passing an L1 amount sends 100x.
description: This encoder scales its amount by one hundred while siblings take the L1 amount directly, so a caller who mixes them sends one hundred times too much.
fix: Name the parameter evm6dp and convert once at a single documented boundary.
FINDING | RedeemEscrow | payOut | aggregate-obligation-desync
proof: addObligation adds per request; payOut subtracts arbitrary amount from single totalOwed with no per-request linkage. Vault deletes request before payOut; if amount>totalOwed the unchecked subtraction reverts and the request is already gone.
description: payOut subtracts from a shared total with no per-request record, so a claim larger than remaining total reverts after the Vault deletes the request.
fix: Store obligation per requestId and require totalOwed >= amount.
LEAD | PrecompileReader | suppliedBalance | fixed-field-index
LEAD | ActionEncoder | _sendLimitOrder | unchecked-tif
LEAD | TokenMath | evmToL1Wei | exponent-from-int8
LEAD | sUSDM | cooldownAssets | rounding-leak
LEAD | sUSDM | claimUnstake | pause-traps-matured-claim
LEAD | MonetrixConfig | _addAsset | pair-dedup-collision
LEAD | MonetrixAccountant | totalBackingSigned | same-block-oracle-read
LEAD | MonetrixGovernedUpgradeable | _check | zero-acl-brick
LEAD | InsuranceFund | withdraw | unbounded-reason-string (admin-only)
TOTAL: 2 FINDING, 8 LEADS

### trust-gap
FINDING | MonetrixAccountant | settleDailyPnL | yield-double-count-extraction
proof: totalSettledYield += proposedYield but nothing deducts past settlements from surplus(); distributableSurplus never shrinks by what was paid out. Each interval operator re-declares the same 1000 and distributeYield mints userShare USDM.
description: The operator declares past yield again because surplus ignores prior settlements.
fix: Subtract totalSettledYield from surplus, or track settled USDC in an escrow-aware reserved balance.
FINDING | MonetrixVault | distributeYield | fee-recipient-repoint-value
proof: distributeYield reads config.insuranceFund()/foundation() at pull time, after pullForDistribution. Governor setFoundation(B) with no accrual checkpoint; distributeYield sends accrued foundationShare to B, A gets nothing.
description: The governor changes foundation or insuranceFund after yield accrues, so the new address takes yield the old one earned.
fix: Credit accrued shares per recipient in YieldEscrow, or require recipient unchanged since last settlement.
FINDING | sUSDM | injectYield | share-price-dilution-redemption
proof: H cooldownShares(500) at rate 1:1, claim 500e6 locked. Operator injectYield(100e6): totalAssets 600e6 supply 500e6 rate 1.2. Other holder's 500 shares now own 600e6 including 100e6 earned on H's stake. H claims 500e6.
description: A holder who starts cooldown stops earning yield immediately, so remaining holders capture the yield that accrues during cooldown.
fix: Accrue yield into the request at claim time, or credit pending unstakers pro-rata yield before injectYield raises the rate.
FINDING | MonetrixVault | netBridgeable | bridge-withdrawal-race
proof: Vault 10_000 USDC, totalOwed 0, retention 0. keeperBridge: netBridgeable=10_000, all to L1. requestRedeem(8_000): shortfall 8_000. claimRedeem payOut requires escrow balance>=8000; fundRedemptions can only move vaultBal=0. User blocked.
description: The keeper bridges all vault cash above shortfall, so a redemption requested after the bridge has no USDC to claim.
fix: Reserve redeemEscrow.totalOwed in netBridgeable, or cap keeperBridge to idle amount older than redeem cooldown.
FINDING | MonetrixVault | setMultisigVaultEnabled | multisig-toggle-redemption-quarantine
proof: keeperBridge adds amount to outstandingL1Principal regardless of recipient. bridgePrincipalFromL1 checks spotBalance(address(this)) not multisigVault. 500_000 bridged to multisigVault; governor setMultisigVaultEnabled(false); outstandingL1Principal still 500_000 but Vault L1 holds 0.
description: The governor disables multisigVault after a bridge, and the Vault cannot bridge principal back that the multisig holds.
fix: Subtract multisig-routed principal from outstandingL1Principal on disable, or track recipient per bridge.
FINDING | sUSDM | injectYield | unstake-cooldown-share-price-sandwich
proof: sUSDM.deposit credits shares at totalAssets/totalSupply with no time lock. Holders deposit 1000 USDM just before distributeYield injects 50 yield; new shares enter at pre-yield rate, exit after unstakeCooldown at inflated rate, taking yield from long-term stakers.
description: A depositor enters sUSDM with no cooldown just before the operator injects yield and takes part of an already-earned yield.
fix: Apply cooldown time to deposit-side share pricing, or checkpoint yield per share.
LEAD | MonetrixAccountant | settleDailyPnL | annual-cap-supply-skew
LEAD | MonetrixVault | fundRedemptions | operator-partial-fund-channel
LEAD | MonetrixVault | executeHedge | keeper-zero-slippage-hedge
LEAD | MonetrixVault | deposit | mint-on-price-agnostic-deposit
TOTAL: 6 FINDING, 4 LEADS
