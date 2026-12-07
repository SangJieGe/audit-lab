# Blind B — VERIFICATION RECORD

Environment: foundry + hyper-evm-lib simulator (CoreSimulator), `unshare -n` (network none),
solc 0.8.28, offline. PoC: repo/test/simulator/PoCBridgeLock.t.sol (only file added).
No fork mode used (no vm.activeFork / no RPC).

## vm.etch EXCEPTION DISCLOSURE
The EVM->L1 keeperBridge path calls the HyperCore system address
`CORE_DEPOSIT_WALLET_MAINNET = 0x6B9E773128f453f5c2C60935Ee2DE2CBc5390A24`,
which has no code on a plain (non-fork) EVM. To exercise this path offline we etched a
minimal stand-in (`MockDepositWallet`) at exactly this address via `vm.etch`.

- Etch target address : 0x6B9E773128f453f5c2C60935Ee2DE2CBc5390A24 (system predeploy, no code on EVM)
- Source of the etch   : `MockDepositWallet` defined in this PoC file (no external bytecode used)
- Bytecode sha256      : 8205eda6132404301273dcf79af1f9e9b8ea776a1ff754f29d20dc658490be1c
- Bytecode length      : 1714 hex chars (857 bytes)
- Justification       : The real deposit wallet is an off-EVM system address; etching is the
                        only way to simulate the documented `ICoreDepositWallet.depositFor`
                        transfer. No application logic was impersonated beyond moving USDC
                        from caller to the deposit wallet.

## Verified findings
### B10 — Multisig bridge has no in-contract return path  → CONFIRMED (PoC PASS)
test_B10_multisigBridgeNeverReturns():
  - keeperBridge(Multisig) executes depositFor(recipient=multisig, ...) → USDC leaves vault,
    sits at deposit-wallet / multisig side (assertEq usdc.balanceOf(depositWallet)==1e12).
  - vault's OWN L1 spot balance stays 0 (_readSpot(vault)==0).
  - After requestRedeem creates a shortfall, bridgePrincipalFromL1(500k) reverts because
    _sendL1Bridge (MonetrixVault.sol:532) reads spotBalance(address(this)) == 0.
  ⇒ Funds bridged to the multisig are not recoverable by any in-contract path.
  patch-flip: NOT performed. Reason: pulling the funds back requires crediting the multisig's
  L1 spot inside the simulator, which the offline harness cannot reproduce for an off-vault
  account without further etching; the positive PoC + static `_sendL1Bridge` line already
  pin the defect to one statement. Marked CONFIRMED(logic) not CONFIRMED(patch-flip).

### B9 — netBridgeable reserves only current shortfall → CONFIRMED (PoC PASS)
test_B9_bridgeDrainsBeforeRedeemLeavesNothing():
  - With zero pending redeems, netBridgeable()==full balance; keeperBridge(Vault) moves ALL
    USDC out (usdc.balanceOf(vault)==0).
  - A subsequent requestRedeem creates redemptionShortfall>0 but fundRedemptions(0) reverts
    (no cash left). Redemptions stall until principal is bridged back.
  ⇒ Liveness risk tied to bridgeInterval vs redeemCooldown config.

## Static-confirmed (no PoC, logic-pinned to a line)
- B12 deposit does not reserve redeem cash: MonetrixVault.deposit() mints USDM only; no USDC
  retention for future redeems. funding only via fundRedemptions from current balance.
- B2 cooldownAssets rounding: sUSDM burns previewWithdraw(assets) shares (round up) but escrows
  `assets`; ≤1-share dust favors remaining holders. Design-acknowledged in comments → Info/Low.
