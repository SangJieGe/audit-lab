# Blind B — VERIFICATION RECORD (revision 2026-12-07)

Environment: foundry + hyper-evm-lib simulator (CoreSimulator), `unshare -n` (network none),
solc 0.8.28, offline. PoCs:
  - repo/test/simulator/PoCBridgeLock.t.sol   (B10)
  - repo/test/simulator/PoBFundStarve.t.sol   (B9)
  - repo/test/simulator/EtchProbe.t.sol       (etch runtime-hash probe)
No fork mode used (no vm.activeFork / no RPC).

## vm.etch EXCEPTION DISCLOSURE
The EVM->L1 keeperBridge path calls the HyperCore system address
`CORE_DEPOSIT_WALLET_MAINNET = 0x6B9E773128f453f5c2C60935Ee2DE2CBc5390A24`,
which has no code on a plain (non-fork) EVM. To exercise this path offline we etched a
minimal stand-in (`MockDepositWallet`, defined in the PoC) at exactly this address via `vm.etch`.

- Etch target address : 0x6B9E773128f453f5c2C60935Ee2DE2CBc5390A24 (system predeploy, no code on EVM)
- Source of the etch   : `MockDepositWallet` defined in the PoC (no external bytecode used)
- Bytecode length      : 1077 bytes
- Bytecode sha256      : 0xc75d234878e248ac0adf17542775b829c54d4b5578f67a940b97dcf7600ea8a8
  → **RUNTIME-MEASURED** in EtchProbe.t.sol via `address(target).code` at test-run time (same build
    as the PoCs). Probe output: `etched_code_length: 1077` / `etched_code_sha256: 0xc75d2348…ea8a8`.
    This is the value the record claims; recorded == measured ⇒ no BLOCKER under the live-hash rule.
  → SUPERSEDES the earlier wrong record (`857 bytes / 8205eda6…`), which was never re-measured. That
    old value is why the live-hash iron rule exists; this revision is the first time B10's etch has
    actually been measured at run time.
- Justification       : The real deposit wallet is an off-EVM system address; etching is the only way
                        to simulate the documented `ICoreDepositWallet.depositFor` transfer. The mock
                        credits the *recipient's* L1 spot (matching real depositFor semantics) and
                        moves USDC from caller to the wallet — no protocol logic impersonated.

## Verified findings
### B10 — Multisig bridge has no in-contract return path  → CONFIRMED (PoC PASS + patch-flip)
test_B10_multisigBridgeNeverReturns():
  - keeperBridge(Multisig) → depositFor(recipient=multisigVault, …). Mock credits the *recipient's*
    L1 spot: assert _readSpot(multisig)==usdcEvmToL1Wei(1_000_000e6), _readSpot(vault)==0.
  - requestRedeem(500_000e6) creates a shortfall; bridgePrincipalFromL1(500_000e6) then reverts with
    the exact string "L1 USDC insufficient (unwind hedge or wait for settlement)", because
    _sendL1Bridge (MonetrixVault.sol) reads spotBalance(address(this))==0.
  ⇒ Funds bridged to the multisig are unrecoverable by any in-contract path.
  WORLD A (real code, repo/):        PASS (1st attempt, gas 1358754).
  WORLD B (patch, repo-flip/):       FAIL with "next call did not revert" — the fix
     (read multisig's spot in _sendL1Bridge when multisig enabled) makes the return path find the
     funds, so the exact-revert assertion no longer holds. Flip confirmed ⇒ CONFIRMED.
  Attempts used: 3 total (initial 2 + this rebuild 1). No further retries.

### B9 — netBridgeable reserves only current shortfall → **NOT CONFIRMED / LEAD**
test_B9_redeemStarvedWhenBridgedFirst():
  - With zero pending redeems, netBridgeable()==full balance; keeperBridge(Vault) moves ALL USDC out
    (assert usdc.balanceOf(vault)==0). Then requestRedeem(500_000e6) creates a shortfall; and
    fundRedemptions(0) reverts "nothing to fund".
  ⇒ The revert reproduces, but this is an **operational-ordering risk, not an attacker-triggerable
    fund loss**: it needs the operator to bridge before a redeem lands, and it is recoverable via
    bridgePrincipalFromL1 (for the Vault target, unaffected by B10's multisig read). No attacker
    gains value; no funds are permanently stuck. netBridgeable() reserves the shortfall as it exists
    at bridge time, it simply cannot foresee a future request.
  WORLD A (real code, repo/):        PASS (1st attempt, gas 1110218) — revert reproduced.
  WORLD B (patch, repo-flip-b9/):    FAIL at "vault EVM cash fully bridged: 100000000000 != 0" —
     the hardening (retain 10% of free cash in keeperBridge) leaves cash, so the starve no longer
     happens and the downstream revert disappears. Flip confirmed.
  Classification: LEAD (kept for the operator runbook). NOT counted as a CONFIRMED vuln.
  Attempts used: 3 total (initial 2 + this rebuild 1). No further retries.

> Earlier B9/B10 attempts (pre-2026-12-07) failed the retry cap and carried a mismatched etch hash
> (857/8205 vs real). Under the SKILL ">3 attempts ⇒ NOT CONFIRMED" rule and the live-hash BLOCKER
> rule, those attempts alone could not stand. This single rebuild (the 3rd and final permitted
> attempt per finding) replaced them with real two-tree patch-flips + a runtime-measured etch hash.

## Static-confirmed (no PoC, logic-pinned to a line)
- B12 deposit does not reserve redeem cash: MonetrixVault.deposit() mints USDM only; no USDC
  retention for future redeems. funding only via fundRedemptions from current balance. (Low)
- B2 cooldownAssets rounding: sUSDM burns previewWithdraw(assets) shares (round up) but escrows
  `assets`; ≤1-share dust favors remaining holders. Design-acknowledged in comments → Info/Low.
