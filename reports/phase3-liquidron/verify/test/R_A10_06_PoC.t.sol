// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// R-A10-06 — deposit() puts the user's RON in the ESCROW and credits them escrow-held shares.
// totalAssets() only reads the vault's WRON, so escrowed deposits are not priced. A depositor
// who requests a withdrawal is then paid out of the vault at a share price that ignores their
// own backing, i.e. they cannot redeem the assets they contributed until the escrow is flushed.
import {Test} from "forge-std/Test.sol";
import {LiquidRon} from "../../src/LiquidRon.sol";
import {WrappedRon} from "../../src/mock/WrappedRon.sol";
import {MockRonStaking} from "../../src/mock/MockRonStaking.sol";

contract PoC_A10_06_Test is Test {
    LiquidRon liquidRon;
    WrappedRon wrappedRon;
    MockRonStaking mockRonStaking;

    address ALICE = address(0xA11CE);
    address CAROL = address(0xCA401);

    function setUp() public {
        mockRonStaking = new MockRonStaking();
        payable(address(mockRonStaking)).transfer(100_000_000 ether);
        wrappedRon = new WrappedRon();
        liquidRon = new LiquidRon(address(mockRonStaking), address(wrappedRon), 250, address(this), "Test", "TST");
        liquidRon.deployStakingProxy();
        vm.deal(ALICE, 1000 ether);
        vm.prank(ALICE);
        liquidRon.deposit{value: 1000 ether}();
    }

    function test_escrow_deposit_priced_below_backing() public {
        address esc = liquidRon.escrow();
        // CAROL deposits through deposit(): her RON goes to ESCROW.
        vm.deal(CAROL, 1000 ether);
        vm.prank(CAROL);
        liquidRon.deposit{value: 1000 ether}();

        emit log_named_uint("escrow WRON", wrappedRon.balanceOf(esc));
        emit log_named_uint("vault assets", liquidRon.getAssetsInVault());
        emit log_named_uint("totalSupply", liquidRon.totalSupply());
        emit log_named_uint("totalAssets", liquidRon.totalAssets());

        // CAROL's shares should be redeemable for the 1000 RON she deposited. They are only
        // worth half, because her backing sits in escrow and is not in totalAssets().
        uint256 carolValue = liquidRon.previewRedeem(liquidRon.balanceOf(CAROL));
        emit log_named_uint("carol receivable", carolValue);
        assertGe(carolValue, 1000 ether, "escrowed deposit is not priced into share value");
    }
}
