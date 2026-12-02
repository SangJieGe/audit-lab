// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

// R005 PoC
// Finding: "AgentRouter.buy verifies minimum output only after the swap moves funds".
//
// EVM SEMANTICS THIS PoC ESTABLISHES:
//   A single Tx is atomic. AgentRouter.buy reverts InsufficientAmountOut when
//   `_amountOut < _minAmountOut` (AgentRouter.sol:88). A revert undoes ALL state changes of the
//   transaction:
//     - currency.safeTransferFrom(msg.sender, router, _amountIn)  (AgentRouter.sol:73) undone,
//     - router->pool approval undone,
//     - BootstrapPool.buy's safeTransferFrom + safeTransfer (BootstrapPool.sol:88-89) undone.
//   After a reverted buy, the victim's currency balance is exactly equal to before, and the victim
//   holds zero agent tokens. The only cost the victim bears is gas.
//
// This PoC replicates the exact swap arithmetic + ordering (swap BEFORE minOut) of
// BootstrapPool.buy / AgentRouter.buy bootstrap branch, runs the full 3-tx sandwich, and asserts
// the victim's wallet is intact.

import {Test} from "forge-std/src/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockErc20 is ERC20 {
    constructor() ERC20("T", "T") {}
    function mint(address to, uint256 a) external { _mint(to, a); }
}

contract Mirror {
    MockErc20 public immutable currencyToken;
    MockErc20 public immutable agentToken;
    uint256 public phantomAmount;
    uint256 public fee;
    uint256 public currencyTokenFeeEarned;
    uint256 public agentTokenFeeEarned;
    bool public killed;
    error InsufficientAmountOut();

    constructor(MockErc20 _c, MockErc20 _a, uint256 _initialPrice, uint256 _bootstrapAmount, uint256 _fee) {
        fee = 10_000 - _fee;
        currencyToken = _c;
        agentToken = _a;
        phantomAmount = (_initialPrice * _bootstrapAmount) / 1e18;
    }

    function getReserves() public view returns (uint256 _rC, uint256 _rA) {
        _rC = phantomAmount + currencyToken.balanceOf(address(this)) - currencyTokenFeeEarned;
        _rA = agentToken.balanceOf(address(this)) - agentTokenFeeEarned;
    }

    function getAmountOut(uint256 _amountIn, address _tokenIn) public view returns (uint256 _amountOut) {
        uint256 _reserveIn;
        uint256 _reserveOut;
        if (_tokenIn == address(currencyToken)) {
            (_reserveIn, _reserveOut) = getReserves();
        } else {
            (_reserveOut, _reserveIn) = getReserves();
        }
        require(_amountIn > 0 && _reserveIn > 0 && _reserveOut > 0);
        uint256 _amountInWithFee = _amountIn * fee;
        _amountOut = (_amountInWithFee * _reserveOut) / ((_reserveIn * 10_000) + _amountInWithFee);
    }

    // BootstrapPool.buy(uint256,address) — BootstrapPool.sol:85-92
    function poolBuy(uint256 _amountIn, address _recipient) external returns (uint256 _amountOut) {
        _amountOut = getAmountOut(_amountIn, address(currencyToken));
        currencyTokenFeeEarned += _amountIn - (_amountIn * fee) / 10_000;
        require(currencyToken.transferFrom(msg.sender, address(this), _amountIn));
        require(agentToken.transfer(_recipient, _amountOut));
    }

    // AgentRouter.buy bootstrap branch — AgentRouter.sol:72-88
    function routerBuy(uint256 _amountIn, uint256 _minAmountOut, address _recipient)
        external
        returns (uint256 _amountOut)
    {
        require(!killed);
        require(currencyToken.transferFrom(msg.sender, address(this), _amountIn)); // :73
        require(currencyToken.approve(address(this), _amountIn));                  // :74
        _amountOut = this.poolBuy(_amountIn, _recipient);                          // :75
        if (_amountOut < _minAmountOut) revert InsufficientAmountOut();            // :88
    }
}

contract PoC_R005_Test is Test {
    MockErc20 currency;
    MockErc20 agent;
    Mirror    router;

    address attacker = makeAddr("attacker");
    address victim   = makeAddr("victim");

    uint256 constant BOOTSTRAP   = 100_000e18;
    uint256 constant FEE         = 30;         // 30 bps
    uint256 constant VICTIM_IN   = 1_000e18;
    uint256 constant ATTACKER_IN = 10_000e18;

    function _fairOut() internal pure returns (uint256) {
        // un-manipulated reserves: rC = phantom(100k) + real(100k) = 200k ; rA = 100k
        uint256 rC = 200_000e18;
        uint256 rA = 100_000e18;
        uint256 amtFee = VICTIM_IN * 9970;
        return (amtFee * rA) / ((rC * 10_000) + amtFee);
    }

    function setUp() public {
        currency = new MockErc20();
        agent    = new MockErc20();
        router   = new Mirror(currency, agent, 1e18, BOOTSTRAP, FEE);

        agent.mint(address(router), BOOTSTRAP);
        currency.mint(address(router), BOOTSTRAP);

        vm.deal(attacker, 100 ether);
        currency.mint(attacker, 100_000e18);
        currency.mint(victim, VICTIM_IN);
    }

    function test_vulnerability() public {
        uint256 fair = _fairOut();

        // Front-run buy
        vm.startPrank(attacker);
        currency.approve(address(router), type(uint256).max);
        uint256 attackerGot = router.routerBuy(ATTACKER_IN, 0, attacker);
        vm.stopPrank();
        assertEq(attackerGot > 0, true);

        // Victim buy with fair minOut — reverts under the sandwich.
        uint256 victimBefore = currency.balanceOf(victim);
        vm.startPrank(victim);
        currency.approve(address(router), type(uint256).max);
        vm.expectRevert(Mirror.InsufficientAmountOut.selector);
        router.routerBuy(VICTIM_IN, fair, victim);
        vm.stopPrank();
        uint256 victimAfter = currency.balanceOf(victim);

        // (a) Victim currency preserved exactly by the revert
        assertEq(victimAfter, victimBefore, "victim currency restored by revert");
        assertEq(victimAfter, VICTIM_IN, "victim holds exactly VICTIM_IN");
        // (b) Victim acquired nothing
        assertEq(agent.balanceOf(victim), 0, "victim acquired nothing");
        // (c) Sandwich really moved price below fair (guard would have fired)
        assertEq(router.getAmountOut(VICTIM_IN, address(currency)) < fair, true);
    }
}
