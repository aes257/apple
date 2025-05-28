//
//  StatusMenu.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

#if os(macOS)
struct StatusMenu: View {
    @ObservedObject var menuBridge = MenuBridge.shared

    var body: some View {
        Text(menuBridge.activeServerState.description)
        if let displayName = menuBridge.activeServerDetailViewModel?.server.displayName {
            Button(displayName) {
                print("TODO Show Window")
            }
        }
        Divider()
        ForEach(menuBridge.servers) { server in
            Toggle(server.displayName, isOn: MenuBridge.shared.binding(serverId: server.serverId))
                .disabled(menuBridge.activeServerState != .notStarted
                          && menuBridge.activeServerState != .notConnected
                          && menuBridge.activeServerState != .connected)
        }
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
