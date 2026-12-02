
## Reproduction

```
export PATH="$HOME/.foundry/bin:$PATH"
cd /tmp/p4/src
forge test --match-path 'test/poc/R00X_PoC.t.sol' --evm-version cancun -vvv
```
`--evm-version cancun` is required (OZ 5.x `mcopy`; repo pins shanghai).
PoC files must live under `test/poc/` (foundry.toml sets `test = "test"`).
