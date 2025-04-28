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

        var sectionHeaderImageResourceName: String {
            switch serverType {
                case .instituteAccess:
                    return "SectionHeaderSecureInternet"
                case .secureInternet:
                    return "SectionHeaderSecureInternet"
                case .custom:
                    return "SectionHeaderCustomServer"
            }
        }
    }

    @Published var sections: [Section] = []
    @Published var isTunnelManagerInitialized: Bool = false
    @Published var connectedOnInitServer: EduVPNCommon.Server? = nil

    let eduVPNCommon: EduVPNCommon
    var tunnelManager: TunnelManager? = nil
    var notificationManager = NotificationManager()

    var clientId: String {
        self.eduVPNCommon.clientId
    }

    init(eduVPNCommon: EduVPNCommon) {
        self.eduVPNCommon = eduVPNCommon
        self.update()
    }

    func initializeTunnelManager() async {
        do {
            let tunnelManager = try await TunnelManager.create()
            self.tunnelManager = tunnelManager
            self.isTunnelManagerInitialized = true
            if tunnelManager.isVPNOn() {
                if let currentServer = eduVPNCommon.getCurrentServer() {
                    if let serverInfo = tunnelManager.currentServerInfo() {
                        if (serverInfo.serverType == currentServer.serverType),
                           (serverInfo.serverId == currentServer.serverId) {
                            connectedOnInitServer = currentServer
                        } else {
                            try await tunnelManager.disableVPN()
                            connectedOnInitServer = nil
                        }
                    }
                }
            }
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
