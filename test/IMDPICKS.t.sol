// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IMDPICKS} from "../src/IMDPICKS.sol";
import {Vm} from "./helpers/Vm.sol";

contract IMDPICKSTest {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 private constant SUPPLY = 1e27;
    address private constant HOLDER = address(0xA11CE);
    address private constant SPENDER = address(0xB0B);
    address private constant DISTRIBUTOR = address(0xD157);
    address private constant POOL_MANAGER = address(0x9001);

    IMDPICKS private token;

    // This contract plays the role of the deploying factory.
    function setUp() public {
        token = new IMDPICKS();
    }

    function testMetadataAndInitialBalances() public view {
        assert(keccak256(bytes(token.name())) == keccak256("IMDPICKS"));
        assert(keccak256(bytes(token.symbol())) == keccak256("IMDPICKS"));
        assert(token.decimals() == 18);
        assert(token.totalSupply() == SUPPLY);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(address(token)) == 0);
    }

    function testCreate2EmitsExactlyOneMintToDeployer() public {
        vm.recordLogs();
        IMDPICKS deployed = new IMDPICKS{salt: bytes32("IMDPICKS")}();
        Vm.Log[] memory logs = vm.getRecordedLogs();

        assert(logs.length == 1);
        assert(logs[0].emitter == address(deployed));
        assert(logs[0].topics.length == 3);
        assert(logs[0].topics[0] == IERC20.Transfer.selector);
        assert(logs[0].topics[1] == bytes32(0));
        assert(logs[0].topics[2] == bytes32(uint256(uint160(address(this)))));
        assert(abi.decode(logs[0].data, (uint256)) == SUPPLY);
        assert(deployed.balanceOf(address(this)) == SUPPLY);
    }

    function testDistributionClaimsAndPoolTransfersDeliverExactAmounts() public {
        assert(token.transfer(DISTRIBUTOR, 100_000_000e18));
        assert(token.transfer(POOL_MANAGER, 800_000_000e18));
        assert(token.transfer(HOLDER, 100_000_000e18));
        assert(token.balanceOf(address(this)) == 0);
        assert(token.balanceOf(DISTRIBUTOR) == 100_000_000e18);
        assert(token.balanceOf(POOL_MANAGER) == 800_000_000e18);
        assert(token.balanceOf(HOLDER) == 100_000_000e18);

        vm.prank(DISTRIBUTOR);
        assert(token.transfer(SPENDER, 100_000_000e18));
        assert(token.balanceOf(DISTRIBUTOR) == 0);
        assert(token.balanceOf(SPENDER) == 100_000_000e18);

        uint256 trade = 7e18 + 1;
        vm.prank(POOL_MANAGER);
        assert(token.transfer(HOLDER, trade));
        assert(token.balanceOf(HOLDER) == 100_000_000e18 + trade);
        vm.prank(HOLDER);
        assert(token.transfer(POOL_MANAGER, trade));
        assert(token.balanceOf(HOLDER) == 100_000_000e18);
        assert(token.balanceOf(POOL_MANAGER) == 800_000_000e18);
        assert(token.totalSupply() == SUPPLY);
    }

    function testZeroAndSelfTransfersEmitWithoutChangingBalances() public {
        vm.expectEmit(address(token));
        emit IERC20.Transfer(address(this), HOLDER, 0);
        assert(token.transfer(HOLDER, 0));
        vm.expectEmit(address(token));
        emit IERC20.Transfer(address(this), address(this), SUPPLY);
        assert(token.transfer(address(this), SUPPLY));
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(HOLDER) == 0);
    }

    function testFuzzDelegatedTransferConservesSupply(uint96 rawGrant, uint96 rawSpend) public {
        uint256 grant = rawGrant % (SUPPLY + 1);
        uint256 spend = rawSpend % (grant + 1);
        assert(token.transfer(HOLDER, grant));

        vm.expectEmit(address(token));
        emit IERC20.Approval(HOLDER, SPENDER, grant);
        vm.prank(HOLDER);
        assert(token.approve(SPENDER, grant));
        vm.expectEmit(address(token));
        emit IERC20.Transfer(HOLDER, address(this), spend);
        vm.prank(SPENDER);
        assert(token.transferFrom(HOLDER, address(this), spend));

        assert(token.allowance(HOLDER, SPENDER) == grant - spend);
        assert(token.balanceOf(SPENDER) == 0);
        assert(token.balanceOf(HOLDER) == grant - spend);
        assert(token.balanceOf(address(this)) == SUPPLY - grant + spend);
        assert(token.totalSupply() == SUPPLY);
    }

    function testUnlimitedAllowanceCanBeRevoked() public {
        assert(token.approve(SPENDER, type(uint256).max));
        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), HOLDER, 1));
        assert(token.allowance(address(this), SPENDER) == type(uint256).max);
        assert(token.approve(SPENDER, 0));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, 0, 1));
        vm.prank(SPENDER);
        token.transferFrom(address(this), HOLDER, 1);
        assert(token.balanceOf(HOLDER) == 1);
    }

    function testDeployerCannotSpendHolderFundsWithoutApproval() public {
        assert(token.transfer(HOLDER, SUPPLY));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, address(this), 0, 1));
        token.transferFrom(HOLDER, address(this), 1);
        assert(token.balanceOf(HOLDER) == SUPPLY);
    }

    function testSpendingAboveAllowanceRevertsWithoutChanges() public {
        assert(token.approve(SPENDER, 10));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, 10, 11));
        vm.prank(SPENDER);
        token.transferFrom(address(this), HOLDER, 11);
        assert(token.allowance(address(this), SPENDER) == 10);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(HOLDER) == 0);
    }

    function testInsufficientBalanceRevertsAndPreservesAllowance() public {
        assert(token.approve(SPENDER, SUPPLY + 1));
        bytes memory reason =
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(this), SUPPLY, SUPPLY + 1);
        vm.expectRevert(reason);
        token.transfer(HOLDER, SUPPLY + 1);
        vm.expectRevert(reason);
        vm.prank(SPENDER);
        token.transferFrom(address(this), HOLDER, SUPPLY + 1);
        assert(token.allowance(address(this), SPENDER) == SUPPLY + 1);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(HOLDER) == 0);
    }

    function testRejectsZeroRecipientAndSpender() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        token.transfer(address(0), 1);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSpender.selector, address(0)));
        token.approve(address(0), 1);
        assert(token.totalSupply() == SUPPLY);
        assert(token.balanceOf(address(this)) == SUPPLY);
    }

    function testDeployerCannotMintOrBurnAfterDeployment() public {
        (bool minted,) = address(token).call(abi.encodeWithSignature("mint(address,uint256)", HOLDER, 1));
        (bool burned,) = address(token).call(abi.encodeWithSignature("burn(uint256)", 1));
        assert(!minted && !burned);
        assert(token.totalSupply() == SUPPLY);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(HOLDER) == 0);
    }

    function testReplacingAnApprovalOnlyChangesThatSpendersLimit() public {
        assert(token.approve(SPENDER, 10));
        assert(token.approve(HOLDER, 8));
        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), HOLDER, 4));
        assert(token.allowance(address(this), SPENDER) == 6);

        assert(token.approve(SPENDER, 2));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, 2, 3));
        vm.prank(SPENDER);
        token.transferFrom(address(this), HOLDER, 3);

        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), HOLDER, 2));
        vm.prank(HOLDER);
        assert(token.transferFrom(address(this), HOLDER, 8));
        assert(token.allowance(address(this), SPENDER) == 0);
        assert(token.allowance(address(this), HOLDER) == 0);
        assert(token.balanceOf(HOLDER) == 14);
        assert(token.balanceOf(address(this)) == SUPPLY - 14);
    }

    function testDelegatedSelfTransferConsumesEvenALargeFiniteAllowance() public {
        uint256 grant = type(uint256).max - 1;
        assert(token.approve(SPENDER, grant));
        vm.expectEmit(address(token));
        emit IERC20.Transfer(address(this), address(this), SUPPLY);
        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), address(this), SUPPLY));
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(SPENDER) == 0);
        assert(token.allowance(address(this), SPENDER) == grant - SUPPLY);
    }

    function testDelegatedTransferToZeroRollsBackAllowance() public {
        assert(token.approve(SPENDER, SUPPLY));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(SPENDER);
        token.transferFrom(address(this), address(0), SUPPLY);
        assert(token.allowance(address(this), SPENDER) == SUPPLY);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(address(0)) == 0);
        assert(token.totalSupply() == SUPPLY);
    }

    function testEmptyAccountCanTransferZeroByDelegateWithoutApproval() public {
        vm.expectEmit(address(token));
        emit IERC20.Transfer(HOLDER, DISTRIBUTOR, 0);
        vm.prank(SPENDER);
        assert(token.transferFrom(HOLDER, DISTRIBUTOR, 0));
        assert(token.balanceOf(HOLDER) == 0);
        assert(token.balanceOf(DISTRIBUTOR) == 0);
        assert(token.allowance(HOLDER, SPENDER) == 0);
    }

    function testInfiniteApprovalStillRejectsAnUnfundedSelfTransfer() public {
        vm.prank(HOLDER);
        assert(token.approve(SPENDER, type(uint256).max));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, HOLDER, 0, 1));
        vm.prank(SPENDER);
        token.transferFrom(HOLDER, HOLDER, 1);
        assert(token.allowance(HOLDER, SPENDER) == type(uint256).max);
        assert(token.balanceOf(HOLDER) == 0);
    }

    /// forge-config: default.fuzz.runs = 1000
    function testFuzzHolderCanReturnEveryUnitReceived(uint256 seed) public {
        uint256 amount = seed % (SUPPLY + 1);
        assert(token.transfer(HOLDER, amount));
        assert(token.balanceOf(HOLDER) == amount);
        assert(token.balanceOf(address(this)) == SUPPLY - amount);

        vm.prank(HOLDER);
        assert(token.transfer(address(this), amount));
        assert(token.balanceOf(HOLDER) == 0);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }
}
