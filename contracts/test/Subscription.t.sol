// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/Subscription.sol";

contract MockToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 a) external { balanceOf[to] += a; }
    function approve(address s, uint256 a) external returns (bool) { allowance[msg.sender][s] = a; return true; }
    function transferFrom(address f, address t, uint256 a) external returns (bool) {
        require(balanceOf[f] >= a && allowance[f][msg.sender] >= a);
        allowance[f][msg.sender] -= a; balanceOf[f] -= a; balanceOf[t] += a; return true;
    }
}

contract SubscriptionTest is Test {
    Subscription sub;
    MockToken token;
    address admin;
    address alice = makeAddr("alice");
    address keeper = makeAddr("keeper");

    function setUp() public {
        vm.warp(10000);
        admin = address(this);
        token = new MockToken();
        sub = new Subscription(address(token));
        sub.createPlan(100e18, 30 days); // plan 0
        token.mint(alice, 100_000e18);
        vm.prank(alice); token.approve(address(sub), type(uint256).max);
    }

    // ─── Constructor ─────────────────────────────────────────────────
    function test_constructor() public view { assertEq(sub.owner(), admin); }
    function test_constructor_zero() public { vm.expectRevert("zero token"); new Subscription(address(0)); }

    // ─── Create Plan ─────────────────────────────────────────────────
    function test_createPlan() public view { assertEq(sub.planCount(), 1); }
    function test_create_zeroPrice() public { vm.expectRevert("zero price"); sub.createPlan(0, 30 days); }
    function test_create_tooShort() public { vm.expectRevert("too short"); sub.createPlan(100e18, 30 minutes); }
    function test_create_notOwner() public { vm.prank(alice); vm.expectRevert("not owner"); sub.createPlan(100e18, 30 days); }

    // ─── Toggle Plan ─────────────────────────────────────────────────
    function test_togglePlan() public {
        sub.togglePlan(0);
        (, , bool active) = sub.plans(0);
        assertFalse(active);
    }
    function test_toggle_noPlan() public { vm.expectRevert("no plan"); sub.togglePlan(99); }

    // ─── Subscribe ───────────────────────────────────────────────────
    function test_subscribe() public {
        vm.prank(alice); sub.subscribe(0);
        assertTrue(sub.isActive(alice));
        assertEq(token.balanceOf(admin), 100e18);
        assertEq(sub.totalCollected(), 100e18);
    }

    function test_subscribe_inactive() public {
        sub.togglePlan(0);
        vm.prank(alice); vm.expectRevert("plan not active"); sub.subscribe(0);
    }

    function test_subscribe_already() public {
        vm.prank(alice); sub.subscribe(0);
        vm.prank(alice); vm.expectRevert("already subscribed"); sub.subscribe(0);
    }

    // ─── Renew ───────────────────────────────────────────────────────
    function test_renew() public {
        vm.prank(alice); sub.subscribe(0);
        vm.warp(block.timestamp + 30 days);
        sub.renew(alice);
        assertEq(sub.totalCollected(), 200e18);
    }

    function test_renew_notDue() public {
        vm.prank(alice); sub.subscribe(0);
        vm.expectRevert("not due"); sub.renew(alice);
    }

    function test_renew_notSubscribed() public {
        vm.expectRevert("not subscribed"); sub.renew(alice);
    }

    function test_renew_planInactive() public {
        vm.prank(alice); sub.subscribe(0);
        sub.togglePlan(0);
        vm.warp(block.timestamp + 30 days);
        vm.expectRevert("plan not active"); sub.renew(alice);
    }

    // ─── Cancel ──────────────────────────────────────────────────────
    function test_cancel() public {
        vm.prank(alice); sub.subscribe(0);
        vm.prank(alice); sub.cancel();
        assertFalse(sub.isActive(alice));
    }

    function test_cancel_notSubscribed() public {
        vm.prank(alice); vm.expectRevert("not subscribed"); sub.cancel();
    }

    // ─── Views ───────────────────────────────────────────────────────
    function test_isActive_expired() public {
        vm.prank(alice); sub.subscribe(0);
        vm.warp(block.timestamp + 31 days);
        assertFalse(sub.isActive(alice));
    }

    function test_timeUntilRenewal() public {
        vm.prank(alice); sub.subscribe(0);
        assertTrue(sub.timeUntilRenewal(alice) > 0);
    }

    function test_timeUntilRenewal_expired() public {
        vm.prank(alice); sub.subscribe(0);
        vm.warp(block.timestamp + 31 days);
        assertEq(sub.timeUntilRenewal(alice), 0);
    }
}
