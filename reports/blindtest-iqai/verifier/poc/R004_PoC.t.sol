// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Test} from "forge-std/src/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {AgentFactory} from "src/AgentFactory.sol";
import {Agent} from "src/Agent.sol";
import {TokenGovernor} from "src/TokenGovernor.sol";
import {LiquidityManager} from "src/LiquidityManager.sol";

/// @dev Plain ERC20 used as the currency token. Users are funded with vm.deal-style
///      ordinary capital; the protocol only ever receives tokens through real entry points.
contract MockERC20 is ERC20 {
    constructor() ERC20("Currency", "CCY") {}
    function mint(address to, uint256 a) external { _mint(to, a); }
}

/**
 * Finding R004 claim (target repo /tmp/p4/src):
 *   "Failed stage authorization returns success and BREAKS liquidity migration."
 *   Premise: moveLiquidity() -> AgentFactory.setAgentStage(agent,1) is called with
 *   msg.sender == the LiquidityManager, which the record claims is NOT agentManager[agent]
 *   and NOT owner(), so the stage-1 write is skipped => agent never reaches stage 1.
 *
 * This PoC exercises the REAL AgentFactory + REAL Agent + REAL LiquidityManager wiring
 * produced by createAgent(), and simulates the EXACT final call of moveLiquidity()
 * (LiquidityManager.sol:127) with msg.sender == the deployed manager address.
 */
contract PoC_R004_Test is Test {
    MockERC20 currency;
    AgentFactory factory;
    Agent agent;
    address manager;

    address user = makeAddr("user");
    address attacker = makeAddr("attacker");

    function setUp() public {
        currency = new MockERC20();

        // Deploy the real factory. Foundry test contract (address(this)) is owner.
        factory = new AgentFactory(currency, 0);

        // Operational setup by the owner — legitimate factory configuration.
        factory.setAgentBytecode(type(Agent).creationCode);
        factory.setGovenerBytecode(type(TokenGovernor).creationCode);
        factory.setLiquidityManagerBytecode(type(LiquidityManager).creationCode);
        factory.setTargetCCYLiquidity(0); // disable end-criterion gate relevance; not needed here
        factory.setInitialPrice(1e18);
        factory.setTradingFee(100);
        factory.setMintToDAO(0);
        factory.setMintToAgent(0);

        // A normal user creates an agent with an initial buy.
        currency.mint(user, 1_000e18);
        vm.startPrank(user);
        currency.approve(address(factory), type(uint256).max);
        agent = factory.createAgent("AI", "AI", "uri", 100e18);
        vm.stopPrank();

        manager = factory.agentManager(address(agent));
        assertTrue(manager != address(0));
    }

    /// PREMISE CHECK: the record says the manager is not agentManager[agent].
    /// The code (AgentFactory.sol:179) sets agentManager[_agent] = address(_manager).
    function test_premise_managerIsAgentManager() public view {
        assertEq(manager, factory.agentManager(address(agent)));
    }

    /// IMPACT CLAIM #1 (record: "migration never completes, agent never reaches stage 1").
    /// Simulate the EXACT final line of moveLiquidity(): the manager calls
    /// setAgentStage(agent, 1). We prank as the real manager address (which IS
    /// agentManager[agent]) — no extra privilege is invented; this is precisely what
    /// the contract at LiquidityManager.sol:127 does on its own behalf.
    function test_migrationPathSetsStageTo1() public {
        assertEq(agent.stage(), 0);
        vm.prank(manager);
        factory.setAgentStage(address(agent), 1);
        // If the record were right, this would stay 0 (silent skip). It does not:
        assertEq(agent.stage(), 1);
    }

    /// IMPACT CLAIM #2 (record: "any external caller gets silent success and changes nothing").
    /// An unprivileged attacker calling setAgentStage with stage 1 (and with arbitrary 999)
    /// performs NO state transition: stage stays exactly 0. Nothing of value moves or wedges.
    function test_unprivilegedSilentNoOp() public {
        assertEq(agent.stage(), 0);

        vm.prank(attacker);
        factory.setAgentStage(address(agent), 1); // returns successfully, writes nothing
        assertEq(agent.stage(), 0);

        vm.prank(attacker);
        factory.setAgentStage(address(agent), 999); // arbitrary value, still writes nothing
        assertEq(agent.stage(), 0);

        // No funds moved: attacker gained nothing, agent still holds its tokens as before.
        assertEq(currency.balanceOf(attacker), 0);
    }
}
