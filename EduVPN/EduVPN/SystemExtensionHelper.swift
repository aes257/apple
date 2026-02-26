//
//  SystemExtensionHelper.swift
//  EduVPN
//

#if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION

import Cocoa
import Combine
import SwiftUI
import SystemExtensions

enum SystemExtensionHelperError: String, Error {
    case rebootRequiredError = "Reboot required"
    case unknownError = "Unknown error"
}

class SystemExtensionHelper: NSObject {
    let logger: Logger

    @AppStorage(UserDefaultsKeys.hasSystemExtensionBeenEnabledKey.rawValue) private(set) var hasSystemExtensionBeenEnabled: Bool = false

    enum SystemExtensionInstallationState {
        case notRequested
        case needsUserApproval
        case failed(message: String)
        case installed
    }

    @Published var installationState: SystemExtensionInstallationState = .notRequested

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

    func requestSystemExtensionInstallationIfPreviouslyEnabled() {
        self.logger.log("\(#function): hasSystemExtensionBeenEnabled = \(hasSystemExtensionBeenEnabled)")
        if self.hasSystemExtensionBeenEnabled {
            self.requestSystemExtensionInstallation()
        }
    }
}

extension SystemExtensionHelper: OSSystemExtensionRequestDelegate {
    func request(_ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties, withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction {
        logger.log("System Extension: Replacing version \(existing.bundleShortVersion) with version \(ext.bundleShortVersion)")
        return .replace
    }

    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        logger.log("System Extension: Needs user approval")
        self.installationState = .needsUserApproval
        self.hasSystemExtensionBeenEnabled = false
    }

    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        if result == .completed {
            logger.log("System Extension: Loading complete")
            self.installationState = .installed
            self.hasSystemExtensionBeenEnabled = true
        } else if result == .willCompleteAfterReboot {
            logger.log("System Extension: Loading requires reboot")
            self.installationState = .failed(message: "Please reboot the machine")
            self.hasSystemExtensionBeenEnabled = false
        } else {
            logger.log("System Extension: OSSystemExtensionRequest code = \(result.rawValue)")
            self.installationState = .failed(message: "Unknown error")
            self.hasSystemExtensionBeenEnabled = false
        }
    }

    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        logger.log("System Extension: Error: \(error)")
        self.installationState = .failed(message: "Internal error")
        self.hasSystemExtensionBeenEnabled = false
    }
}

#endif
