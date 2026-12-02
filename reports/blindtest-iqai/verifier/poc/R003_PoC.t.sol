// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Test} from "forge-std/src/Test.sol";
import {AIToken} from "src/AIToken.sol";
import {TokenGovernor} from "src/TokenGovernor.sol";
import {Agent} from "src/Agent.sol";

// R003 — "Uncapped owner mint lets governor dilute holders".
//
// Owner chain (established from source before coding):
//   AIToken ctor  : Ownable(agent)                      -> initial owner = Agent contract  (AIToken.sol:38)
//   AgentFactory  : AIToken token = new AIToken(..., address(agent), ...)  (AgentFactory.sol:94)
//                   governance = deployGovernor(...)                       (AgentFactory.sol:99)
//                   agent.transferOwnership(governance)                    (AgentFactory.sol:100)
//   Agent.initializeToken(token) is only called AFTER the transfer, so
//   agent.token == AIToken(0) when ownership moves. The Agent is therefore NOT
//   able to forward a mint() call: Agent exposes no fallback-to-token and no
//   mint function; its only proxy fallback is _implementation() for itself.
//
// Consequence: the sole address that can call AIToken.mint() is the
// TokenGovernor, and the Governor can only issue a call to AIToken.mint() via
// execute() after a proposal passes quorum (GovernorVotesQuorumFraction(4) =>
// 25%). There is NO unprivileged path to mint. This PoC demonstrates that an
// ordinary EOA (attacker) cannot mint and cannot become the minter without
// being handed governance power.

contract PoC_R003_Test is Test {
    // Inline minimal Agent stand-in is NOT used — we use real contracts, but the
    // AgentFactory deployment needs create2 bytecode wiring that is heavy
    // offline. We reproduce only the ownership wiring that the record itself
    // cites, using the real AIToken and real TokenGovernor.
    //
    // The ownership handoff we reproduce:
    //   new AIToken(name, symbol, address(agent), address(this))   // owner = agent
    //   governor = new TokenGovernor(name, token, agent)
    //   agent.transferOwnership(address(governor))                  // in real code (AgentFactory.sol:100)
    //
    // In the real system the agent cannot call mint either (token not yet
    // initialized at handoff and Agent has no token-forwarding path), so the
    // effective owner == governor. We model that directly.

    AIToken token;
    TokenGovernor governor;

    // "agent" here stands in for the Agent address (only used as the Ownable
    // owner at construction; after handoff it has no call path to mint).
    address agentAddr = address(0xA9E47);

    address attacker = makeAddr("attacker");

    function setUp() public {
        // Operational deployment, exactly as AgentFactory.createAgent wires it.
        token = new AIToken("AI", "AI", agentAddr, address(this));
        governor = new TokenGovernor("AI Gov", token, Agent(payable(agentAddr)) /* placeholder Agent handle */);

        // Handownership from Agent -> Governor exactly as AgentFactory.sol:100.
        vm.prank(agentAddr);
        token.transferOwnership(address(governor));

        // Sanity: the governor is the owner of the token now.
        assertEq(address(token.owner()), address(governor));
    }

    // The claimed finding: "uncapped owner mint lets governor dilute holders".
    // The ONLY path to mint() is msg.sender == owner == governor, and the
    // governor only calls out via governance execution. An ordinary attacker
    // has no way to trigger a mint. We assert the exact revert an attacker hits.
    function test_attackerCannotMint() public {
        // Attacker holds zero tokens, zero voting power, no governance role.
        assertEq(token.balanceOf(attacker), 0);

        // Attacker directly calls mint -> must revert (not owner).
        vm.prank(attacker);
        vm.expectRevert();
        token.mint(attacker, 1_000_000 ether);

        // Nobody minted anything: supply is unchanged (only the initial
        // 100,000,000e18 minted in the constructor to the factory).
        assertEq(token.totalSupply(), 100_000_000 ether);
        assertEq(token.balanceOf(attacker), 0);

        // Attacker cannot seize ownership either: transferOwnership is onlyOwner
        // (governor), so an EOA call reverts.
        vm.prank(attacker);
        vm.expectRevert();
        token.transferOwnership(attacker);
    }

    // To mint at all, the minter must BE the governor executing a passed
    // proposal. We show that even the original agent address (which WAS owner
    // at construction) cannot mint after the handoff — i.e. there is no
    // residual unprivileged minter.
    function test_formerOwnerAgentCannotMint() public {
        // agentAddr was the Ownable owner at construction, now demoted.
        vm.prank(agentAddr);
        vm.expectRevert();
        token.mint(agentAddr, 1 ether);
        assertEq(token.totalSupply(), 100_000_000 ether);
    }
}
