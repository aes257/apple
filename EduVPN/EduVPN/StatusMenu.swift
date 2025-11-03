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
        if menuBridge.activeServerState.isOnState, let displayName = menuBridge.activeServerDetailViewModel?.server.displayName {
            Text(displayName)
        }
        Divider()
        ForEach(menuBridge.servers) { server in
            Toggle(server.displayName, isOn: MenuBridge.shared.binding(uniqueId: server.uniqueId))
                .disabled(menuBridge.activeServerState != .notStarted
                          && menuBridge.activeServerState != .notConnected
                          && menuBridge.activeServerState != .connected)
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
                    "Copyright © 2017-2025 The Commons Conservancy. All rights reserved. For source code and licenses, please see: ",
                    comment: "macOS about panel message"),
                attributes: [.font: font])
            let linkedString = NSAttributedString(
                string: sourceRepositoryLink,
                attributes: [.link: url, .font: font])
            string.append(linkedString)
            return string
        }
        NSApp.orderFrontStandardAboutPanel(options: [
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

class MenuBridge: ObservableObject {
    @Published var servers: [EduVPNCommon.Server] = []
    @Published var activeServerId: String?
    @Published var activeServerState: ServerDetailViewModel.State = .notStarted

    @Published var menuSelectedServerId: String?

    weak var activeServerDetailViewModel: ServerDetailViewModel?

    static var shared = MenuBridge()

    func binding(uniqueId: String) -> Binding<Bool> {
        Binding<Bool>(
            get: {
                self.activeServerId == uniqueId && self.activeServerState.isOnState
            },
            set: { newValue in
                if newValue {
                    if self.activeServerId != uniqueId {
                        Task {
                            await self.activeServerDetailViewModel?.cancelConnection()
                            await MainActor.run {
                                self.activeServerId = nil
                                self.menuSelectedServerId = uniqueId
                            }
                        }
                    }
                    if self.activeServerId == uniqueId && !self.activeServerState.isOnState {
                        Task {
                            await self.activeServerDetailViewModel?.proceedToConnect()
                        }
                    }
                } else {
                    if self.activeServerId == uniqueId {
                        Task {
                            await self.activeServerDetailViewModel?.cancelConnection()
                            await MainActor.run {
                                self.activeServerId = nil
                                self.menuSelectedServerId = nil
                            }
                        }
                    }
                }
            }
        )
    }
}
#endif
