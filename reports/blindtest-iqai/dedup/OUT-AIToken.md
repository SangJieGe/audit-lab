## DESTINATIONS
RECORD 1 | AIToken|constructor|decimal-mismatch | LEAD
RECORD 2 | AIToken|mint|owner-mint-no-supply-cap | MERGED
RECORD 3 | AIToken|mint|owner-mint-no-supply-cap | MERGED
RECORD 4 | AIToken|mint|owner-mint-no-supply-cap | MERGED
RECORD 5 | AIToken|mint|owner-mint-no-supply-cap | MERGED

## FINDINGS


<!--F key=AIToken|mint|owner-mint-no-supply-cap conf=80 kind=FINDING agents=4-->
[80] **Uncapped owner mint lets governor dilute holders**

`AIToken.mint` · Confidence: 80

**Description**
`mint` is guarded only by `onlyOwner` and has no maximum supply. Ownership starts at the `Agent` and moves to the `TokenGovernor` when `createAgent` calls `agent.transferOwnership(governance)`. The governor must first pass a proposal, and that proposal needs the 25% quorum from `GovernorVotesQuorumFraction(4)`. When the proposal executes, the governor mints any amount to any address, so holders who do not vote lose relative voting power. The same limit also inflates the circulating supply that later quorum is measured against. This is a bounded, admin-gated governance risk with no unprivileged amplifier.

**Proof**
- `AIToken.sol:56` `function mint(address to, uint256 amount) external onlyOwner {`
- `AIToken.sol:57` `_mint(to, amount);` — no cap or `require` on supply.
- `AgentFactory.sol:100` `agent.transferOwnership(address(governance));`
- `Agent.sol:27` `AIToken public token;` and `AgentFactory.sol:94` `AIToken token = new AIToken(string.concat(_name, " by IQ"), _symbol, address(agent), address(this));` — the `Agent` is the initial owner of the token.
- `TokenGovernor.sol:55` `GovernorVotesQuorumFraction(4)` — a proposal needs 25% quorum before `mint` can execute.

**Fix**
```diff
-     function mint(address to, uint256 amount) external onlyOwner {
-         _mint(to, amount);
+     uint256 public constant MAX_SUPPLY = 1_000_000_000 * 10 ** 18;
+     function mint(address to, uint256 amount) external onlyOwner {
+         require(totalSupply() + amount <= MAX_SUPPLY, "supply cap");
+         _mint(to, amount);
```
<!--/F-->

## LEADS

<!--F key=AIToken|constructor|decimal-mismatch kind=LEAD agents=1-->

- **Claimed decimal mismatch in INITAL_SUPPLY is refuted by the source** — `AIToken.constructor` — `INITAL_SUPPLY = 100_000_000 * 10 ** 18` (`AIToken.sol:21`) assumes 18 decimals, and `AIToken` inherits `ERC20Votes`/`ERC20Permit` without overriding `decimals()`, so the ERC20 default of 18 applies and agrees. `_mint(factory, INITAL_SUPPLY)` (`AIToken.sol:39`) mints 1.0e26, far below `type(uint256).max`. UNVERIFIED: no defect found; the original agent's premise is contradicted by `AIToken.sol:21,27,39`.

<!--/F-->

## COMPLETENESS
Completeness: 2 unique (Contract, function) in raw, 2 covered in final.
