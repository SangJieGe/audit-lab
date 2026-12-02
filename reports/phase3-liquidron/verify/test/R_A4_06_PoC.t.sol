// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// R-A4-06 — LiquidProxy forwards the REQUESTED undelegated sum to the vault, and the proxy is
// its own accounting domain. Any RON sitting in the proxy at undelegate time (a
// third-party send to the open receive()) is spent to make up the forwarded amount, so the
// vault's liquid balance is credited with someone else's stray RON instead of only the
// principal that was undelegated.
import {Test} from "forge-std/Test.sol";
import {LiquidRon} from "../../src/LiquidRon.sol";
import {WrappedRon} from "../../src/mock/WrappedRon.sol";
import {MockRonStaking} from "../../src/mock/MockRonStaking.sol";

contract PoC_A4_06_Test is Test {
    LiquidRon liquidRon;
    WrappedRon wrappedRon;
    MockRonStaking mockRonStaking;

    address ALICE = address(0xA11CE);
    address STRANGER = address(0xBAD);

    function setUp() public {
        mockRonStaking = new MockRonStaking();
        payable(address(mockRonStaking)).transfer(100_000_000 ether);
        wrappedRon = new WrappedRon();
        liquidRon = new LiquidRon(address(mockRonStaking), address(wrappedRon), 250, address(this), "Test", "TST");
        liquidRon.deployStakingProxy();
        vm.deal(ALICE, 1000 ether);
        vm.prank(ALICE);
        liquidRon.deposit{value: 1000 ether}();

        address[] memory addrs = new address[](1);
        addrs[0] = address(0xCAFE);
        liquidRon.delegateAmount(0, _arr(1000 ether), addrs);
        vm.warp(block.timestamp + 3 days + 1);
    }

    function test_stray_ron_inflates_forwarded_amount() public {
        address proxy = liquidRon.stakingProxies(0);
        // Stray 500 RON dropped into the proxy's open receive() (does NOT touch totalAssets).
        vm.deal(STRANGER, 500 ether);
        vm.prank(STRANGER);
        (bool ok,) = payable(proxy).call{value: 500 ether}("");
        assertTrue(ok, "stray send failed");
        uint256 inVault = liquidRon.getAssetsInVault();
        assertEq(address(proxy).balance, 500 ether, "setup: stray RON sits in proxy");

        address[] memory addrs = new address[](1);
        addrs[0] = address(0xCAFE);
        uint256 vaultBefore = liquidRon.getAssetsInVault();
        uint256 aliceValue0 = liquidRon.previewRedeem(liquidRon.balanceOf(ALICE));
        liquidRon.undelegateAmount(0, _arr(1000 ether), addrs);
        uint256 credited = liquidRon.getAssetsInVault() - vaultBefore;
        emit log_named_uint("vault credited", credited);

        // Only 1000 RON of principal was undelegated; the vault must receive 1000 RON, not
        // 1000 RON padded with the stranger's 500. The 500 must still be in the proxy.
        assertEq(address(proxy).balance, 500 ether, "stray RON was spent to pad the forward");
        assertEq(credited, 1000 ether, "vault credited more than the undelegated principal");
        // Strong invariant: the stranger's stray RON must not leak into ALICE's redemption value
        // or the vault's reported NAV. It ends up held as the vault's wrapped balance without
        // being counted, i.e. it is stranded inside the vault/proxy unattributed.
        uint256 aliceValue1 = liquidRon.previewRedeem(liquidRon.balanceOf(ALICE));
        emit log_named_uint("alice value delta", aliceValue1 - aliceValue0);
        assertEq(aliceValue1, aliceValue0, "stray RON changed ALICE's share price");
    }

    function _arr(uint256 v) internal pure returns (uint256[] memory a) {
        a = new uint256[](1);
        a[0] = v;
    }
}
