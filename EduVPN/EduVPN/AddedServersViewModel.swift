//
//  AddedServersViewModel.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

@MainActor
class AddedServersViewModel: ObservableObject {
    enum Server: Identifiable, Hashable, Equatable {
        case instituteAccessServer(EduVPNCommon.InsituteAccessServerData)
        case secureInternetServer(EduVPNCommon.SecureInternetServerData)
        case customServer(EduVPNCommon.SimpleServerData)

        var serverId: String {
            switch self {
            case .instituteAccessServer(let serverData):
                serverData.identifier
            case .secureInternetServer(let serverData):
                serverData.identifier
            case .customServer(let serverData):
                serverData.identifier
            }
        }

        var displayName: String {
            switch self {
            case .instituteAccessServer(let serverData):
                serverData.displayName?["en"] ?? "Unknown"
            case .secureInternetServer(let serverData):
                serverData.displayName?["en"] ?? "Unknown"
            case .customServer(let serverData):
                serverData.displayName?["en"] ?? "Unknown"
            }
        }

        var supportContacts: String {
            switch self {
            case .instituteAccessServer(let serverData):
                serverData.supportContacts?.joined(separator: ", ") ?? ""
            case .secureInternetServer(let serverData):
                serverData.supportContacts?.joined(separator: ", ") ?? ""
            case .customServer(_):
                ""
            }
        }

        var id: String { serverId }

        func hash(into hasher: inout Hasher) {
            hasher.combine(serverId)
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
            case (.instituteAccessServer, .instituteAccessServer),
                (.secureInternetServer, .secureInternetServer),
                (.customServer, .customServer):
                return (lhs.serverId == rhs.serverId)
            default:
                return false
            }
        }
    }

    struct Section: Identifiable {
        let serverType: EduVPNCommon.ServerType
        let servers: [Server]

        var title: String { serverType.description }
        var id: EduVPNCommon.ServerType { serverType }
    }

    @Published var sections: [Section] = []

    let eduVPNCommon: EduVPNCommon

    init(eduVPNCommon: EduVPNCommon) {
        self.eduVPNCommon = eduVPNCommon
        self.update()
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
