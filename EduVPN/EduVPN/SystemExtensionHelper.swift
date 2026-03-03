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

    private var ensureSystemExtensionIsInstalledContinuation: CheckedContinuation<Bool, any Error>?
    private var didLastInstallationRequestRequireUserApproval = false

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
        if #available(macOS 15.1, *) {
            do {
                try OSSystemExtensionsWorkspace.shared.addObserver(self)
            } catch {
                logger.log("Error observing system extension workspace: \(error)")
            }
        } else {
            // Fallback on earlier versions
        }
        self.didLastInstallationRequestRequireUserApproval = false
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    func requestSystemExtensionInstallationIfPreviouslyEnabled() {
        self.logger.log("\(#function): hasSystemExtensionBeenEnabled = \(hasSystemExtensionBeenEnabled)")
        if self.hasSystemExtensionBeenEnabled {
            self.requestSystemExtensionInstallation()
        }
    }

    func ensureSystemExtensionIsInstalled() async throws -> Bool {
        self.logger.log("\(#function)")
        let neededUserApproval = try await withCheckedThrowingContinuation { continuation in
            self.ensureSystemExtensionIsInstalledContinuation = continuation
            self.requestSystemExtensionInstallation()
        }
        return neededUserApproval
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
        self.didLastInstallationRequestRequireUserApproval = true
    }

    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        if result == .completed {
            logger.log("System Extension: Loading complete")
            self.installationState = .installed
            self.hasSystemExtensionBeenEnabled = true
            self.ensureSystemExtensionIsInstalledContinuation?.resume(returning: self.didLastInstallationRequestRequireUserApproval)
        } else if result == .willCompleteAfterReboot {
            logger.log("System Extension: Loading requires reboot")
            self.installationState = .failed(message: "Please reboot the machine")
            self.hasSystemExtensionBeenEnabled = false
            self.ensureSystemExtensionIsInstalledContinuation?.resume(throwing: SystemExtensionHelperError.rebootRequiredError)
        } else {
            logger.log("System Extension: OSSystemExtensionRequest code = \(result.rawValue)")
            self.installationState = .failed(message: "Unknown error")
            self.hasSystemExtensionBeenEnabled = false
            self.ensureSystemExtensionIsInstalledContinuation?.resume(throwing: SystemExtensionHelperError.unknownError)
        }
    }

    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        logger.log("System Extension: Error: \(error)")
        if let systemExtensionError = error as? OSSystemExtensionError,
           systemExtensionError.code == .requestSuperseded {
            // This error is because a second request has been made while a first request was in flight,
            // most likely because the user clicked "Try Again".
            // This error should not be shown to the user.
        } else {
            self.installationState = .failed(message: "Internal error")
            self.hasSystemExtensionBeenEnabled = false
        }
        self.ensureSystemExtensionIsInstalledContinuation?.resume(throwing: error)
    }
}

@available(macOS 15.1, *)
extension SystemExtensionHelper: OSSystemExtensionsWorkspaceObserver {
    func systemExtensionWillBecomeEnabled(_ systemExtensionInfo: OSSystemExtensionInfo) {
        logger.log("systemExtensionWillBecomeEnabled: \(systemExtensionInfo)")
    }

    func systemExtensionWillBecomeDisabled(_ systemExtensionInfo: OSSystemExtensionInfo) {
        logger.log("systemExtensionWillBecomeDisabled: \(systemExtensionInfo)")
    }

    func systemExtensionWillBecomeInactive(_ systemExtensionInfo: OSSystemExtensionInfo) {
        logger.log("systemExtensionWillBecomeInactive: \(systemExtensionInfo)")
    }
}

#endif
