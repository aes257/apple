//
//  Server.swift
//  EduVPN
//

import EduVPNCommon

extension EduVPNCommon.Server {

    var serverType: EduVPNCommon.ServerType {
        switch self {
        case .instituteAccessServer: return .instituteAccess
        case .secureInternetServer: return .secureInternet
        case .customServer: return .custom
        }
    }

    var displayName: String {
        switch self {
        case .instituteAccessServer(let serverData):
                serverData.displayName?.stringForCurrentLanguage() ?? "Unknown"
        case .secureInternetServer(let serverData):
                serverData.displayName?.stringForCurrentLanguage() ?? "Unknown"
        case .customServer(let serverData):
                serverData.displayName?.stringForCurrentLanguage() ?? "Unknown"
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
        case .customServer(_):
            false
        }
    }
}

