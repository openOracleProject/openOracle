// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "forge-std/Test.sol";
import {OpenOracle as Slim} from "../../src/OpenOracleSlim.sol";
import {OpenOracleOld} from "./OpenOracleOld.sol";

/// Minimal token: returns true, never fails on large balances, so shared user balances
/// cannot make the old and new oracle diverge for reasons outside the oracle.
contract SimpleToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 a) external {
        balanceOf[to] += a;
    }

    function approve(address s, uint256 a) external returns (bool) {
        allowance[msg.sender][s] = a;
        return true;
    }

    function transfer(address to, uint256 a) external returns (bool) {
        balanceOf[msg.sender] -= a;
        balanceOf[to] += a;
        return true;
    }

    function transferFrom(address f, address to, uint256 a) external returns (bool) {
        uint256 al = allowance[f][msg.sender];
        if (al != type(uint256).max) allowance[f][msg.sender] = al - a;
        balanceOf[f] -= a;
        balanceOf[to] += a;
        return true;
    }
}

/// Equivalence of dispute() before (OpenOracleOld, 90d36a9) and after (src, edcd2e1) the
/// merge of its two swap branches. Each case makes the same report on both oracles, then
/// sends both the same dispute, and requires the same success or revert, the same return
/// or revert data, the same stored hash, the same internal balances and the same token
/// movements. The prove_ functions are for Halmos; see README.md for how to run them and
/// which cases are proven.
contract DisputeEquivTest is Test {
    uint8 constant FLAG_TIME_TYPE = 1 << 0;

    Slim newO;
    Slim oldO;
    SimpleToken t1;
    SimpleToken t2;
    address constant alice = address(0xA11CE);
    address constant bob = address(0xB0B);
    address constant feeTo = address(0xFEE);

    function setUp() public {
        newO = new Slim();
        oldO = Slim(address(new OpenOracleOld()));
        t1 = new SimpleToken();
        t2 = new SimpleToken();
        _fund(alice);
        _fund(bob);
    }

    function _fund(address u) internal {
        t1.mint(u, type(uint256).max / 4);
        t2.mint(u, type(uint256).max / 4);
        vm.prank(u);
        t1.approve(address(newO), type(uint256).max);
        vm.prank(u);
        t1.approve(address(oldO), type(uint256).max);
        vm.prank(u);
        t2.approve(address(newO), type(uint256).max);
        vm.prank(u);
        t2.approve(address(oldO), type(uint256).max);
    }

    // ---------------------------------------------------------------------------------
    // Funding cases (proven): every amount and both fees, multiplier 110, no escalation
    // halt, disputer starts with no internal balance. n = normal dispute, s = self-dispute,
    // then the two funding flags (1 = try internal balance first).
    // ---------------------------------------------------------------------------------

    function _fundingCase(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee, bool tib1, bool tib2, bool self)
        internal
    {
        uint256 step = uint256(a1) * 110 / 100;
        vm.assume(step <= type(uint128).max);
        _compare(a1, a2, uint128(step), n2, fee, pfee, 110, type(uint128).max, tib1, tib2, self, 0, 0);
    }

    function prove_fund_n00(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee) public {
        _fundingCase(a1, a2, n2, fee, pfee, false, false, false);
    }

    function prove_fund_n01(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee) public {
        _fundingCase(a1, a2, n2, fee, pfee, false, true, false);
    }

    function prove_fund_n10(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee) public {
        _fundingCase(a1, a2, n2, fee, pfee, true, false, false);
    }

    function prove_fund_n11(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee) public {
        _fundingCase(a1, a2, n2, fee, pfee, true, true, false);
    }

    function prove_fund_s00(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee) public {
        _fundingCase(a1, a2, n2, fee, pfee, false, false, true);
    }

    function prove_fund_s01(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee) public {
        _fundingCase(a1, a2, n2, fee, pfee, false, true, true);
    }

    function prove_fund_s10(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee) public {
        _fundingCase(a1, a2, n2, fee, pfee, true, false, true);
    }

    function prove_fund_s11(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee) public {
        _fundingCase(a1, a2, n2, fee, pfee, true, true, true);
    }

    // ---------------------------------------------------------------------------------
    // Escalation case (proven, 9 checks settled by Bitwuzla): normal dispute paid from
    // the wallet, with symbolic multiplier, escalation halt and both new amounts.
    // ---------------------------------------------------------------------------------

    function prove_escalation(
        uint128 a1,
        uint128 a2,
        uint128 n1,
        uint128 n2,
        uint24 fee,
        uint24 pfee,
        uint16 mult,
        uint128 halt
    ) public {
        _compare(a1, a2, n1, n2, fee, pfee, mult, halt, false, false, false, 0, 0);
    }

    // ---------------------------------------------------------------------------------
    // Balances cases (NOT proven): the funding cases with the disputer's starting internal
    // balances symbolic. No difference found, but 60-66 checks per case stay undecided.
    // ---------------------------------------------------------------------------------

    function _balancesCase(
        uint128 a1,
        uint128 a2,
        uint128 n2,
        uint24 fee,
        uint24 pfee,
        bool tib1,
        bool tib2,
        bool self,
        uint128 dep1,
        uint128 dep2
    ) internal {
        uint256 step = uint256(a1) * 110 / 100;
        vm.assume(step <= type(uint128).max);
        _compare(a1, a2, uint128(step), n2, fee, pfee, 110, type(uint128).max, tib1, tib2, self, dep1, dep2);
    }

    function prove_bal_n00(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee, uint128 dep1, uint128 dep2)
        public
    {
        _balancesCase(a1, a2, n2, fee, pfee, false, false, false, dep1, dep2);
    }

    function prove_bal_n01(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee, uint128 dep1, uint128 dep2)
        public
    {
        _balancesCase(a1, a2, n2, fee, pfee, false, true, false, dep1, dep2);
    }

    function prove_bal_n10(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee, uint128 dep1, uint128 dep2)
        public
    {
        _balancesCase(a1, a2, n2, fee, pfee, true, false, false, dep1, dep2);
    }

    function prove_bal_n11(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee, uint128 dep1, uint128 dep2)
        public
    {
        _balancesCase(a1, a2, n2, fee, pfee, true, true, false, dep1, dep2);
    }

    function prove_bal_s00(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee, uint128 dep1, uint128 dep2)
        public
    {
        _balancesCase(a1, a2, n2, fee, pfee, false, false, true, dep1, dep2);
    }

    function prove_bal_s01(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee, uint128 dep1, uint128 dep2)
        public
    {
        _balancesCase(a1, a2, n2, fee, pfee, false, true, true, dep1, dep2);
    }

    function prove_bal_s10(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee, uint128 dep1, uint128 dep2)
        public
    {
        _balancesCase(a1, a2, n2, fee, pfee, true, false, true, dep1, dep2);
    }

    function prove_bal_s11(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee, uint128 dep1, uint128 dep2)
        public
    {
        _balancesCase(a1, a2, n2, fee, pfee, true, true, true, dep1, dep2);
    }

    // ---------------------------------------------------------------------------------
    // Harness
    // ---------------------------------------------------------------------------------

    /// Run the same setup call on both oracles and keep only paths where both succeed.
    /// Each result is assumed right away, so failing paths are dropped before the next call.
    function _both(address from, bytes memory data) internal {
        vm.prank(from);
        (bool a,) = address(oldO).call(data);
        vm.assume(a);
        vm.prank(from);
        (bool b,) = address(newO).call(data);
        vm.assume(b);
    }

    /// Report a1/a2 on both oracles, optionally deposit dep1/dep2 for the disputer, then
    /// dispute with n1/n2 on both and compare. Returns whether the dispute succeeded.
    function _compare(
        uint128 a1,
        uint128 a2,
        uint128 n1,
        uint128 n2,
        uint24 fee,
        uint24 pfee,
        uint16 mult,
        uint128 halt,
        bool tib1,
        bool tib2,
        bool self,
        uint128 dep1,
        uint128 dep2
    ) internal returns (bool) {
        // report() rules, stated up front so paths where report() reverts are dropped early.
        vm.assume(a1 > 0 && a2 > 0 && mult >= 100 && uint256(fee) + pfee <= 1e7);
        Slim.OracleGame memory g;
        g.currentAmount1 = a1;
        g.currentAmount2 = a2;
        g.currentReporter = alice;
        g.token1 = address(t1);
        g.token2 = address(t2);
        g.settlementTime = 300;
        g.escalationHalt = halt;
        g.protocolFeeRecipient = feeTo;
        g.feePercentage = fee;
        g.multiplier = mult;
        g.protocolFee = pfee;
        g.flags = FLAG_TIME_TYPE;
        Slim.TimingBoundaries memory tz;

        _both(alice, abi.encodeCall(Slim.report, (g, false, false, tz)));
        address d = self ? alice : bob;
        if (dep1 > 0) _both(d, abi.encodeCall(Slim.deposit, (address(t1), dep1, d)));
        if (dep2 > 0) _both(d, abi.encodeCall(Slim.deposit, (address(t2), dep2, d)));

        g.reportTimestamp = uint48(block.timestamp);
        g.lastReportOppoTime = uint48(block.number);
        Slim.PreimageHelper memory h = Slim.PreimageHelper({
            reportId: 1, creator: alice, blockTimestamp: block.timestamp, blockNumber: block.number
        });
        bytes memory call = abi.encodeCall(Slim.dispute, (1, n1, n2, d, tib1, tib2, g, h, tz));

        uint256 b1 = t1.balanceOf(d);
        uint256 b2 = t2.balanceOf(d);
        vm.prank(d);
        (bool okO, bytes memory rO) = address(oldO).call(call);
        uint256 m1 = t1.balanceOf(d);
        uint256 m2 = t2.balanceOf(d);
        vm.prank(d);
        (bool okN, bytes memory rN) = address(newO).call(call);

        assertEq(okO, okN, "success differs");
        assertEq(keccak256(rO), keccak256(rN), "return or revert data differs");
        if (!okN) return false;

        assertEq(oldO.oracleGame(1), newO.oracleGame(1), "stored hash differs");
        assertEq(b1 - m1, m1 - t1.balanceOf(d), "token1 pulled differs");
        assertEq(b2 - m2, m2 - t2.balanceOf(d), "token2 pulled differs");
        assertEq(t1.balanceOf(address(oldO)), t1.balanceOf(address(newO)), "oracle token1 differs");
        assertEq(t2.balanceOf(address(oldO)), t2.balanceOf(address(newO)), "oracle token2 differs");
        address[3] memory us = [alice, bob, feeTo];
        for (uint256 i; i < 3; i++) {
            assertEq(
                oldO.tokenHolder(us[i], address(t1)), newO.tokenHolder(us[i], address(t1)), "holder token1 differs"
            );
            assertEq(
                oldO.tokenHolder(us[i], address(t2)), newO.tokenHolder(us[i], address(t2)), "holder token2 differs"
            );
        }
        return true;
    }

    // ---------------------------------------------------------------------------------
    // Forge checks of the harness itself (run with the normal test suite)
    // ---------------------------------------------------------------------------------

    function test_concreteNormalDispute() public {
        assertTrue(_compare(1e18, 2000e18, 1.1e18, 2100e18, 3000, 1000, 110, 10e18, false, false, false, 0, 0));
    }

    function test_concreteSelfDisputeFromBalance() public {
        assertTrue(_compare(1e18, 2000e18, 1.1e18, 1900e18, 3000, 1000, 110, 10e18, true, true, true, 5e17, 1e20));
    }

    function test_concreteTooSmallDisputeRevertsOnBoth() public {
        assertFalse(_compare(1e18, 2000e18, 1.05e18, 2100e18, 3000, 1000, 110, 10e18, false, false, false, 0, 0));
    }

    function testFuzz_fund_n00(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee) public {
        prove_fund_n00(a1, a2, n2, fee, pfee);
    }

    function testFuzz_fund_s00(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee) public {
        prove_fund_s00(a1, a2, n2, fee, pfee);
    }

    function testFuzz_bal_n11(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee, uint128 dep1, uint128 dep2)
        public
    {
        prove_bal_n11(a1, a2, n2, fee, pfee, dep1, dep2);
    }

    function testFuzz_bal_s11(uint128 a1, uint128 a2, uint128 n2, uint24 fee, uint24 pfee, uint128 dep1, uint128 dep2)
        public
    {
        prove_bal_s11(a1, a2, n2, fee, pfee, dep1, dep2);
    }
}
