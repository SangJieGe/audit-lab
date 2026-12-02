// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// R-A6-01 — withdraw/redeem price in staked+reward assets the vault does not hold,
// so a user's exit reverts once the redeemed amount exceeds the liquid WRON balance.
import {Test} from "forge-std/Test.sol";
import {LiquidRon} from "../../src/LiquidRon.sol";
import {WrappedRon} from "../../src/mock/WrappedRon.sol";
import {MockRonStaking} from "../../src/mock/MockRonStaking.sol";

contract PoC_A6_01_Test is Test {
    LiquidRon liquidRon;
    WrappedRon wrappedRon;
    MockRonStaking mockRonStaking;

    address ALICE = address(0xA11CE);

    address[] consensusAddrs = [
        0xF000000000000000000000000000000000000001,
        0xf000000000000000000000000000000000000002,
        0xf000000000000000000000000000000000000003,
        0xF000000000000000000000000000000000000004,
        0xf000000000000000000000000000000000000005
    ];

    function setUp() public {
        mockRonStaking = new MockRonStaking();
        payable(address(mockRonStaking)).transfer(100_000_000 ether);
        wrappedRon = new WrappedRon();
        liquidRon = new LiquidRon(address(mockRonStaking), address(wrappedRon), 250, address(this), "Test", "TST");
        liquidRon.deployStakingProxy();

        // Alice deposits 1000 RON as an ordinary user.
        vm.deal(ALICE, 1000 ether);
        vm.prank(ALICE);
        liquidRon.deposit{value: 1000 ether}();
    }

    function stakesAll() external {
        // Owner stakes the whole deposit (documented flow: delegate all idle assets).
        uint256 bal = liquidRon.getAssetsInVault();
        address[] memory addrs = new address[](1);
        addrs[0] = consensusAddrs[0];
        liquidRon.delegateAmount(0, _one(bal), addrs);
    }

    function _one(uint256 x) internal pure returns (uint256[] memory a) {
        a = new uint256[](1);
        a[0] = x;
    }

    function exitAll() external {
        uint256 shares = liquidRon.balanceOf(ALICE);
        vm.prank(ALICE);
        liquidRon.redeem(shares, ALICE, ALICE);
    }

    // UNPATCHED: redemption is priced on totalAssets() (staked + rewards) but paid from
    // the vault's liquid WRON balance. After staking, that balance is 0, so the
    // ERC4626 payout transfer reverts and the user cannot exit.
    // PATCHED: the exit path must actually return the depositor's assets.
    function test_user_can_exit_after_staking() public {
        this.stakesAll();
        assertEq(liquidRon.getAssetsInVault(), 0, "setup: all assets staked");

        // Staking protocol enforces a 3-day unbonding delay (MockRonStaking L46).
        vm.warp(block.timestamp + 3 days + 1);

        uint256 before = ALICE.balance;
        this.exitAll();
        uint256 received = ALICE.balance - before;

        // The depositor must get back (at least) what she put in.
        assertGt(received, 0, "victim received nothing");
        assertGe(received, 1000 ether, "victim did not recover deposit");
    }
}
