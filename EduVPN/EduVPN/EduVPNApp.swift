//
//  EduVPNApp.swift
//  EduVPN
//

import AuthenticationServices
import EduVPNCommon
import SwiftUI

@main
struct EduVPNApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    @AppStorage(UserDefaultsKeys.showInStatusBarKey.rawValue) private var showInStatusBar: Bool = true
    @AppStorage(UserDefaultsKeys.isStatusItemInColorKey.rawValue) private var isStatusItemInColor: Bool = false

    var body: some Scene {
        Window(Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "EduVPN", id: "mainWindow") {
            MainView(eduVPNCommon: EduVPNCommon.shared)
        }
        #if os(macOS)
        .defaultSize(width: 360, height: 480)
        .windowToolbarStyle(.unified(showsTitle: false))
        #endif
        #if os(macOS)
        MenuBarExtra(
            "Status Menu",
            image: "StatusItem\(isStatusItemInColor ? "Color" : "Grayscale")NotConnected",
            isInserted: $showInStatusBar) {
                StatusMenu()
        }
        #endif
    }
}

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
