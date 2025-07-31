//
//  EduVPNApp.swift
//  EduVPN
//

import AuthenticationServices
import EduVPNCommon
import SwiftUI

@main
struct EduVPNApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    @AppStorage(UserDefaultsKeys.showInStatusBarKey.rawValue) private var showInStatusBar: Bool = true
    @AppStorage(UserDefaultsKeys.showInDockKey.rawValue) private var showInDock: Bool = true
    #endif

    var body: some Scene {
        #if os(macOS)
        Window(Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "EduVPN", id: "mainWindow") {
            MainView(eduVPNCommon: EduVPNCommon.shared, appDelegate: appDelegate)
                .onChange(of: showInDock) { showInDock in
                    appDelegate.setShowInDock(enabled: showInDock)
                }
        }
        .defaultSize(width: 360, height: 480)
        .windowToolbarStyle(.unified(showsTitle: false))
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

        #if os(iOS)
        WindowGroup {
            MainView(eduVPNCommon: EduVPNCommon.shared)
        }
        #endif
    }
}

#if os(macOS)
struct StatusMenuImage: View {
    @AppStorage(UserDefaultsKeys.isStatusItemInColorKey.rawValue) private var isStatusItemInColor: Bool = false
    @ObservedObject var menuBridge = MenuBridge.shared

    var body: some View {
        Image("StatusItem\(isStatusItemInColor ? "Color" : "Grayscale")\(menuBridge.activeServerState.statusImageResourceSuffix)")
    }
}
#endif
