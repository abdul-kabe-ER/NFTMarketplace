// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title MinimalNft
 * @notice Marketplace ke saath test karne ke liye chhota sa ERC721.
 * @dev Sirf wohi functions jo marketplace ko chahiyein: mint, ownerOf,
 *      balanceOf, approve, getApproved, setApprovalForAll, isApprovedForAll,
 *      transferFrom, tokenURI. Koi external library nahi.
 */
contract MinimalNft {
    error MinimalNft__ZeroAddress();
    error MinimalNft__TokenDoesNotExist(uint256 tokenId);
    error MinimalNft__NotOwnerNorApproved(address caller, uint256 tokenId);
    error MinimalNft__TransferFromIncorrectOwner(address from, uint256 tokenId);

    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);
    event Approval(address indexed owner, address indexed approved, uint256 indexed tokenId);
    event ApprovalForAll(address indexed owner, address indexed operator, bool approved);

    string public name;
    string public symbol;

    uint256 private s_tokenCounter;
    mapping(uint256 tokenId => address owner) private s_owners;
    mapping(address owner => uint256 balance) private s_balances;
    mapping(uint256 tokenId => address approved) private s_tokenApprovals;
    mapping(address owner => mapping(address operator => bool)) private s_operatorApprovals;
    mapping(uint256 tokenId => string uri) private s_tokenUris;

    constructor(string memory name_, string memory symbol_) {
        name = name_;
        symbol = symbol_;
    }

    /// @notice Naya NFT mint karo, token id wapas milti hai.
    function mint(address to, string memory uri) external returns (uint256 tokenId) {
        if (to == address(0)) revert MinimalNft__ZeroAddress();
        tokenId = s_tokenCounter;
        s_tokenCounter++;
        s_owners[tokenId] = to;
        s_balances[to] += 1;
        s_tokenUris[tokenId] = uri;
        emit Transfer(address(0), to, tokenId);
    }

    function ownerOf(uint256 tokenId) public view returns (address) {
        address owner = s_owners[tokenId];
        if (owner == address(0)) revert MinimalNft__TokenDoesNotExist(tokenId);
        return owner;
    }

    function balanceOf(address owner) external view returns (uint256) {
        if (owner == address(0)) revert MinimalNft__ZeroAddress();
        return s_balances[owner];
    }

    function tokenURI(uint256 tokenId) external view returns (string memory) {
        if (s_owners[tokenId] == address(0)) revert MinimalNft__TokenDoesNotExist(tokenId);
        return s_tokenUris[tokenId];
    }

    function getApproved(uint256 tokenId) public view returns (address) {
        if (s_owners[tokenId] == address(0)) revert MinimalNft__TokenDoesNotExist(tokenId);
        return s_tokenApprovals[tokenId];
    }

    function isApprovedForAll(address owner, address operator) public view returns (bool) {
        return s_operatorApprovals[owner][operator];
    }

    function approve(address to, uint256 tokenId) external {
        address owner = ownerOf(tokenId);
        if (msg.sender != owner && !isApprovedForAll(owner, msg.sender)) {
            revert MinimalNft__NotOwnerNorApproved(msg.sender, tokenId);
        }
        s_tokenApprovals[tokenId] = to;
        emit Approval(owner, to, tokenId);
    }

    function setApprovalForAll(address operator, bool approved) external {
        if (operator == address(0)) revert MinimalNft__ZeroAddress();
        s_operatorApprovals[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    function transferFrom(address from, address to, uint256 tokenId) public {
        if (to == address(0)) revert MinimalNft__ZeroAddress();
        address owner = ownerOf(tokenId);
        if (owner != from) revert MinimalNft__TransferFromIncorrectOwner(from, tokenId);
        bool authorized =
            msg.sender == owner || s_tokenApprovals[tokenId] == msg.sender || isApprovedForAll(owner, msg.sender);
        if (!authorized) revert MinimalNft__NotOwnerNorApproved(msg.sender, tokenId);
        s_tokenApprovals[tokenId] = address(0);
        s_balances[from] -= 1;
        s_balances[to] += 1;
        s_owners[tokenId] = to;
        emit Transfer(from, to, tokenId);
    }

    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return interfaceId == 0x01ffc9a7 || interfaceId == 0x80ac58cd || interfaceId == 0x5b5e139f;
    }
}
