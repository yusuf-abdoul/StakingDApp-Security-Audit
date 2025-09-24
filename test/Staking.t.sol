// SPDX-License-Identifier: SEE LICENSE IN LICENSE

pragma solidity ^0.8.26;

import "forge-std/Test.sol";
import {StakingRewards, IERC20} from "../src/StakingRewards.sol";
import {MockERC20} from "./MockERC20.sol";

contract StakingTest is Test {
    StakingRewards staking;
    MockERC20 stakingToken;
    MockERC20 rewardToken;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address owner = makeAddr("owner");

    function setUp() public {
        vm.startPrank(owner);
        stakingToken = new MockERC20();
        rewardToken = new MockERC20();
        staking = new StakingRewards(
            address(stakingToken),
            address(rewardToken)
        );
        vm.stopPrank();
    }

    function test_alwaysPass() public view {
        assertEq(staking.owner(), owner, "Wrong owner set");
        assertEq(
            address(staking.stakingToken()),
            address(stakingToken),
            "Wrong staking token address"
        );
        assertEq(
            address(staking.rewardsToken()),
            address(rewardToken),
            "Wrong reward token address"
        );

        assertTrue(true);
    }

    function test_cannot_stake_amount0() public {
        assertEq(staking.owner(), owner, "Wrong owner set");
        vm.startPrank(alice);
        IERC20(address(stakingToken)).approve(address(staking), type(uint).max);
        vm.expectRevert("amount = 0");
        staking.stake(0);
        vm.stopPrank();
    }

    function test_can_stake_successfully() public {
        deal(address(stakingToken), alice, 100 ether);
        vm.startPrank(alice);
        IERC20(address(stakingToken)).approve(address(staking), type(uint).max);
        staking.stake(50 ether);
        assertEq(
            staking.balanceOf(alice),
            50 ether,
            "Wrong balance after staking"
        );
        assertEq(
            staking.totalSupply(),
            50 ether,
            "Wrong total supply after staking"
        );
        assertEq(
            stakingToken.balanceOf(alice),
            50 ether,
            "Wrong token balance after staking"
        );
    }

    function test_cannot_withdraw_amount0() public {
        vm.prank(alice);
        vm.expectRevert("amount = 0");
        staking.withdraw(0);
    }

    function test_can_withdraw_deposited_amount() public {
        test_can_stake_successfully();

        uint userStakebefore = staking.balanceOf(alice);
        uint totalSupplyBefore = staking.totalSupply();

        staking.withdraw(3e18);
        vm.stopPrank();
        assertEq(
            staking.balanceOf(alice),
            userStakebefore - 3e18,
            "Balance didnt update correctly"
        );
        assertEq(
            staking.totalSupply(),
            totalSupplyBefore - 3e18,
            "Total supply didnt update correctly"
        );
    }

    function test_cannot_notifyReward_ifNotOwner() public {
        vm.prank(alice);
        vm.expectRevert("not authorized");
        staking.notifyRewardAmount(10e18);
    }

    function test_getReward_scenarios() public {
        // === Case 1: no rewards yet ===
        uint balanceBefore = rewardToken.balanceOf(alice);
        vm.prank(alice);
        staking.getReward(); // nothing earned
        uint balanceAfter = rewardToken.balanceOf(alice);
        assertEq(
            balanceAfter,
            balanceBefore,
            "Balance should not change when no rewards"
        );

        // === Case 2: Alice stakes and claims ===
        deal(address(stakingToken), alice, 100 ether);
        vm.startPrank(alice);
        stakingToken.approve(address(staking), type(uint).max);
        staking.stake(50 ether);
        vm.stopPrank();

        vm.startPrank(owner);
        staking.setRewardsDuration(1000);
        deal(address(rewardToken), owner, 100 ether);
        rewardToken.transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        vm.warp(block.timestamp + 200);

        uint earnedAlice = staking.earned(alice);
        assertGt(earnedAlice, 0, "Alice should have earned rewards");
        uint aliceBefore = rewardToken.balanceOf(alice);
        vm.prank(alice);
        staking.getReward();
        uint aliceAfter = rewardToken.balanceOf(alice);
        assertEq(
            aliceAfter - aliceBefore,
            earnedAlice,
            "Alice reward not updated correctly"
        );

        // === Case 3: Bob stakes and claims ===
        deal(address(stakingToken), bob, 1 ether);
        vm.startPrank(bob);
        stakingToken.approve(address(staking), 1 ether);
        staking.stake(1 ether);
        vm.stopPrank();

        vm.warp(block.timestamp + 5000);

        vm.startPrank(owner);
        // Top-up rewards for Bob’s case
        deal(address(rewardToken), owner, 100 ether);
        rewardToken.transfer(address(staking), 100 ether);
        staking.setRewardsDuration(100);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        vm.warp(block.timestamp + 50);

        uint earnedBob = staking.earned(bob);
        assertGt(earnedBob, 0, "Bob should have earned rewards");

        vm.prank(bob);
        staking.getReward();
        assertEq(staking.rewards(bob), 0, "Bob's rewards not reset");
        assertGt(rewardToken.balanceOf(bob), 0, "Bob did not receive rewards");
    }

    function test_lastTimeRewardApplicable() public {
        vm.startPrank(owner);
        vm.warp(1000);
        staking.setRewardsDuration(1000); // owner only
        deal(address(rewardToken), owner, 2000 ether);
        rewardToken.transfer(address(staking), 1000 ether);
        staking.notifyRewardAmount(1000 ether); // owner only
        vm.stopPrank();
        vm.warp(1500);
        assertEq(staking.lastTimeRewardApplicable(), 1500);
        vm.warp(2500);
        assertEq(staking.lastTimeRewardApplicable(), staking.finishAt());
    }

    function test_notifyRewardAmount_beforeFinishAt() public {
        vm.startPrank(owner);
        staking.setRewardsDuration(100);
        deal(address(rewardToken), owner, 200 ether);
        rewardToken.transfer(address(staking), 200 ether);
        staking.notifyRewardAmount(100 ether);
        vm.warp(block.timestamp + 50);
        staking.notifyRewardAmount(100 ether); // triggers remainingRewards branch
        vm.stopPrank();
    }
    function test_rewardPerToken_withAndWithoutSupply() public {
        assertEq(staking.rewardPerToken(), 0);
        deal(address(stakingToken), bob, 1 ether);
        vm.startPrank(bob);
        stakingToken.approve(address(staking), 1 ether);
        staking.stake(1 ether);
        vm.warp(block.timestamp + 100);
        // rewardRate still 0, so rewardPerToken stays 0
        assertEq(staking.rewardPerToken(), 0);
        vm.stopPrank();
    }
    function test_lastTimeRewardApplicable_noRewards() public {
        assertEq(
            staking.lastTimeRewardApplicable(),
            0,
            "Should be 0 when no rewards set"
        );
    }

    function test_lastTimeRewardApplicable_equalCase() public {
        vm.startPrank(owner);
        staking.setRewardsDuration(100);
        deal(address(rewardToken), owner, 100 ether);
        rewardToken.transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        vm.warp(staking.finishAt()); // exactly equal
        assertEq(staking.lastTimeRewardApplicable(), staking.finishAt());
    }

    function test_setRewardsDuration_revertIfNotFinished() public {
        vm.startPrank(owner);
        staking.setRewardsDuration(100);
        deal(address(rewardToken), owner, 100 ether);
        rewardToken.transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.expectRevert("reward duration not finished");
        staking.setRewardsDuration(200); // should revert
        vm.stopPrank();
    }

    function test_notifyRewardAmount_revertIfZeroRate() public {
        vm.startPrank(owner);
        staking.setRewardsDuration(100);
        vm.expectRevert("reward rate = 0");
        staking.notifyRewardAmount(0); // triggers rate = 0
        vm.stopPrank();
    }

    function test_notifyRewardAmount_revertIfExceedsBalance() public {
        vm.startPrank(owner);
        staking.setRewardsDuration(100);
        vm.expectRevert("reward amount > balance");
        staking.notifyRewardAmount(100 ether); // no tokens funded
        vm.stopPrank();
    }
    function test_notifyRewardAmount_afterFinishAt() public {
        vm.startPrank(owner);
        staking.setRewardsDuration(100);
        deal(address(rewardToken), owner, 200 ether);
        rewardToken.transfer(address(staking), 200 ether);

        // First notify
        staking.notifyRewardAmount(100 ether);

        // Move time forward beyond finishAt
        vm.warp(block.timestamp + 200); // > rewardsDuration

        // This call should trigger the "if" branch
        staking.notifyRewardAmount(100 ether);

        vm.stopPrank();

        // Check that rewardRate updated cleanly (no leftover rewards)
        assertEq(
            rewardToken.balanceOf(address(staking)),
            200 ether,
            "staking contract should still hold all rewards"
        );
    }
}
