// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Test} from "forge-std/src/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {AgentFactory} from "src/AgentFactory.sol";
import {Agent} from "src/Agent.sol";
import {AIToken} from "src/AIToken.sol";
import {LiquidityManager} from "src/LiquidityManager.sol";

contract MockERC20 is ERC20 {
    constructor() ERC20("CUR", "CUR") {}
    function mint(address to, uint256 a) external { _mint(to, a); }
}

contract DummyGovernor {
    constructor(string memory, address, address) {}
}

/// R002 verifier PoC.
///
/// The record claims an unprivileged attacker can front-run createAgent by calling
/// initializeBootstrapPool on a freshly-deployed LiquidityManager, so the factory's own
/// initializeBootstrapPool() (AgentFactory.sol:119) reverts and createAgent is griefed.
///
/// This test reproduces the exact on-chain ordering and asks: is there a window between
/// the manager's create2 deployment and initializeBootstrapPool() during which a stranger
/// could have called it first?
contract PoC_R002_Test is Test {
    MockERC20 currency;
    AgentFactory factory;
    address attacker = makeAddr("attacker");
    address creator = makeAddr("creator");

    function setUp() public {
        currency = new MockERC20();
        factory = new AgentFactory(currency, 0); // deployer == owner
        factory.setAgentBytecode(type(Agent).creationCode);
        factory.setGovenerBytecode(type(DummyGovernor).creationCode);
        factory.setLiquidityManagerBytecode(type(LiquidityManager).creationCode);
        factory.setInitialPrice(1e18);
        factory.setTargetCCYLiquidity(1_000e18);
    }

    /// Run createAgent as a normal user; then attempt the attacker's front-run AFTER the fact.
    /// If the record were correct, an attacker could have set initialized=true before the
    /// factory's line 119 call. Instead createAgent completes, and any subsequent stranger call
    /// reverts on the already-set flag — proving there is no reachable interleave window.
    function test_R002_createAgent_atomic_no_window() public {
        // Normal user, no role, pays zero creation fee.
        vm.prank(creator);
        Agent a = factory.createAgent("X", "X", "url", 0);

        LiquidityManager mgr = LiquidityManager(factory.agentManager(address(a)));

        // createAgent's line 119 already ran initializeBootstrapPool inside the SAME tx.
        assertEq(mgr.initialized(), true);

        // The attacker's would-be call is now a no-op revert; there was never a moment
        // before line 119 where an external call could land, because deployment (line 174
        // create2) and initialization (line 119) are consecutive statements in one tx.
        vm.prank(attacker);
        vm.expectRevert("BootstrapPool already initialized");
        mgr.initializeBootstrapPool();
    }
}
