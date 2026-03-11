// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import { Test, console } from "forge-std/Test.sol";
import { AMM } from "src/AMM.sol";
import { ERC20Mock } from "@openzeppelin/contracts/mocks/token/ERC20Mock.sol";

contract AMMTest is Test {
    AMM public amm;
    ERC20Mock public tokenA;
    ERC20Mock public tokenB;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    uint256 constant INITIAL_MINT = 100_000e18;

    function setUp() public {
        tokenA = new ERC20Mock();
        tokenB = new ERC20Mock();

        amm = new AMM(address(tokenA), address(tokenB));

        tokenA.mint(alice, INITIAL_MINT);
        tokenB.mint(alice, INITIAL_MINT);
        tokenA.mint(bob, INITIAL_MINT);
        tokenB.mint(bob, INITIAL_MINT);

        vm.startPrank(alice);
        tokenA.approve(address(amm), type(uint256).max);
        tokenB.approve(address(amm), type(uint256).max);
        vm.stopPrank();

        vm.startPrank(bob);
        tokenA.approve(address(amm), type(uint256).max);
        tokenB.approve(address(amm), type(uint256).max);
        vm.stopPrank();
    }

    // ── Constructor ──────────────────────────────────────────────────

    function test_RevertConstructor_ZeroAddress() public {
        vm.expectRevert(AMM.ZeroAddress.selector);
        new AMM(address(0), address(tokenB));
    }

    function test_RevertConstructor_IdenticalTokens() public {
        vm.expectRevert(AMM.IdenticalTokens.selector);
        new AMM(address(tokenA), address(tokenA));
    }

    // ── Add Liquidity ────────────────────────────────────────────────

    function test_AddLiquidity_Initial() public {
        vm.prank(alice);
        uint256 lp = amm.addLiquidity(10_000e18, 10_000e18);

        assertGt(lp, 0);
        assertEq(amm.reserve0(), 10_000e18);
        assertEq(amm.reserve1(), 10_000e18);
        assertEq(amm.balanceOf(alice), lp);
    }

    function test_AddLiquidity_Subsequent() public {
        vm.prank(alice);
        amm.addLiquidity(10_000e18, 10_000e18);

        vm.prank(bob);
        uint256 lp2 = amm.addLiquidity(5_000e18, 5_000e18);

        assertGt(lp2, 0);
        assertEq(amm.reserve0(), 15_000e18);
        assertEq(amm.reserve1(), 15_000e18);
    }

    function test_RevertAddLiquidity_ZeroAmount() public {
        vm.prank(alice);
        vm.expectRevert(AMM.ZeroAmount.selector);
        amm.addLiquidity(0, 1e18);
    }

    // ── Remove Liquidity ─────────────────────────────────────────────

    function test_RemoveLiquidity() public {
        vm.startPrank(alice);
        uint256 lp = amm.addLiquidity(10_000e18, 10_000e18);

        uint256 balA_before = tokenA.balanceOf(alice);
        uint256 balB_before = tokenB.balanceOf(alice);

        (uint256 out0, uint256 out1) = amm.removeLiquidity(lp);
        vm.stopPrank();

        assertGt(out0, 0);
        assertGt(out1, 0);
        assertEq(tokenA.balanceOf(alice), balA_before + out0);
        assertEq(tokenB.balanceOf(alice), balB_before + out1);
    }

    function test_RevertRemoveLiquidity_ZeroAmount() public {
        vm.prank(alice);
        vm.expectRevert(AMM.ZeroAmount.selector);
        amm.removeLiquidity(0);
    }

    // ── Swap ─────────────────────────────────────────────────────────

    function test_Swap_Token0ForToken1() public {
        vm.prank(alice);
        amm.addLiquidity(10_000e18, 10_000e18);

        uint256 expected = amm.getAmountOut(address(tokenA), 1_000e18);

        vm.prank(bob);
        uint256 received = amm.swap(address(tokenA), 1_000e18);

        assertEq(received, expected);
        assertGt(received, 0);
        // 0.3% fee means output < input for equal reserves
        assertLt(received, 1_000e18);
    }

    function test_Swap_Token1ForToken0() public {
        vm.prank(alice);
        amm.addLiquidity(10_000e18, 10_000e18);

        vm.prank(bob);
        uint256 received = amm.swap(address(tokenB), 500e18);

        assertGt(received, 0);
        assertLt(received, 500e18);
    }

    function test_RevertSwap_InvalidToken() public {
        vm.prank(alice);
        amm.addLiquidity(10_000e18, 10_000e18);

        vm.prank(bob);
        vm.expectRevert(AMM.InvalidToken.selector);
        amm.swap(address(0xdead), 1e18);
    }

    function test_RevertSwap_ZeroAmount() public {
        vm.prank(alice);
        amm.addLiquidity(10_000e18, 10_000e18);

        vm.prank(bob);
        vm.expectRevert(AMM.ZeroAmount.selector);
        amm.swap(address(tokenA), 0);
    }

    // ── Fee Accuracy ─────────────────────────────────────────────────

    function test_FeeIsApproximatelyPointThreePercent() public {
        vm.prank(alice);
        amm.addLiquidity(50_000e18, 50_000e18);

        // Small swap relative to reserves ≈ minimal price impact
        uint256 amountIn = 1e18;
        uint256 amountOut = amm.getAmountOut(address(tokenA), amountIn);

        // With negligible price impact, output ≈ amountIn * 0.997
        // Allow 0.1 % tolerance for price impact
        uint256 idealOut = (amountIn * 997) / 1000;
        uint256 tolerance = idealOut / 1000;
        assertApproxEqAbs(amountOut, idealOut, tolerance);
    }

    // ── Fuzz ─────────────────────────────────────────────────────────

    function testFuzz_SwapPreservesInvariant(uint256 amountIn) public {
        vm.prank(alice);
        amm.addLiquidity(10_000e18, 10_000e18);

        amountIn = bound(amountIn, 1e15, 5_000e18);

        tokenA.mint(bob, amountIn);

        uint256 kBefore = amm.reserve0() * amm.reserve1();

        vm.prank(bob);
        amm.swap(address(tokenA), amountIn);

        uint256 kAfter = amm.reserve0() * amm.reserve1();
        assertGe(kAfter, kBefore);
    }
}
