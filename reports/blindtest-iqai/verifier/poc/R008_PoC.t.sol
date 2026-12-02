// PoC attempt for finding R008 ("moveLiquidity sends all currency to agent, zero to factory").
//
// ============================ OUTCOME: NOT VERIFIABLE AS WRITTEN ============================
//
// The claimed harm of R008 is that LiquidityManager.moveLiquidity() at src/LiquidityManager.sol:124
// sends the currency-token balance to `agent` instead of to `owner` (the AgentFactory):
//
//     src/LiquidityManager.sol:123  agentToken.safeTransfer(address(agent), agentToken.balanceOf(address(this)));
//     src/LiquidityManager.sol:124  currencyToken.safeTransfer(address(agent), currencyToken.balanceOf(address(this)));
//
// READ THE CONTROL FLOW OF moveLiquidity() (src/LiquidityManager.sol:103-128):
//
//     113  bootstrapPool.kill();                                          // sweeps pool balances to THIS manager
//     116  currencyAmount = currencyToken.balanceOf(address(this));      //  == the currency the finding cares about
//     117  liquidityAmount = currencyAmount * 1e18 / price;
//     120  IFraxswapPair fraxswapPair = addLiquidityToFraxswap(...);     // <-- UNCONDITIONAL, reverts offline
//     123  agentToken.safeTransfer(agent, ...);                          // <-- the alleged harm
//     124  currencyToken.safeTransfer(agent, ...);                       // <-- the alleged harm
//
// The two transfers the finding objects to (lines 123-124) execute STRICTLY AFTER line 120. Line 120
// calls addLiquidityToFraxswap(), whose FIRST action is (src/LiquidityManager.sol:137):
//
//     fraxswapFactory.getPair(address(currencyToken), address(agentToken));
//
// `fraxswapFactory` is a COMPILE-TIME CONSTANT hardcoded to 0xE30521fe7f3bEB6Ad556887b50739d6C7CA667E6
// (src/LiquidityManager.sol:54). There is no constructor argument and no setter. Offline that address
// has no code, so getPair reverts with "call to non-contract address". The verifier rules forbid
// vm.etch / vm.store / vm.deal on a protocol contract to bypass this.
//
// Consequence: the exact currency transfer R008 describes (line 124) can NEVER be reached in this
// offline environment, because it is downstream of the Fraxswap call. The harm inherently requires
// the Fraxswap path. It cannot be proven "strictly before the first Fraxswap call" because it isn't —
// it is strictly after. Therefore the honest verdict is NOT VERIFIABLE AS WRITTEN.
//
// Separately, and independent of reachability, the finding's premise is also economically wrong:
//   - BootstrapPool.kill() (src/BootstrapPool.sol:116-121) calls _sweepFees() FIRST, which already
//     pays currencyTokenFeeEarned / agentTokenFeeEarned to `LiquidityManager(owner).owner()` ==
//     AgentFactory (src/BootstrapPool.sol:195-201). So the fees the finding says are "redirected"
//     are, by the time kill() returns, ALREADY delivered to the factory. The currency/agent mass
//     that lines 123-124 forward is the LP's principal, not the factory's fee revenue.
//
// This PoC exercises all that IS reachable offline: a real BootstrapPool, a real funder buy, the real
// bootstrapPool.kill() sweep, and then moveLiquidity() reverting at the hardcoded factory. The
// line-124 transfer is shown to be unreachable. No banned cheatcode is used.
//
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Test} from "forge-std/src/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/interfaces/IERC20.sol";

import {LiquidityManager} from "src/LiquidityManager.sol";
import {BootstrapPool} from "src/BootstrapPool.sol";

// Minimal stand-in for AgentFactory: only the getters moveLiquidity needs before line 120.
contract AgentFactoryStub {
    uint256 public targetCCYLiquidity;
    uint256 public shareToBamm;

    constructor(uint256 _target, uint256 _share) {
        targetCCYLiquidity = _target;
        shareToBamm = _share;
    }

    function setAgentStage(address, uint256) external {}
}

contract MockERC20 is ERC20 {
    constructor() ERC20("M", "M") {}

    function mint(address to, uint256 a) external {
        _mint(to, a);
    }
}

contract PoC_R008_Test is Test {
    uint256 constant INITIAL_PRICE = 0.01e18;
    uint256 constant AGENT_SUPPLY = 1_000_000e18;
    uint256 constant BOOTSTRAP_SEED = 200_000e18;
    uint256 constant FEE = 30;
    uint256 constant TARGET = 100e18;

    address user = makeAddr("user");
    address agent = makeAddr("agent");

    MockERC20 currency;
    MockERC20 agentToken;
    AgentFactoryStub factoryStub;
    LiquidityManager lm;
    BootstrapPool pool;

    function setUp() public {
        currency = new MockERC20();
        agentToken = new MockERC20();

        currency.mint(user, 1_000_000e18);
        agentToken.mint(address(this), AGENT_SUPPLY);

        factoryStub = new AgentFactoryStub(TARGET, 0);

        // owner = factoryStub (a mock AgentFactory); agent = `agent` EOA. Owner and agent are
        // constructor arguments (not hardcoded), so supplying them is legitimate deployment wiring.
        lm = new LiquidityManager(
            IERC20(address(currency)),
            IERC20(address(agentToken)),
            address(factoryStub),
            agent,
            INITIAL_PRICE,
            TARGET,
            BOOTSTRAP_SEED,
            FEE
        );

        agentToken.mint(address(lm), BOOTSTRAP_SEED);
        lm.initializeBootstrapPool();
        pool = BootstrapPool(lm.bootstrapPool());

        // Real user buy to push net currency reserve past the end-criterion (target == 100e18).
        vm.startPrank(user);
        currency.approve(address(pool), type(uint256).max);
        pool.buy(150e18);
        vm.stopPrank();

        require(!pool.killed());
    }

    /// Step 1: everything up to (and including) kill() runs. Shows the factory already received the
    /// fees via _sweepFees, and that the currency mass the finding talks about lands in the manager.
    function test_R008_kill_sweeps_fees_to_factory_then_mass_to_manager() public {
        uint256 factoryCurrencyBefore = currency.balanceOf(address(factoryStub)); // 0
        uint256 feeEarned = pool.currencyTokenFeeEarned();
        // fee = 30, so fee-in = 150e18 * 30/10000 = 0.45e18 exactly.
        assertEq(feeEarned, 0.45e18);

        // kill() requires onlyOwner == the manager.
        vm.prank(address(lm));
        pool.kill();

        // The factory (== LiquidityManager(owner).owner()) already got the full currency fee.
        assertEq(currency.balanceOf(address(factoryStub)) - factoryCurrencyBefore, 0.45e18);

        // The currency that R008 says should go to the factory now sits in the manager (where line
        // 116 reads it). It is the LP principal + the user's post-fee buy currency, NOT the fee.
        // pool held 150e18 currency; 0.45e18 went to the factory as fee; remainder swept to manager.
        assertEq(currency.balanceOf(address(lm)), 150e18 - 0.45e18);
    }

    /// Step 2: the reachability wall. moveLiquidity() reverts at the hardcoded factory address BEFORE
    /// lines 123-124. The agent receives ZERO currency — line 124 is unreachable, so the alleged harm
    /// does not occur here and cannot be made to occur without a banned vm.etch.
    function test_R008_moveLiquidity_reverts_at_hardcoded_factory_before_line124() public {
        assertEq(currency.balanceOf(agent), 0);
        assertEq(agentToken.balanceOf(agent), 0);

        // The hardcoded Fraxswap factory (src/LiquidityManager.sol:54) has no code offline.
        assertEq(address(0xE30521fe7f3bEB6Ad556887b50739d6C7CA667E6).code.length, 0);

        // Reverts at the hardcoded factory (no code) before reaching line 123/124. The revert is
        // bubbled with empty data ("call reverted ... without data"); the trace shows
        // "Revert: call to non-contract address 0xE305...".
        vm.expectRevert();
        lm.moveLiquidity();

        // Nothing was delivered to the agent: the failing call reverted atomically at line 120,
        // long before lines 123-124. The exact "harm" (currency balance forwarded to agent) is not
        // observable because it never executes.
        assertEq(currency.balanceOf(agent), 0);
        assertEq(agentToken.balanceOf(agent), 0);

        // And the pool was NOT killed (state rolled back), proving the revert is at the Fraxswap call
        // inside the same tx that would have reached line 124.
        assertEq(pool.killed(), false);
    }
}
