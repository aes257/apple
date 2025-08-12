//
//  StatusMenu.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

#if os(macOS)
struct StatusMenu: View {
    @ObservedObject var menuBridge = MenuBridge.shared
    @Environment(\.openWindow) private var openWindow

    let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "app"

    @Binding var isSettingsShown: Bool

    var body: some View {
        Text(menuBridge.activeServerState.description)
        if let displayName = menuBridge.activeServerDetailViewModel?.server.displayName {
            Divider()
            Button(displayName) {
                self.showWindow()
            }
        }
        Divider()
        ForEach(menuBridge.servers) { server in
            Toggle(server.displayName, isOn: MenuBridge.shared.binding(serverId: server.serverId))
                .disabled(menuBridge.activeServerState != .notStarted
                          && menuBridge.activeServerState != .notConnected
                          && menuBridge.activeServerState != .connected)
        }
        Divider()
        Button("Show \(appName) window") {
            self.showWindow()
        }
        Divider()
        Button("Settings...") {
            showWindow()
            isSettingsShown = true
        }
        Divider()
        Button("Quit \(appName)") {
            NSApp.terminate(nil)
        }
    }

    func showWindow() {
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

    func binding(serverId: String) -> Binding<Bool> {
        Binding<Bool>(
            get: {
                self.activeServerId == serverId
            },
            set: { newValue in
                if newValue {
                    if self.activeServerId != serverId {
                        Task {
                            await self.activeServerDetailViewModel?.cancelConnection()
                            await MainActor.run {
                                self.activeServerId = nil
                                self.menuSelectedServerId = serverId
                            }
                        }
                    }
                } else {
                    if self.activeServerId == serverId {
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
