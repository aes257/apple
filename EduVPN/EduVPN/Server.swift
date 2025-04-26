//
//  Server.swift
//  EduVPN
//

import EduVPNCommon

extension EduVPNCommon.Server: @retroactive Identifiable, @retroactive Hashable, @retroactive Equatable {

    var serverType: EduVPNCommon.ServerType {
        switch self {
        case .instituteAccessServer: return .instituteAccess
        case .secureInternetServer: return .secureInternet
        case .customServer: return .custom
        }
    }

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

    var profiles: EduVPNCommon.Profiles {
        switch self {
        case .instituteAccessServer(let serverData):
            serverData.profiles
        case .secureInternetServer(let serverData):
            serverData.profiles
        case .customServer(let serverData):
            serverData.profiles
        }
    }

    public var isDelisted: Bool {
        switch self {
        case .instituteAccessServer(let serverData):
            serverData.isDelisted
        case .secureInternetServer(let serverData):
            serverData.isDelisted
        case .customServer(let serverData):
            false
        }
    }

    public var id: String { serverId }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(serverId)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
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

