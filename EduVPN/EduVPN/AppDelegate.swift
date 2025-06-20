//
//  AppDelegate.swift
//  EduVPN
//

#if os(macOS)
import AppKit
#endif

import EduVPNCommon
import SwiftUI

#if os(macOS)
@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    @AppStorage(UserDefaultsKeys.showInStatusBarKey.rawValue) private var showInStatusBar: Bool = true
    @AppStorage(UserDefaultsKeys.showInDockKey.rawValue) private var showInDock: Bool = true

    func applicationWillFinishLaunching(_ notification: Notification) {
        if showInDock {
            NSApp.setActivationPolicy(.regular)
        } else {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        do {
            try EduVPNCommon.shared.deregister()
        } catch {
            NSLog("Error while deregistering: \(error.localizedDescription)")
        }
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return !showInStatusBar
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
}
#endif
