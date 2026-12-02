// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// R-A8-04 — operatorFeeAmount is never subtracted from totalAssets(). The harvested WRON (fee
// included) sits in the vault balance and is priced into shares, AND the fee recipient can pull
// the same RON out via fetchOperatorFee. Over-claim: shares + fee exceed the vault's backing.
import {Test} from "forge-std/Test.sol";
import {LiquidRon} from "../../src/LiquidRon.sol";
import {WrappedRon} from "../../src/mock/WrappedRon.sol";
import {MockRonStaking} from "../../src/mock/MockRonStaking.sol";

contract PoC_A8_04_Test is Test {
    LiquidRon liquidRon;
    WrappedRon wrappedRon;
    MockRonStaking mockRonStaking;

    address ALICE = address(0xA11CE);
    address FEE = address(0xFEE);

    function setUp() public {
        mockRonStaking = new MockRonStaking();
        payable(address(mockRonStaking)).transfer(100_000_000 ether);
        wrappedRon = new WrappedRon();
        liquidRon = new LiquidRon(address(mockRonStaking), address(wrappedRon), 250, FEE, "Test", "TST");
        liquidRon.deployStakingProxy();
        vm.deal(ALICE, 1000 ether);
        vm.prank(ALICE);
        liquidRon.deposit{value: 1000 ether}();
    }

    function test_fee_double_counted() public {
        address[] memory addrs = new address[](1);
        addrs[0] = address(0xCAFE);
        liquidRon.delegateAmount(0, _arr(1000 ether), addrs);

        // Let rewards accrue naturally, then harvest them (mock pays from its own balance).
        vm.warp(block.timestamp + 30 days);
        vm.deal(address(mockRonStaking), 100_000_000 ether);

        uint256 supply = liquidRon.totalSupply();
        liquidRon.harvest(0, addrs);
        uint256 fee = liquidRon.operatorFeeAmount();
        uint256 ta = liquidRon.totalAssets();
        emit log_named_uint("fee", fee);
        emit log_named_uint("totalAssets (incl fee)", ta);
        emit log_named_uint("supply", supply);

        // All holders together can claim previewRedeem(supply) == totalAssets.
        uint256 allSharesValue = liquidRon.previewRedeem(supply);
        // The fee recipient can ALSO claim `fee`. Total claims = allSharesValue + fee.
        uint256 vaultWRON = wrappedRon.balanceOf(address(liquidRon));
        emit log_named_uint("holders claim", allSharesValue);
        emit log_named_uint("vault WRON", vaultWRON);

        // Correctness bar: the operator fee is owed to the fee recipient. Shareholders must not
        // ALSO be able to redeem it. So the assets backing all shares must exclude the fee:
        //   previewRedeem(totalSupply) <= totalAssets() - operatorFeeAmount
        uint256 backingExFee = wrappedRon.balanceOf(address(liquidRon)) + liquidRon.getTotalStaked() + liquidRon.getTotalRewards() - fee;
        emit log_named_uint("backing ex fee", backingExFee);
        assertLe(allSharesValue, backingExFee, "shareholders can also claim the operator fee");
    }

    function _arr(uint256 v) internal pure returns (uint256[] memory a) {
        a = new uint256[](1);
        a[0] = v;
    }
}
