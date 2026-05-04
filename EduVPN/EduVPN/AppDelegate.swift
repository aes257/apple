//
//  AppDelegate.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

#if os(macOS)
import AppKit
import ServiceManagement
#endif

import EduVPNCommon
import SwiftUI

#if os(macOS)
@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    @AppStorage(UserDefaultsKeys.showInStatusBarKey.rawValue) private var showInStatusBar: Bool = true
    @AppStorage(UserDefaultsKeys.showInDockKey.rawValue) private var showInDock: Bool = true
    @AppStorage(UserDefaultsKeys.launchAtLoginKey.rawValue) private var launchAtLogin: Bool = false

    var mainViewModel: MainViewModel? = nil

    func applicationWillFinishLaunching(_ notification: Notification) {
        if showInDock {
            NSApp.setActivationPolicy(.regular)
        } else {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        mainViewModel?.logger.log("applicationShouldTerminate")
        guard let tunnelManager = mainViewModel?.tunnelManager else {
            mainViewModel?.logger.log("applicationShouldTerminate: No tunnelManager. Returning terminateNow.")
            return .terminateNow
        }

        if !tunnelManager.isVPNOn() {
            mainViewModel?.logger.log("applicationShouldTerminate: VPN is not on. Returning terminateNow.")
            return .terminateNow
        }

        if isQuittingForLogoutShutdownOrRestart() {
            mainViewModel?.logger.log("applicationShouldTerminate: Invoking silentlyStopVPNAndQuit")
            return silentlyStopVPNAndQuit(tunnelManager: tunnelManager)
        } else {
            mainViewModel?.logger.log("applicationShouldTerminate: Showing confirmation alert")
            return showAlertConfirmingStopVPNAndQuit(tunnelManager: tunnelManager)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return !showInStatusBar
    }

    func applicationWillTerminate(_ notification: Notification) {
        mainViewModel?.logger.log("applicationWillTerminate")
        do {
            try EduVPNCommon.shared.deregister()
        } catch {
            mainViewModel?.logger.log("Error while deregistering: \(#function): \(error.localizedDescription)")
        }
    }
}

extension AppDelegate {
    func setShowInDock(enabled isEnabled: Bool) {
        if isEnabled {
            if NSApp.activationPolicy() != .regular {
                NSApp.setActivationPolicy(.regular)
            }
        } else {
            if NSApp.activationPolicy() != .accessory {
                NSApp.setActivationPolicy(.accessory)
                DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(1)) {
                    NSApp.unhide(nil)
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
    }

    func launchAtLogin(enabled isEnabled: Bool) {
        let service = SMAppService.mainApp
        if isEnabled {
            do {
                try service.register()
            } catch {
                mainViewModel?.logger.log("Error registering as login item: \(error)")
            }
        } else {
            do {
                try service.unregister()
            } catch {
                mainViewModel?.logger.log("Error deregistering as login item: \(error)")
            }
        }
    }

    private func showAlertConfirmingStopVPNAndQuit(
        tunnelManager: TunnelManager) -> NSApplication.TerminateReply {

            let alert = NSAlert()
            alert.alertStyle = .warning

            let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "EduVPN"
            alert.messageText = NSLocalizedString(
                "Are you sure you want to quit \(appName)?",
                comment: "macOS alert title on attempt to quit app")
            alert.informativeText = NSLocalizedString(
                "The active VPN connection will be stopped when you quit.",
                comment: "macOS alert text on attempt to quit app")
            alert.addButton(withTitle: NSLocalizedString(
                "Stop VPN & Quit",
                comment: "macOS alert button on attempt to quit app"))
            alert.addButton(withTitle: NSLocalizedString(
                "Cancel", comment: "button title"))

            func handleQuitConfirmationResult(_ result: NSApplication.ModalResponse) {
                if case .alertFirstButtonReturn = result {
                    if tunnelManager.isVPNOn() {
                        Task {
                            if let currentServerDetailViewModel = mainViewModel?.currentServerDetailViewModel {
                                await currentServerDetailViewModel.cancelConnection(nextLaunchBehaviour: .autoPushAndConnect)
                                NSApp.reply(toApplicationShouldTerminate: true)
                            } else {
                                do {
                                    try await tunnelManager.disableVPN()
                                    NSApp.reply(toApplicationShouldTerminate: true)
                                } catch {
                                    mainViewModel?.logger.log("Error turning off VPN: \(#function): \(error)")
                                }
                            }
                        }
                    } else {
                        NSApp.reply(toApplicationShouldTerminate: true)
                    }
            } else {
                NSApp.reply(toApplicationShouldTerminate: false)
            }
        }

        if let window = NSApp.windows.first {
            alert.beginSheetModal(for: window) { result in
                handleQuitConfirmationResult(result)
            }
        } else {
            let result = alert.runModal()
            handleQuitConfirmationResult(result)
        }

        return .terminateLater
    }

    private func silentlyStopVPNAndQuit(tunnelManager: TunnelManager) -> NSApplication.TerminateReply {
        if tunnelManager.isVPNOn() {
            Task {
                if let currentServerDetailViewModel = mainViewModel?.currentServerDetailViewModel {
                    await currentServerDetailViewModel.cancelConnection(nextLaunchBehaviour: .autoPushAndConnect)
                    NSApp.reply(toApplicationShouldTerminate: true)
                } else {
                    do {
                        try await tunnelManager.disableVPN()
                        NSApp.reply(toApplicationShouldTerminate: true)
                    } catch {
                        mainViewModel?.logger.log("Error turning off VPN: \(#function): \(error)")
                    }
                }
            }
            return .terminateLater
        } else {
            return .terminateNow
        }
    }

    private func isQuittingForLogoutShutdownOrRestart() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else {
            return false
        }
        guard let reasonCode = event.attributeDescriptor(forKeyword: kAEQuitReason) else {
            return false
        }
        switch reasonCode.enumCodeValue {
        case kAELogOut, kAEReallyLogOut,
             kAEShowShutdownDialog, kAEShutDown,
             kAEShowRestartDialog, kAERestart:
            return true
        default:
            return false
        }
    }

}
#endif
