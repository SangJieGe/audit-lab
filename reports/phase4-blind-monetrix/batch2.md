## Batch 2 (invariant, boundary, flow-gap)

### invariant
FINDING | MonetrixVault | keeperBridge | principal-accounting-divergence
proof: keeperBridge(Multisig) amount=1000 credits 1000 USDC to multisigVault and sets outstandingL1Principal=1000. Vault's own L1 account holds 0. bridgePrincipalFromL1(1000) passes amount<=outstandingL1Principal, then _sendL1Bridge checks spotBalance(address(this))=0 < l1Need and reverts.
description: The Vault counts multisig-bridged USDC as its own principal, but only the multisig can move that USDC back.
fix: Track multisig-bridged principal in a separate counter and exclude it from bridgePrincipalFromL1 limits.
LEAD | sUSDM | deposit | jit-yield-capture
LEAD | MonetrixVault | setPmEnabled | registry-backfill-gap
LEAD | MonetrixVault | withdrawFromBlp | registry-stale-entry
LEAD | sUSDM | cooldownShares | rate-view-write-mismatch
LEAD | MonetrixVault | claimRedeem | escrow-funding-coupling
LEAD | MonetrixAccountant | settleDailyPnL | annualized-cap-supply-base
TOTAL: 1 FINDING, 6 LEADS

### boundary
FINDING | MonetrixVault | keeperBridge | approve-residual
path: keeperBridge -> usdc.forceApprove(coreDepositWallet, amount) -> depositFor(recipient, amount, SPOT_DEX)
proof: If coreDepositWallet pulls less than amount, residual allowance remains. USDC standard + depositFor pulls full amount, unproven exploitable.
LEAD | RedeemEscrow | reclaimTo | unbacked-reclaim (downgraded: bal>=amount+totalOwed guard is sound)
LEAD | MonetrixVault | distributeYield | pull-mismatch (fee-on-transfer USDC)
LEAD | MonetrixVault | depositToHLP | unchecked-decimal-boundary
FINDING | PrecompileReader | suppliedBalance | wrong-field-decode (0x811 word-3 vs real layout, unverifiable from source)
FINDING | PrecompileReader | accountValueSigned | wrong-field-decode (0x80F word-0 vs real layout, unverifiable)
LEAD | PrecompileReader | spotBalance | length-check-insufficient
LEAD | TokenMath | spotNotionalUsdcFromPerpPx | decimals-underflow (same as math-precision F, no keyed trigger)
LEAD | TokenMath | usdcEvmToL1Wei | overflow-revert
LEAD | sUSDM | injectYield | donation-reattribution
LEAD | sUSDM | claimUnstake | escrow-solvency
LEAD | sUSDM | injectYield | unsynced-totalAssets (lastCumulativeYield dead)
LEAD | MonetrixVault | fundRedemptions | zero-amount-max
LEAD | ActionEncoder | sendSpotSend | decimal-conversion-mismatch
LEAD | MonetrixVault | emergencyRawAction | governor-arbitrary-bytes (admin-only)
LEAD | MonetrixAccountant | settleDailyPnL | cap-uses-timestamp-delta
LEAD | MonetrixVault | settle | settle-then-escrow-mint
LEAD | MonetrixConfig | foundationYieldBps | view-underflow
LEAD | sUSDM | _decimalsOffset | share-inflation-initial
TOTAL: 4 FINDING, 12 LEADS

### flow-gap
FINDING | MonetrixVault | bridgePrincipalFromL1 | cross-guarantee-principal-yield-mix
proof: outstandingL1Principal=100e6 + 10e6 yield in one L1 spot balance (110e6). redemptionShortfall()=100e6. bridgePrincipalFromL1(100e6): l1Available=110e6 passes; L1 now 10e6, outstandingL1Principal=0. 10e6 yield stranded on L1 while counted as EVM surplus.
description: Principal and yield share one L1 balance, so bridging principal can spend yield and leave the two out of step.
fix: Track L1 principal and yield as separate balances or read the L1 spot split before each bridge.
FINDING | MonetrixVault | settle | settle-then-transfer-frontrun
proof: RedeemEscrow holds 100 USDC owed 100 (shortfall 0). Vault holds 50. settle(30): shortfall_=0, available=50, cap passes. Before safeTransfer a queued claim of 100 burns USDM and RE.payOut drops RE to 0. settle sends 30 to YieldEscrow, shortfall now 100 uncovered.
description: A matured claim that pays out mid-settle lowers escrow USDC after the shortfall read, so yield receives backing redemptions need.
fix: Re-check RedeemEscrow.shortfall after transferring, or fund escrow to zero shortfall before moving yield.
FINDING | MonetrixAccountant | settleDailyPnL | annual-cap-uninitialized-config
proof: Vault holds 1 BTC spot hedge 60k USDC via L1 0x801 + 10k USDC, supply 65k, surplus +5k. removeTradeableAsset(BTC perp) -> _readL1Backing loops zero assets -> spot BTC reads 0 -> surplus = 10k-65k = -55k. L1 asset exists in both states; only config list changed.
description: Removing a whitelisted asset stops its L1 hedge balance from counting as backing, so surplus jumps without any token moving.
fix: Read hedge balances from the supplied registry, not only the config tradeableAssets loop.
FINDING | sUSDM | cooldownShares | burn-before-escrow-transfer-rate-race
proof: supply=1e6, totalAssets=1e6+1 wei dust. cooldownShares(999999) rounds assets down; 1 wei assets stay with 1 share. Second cooldownShares(1) -> convertToAssets(1)=0 -> reverts "zero assets", last share cannot exit; dust locked.
description: Rounding on the last shares makes convertToAssets return zero, so a holder cannot cooldown the final share.
fix: Allow cooldownShares to take assets==0 by burning the share, or round assets up in this path.
LEAD | sUSDM | injectYield | yield-manipulates-pending-rate
LEAD | MonetrixVault | distributeYield | bps-sum-drains-foundation
TOTAL: 4 FINDING, 2 LEADS
