//
//  AddedServersViewModel.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

@MainActor
class MainViewModel: ObservableObject {
    struct Section: Identifiable {
        let serverType: EduVPNCommon.ServerType
        let servers: [EduVPNCommon.Server]

        var title: String { serverType.description }
        var id: EduVPNCommon.ServerType { serverType }
    }

    @Published var sections: [Section] = []
    @Published var isTunnelManagerInitialized: Bool = false

    let eduVPNCommon: EduVPNCommon
    var tunnelManager: TunnelManager? = nil

    var clientId: String {
        self.eduVPNCommon.clientId
    }

    init(eduVPNCommon: EduVPNCommon) {
        self.eduVPNCommon = eduVPNCommon
        self.update()
    }

    func initializeTunnelManager() async {
        do {
            self.tunnelManager = try await TunnelManager.create()
            self.isTunnelManagerInitialized = true
        } catch {
            NSLog("Error: \(error)")
        }
    }

    func update() {
        Task {
            do {
                let servers = try await eduVPNCommon.listServers()
                let instituteAccessServers = servers.instituteAccessServers ?? []
                let secureInternetServer = servers.secureInternetServer
                let customServers = servers.customServers ?? []

                var sections: [Section] = []
                if !instituteAccessServers.isEmpty {
                    sections.append(
                        Section(
                            serverType: .instituteAccess,
                            servers: instituteAccessServers
                                .map { .instituteAccessServer($0) }
                        )
                    )
                }
                if let secureInternetServer = secureInternetServer {
                    sections.append(
                        Section(
                            serverType: .secureInternet,
                            servers: [.secureInternetServer(secureInternetServer)]
                        )
                    )
                }
                if !customServers.isEmpty {
                    sections.append(
                        Section(
                            serverType: .custom,
                            servers: customServers
                                .map { .customServer($0) }
                        )
                    )
                }

                NSLog("sections = \(sections)")
                self.sections = sections
            }
        }
    }
}
