// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {MinimalNft} from "../src/MinimalNft.sol";
import {NftMarketplace} from "../src/NftMarketplace.sol";

/// @notice Minimal cheatcode interface (forge-std nahi use kar rahe).
interface Vm {
    function prank(address) external;
    function startPrank(address) external;
    function stopPrank() external;
    function deal(address, uint256) external;
    function expectRevert(bytes4) external;
    function expectRevert(bytes calldata) external;
    function warp(uint256) external;
    function sign(uint256, bytes32) external returns (uint8, bytes32, bytes32);
    function addr(uint256) external returns (address);
}

/// @notice Reentrancy attacker: withdraw ke doran dobara withdraw karne ki koshish karta hai.
contract ReentrantSeller {
    NftMarketplace internal immutable i_marketplace;
    MinimalNft internal immutable i_nft;
    uint256 public reentryAttempts;

    constructor(NftMarketplace marketplace, MinimalNft nft) {
        i_marketplace = marketplace;
        i_nft = nft;
    }

    function approveAndList(uint256 tokenId, uint256 price) external {
        i_nft.approve(address(i_marketplace), tokenId);
        i_marketplace.listItem(address(i_nft), tokenId, price);
    }

    function attackWithdraw() external {
        i_marketplace.withdrawProceeds();
    }

    receive() external payable {
        // Paisay miltay hi dobara withdraw ki koshish — lock ki wajah se fail honi chahiye.
        if (reentryAttempts == 0) {
            reentryAttempts++;
            try i_marketplace.withdrawProceeds() {} catch {}
        }
    }
}

contract NftMarketplaceTest {
    Vm internal vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    MinimalNft internal nft;
    NftMarketplace internal marketplace;

    address internal seller = address(0x5E11E2);
    address internal buyer = address(0xB012E2);
    address internal stranger = address(0x57A9E2);

    uint256 internal constant PRICE = 1 ether;
    uint256 internal constant FEE_BPS = 250; // 2.5%

    function setUp() public {
        nft = new MinimalNft("Saylani NFT", "SNFT");
        marketplace = new NftMarketplace(FEE_BPS); // owner = ye test contract
        vm.deal(buyer, 10 ether);
        vm.deal(seller, 1 ether);
        vm.deal(stranger, 10 ether);
    }

    /* ------------------------- assertion helpers ------------------------- */
    function assertEq(address a, address b, string memory m) internal pure {
        require(a == b, m);
    }

    function assertEq(uint256 a, uint256 b, string memory m) internal pure {
        require(a == b, m);
    }

    /* ------------------------------ helpers ------------------------------ */
    /// @dev Seller ko NFT mint karke marketplace ko approve + list kar deta hai.
    function _mintAndList() internal returns (uint256 tokenId) {
        tokenId = nft.mint(seller, "ipfs://saylani/0.json");
        vm.startPrank(seller);
        nft.approve(address(marketplace), tokenId);
        marketplace.listItem(address(nft), tokenId, PRICE);
        vm.stopPrank();
    }

    /* ------------------------------- tests ------------------------------- */

    function testListItemStoresListing() public {
        uint256 tokenId = _mintAndList();
        NftMarketplace.Listing memory listing = marketplace.getListing(address(nft), tokenId);
        assertEq(listing.price, PRICE, "price ghalat");
        assertEq(listing.seller, seller, "seller ghalat");
        // NFT ab bhi seller ke paas hai (escrow nahi hota).
        assertEq(nft.ownerOf(tokenId), seller, "NFT seller ke paas rehna chahiye");
    }

    function testListWithoutApprovalReverts() public {
        uint256 tokenId = nft.mint(seller, "ipfs://x");
        vm.prank(seller);
        vm.expectRevert(
            abi.encodeWithSelector(
                NftMarketplace.NftMarketplace__NotApprovedForMarketplace.selector, address(nft), tokenId
            )
        );
        marketplace.listItem(address(nft), tokenId, PRICE);
    }

    function testListByNonOwnerReverts() public {
        uint256 tokenId = nft.mint(seller, "ipfs://x");
        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(NftMarketplace.NftMarketplace__NotOwner.selector, address(nft), tokenId)
        );
        marketplace.listItem(address(nft), tokenId, PRICE);
    }

    function testListWithZeroPriceReverts() public {
        uint256 tokenId = nft.mint(seller, "ipfs://x");
        vm.startPrank(seller);
        nft.approve(address(marketplace), tokenId);
        vm.expectRevert(NftMarketplace.NftMarketplace__PriceMustBeAboveZero.selector);
        marketplace.listItem(address(nft), tokenId, 0);
        vm.stopPrank();
    }

    function testBuyItemTransfersNftAndSplitsFee() public {
        uint256 tokenId = _mintAndList();
        vm.prank(buyer);
        marketplace.buyItem{value: PRICE}(address(nft), tokenId);

        assertEq(nft.ownerOf(tokenId), buyer, "buyer owner hona chahiye");
        // 1 ether par 2.5% fee = 0.025 ether owner ko, 0.975 seller ko.
        assertEq(marketplace.getProceeds(seller), 0.975 ether, "seller proceeds ghalat");
        assertEq(marketplace.getProceeds(address(this)), 0.025 ether, "fee proceeds ghalat");
        // Listing khatam ho jani chahiye.
        assertEq(marketplace.getListing(address(nft), tokenId).price, 0, "listing delete nahi hui");
    }

    function testBuyWithInsufficientValueReverts() public {
        uint256 tokenId = _mintAndList();
        vm.prank(buyer);
        vm.expectRevert(
            abi.encodeWithSelector(
                NftMarketplace.NftMarketplace__PriceNotMet.selector, address(nft), tokenId, PRICE
            )
        );
        marketplace.buyItem{value: PRICE - 1}(address(nft), tokenId);
        assertEq(nft.ownerOf(tokenId), seller, "NFT seller ke paas hi rehna chahiye");
    }

    function testBuyRefundsExcess() public {
        uint256 tokenId = _mintAndList();
        uint256 buyerBefore = buyer.balance;
        vm.prank(buyer);
        marketplace.buyItem{value: PRICE + 0.5 ether}(address(nft), tokenId);
        // Buyer se sirf PRICE kata, 0.5 ether wapas mila.
        assertEq(buyer.balance, buyerBefore - PRICE, "excess refund nahi mila");
    }

    function testBuyUnlistedReverts() public {
        uint256 tokenId = nft.mint(seller, "ipfs://x");
        vm.prank(buyer);
        vm.expectRevert(
            abi.encodeWithSelector(NftMarketplace.NftMarketplace__NotListed.selector, address(nft), tokenId)
        );
        marketplace.buyItem{value: PRICE}(address(nft), tokenId);
    }

    function testCancelListingBySeller() public {
        uint256 tokenId = _mintAndList();
        vm.prank(seller);
        marketplace.cancelListing(address(nft), tokenId);
        assertEq(marketplace.getListing(address(nft), tokenId).price, 0, "listing cancel nahi hui");

        // Cancel ke baad buy nahi ho sakta.
        vm.prank(buyer);
        vm.expectRevert(
            abi.encodeWithSelector(NftMarketplace.NftMarketplace__NotListed.selector, address(nft), tokenId)
        );
        marketplace.buyItem{value: PRICE}(address(nft), tokenId);
    }

    function testCancelByNonSellerReverts() public {
        uint256 tokenId = _mintAndList();
        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(NftMarketplace.NftMarketplace__NotSeller.selector, address(nft), tokenId)
        );
        marketplace.cancelListing(address(nft), tokenId);
    }

    function testUpdateListingPrice() public {
        uint256 tokenId = _mintAndList();
        vm.prank(seller);
        marketplace.updateListing(address(nft), tokenId, 2 ether);
        assertEq(marketplace.getListing(address(nft), tokenId).price, 2 ether, "price update nahi hui");

        vm.prank(buyer);
        marketplace.buyItem{value: 2 ether}(address(nft), tokenId);
        assertEq(nft.ownerOf(tokenId), buyer, "nayi price par buy fail");
        assertEq(marketplace.getProceeds(seller), 1.95 ether, "2 ether par fee hisaab ghalat");
    }

    function testWithdrawProceeds() public {
        uint256 tokenId = _mintAndList();
        vm.prank(buyer);
        marketplace.buyItem{value: PRICE}(address(nft), tokenId);

        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        marketplace.withdrawProceeds();
        assertEq(seller.balance, sellerBefore + 0.975 ether, "withdraw amount ghalat");
        assertEq(marketplace.getProceeds(seller), 0, "proceeds zero hone chahiye");

        // Dusri dafa withdraw par kuch nahi bacha — revert.
        vm.prank(seller);
        vm.expectRevert(NftMarketplace.NftMarketplace__NoProceeds.selector);
        marketplace.withdrawProceeds();
    }

    function testWithdrawWithNoProceedsReverts() public {
        vm.prank(stranger);
        vm.expectRevert(NftMarketplace.NftMarketplace__NoProceeds.selector);
        marketplace.withdrawProceeds();
    }

    function testReentrantWithdrawGetsPaidOnlyOnce() public {
        ReentrantSeller attacker = new ReentrantSeller(marketplace, nft);
        uint256 tokenId = nft.mint(address(attacker), "ipfs://x");
        attacker.approveAndList(tokenId, PRICE);

        vm.prank(buyer);
        marketplace.buyItem{value: PRICE}(address(nft), tokenId);
        assertEq(marketplace.getProceeds(address(attacker)), 0.975 ether, "attacker proceeds ghalat");

        attacker.attackWithdraw();
        // Reentry ki koshish hui lekin paisay sirf ek dafa mile.
        assertEq(attacker.reentryAttempts(), 1, "reentry try honi chahiye thi");
        assertEq(address(attacker).balance, 0.975 ether, "attacker ko sirf ek dafa payment milni chahiye");
        assertEq(marketplace.getProceeds(address(attacker)), 0, "proceeds zero hone chahiye");
    }

    function testOnlyOwnerCanSetFeeAndFeeCap() public {
        vm.prank(stranger);
        vm.expectRevert(NftMarketplace.NftMarketplace__NotMarketplaceOwner.selector);
        marketplace.setFeeBps(100);

        // Owner (ye contract) fee badal sakta hai lekin 10% se zyada nahi.
        marketplace.setFeeBps(500);
        assertEq(marketplace.getFeeBps(), 500, "fee update nahi hui");
        vm.expectRevert(abi.encodeWithSelector(NftMarketplace.NftMarketplace__FeeTooHigh.selector, 1001));
        marketplace.setFeeBps(1001);
    }

    function testDoubleListingReverts() public {
        uint256 tokenId = _mintAndList();
        vm.prank(seller);
        vm.expectRevert(
            abi.encodeWithSelector(NftMarketplace.NftMarketplace__AlreadyListed.selector, address(nft), tokenId)
        );
        marketplace.listItem(address(nft), tokenId, PRICE);
    }
}
