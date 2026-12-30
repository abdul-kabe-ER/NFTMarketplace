// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Marketplace ko NFT contract se sirf ye functions chahiyein.
interface IERC721Minimal {
    function ownerOf(uint256 tokenId) external view returns (address);
    function getApproved(uint256 tokenId) external view returns (address);
    function isApprovedForAll(address owner, address operator) external view returns (bool);
    function transferFrom(address from, address to, uint256 tokenId) external;
}

/**
 * @title NftMarketplace
 * @author Saylani Blockchain Bootcamp
 * @notice NFT list karo, khareedo, listing cancel karo, aur apni kamai withdraw karo.
 * @dev Patrick Collins style. Aham baatein:
 *      - NFT seller ke wallet mein hi rehta hai (escrow nahi); marketplace ko sirf
 *        approval milti hai, buy ke waqt transferFrom se NFT buyer ko jata hai.
 *      - Paisay foran seller ko nahi bhejte; `s_proceeds` mein jama hote hain aur
 *        seller khud `withdrawProceeds` se nikalta hai (pull-payment pattern).
 *      - Har sale par marketplace fee (basis points mein, 100 bps = 1%) kat-ti hai.
 *      - Reentrancy se bachao: checks-effects-interactions + nonReentrant lock.
 */
contract NftMarketplace {
    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/
    error NftMarketplace__PriceMustBeAboveZero();
    error NftMarketplace__NotOwner(address nftAddress, uint256 tokenId);
    error NftMarketplace__NotApprovedForMarketplace(address nftAddress, uint256 tokenId);
    error NftMarketplace__AlreadyListed(address nftAddress, uint256 tokenId);
    error NftMarketplace__NotListed(address nftAddress, uint256 tokenId);
    error NftMarketplace__NotSeller(address nftAddress, uint256 tokenId);
    error NftMarketplace__PriceNotMet(address nftAddress, uint256 tokenId, uint256 price);
    error NftMarketplace__NoProceeds();
    error NftMarketplace__TransferFailed();
    error NftMarketplace__NotMarketplaceOwner();
    error NftMarketplace__FeeTooHigh(uint256 feeBps);
    error NftMarketplace__ReentrantCall();

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/
    event ItemListed(address indexed seller, address indexed nftAddress, uint256 indexed tokenId, uint256 price);
    event ItemBought(address indexed buyer, address indexed nftAddress, uint256 indexed tokenId, uint256 price);
    event ItemCancelled(address indexed seller, address indexed nftAddress, uint256 indexed tokenId);
    event ListingUpdated(address indexed seller, address indexed nftAddress, uint256 indexed tokenId, uint256 newPrice);
    event ProceedsWithdrawn(address indexed seller, uint256 amount);
    event FeeUpdated(uint256 newFeeBps);

    /*//////////////////////////////////////////////////////////////
                                 TYPES
    //////////////////////////////////////////////////////////////*/
    struct Listing {
        uint256 price;
        address seller;
    }

    /*//////////////////////////////////////////////////////////////
                            STATE VARIABLES
    //////////////////////////////////////////////////////////////*/
    uint256 public constant MAX_FEE_BPS = 1000; // zyada se zyada 10%
    uint256 private constant BPS_DENOMINATOR = 10_000;

    address private immutable i_owner;
    uint256 private s_feeBps;
    uint256 private s_reentrancyStatus; // 1 = khula, 2 = band (lock)

    mapping(address nftAddress => mapping(uint256 tokenId => Listing)) private s_listings;
    mapping(address seller => uint256 proceeds) private s_proceeds;

    /*//////////////////////////////////////////////////////////////
                                MODIFIERS
    //////////////////////////////////////////////////////////////*/
    /// @dev Reentrancy lock: function chalte hue dobara entry band.
    modifier nonReentrant() {
        if (s_reentrancyStatus == 2) revert NftMarketplace__ReentrantCall();
        s_reentrancyStatus = 2;
        _;
        s_reentrancyStatus = 1;
    }

    modifier onlyOwner() {
        if (msg.sender != i_owner) revert NftMarketplace__NotMarketplaceOwner();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                               CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/
    /// @param feeBps_ Marketplace fee basis points mein (masalan 250 = 2.5%).
    constructor(uint256 feeBps_) {
        if (feeBps_ > MAX_FEE_BPS) revert NftMarketplace__FeeTooHigh(feeBps_);
        i_owner = msg.sender;
        s_feeBps = feeBps_;
        s_reentrancyStatus = 1;
    }

    /*//////////////////////////////////////////////////////////////
                               LISTING
    //////////////////////////////////////////////////////////////*/
    /**
     * @notice Apna NFT sale ke liye list karo.
     * @dev Pehle NFT contract par marketplace ko approve karna lazmi hai, warna
     *      buy ke waqt marketplace transfer nahi kar sakay ga.
     */
    function listItem(address nftAddress, uint256 tokenId, uint256 price) external {
        if (price == 0) revert NftMarketplace__PriceMustBeAboveZero();
        if (s_listings[nftAddress][tokenId].price != 0) {
            revert NftMarketplace__AlreadyListed(nftAddress, tokenId);
        }
        IERC721Minimal nft = IERC721Minimal(nftAddress);
        if (nft.ownerOf(tokenId) != msg.sender) revert NftMarketplace__NotOwner(nftAddress, tokenId);
        if (nft.getApproved(tokenId) != address(this) && !nft.isApprovedForAll(msg.sender, address(this))) {
            revert NftMarketplace__NotApprovedForMarketplace(nftAddress, tokenId);
        }
        s_listings[nftAddress][tokenId] = Listing({price: price, seller: msg.sender});
        emit ItemListed(msg.sender, nftAddress, tokenId, price);
    }

    /// @notice Listed item ki price badlo (sirf seller).
    function updateListing(address nftAddress, uint256 tokenId, uint256 newPrice) external {
        if (newPrice == 0) revert NftMarketplace__PriceMustBeAboveZero();
        Listing storage listing = s_listings[nftAddress][tokenId];
        if (listing.price == 0) revert NftMarketplace__NotListed(nftAddress, tokenId);
        if (listing.seller != msg.sender) revert NftMarketplace__NotSeller(nftAddress, tokenId);
        listing.price = newPrice;
        emit ListingUpdated(msg.sender, nftAddress, tokenId, newPrice);
    }

    /// @notice Listing cancel karo (sirf seller). NFT seller ke paas hi rehta hai.
    function cancelListing(address nftAddress, uint256 tokenId) external {
        Listing memory listing = s_listings[nftAddress][tokenId];
        if (listing.price == 0) revert NftMarketplace__NotListed(nftAddress, tokenId);
        if (listing.seller != msg.sender) revert NftMarketplace__NotSeller(nftAddress, tokenId);
        delete s_listings[nftAddress][tokenId];
        emit ItemCancelled(msg.sender, nftAddress, tokenId);
    }

    /*//////////////////////////////////////////////////////////////
                                BUYING
    //////////////////////////////////////////////////////////////*/
    /**
     * @notice Listed NFT khareedo. `msg.value` price ke barabar ya zyada ho.
     * @dev Checks-Effects-Interactions: pehle listing delete aur proceeds update
     *      (effects), phir NFT transfer aur zyada paisay wapas (interactions).
     *      Fee kat kar seller ko baqi, fee marketplace owner ke proceeds mein.
     */
    function buyItem(address nftAddress, uint256 tokenId) external payable nonReentrant {
        Listing memory listing = s_listings[nftAddress][tokenId];
        if (listing.price == 0) revert NftMarketplace__NotListed(nftAddress, tokenId);
        if (msg.value < listing.price) {
            revert NftMarketplace__PriceNotMet(nftAddress, tokenId, listing.price);
        }

        // Effects
        delete s_listings[nftAddress][tokenId];
        uint256 fee = (listing.price * s_feeBps) / BPS_DENOMINATOR;
        s_proceeds[listing.seller] += listing.price - fee;
        if (fee > 0) s_proceeds[i_owner] += fee;
        emit ItemBought(msg.sender, nftAddress, tokenId, listing.price);

        // Interactions
        IERC721Minimal(nftAddress).transferFrom(listing.seller, msg.sender, tokenId);
        uint256 excess = msg.value - listing.price;
        if (excess > 0) {
            (bool ok,) = payable(msg.sender).call{value: excess}("");
            if (!ok) revert NftMarketplace__TransferFailed();
        }
    }

    /*//////////////////////////////////////////////////////////////
                              WITHDRAWALS
    //////////////////////////////////////////////////////////////*/
    /**
     * @notice Apni jama kamai (proceeds) withdraw karo.
     * @dev Pull-payment: pehle balance zero (effect), phir ETH bhejo (interaction).
     *      Agar bhejna fail ho to poori transaction revert, paisay zaya nahi hote.
     */
    function withdrawProceeds() external nonReentrant {
        uint256 amount = s_proceeds[msg.sender];
        if (amount == 0) revert NftMarketplace__NoProceeds();
        s_proceeds[msg.sender] = 0;
        emit ProceedsWithdrawn(msg.sender, amount);
        (bool ok,) = payable(msg.sender).call{value: amount}("");
        if (!ok) revert NftMarketplace__TransferFailed();
    }

    /*//////////////////////////////////////////////////////////////
                                 ADMIN
    //////////////////////////////////////////////////////////////*/
    /// @notice Marketplace fee badlo (sirf owner, zyada se zyada 10%).
    function setFeeBps(uint256 newFeeBps) external onlyOwner {
        if (newFeeBps > MAX_FEE_BPS) revert NftMarketplace__FeeTooHigh(newFeeBps);
        s_feeBps = newFeeBps;
        emit FeeUpdated(newFeeBps);
    }

    /*//////////////////////////////////////////////////////////////
                            VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/
    function getListing(address nftAddress, uint256 tokenId) external view returns (Listing memory) {
        return s_listings[nftAddress][tokenId];
    }

    function getProceeds(address seller) external view returns (uint256) {
        return s_proceeds[seller];
    }

    function getFeeBps() external view returns (uint256) {
        return s_feeBps;
    }

    function getOwner() external view returns (address) {
        return i_owner;
    }
}
