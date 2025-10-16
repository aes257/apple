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
    @StateObject private var logger = Self.createLogger()
    @StateObject private var networkMonitor = NetworkMonitor()

    var body: some Scene {
        #if os(macOS)
        Window(Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "EduVPN", id: "mainWindow") {
            MainView(eduVPNCommon: EduVPNCommon.shared, logger: logger, networkMonitor: networkMonitor, appDelegate: appDelegate, isSettingsShown: $isSettingsShown)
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
            MainView(eduVPNCommon: EduVPNCommon.shared, logger: logger, networkMonitor: networkMonitor, isSettingsShown: $isSettingsShown)
        }
        #endif
    }

    static func createLogger() -> Logger {
        let appBundleId: String = Bundle.main.bundleIdentifier ?? ""
        var parentURL = try? FileManager.default.url(for: .applicationSupportDirectory,
                                                     in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
        #if os(macOS)
        parentURL?.appendPathComponent(appBundleId)
        #endif

        let logFileURL = parentURL?.appendingPathComponent("application.log")
        let tempLogFileURL = parentURL?.appendingPathComponent("temp.log")
        let logger = Logger(appComponent: .containerApp,
                            logFileURL: logFileURL,
                            tempFileURL: tempLogFileURL,
                            shouldTruncateTillLogSeparator: true,
                            canAppendLogSeparatorOnInit: true)
        logger.logAppVersion()
        return logger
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
