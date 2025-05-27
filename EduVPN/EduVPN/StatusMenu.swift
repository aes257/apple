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
        Divider()
        ForEach(menuBridge.servers) { server in
            Toggle(server.displayName, isOn: MenuBridge.shared.binding(serverId: server.serverId))
        }
    }
}

class MenuBridge: ObservableObject {
    @Published var servers: [EduVPNCommon.Server] = []
    @Published var activeServerId: String?
    @Published var activeServerState: ServerDetailViewModel.State = .notStarted

    @Published var menuSelectedServerId: String?

    static var shared = MenuBridge()

    func binding(serverId: String) -> Binding<Bool> {
        Binding<Bool>(
            get: {
                self.activeServerId == serverId
            },
            set: { newValue in
                if newValue {
                    self.menuSelectedServerId = serverId
                } else {
                    if self.menuSelectedServerId == serverId {
                        self.menuSelectedServerId = nil
                    }
                }
            }
        )
    }
}
#endif
