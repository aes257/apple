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
            isInserted: $showInStatusBar,
            content: {
                StatusMenu()
            },
            label: {
                StatusMenuImage()
            }
        )
        #endif
    }
}

struct StatusMenuImage: View {
    @AppStorage(UserDefaultsKeys.isStatusItemInColorKey.rawValue) private var isStatusItemInColor: Bool = false
    @ObservedObject var menuBridge = MenuBridge.shared

    var body: some View {
        Image("StatusItem\(isStatusItemInColor ? "Color" : "Grayscale")\(menuBridge.activeServerState.statusImageResourceSuffix)")
    }
}
