//
//  SystemExtensionHelper.swift
//  EduVPN
//

#if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION

import Cocoa
import Combine
import SystemExtensions

enum SystemExtensionHelperError: String, Error {
    case rebootRequiredError = "Reboot required"
    case unknownError = "Unknown error"
}

class SystemExtensionHelper: NSObject {
    let logger: Logger

    @Published var needsUserApproval: Bool = false

    init(logger: Logger) {
        self.logger = logger
    }

    func requestSystemExtensionInstallation() {
        logger.log("\(#function)")
        guard let appId = Bundle.main.bundleIdentifier else { fatalError("missing bundle id") }
        let tunnelExtensionBundleId = "\(appId).TunnelExtension"
        let request = OSSystemExtensionRequest.activationRequest(
            forExtensionWithIdentifier: tunnelExtensionBundleId,
            queue: DispatchQueue.main)
        request.delegate = self
        OSSystemExtensionManager.shared.submitRequest(request)
    }
}

extension SystemExtensionHelper: OSSystemExtensionRequestDelegate {
    func request(_ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties, withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction {
        logger.log("System Extension: Replacing version \(existing.bundleShortVersion) with version \(ext.bundleShortVersion)")
        return .replace
    }

    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        logger.log("System Extension: Needs user approval")
        self.needsUserApproval = true
    }

    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        if result == .completed {
            logger.log("System Extension: Loading complete")
        } else if result == .willCompleteAfterReboot {
            logger.log("System Extension: Loading requires reboot")
        } else {
            logger.log("System Extension: OSSystemExtensionRequest code = \(result.rawValue)")
        }
    }

    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        logger.log("System Extension: Error: \(error)")
    }
}

#endif
