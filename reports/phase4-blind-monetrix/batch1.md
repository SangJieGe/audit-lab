# Blind B — 2026-04-monetrix — RAW agent outputs

Repo: code-423n4/2026-04-monetrix @ 3d94be1361ca01d959f9165a78f0d75c5657fe3e
Bundle: bundle/ (scope.txt 20 files + src/). No dataset answers exist for this project.
Agents: 12 hacking-agents, toolsets=['file'] only, 4 batches x 3.

## Batch 1 (access-control, execution-trace, math-precision)

### access-control
FINDING | contract: MonetrixVault | function: emergencyRawAction | bug_class: pause-bypass-privileged | group_key: MonetrixVault | emergencyRawAction | pause-bypass
path: GOVERNOR (24h timelock) → emergencyRawAction(anyBytes) → CoreWriter.sendRawAction → Vault's L1 account executes any HyperCore action (order, send, vault-withdraw) even while both pause flags are set
proof: emergencyRawAction (MonetrixVault.sol:1630) has only onlyGovernor; comment at 1626 states it intentionally skips both pauses. data is fully caller-chosen. A malicious/compromised governor can move the Vault's entire L1 balance bypassing whenNotPaused/whenOperatorNotPaused that gate every other outflow. keeperBridge (1384) and settle (1525) carry whenNotPaused whenOperatorNotPaused; emergencyRawAction carries neither.
description: The governor can send any raw HyperCore action from the vault account while both pause flags are set.
fix: Restrict emergencyRawAction to an allow-list of recovery actions, or require the guardian to unpause first.

LEAD | contract: MonetrixVault | function: setRedeemEscrow | bug_class: repointable-trust-target | group_key: MonetrixVault | setRedeemEscrow | repointable
code_smells: setRedeemEscrow, setYieldEscrow, setAccountant are onlyGovernor but unconditional and repeatable, unlike one-time USDM.setVault/sUSDM.setVault.
description: The governor can repoint escrow and accountant addresses at any time; no non-governor path found.

LEAD | contract: sUSDM | function: setEscrow | bug_class: infinite-allowance-to-escrow | group_key: sUSDM | setEscrow | allowance
code_smells: setEscrow grants type(uint256).max USDM allowance to the escrow. Escrow is immutable + onlySUSDM, spendable only via sUSDMEscrow.deposit.
description: The approval is scoped to a non-upgradeable escrow; no route for another caller to spend it.

LEAD | contract: MonetrixAccessController | function: initialize | bug_class: residual-admin-not-renounced | group_key: MonetrixAccessController | initialize | admin
code_smells: initialize grants DEFAULT_ADMIN_ROLE to admin (deployer EOA in bootstrap). No on-chain enforcement that the deployer renounces; _authorizeUpgrade is onlyRole(DEFAULT_ADMIN_ROLE).
description: A deployer that never renounces keeps upgrade rights over the whole ACL.

LEAD | contract: InsuranceFund | function: deposit | bug_class: unguarded-open-deposit | group_key: InsuranceFund | deposit | open
code_smells: deposit is unguarded; withdraw is onlyGovernor to any to. Donations inflate totalDeposited; cosmetic.
description: Open deposit only lets anyone add funds; no path lets a depositor remove them.

### execution-trace
FINDING | contract: MonetrixVault | function: _sendL1Bridge | bug_class: stale-read-source-mismatch | group_key: MonetrixVault | _sendL1Bridge | stale-read-source-mismatch
path: bridgePrincipalFromL1/bridgeYieldFromL1 → _sendL1Bridge → reads spot + supplied(0x811) → forwards ACTION_SEND_ASSET which spends spot only
proof: pmEnabled=true; L1 spot USDC = 0, supplied(0x811) USDC = 1_000e6. l1Available = spotBalance.total(0) + suppliedBalance(1_000e6) = 1_000e6; guard l1Available >= usdcEvmToL1Wei(amount) passes. sendBridgeToL1 emits ACTION_SEND_ASSET which moves spot USDC on L1. Spot balance is 0, supplied USDC is not a spot balance, so L1 silently drops. outstandingL1Principal -= amount and PrincipalBridgedFromL1 still fire, so the Vault believes principal returned while no USDC reaches EVM.
assumption: the guard assumes SEND_ASSET draws from the same balance the guard sums (spot + 0x811 supplied), but the action only spends spot.
description: The bridge guard counts supplied USDC, but the L1 send action spends only spot USDC, so the bridge reports a return that never arrives.
fix: Compare the bridge amount against spot balance only, or unwind the supplied position before sending.

FINDING | contract: MonetrixVault | function: distributeYield | bug_class: cap-blocks-distribution | group_key: MonetrixVault | distributeYield | cap-blocks-distribution
path: distributeYield → totalYield = yieldEscrow.balance() → userShare = totalYield*userYieldBps/10000 → injectYield requires userShare ≤ maxYieldPerInjection → revert
proof: YieldEscrow holds 15_000_000e6 USDC, userYieldBps=7000 → userShare = 10_500_000e6. sUSDM.injectYield has require(usdmAmount <= config.maxYieldPerInjection()) with default 1_000_000e6 → reverts. The whole distributeYield tx reverts; operator cannot distribute a smaller slice because totalYield is read from the full escrow balance and never parameterized.
assumption: every distribution's user share stays under the per-injection cap, but the function pulls and splits the entire escrow balance at once.
description: distributeYield splits the whole escrow balance in one call, so a user share above maxYieldPerInjection reverts the entire distribution for every caller.
fix: Let the caller pass an amount, or split the user share across several injectYield calls in the same transaction.

LEAD | contract: MonetrixVault | function: claimRedeem | bug_class: pause-blocks-claim | group_key: MonetrixVault | claimRedeem | pause-blocks-claim
code_smells: claimRedeem calls usdm.burn(amount); USDM._update is whenNotPaused. A GUARDIAN pause of USDM stops every pending claim; Vault holds USDM, escrow holds USDC, user can take neither.
description: A guardian pause of USDM also stops every claimRedeem.

LEAD | contract: MonetrixAccountant | function: settleDailyPnL | bug_class: cap-uses-raw-supply | group_key: MonetrixAccountant | settleDailyPnL | cap-uses-raw-supply
code_smells: Gate 4 cap = usdm.totalSupply() * maxAnnualYieldBps * elapsed / (10000*365 days). totalSupply includes USDM parked in Vault for pending redemptions and inside sUSDM; Gate 3 uses surplus() instead.
description: Gate 4 scales its cap by total USDM supply, which counts USDM held in the Vault for redemptions.

LEAD | contract: sUSDM | function: cooldownShares | bug_class: rate-snapshot-mismatch | group_key: sUSDM | cooldownShares | rate-snapshot-mismatch
code_smells: cooldownShares/cooldownAssets store exchangeRate at request time but pay a fixed usdmAmount = convertToAssets(shares). injectYield later raises totalAssets for remaining holders.
description: The unstake request snapshots the rate but pays a fixed amount; injection between request and claim changes payout relative to recorded rate.

LEAD | contract: MonetrixVault | function: bridgePrincipalFromL1 | bug_class: outstanding-principal-underflow-gap | group_key: MonetrixVault | bridgePrincipalFromL1 | underflow-gap
code_smells: bridgePrincipalFromL1 decrements outstandingL1Principal before _sendL1Bridge; tracked principal can drift from real L1 spot cash.
description: The principal counter is updated from the EVM bridge amount alone, so it can diverge from real L1 spot USDC.

### math-precision
FINDING | contract: TokenMath | function: spotNotionalUsdcFromPerpPx | bug_class: reverting-require-dos | group_key: TokenMath | spotNotionalUsdcFromPerpPx | reverting-require-dos
path: whitelisted hedge token with weiDecimals < perpSzDecimals → Accountant._readL1Backing → spotNotionalUsdcFromPerp → spotNotionalUsdcFromPerpPx(require weiDecimals >= perpSzDecimals) reverts → totalBackingSigned/surplus/settle revert
proof: require(weiDecimals >= perpSzDecimals, "TokenMath: invalid decimals"). If a tradeable asset has weiDecimals=8 and the paired perp has szDecimals=9, 8 < 9. _readL1Backing iterates every tradeable asset, so one entry makes totalBackingSigned() revert for the whole account. settleDailyPnL, surplus, distributableSurplus all revert.
description: Accountant reads every tradeable asset, so one asset with smaller weiDecimals than its perp szDecimals makes all backing reads revert.
fix: Clamp the exponent to zero instead of reverting, or reject such assets in MonetrixConfig._addAsset.

LEAD | contract: PrecompileReader | function: spotNotionalUsdcFromPerp | bug_class: truncation-direction | group_key: PrecompileReader | spotNotionalUsdcFromPerp | truncation-direction
code_smells: spotNotionalUsdcFromPerpPx floor-divides; tiny balances value to zero.
description: The perp-oracle notional floors to zero for tiny balances and undercounts backing.

LEAD | contract: TokenMath | function: spotNotionalUsdcFromSpotPx | bug_class: decimals-mismatch | group_key: TokenMath | spotNotionalUsdcFromSpotPx | decimals-mismatch
code_smells: spotNotionalUsdcFromSpotPx uses exponent weiDecimals + 2 for 0x808; dead code, no caller in scope.
description: The spot-price notional helper is dead code that assumes a 0x808 scaling I cannot confirm.
TOTAL: 1 FINDING, 2 LEADS
