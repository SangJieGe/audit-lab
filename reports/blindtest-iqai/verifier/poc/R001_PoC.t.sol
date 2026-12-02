// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Test} from "forge-std/src/Test.sol";
import {Math} from "dev-fraxswap/src/contracts/core/libraries/Math.sol";

// R001 verifier PoC.
//
// The record claims LiquidityManager.getMaxSell returns 0 in a "common case"
// where a non-zero sell SHOULD happen, leaving the pair unbalanced. We exercise
// the real closed-form formula (identical to src/LiquidityManager.sol:230-241,
// which is `public pure`) and check whether maxSell==0 is (a) wrong for the
// record's own inputs, and (b) economically the CORRECT answer where it occurs.
contract MaxSell {
    // ---- VERBATIM copy of LiquidityManager.getMaxSell body (src/LiquidityManager.sol:230-241) ----
    function getMaxSell(
        uint256 tokenIn,
        uint256 tokenOut,
        uint256 reserveIn,
        uint256 reserveOut
    ) public pure returns (uint256 maxSell) {
        uint256 prod = Math.sqrt(reserveOut * reserveIn) * Math.sqrt((reserveOut + tokenOut) * (reserveIn + tokenIn));
        uint256 minus = reserveIn * tokenOut + reserveOut * reserveIn;
        if (prod > minus) maxSell = (prod - minus) / (reserveOut + tokenOut);
    }

    // Independent oracle: solve exactly for x in y = x*reserveOut/reserveIn and
    // (tokenOut + y) * reserveIn == (tokenIn - x) * reserveOut (no sqrt, no floor).
    //   => tokenOut*reserveIn + x*reserveOut == tokenIn*reserveOut - x*reserveOut
    //   => 2*x*reserveOut == tokenIn*reserveOut - tokenOut*reserveIn
    //   => x == (tokenIn*reserveOut - tokenOut*reserveIn) / (2*reserveOut), clamped at 0.
    function maxSellOracle(
        uint256 tokenIn,
        uint256 tokenOut,
        uint256 reserveIn,
        uint256 reserveOut
    ) public pure returns (uint256) {
        uint256 lhs = tokenIn * reserveOut;
        uint256 rhs = tokenOut * reserveIn;
        if (lhs <= rhs) return 0;
        return (lhs - rhs) / (2 * reserveOut);
    }
}

contract PoC_R001_Test is Test {
    MaxSell m;
    uint256 constant E = 1e18;

    function setUp() public {
        m = new MaxSell();
    }

    // CHECK A: the record's own numeric example is FALSE.
    // Record says: reserveIn=40e18, reserveOut=160e18, tokenOut~0 => prod≈1.131e22 < minus≈1.28e22 => maxSell=0.
    // Recompute with the code: maxSell is large, not zero.
    function test_A_record_example_is_false() public {
        uint256 got = m.getMaxSell(40 * E, 0, 40 * E, 160 * E);
        emit log_named_uint("A: getMaxSell(40e18,0,40e18,160e18)", got);
        // Derived: sqrt(160e18*40e18)=8e19; sqrt((160e18+0)*(40e18+40e18))=sqrt(1.28e40)=1.13137e20
        // prod = 8e19*1.13137e20 = 9.0509e39; minus = 40e18*0 + 160e18*40e18 = 6.4e39
        // maxSell = (9.0509e39 - 6.4e39)/(160e18+0) = 2.6509e39/1.6e20 = 1.65685e19
        assertEq(got, 16568542494923801952);
    }

    // CHECK B: maxSell==0 occurs ONLY when tokenOut >= reserveOut, and there the
    // correct answer (independent exact solve) is ALSO 0. So 0 is NOT wrong.
    function test_B_zero_only_when_correct() public {
        // Case 1: tokenOut == reserveOut (160e18) -> code gives 0
        uint256 code1 = m.getMaxSell(40 * E, 160 * E, 40 * E, 160 * E);
        uint256 orc1 = m.maxSellOracle(40 * E, 160 * E, 40 * E, 160 * E);
        emit log_named_uint("B1 code", code1);
        emit log_named_uint("B1 oracle", orc1);
        assertEq(code1, 0);
        assertEq(orc1, 0);

        // Case 2: tokenOut = 200e18 > reserveOut -> code gives 0, oracle gives 0
        uint256 code2 = m.getMaxSell(40 * E, 200 * E, 40 * E, 160 * E);
        uint256 orc2 = m.maxSellOracle(40 * E, 200 * E, 40 * E, 160 * E);
        emit log_named_uint("B2 code", code2);
        emit log_named_uint("B2 oracle", orc2);
        assertEq(code2, 0);
        assertEq(orc2, 0);

        // Case 3 (control, just below the boundary): tokenOut = 150e18 < reserveOut.
        // Here the correct answer is NON-ZERO and the code DOES return non-zero.
        uint256 code3 = m.getMaxSell(40 * E, 150 * E, 40 * E, 160 * E);
        uint256 orc3 = m.maxSellOracle(40 * E, 150 * E, 40 * E, 160 * E);
        emit log_named_uint("B3 code", code3);
        emit log_named_uint("B3 oracle", orc3);
        assertEq(code3 > 0, true);
        assertEq(orc3 > 0, true);
    }
}
