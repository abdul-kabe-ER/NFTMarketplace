// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {MinimalNft} from "../src/MinimalNft.sol";
import {NftMarketplace} from "../src/NftMarketplace.sol";

/// @notice Minimal cheatcode interface (forge-std nahi use kar rahe).
interface Vm {
    function startBroadcast() external;
    function stopBroadcast() external;
}

/**
 * @title DeployNftMarketplace
 * @notice MinimalNft aur NftMarketplace (2.5% fee) deploy karne ki script.
 * @dev Chalana: forge script script/DeployNftMarketplace.s.sol --rpc-url <RPC> --broadcast --private-key <KEY>
 */
contract DeployNftMarketplace {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 public constant FEE_BPS = 250; // 2.5%

    function run() external returns (MinimalNft nft, NftMarketplace marketplace) {
        vm.startBroadcast();
        nft = new MinimalNft("Saylani NFT", "SNFT");
        marketplace = new NftMarketplace(FEE_BPS);
        vm.stopBroadcast();
    }
}
