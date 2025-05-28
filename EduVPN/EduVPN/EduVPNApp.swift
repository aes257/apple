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
    @AppStorage(UserDefaultsKeys.showInDockKey.rawValue) private var showInDock: Bool = true

    var body: some Scene {
        Window(Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "EduVPN", id: "mainWindow") {
            MainView(eduVPNCommon: EduVPNCommon.shared)
                .onChange(of: showInDock) { showInDock in
                    appDelegate.setShowInDock(enabled: showInDock)
                }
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
