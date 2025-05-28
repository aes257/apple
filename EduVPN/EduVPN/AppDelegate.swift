//
//  AppDelegate.swift
//  EduVPN
//

import AppKit
import EduVPNCommon
import SwiftUI

#if os(macOS)
class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        do {
            try EduVPNCommon.shared.deregister()
        } catch {
            NSLog("Error while deregistering: \(error.localizedDescription)")
        }
        return .terminateNow
    }
}
#endif
