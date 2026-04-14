// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {IntentHubLog} from "../src/IntentHubLog.sol";

contract DeployIntentHubLog is Script {
    function run() external returns (address logAddr) {
        uint256 pk = vm.envUint("DEPLOYER_PRIVATE_KEY");
        vm.startBroadcast(pk);
        IntentHubLog logContract = new IntentHubLog();
        logAddr = address(logContract);
        vm.stopBroadcast();

        console2.log("IntentHubLog deployed at:", logAddr);
        console2.log("Add to .env:");
        console2.log("INTENT_HUB_LOG_ADDRESS=", logAddr);
        console2.log("NEXT_PUBLIC_INTENT_HUB_LOG_ADDRESS=", logAddr);
    }
}
