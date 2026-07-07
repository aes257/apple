//
//  StatusMenu.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

import EduVPNCommon
import SwiftUI

#if os(macOS)
struct StatusMenu: View {
    @ObservedObject var menuBridge = MenuBridge.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL

    let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "app"

    @Binding var isSettingsShown: Bool

    var body: some View {
        Text(menuBridge.activeServerState.description)
        if menuBridge.activeServerState.isOnState, let displayName = menuBridge.mainViewModel?.currentServerDetailViewModel?.server.displayName {
            Text(displayName)
        }
        Divider()
        ForEach(menuBridge.servers) { server in
            Toggle(server.displayName, isOn: MenuBridge.shared.binding(uniqueId: server.uniqueId))
                .disabled((menuBridge.activeServerState != .notStarted
                          && menuBridge.activeServerState != .notConnected
                          && menuBridge.activeServerState != .connected) ||
                          (menuBridge.mainViewModel?.updateManager.isOpeningInstallerPackage ?? false) ||
                          (menuBridge.mainViewModel?.isSystemExtensionActivationControlsShown ?? false) ||
                          (menuBridge.mainViewModel?.isAuthInProgress ?? false))
        }
        Divider()
        Button("Show \(appName) window") {
            MenuActions.showWindow(openWindow)
        }
        Divider()
        Button("Settings...") {
            MenuActions.showWindow(openWindow)
            isSettingsShown = true
        }
        Button("About \(appName)") {
            MenuActions.showAboutPanel()
        }
        Button("Help") {
            MenuActions.openHelpWebsite(openURL)
        }
        Divider()
        Button("Quit \(appName)") {
            NSApp.terminate(nil)
        }
    }
}

struct AppMenuCommands: Commands {
    @ObservedObject var menuBridge = MenuBridge.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL

    let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "app"

    @Binding var isSettingsShown: Bool
    @AppStorage(UserDefaultsKeys.isCheckingForUpdatesAllowedKey.rawValue) private var isCheckingForUpdatesAllowed: Bool = true

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About \(appName)") {
                MenuActions.showAboutPanel()
            }
        }
        CommandGroup(after: .appInfo) {
            Divider()
            Button("Settings...") {
                if NSApp.mainWindow == nil {
                    openWindow(id: "mainWindow")
                }
                NSApp.mainWindow?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                isSettingsShown = true
            }
            .keyboardShortcut(",", modifiers: [.command])
            #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
            if isCheckingForUpdatesAllowed {
                Button("Check for Updates") {
                    menuBridge.mainViewModel?.updateManager.beginCheckForUpdatesExplicit()
                }
            }
            #endif
        }
    }
}

struct MenuActions {
    static func showAboutPanel() {
        NSApp.activate(ignoringOtherApps: true)
        var sourceRepositoryLink: String { "https://codeberg.org/eduVPN/apple/" }
        var sourceRepositoryLinkMessage: NSAttributedString {
            let url = URL(string: sourceRepositoryLink)! // swiftlint:disable:this force_unwrapping
            let font = NSFont.systemFont(ofSize: 10, weight: .light)
            let string = NSMutableAttributedString(
                string: NSLocalizedString(
                    "Copyright © 2017-2026 The Commons Conservancy. All rights reserved. For source code and licenses, please see: ",
                    comment: "macOS about panel message"),
                attributes: [.font: font])
            let linkedString = NSAttributedString(
                string: sourceRepositoryLink,
                attributes: [.link: url, .font: font])
            string.append(linkedString)
            return string
        }
        var buildVersion = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
        buildVersion.append(") (Developer ID")
        #endif
        NSApp.orderFrontStandardAboutPanel(options: [
            .version: buildVersion,
            .credits: sourceRepositoryLinkMessage
        ])
    }

    @MainActor static func openHelpWebsite(_ openURL: OpenURLAction) {
        let clientId = EduVPNCommon.shared.clientId
        if let urlString = ClientConfiguration.supportURLString[clientId],
           let url = URL(string: urlString) {
            openURL(url)
        } else {
            NSLog("App support URL not found")
        }
    }

    static func showWindow(_ openWindow: OpenWindowAction) {
        if NSApp.mainWindow == nil {
            openWindow(id: "mainWindow")
        }
        NSApp.mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@MainActor
class MenuBridge: ObservableObject {
    @Published var servers: [EduVPNCommon.Server] = []
    @Published var activeServerState: ServerDetailViewModel.State = .notStarted

    weak var mainViewModel: MainViewModel? = nil

    static var shared = MenuBridge()

    func binding(uniqueId: String) -> Binding<Bool> {
        Binding<Bool>(
            get: {
                if self.activeServerState.isOnState {
                    return (self.mainViewModel?.currentServerDetailViewModel?.server.uniqueId == uniqueId)
                } else {
                    return false
                }
            },
            set: { newValue in
                if newValue {
                    // The server corresponding to uniqueId was turned ON through the status menu
                    if let currentServerDetailViewModel = self.mainViewModel?.currentServerDetailViewModel {
                        if currentServerDetailViewModel.server.uniqueId == uniqueId {
                            if !currentServerDetailViewModel.isVPNOn() {
                                Task {
                                    await currentServerDetailViewModel.proceedToConnect()
                                }
                            }
                        } else {
                            // We need to connect to a different server
                            Task { [weak self] in
                                await currentServerDetailViewModel.cancelConnection()
                                if let self = self, let mainViewModel = self.mainViewModel {
                                    mainViewModel.resetNavigationPathWithoutAnimation()
                                    assert(mainViewModel.currentServerDetailViewModel == nil)
                                    if let server = self.servers.first(where: { uniqueId == $0.uniqueId }) {
                                        let newViewModel = mainViewModel.serverDetailViewModel(server: server, shouldAutoConnect: false)
                                        mainViewModel.pushToNavigationPathWithoutAnimation(pathComponent: "server:\(server.uniqueId)")
                                        await newViewModel.proceedToConnect()
                                    }
                                }
                            }
                        }
                    } else {
                        // No server is active, and we need to connect to a server
                        Task { [weak self] in
                            if let self = self, let mainViewModel = self.mainViewModel {
                                mainViewModel.resetNavigationPathWithoutAnimation()
                                assert(mainViewModel.currentServerDetailViewModel == nil)
                                if let server = self.servers.first(where: { uniqueId == $0.uniqueId }) {
                                    let newViewModel = mainViewModel.serverDetailViewModel(server: server, shouldAutoConnect: false)
                                    mainViewModel.pushToNavigationPathWithoutAnimation(pathComponent: "server:\(server.uniqueId)")
                                    await newViewModel.proceedToConnect()
                                }
                            }
                        }
                    }
                } else {
                    // The server corresponding to uniqueId was turned OFF through the status menu
                    if let currentServerDetailViewModel = self.mainViewModel?.currentServerDetailViewModel {
                        if (currentServerDetailViewModel.server.uniqueId != uniqueId) {
                            self.mainViewModel?.logger.log("MenuBridge.binding: currentServerDetailViewModel uniqueId \(currentServerDetailViewModel.server.uniqueId) doesn't match with the uniqueId of the server being turned off \(uniqueId)")
                        }
                        Task {
                            await currentServerDetailViewModel.cancelConnection(nextLaunchBehaviour: .autoPushAndConnect)
                        }
                    }
                }
            }
        )
    }
}
#endif
