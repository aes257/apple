//
//  EduVPNApp.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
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
    @AppStorage(UserDefaultsKeys.launchAtLoginKey.rawValue) private var launchAtLogin: Bool = false
    #endif

    @State private var isSettingsShown = false
    @StateObject private var mainViewModel = MainViewModel()

    var body: some Scene {
        #if os(macOS)
        Window(Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "EduVPN", id: "mainWindow") {
            MainView(viewModel: mainViewModel, appDelegate: appDelegate, isSettingsShown: $isSettingsShown)
                .onChange(of: showInDock) { showInDock in
                    appDelegate.setShowInDock(enabled: showInDock)
                }
                .onChange(of: launchAtLogin) { launchAtLogin in
                    appDelegate.launchAtLogin(enabled: launchAtLogin)
                }
        }
        .defaultSize(width: 360, height: 480)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            AppMenuCommands(isSettingsShown: $isSettingsShown)
        }
        MenuBarExtra(
            isInserted: $showInStatusBar,
            content: {
                StatusMenu(isSettingsShown: $isSettingsShown)
            },
            label: {
                StatusMenuImage()
            }
        )
        #endif

        #if os(iOS)
        WindowGroup {
            MainView(viewModel: mainViewModel, appDelegate: nil, isSettingsShown: $isSettingsShown)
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
