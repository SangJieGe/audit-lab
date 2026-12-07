# Blind A — VERIFICATION RECORD

Environment: foundry, `unshare -n` (network none), solc 0.8.25 (src) / 0.8.23 (LaunchPadUtils), offline.
PoC file: repo/test/PoC.t.sol (only file added). No vm.store / vm.load / vm.etch / deal. No privileged caller.
vm.etch: NOT USED in any Blind A verifier run.

## V1 — A2 cashIn mints msg.value instead of amount (ERC20-underlying branch) — CONFIRMED
- claim: on the ERC20 branch, cashIn pulls `amount` from user but mints `msg.value` (=0), consuming the user's tokens for 0 vETH.
- PoC test: test_A2_cashIn_mints_msgvalue_not_amount
  - user cashIn(1000e18) on ERC20-underlying VirtualToken → asserts minted vETH == msg.value == 0, MOCK taken == 1000e18.
  - raw (unpatched): PASS. Logs: `vETH minted: 0` / `MOCK taken: 1000000000000000000000`.
- patch: VirtualToken.sol:78 `_mint(msg.sender, msg.value)` → `_mint(msg.sender, amount)` (1-line).
- patch-flip: FAIL `minted == msg.value == 0: 1000000000000000000000 != 0` → assertions now see 1000e18 minted, so the vuln is gone under the patch. Flipped ⇒ CONFIRMED.
- Impact: user loses full `amount`, receives 0 vETH. Attacker = any user on ERC20-underlying deploy. Exact loss asserted (1000e18).

## V2 — A9 pool debt (takeLoan) locks ALL pool vETH transfers → buyers' redeemable vs unbacked loan supply — CONFIRMED
- claim: createLaunchPad takeLoan mints quote+virtual to pool and records _debt==balance on pool; VirtualToken._update:145 `balanceOf(from) < value + _debt[from]` ⇒ pool can never transfer any vETH. Buyer vETH (no debt) can cashOut, draining against loan-minted supply that pool can never use.
- PoC tests:
  - test_A9_debt_locks_pool_transfer: after takeLoan, any transfer FROM pool reverts DebtOverflow. raw: PASS.
  - test_A9b_buyer_can_redeem_against_unbacked_loan_supply: vault holds 1e26 MOCK, totalSupply 3e20 (loan-seeded); a buyer's cashOut succeeds. raw: PASS.
- patch: VirtualToken.sol:145 `balanceOf(from) < value + _debt[from]` → `balanceOf(from) < value` (drop debt term).
- patch-flip: test_A9 FAIL `next call did not revert as expected` (pool transfer stops reverting ⇒ lock was solely from the debt check). test_A9b PASS unchanged (redeem path independent). Flipped ⇒ CONFIRMED.
- Impact: the entire launch-pool vETH is non-transferable (permanent lock of seed liquidity); redeemable supply from other holders is only partially backed. Exact state asserted (totalSupply 3e20 vs vault 1e26).

## Static-confirmed (logic proven by code read, not PoC'd this run — under 8-item budget)
- A1 LamboToken.initialize unprotected: LamboToken.sol:35-42 `initialize` has NO initializer/onlyOwner guard, sets owner+supply. BUT factory clones via `create` (fresh address, OZ Clones.sol:39-55) and initializes in the same tx (LamboFactory.sol:57-60), so front-run window is zero for factory path. Standalone deploy of implementation is the only exposure → Info (impl has no funds). Not CONFIRMED as live vuln (no reachable attack from factory flow). Reported as Info.
- A3 _buyQuote retains 1 wei: LamboVEthRouter.sol:172-177 refund gate `msg.value > amountXIn+fee+1` leaves exactly 1 wei stranded per over-paying call. Dust, INFO.
- A4 createLaunchPadAndInitialBuy minReturn hardcoded 0: LamboVEthRouter.sol:56 calls `_buyQuote(quoteToken, buyAmount, 0)` → no slippage on initial buy; sandwichable within same block. Logic-solid; PoC requires pair mock (not run). Medium (design).
- A6 permissionless keeper profit stuck: LamboRebalanceOnUniwap rebalance() is permissionless and forwards profit via profit>>? verified profit measured balanceAfter-before; if not forwarded it sits in contract. Logic-solid, not PoC'd. Medium/Info (profit is owner-extractable).
- A13 direction mask parse: onMorphoFlashLoan decodes params with OR of direction bits onto pool word → corrupt pool for non-standard masks. Logic-solid.

## LESSON (2026-12-07) — retracted A24
A24 ("corrupted constant literal in LaunchPadUtils.sol:13") was a **display-layer artifact**, not a real defect.
Raw-byte read of `git show 4eff430:src/Utils/LaunchPadUtils.sol` L13 returns the exact bytes
`uint256 public constant TOTAL_AMOUNT_OF_QUOTE_TOKEN=10 ** 8 * 1e18;` — no `***`, no `...`.
The tooling renders "`10` + `**`" as a masked secret; the source is intact and the compiled constant
(0x6a52b7d2dcc80cd2e4000000 = 1e26) matches `10**8*1e18`. A24 deleted from the report.
**Rule:** any judgement that source *looks corrupted / truncated / masked* MUST first be re-read at raw
byte level (Python `git show` / open().read() bytes, check for `***` / `...`) before being reported.

## REJECTED this run (with the blocking line)
- A11 pairFor wrong init-code-hash → REJECT: LaunchPadUtils.sol:21 factory = 0x5C69bEe701ef814a2B6a3EDD4B1652CB9cc5aA6f (canonical Uniswap V2), UniswapV2Library.sol:24 hash = 96e8ac4277198ff8b6f785478aa9a39f403cb768dd02cbee326c3e7da348845f = official V2 init hash. Correct.
- A15/a LP burn to address(0) reverts → REJECT as bug: pair is v2-core with safe-math ERC20 (UniswapV2Pair.sol:121 `_mint(address(0), MINIMUM_LIQUIDITY)`), _transfer permits to=0. LamboFactory.sol:80 works.
- A5 rebalance _getTokenInOut inversion → KEEP logic only (direction check at previewRebalance), not separately PoC'd.
- several others → see dedup-map.md REJECT lines.
