# Blind B — dedup map (every raw entry gets exactly one disposition)

Raw total: 31 FINDING + 73 LEAD = 104 entries across batch1-4.
Dispositions: KEEP / MERGE:<Bk> / REJECT:<code-line> / LEAD-DROP / DUP-WITHIN-AGENT

## Core candidates (survivors after assembly)
B1 | MonetrixVault.distributeYield | foundation-eats-user-share-when-empty-supply
    code: MonetrixVault.sol:388-393  userShare=0 when susdm.totalSupply()==0; foundationShare = totalYield - userShare - insuranceShare → foundation gets the user share.
    VERDICT: KEEP (real, but by-design reroute; economic impact = stakers absent so nobody to receive — severity Low/Info, no theft from an existing staker). Source: fp-F3, es-F3(dup), econf-empty-vault.

B2 | sUSDM.cooldownAssets | burn-shares-rounded-up-pay-assets
    code: sUSDM.sol:193,201,203  shares=previewWithdraw(assets) rounds UP; _burn(shares); escrow.deposit(assets).
    VERDICT: KEEP Low (value leak ≤1 share unit per call to remaining holders; not an independent attacker profit channel since attacker is also a holder). Source: ms-F4, ng? , periph-L, econf-F1.

B3 | RedeemEscrow.payOut | totalOwed-sub-no-per-request-check
    code: RedeemEscrow.payOut `totalOwed -= amount` with only balance>=amount guard; Vault.claimRedeem deletes request before payOut.
    VERDICT: NEEDS verifier — correctness hinges on whether totalOwed can ever be < amount (addObligation/payOut pairing). Source: fp-F7, periph-F2, es-F(payout).

B4 | ActionEncoder.sendSpotSend | 6dp-vs-8dp-unit-mismatch
    code: ActionEncoder.sendSpotSend scales amount*100 via usdcEvmToL1Wei; siblings take raw L1 8dp.
    VERDICT: KEEP (Medium) — integration footgun, caller passes wrong unit → 100x. Source: periph-F1.

B5 | MonetrixVault.distributeYield | accounting-vs-transfer double-count
    code: settle moves USDC to YieldEscrow (excluded from totalBackingSigned L118); distributeYield mints userShare USDM → supply up, backing unchanged.
    VERDICT: MERGE into B6 (settle/surplus family) — same root: yield USDC excluded from backing while USDM minted.

B6 | MonetrixAccountant.settleDailyPnL | surplus-ignores-prior-settlements (re-declare yield)
    code: totalSettledYield+= but surplus()=totalBackingSigned()-totalSupply, no subtraction of settled. BUT settle transfers USDC out of Vault → totalBackingSigned drops by proposedYield at settle time.
    VERDICT: REJECT as stated — settle() Vault.sol:373 `usdc.safeTransfer(yieldEscrow, proposedYield)` removes the USDC from Vault balance, and totalBackingSigned reads usdc.balanceOf(vault) only (Accountant.sol:119), so surplus already falls by proposedYield. Re-declaring the same yield would fail Gate 3 (proposedYield<=distributableSurplus). The "double count" requires a path that returns USDC to Vault without minting — none on the settle path. Source: tg-F1, es-F2.

B7 | MonetrixVault.distributeYield | fee-recipient-repoint (governor swaps foundation after accrual)
    code: distributeYield reads config.foundation() at L409 / insuranceFund at L402 at pull time; no accrual checkpoint.
    VERDICT: KEEP (Info/Admin) — governor-trusted repoint of accrued yield. Source: tg-F2.

B8 | sUSDM.injectYield | cooldown-holder-misses-yield (rate rises after cooldown snapshot)
    code: cooldownShares freezes assets=convertToAssets at old rate; injectYield raises totalAssets → remaining holders gain, in-cooldown holder fixed.
    VERDICT: KEEP (Low) — standard ERC4626 cooldown design tradeoff; real but expected. Source: tg-F3.

B9 | MonetrixVault.netBridgeable | bridge-leaves-nothing-for-redemption
    code: netBridgeable sends vault cash above shortfall to L1; new requestRedeem after bridge → shortfall, but claimRedeem needs escrow USDC funded by fundRedemptions from vaultBal which is 0.
    VERDICT: NEEDS verifier — depends on keeperBridge interval vs redeemCooldown + fundRedemptions path. Source: tg-F4.

B10| MonetrixVault.setMultisigVaultEnabled | principal-on-multisig-unrecoverable
    code: keeperBridge += outstandingL1Principal regardless of recipient (multisigVault or vault); bridgePrincipalFromL1 checks spotBalance(address(this)).
    VERDICT: NEEDS verifier (Medium) — governor/operator operational lock; verify bridgePrincipalFromL1 destination check. Source: tg-F5.

B11| sUSDM.injectYield | deposit-side-no-cooldown captures fresh yield (sandwich)
    code: sUSDM.deposit credits shares at totalAssets/totalSupply with no timelock; settlement periodic.
    VERDICT: MERGE into B8 (cooldown/yield-timing family).

B12| MonetrixVault.deposit | mints-1:1-ignoring-shortfall
    code: deposit mints USDM 1:1; ignores redeemEscrow.shortfall().
    VERDICT: KEEP (Medium) — new depositor's USDC can fund older redeems. Verify: does deposit reserve shortfall? Source: fp-F1.

## Numeric / math candidates
B13| numerical-gap.distributeYield | cap-scale-mismatch (userShare vs maxYieldPerInjection)
    code: injectYield require usdmAmount<=config.maxYieldPerInjection (sUSDM.sol:236); distributeYield userShare = totalYield*userYieldBps/1e4; if userShare>cap injectYield reverts the whole distribution.
    VERDICT: KEEP Low — DoS on large settlements; falls out when cap configured sanely. Source: ng-F1.

## Lead-only (kept as informational, not scored)
LEAD-DROP list (verified benign / unproven): suppliedBalance-fixed-index, evmToL1Wei-int8-exponent, _addAsset-pair-dedup, totalBackingSigned-same-block-oracle, zero-acl-brick, unbounded-reason, tif-unchecked, reclaimTo-capacity, tvl-cap-supply, cooldown-cast-uint64, cooldownShares-donation, withdrawFromHLP-oracle-lag, fundRedemptions-partial, executeHedge-slippage, insuranceFund-fee-on-transfer(USDC no fee), sUSDMEscrow-shared-pool, closeHedge-registry-not-mirrored, setMultisigVaultEnabled-missing-emit, supplyToBlp-truncation, spotNotional-floor, yieldShortfall-scale, settle-elapsed-cap, bridgeYieldFromL1-unbounded.
