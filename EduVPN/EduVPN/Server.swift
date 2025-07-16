//
//  Server.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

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

    var hasSupportContacts: Bool {
        switch self {
            case .instituteAccessServer(let serverData):
                !(serverData.supportContacts ?? []).isEmpty
            case .secureInternetServer(let serverData):
                !(serverData.supportContacts ?? []).isEmpty
            case .customServer(_):
                false
        }
    }

    var supportContactsString: LocalizedStringKey {
        switch self {
        case .instituteAccessServer(let serverData):
                Self.supportContactsMarkdownString(supportContacts: serverData.supportContacts)
        case .secureInternetServer(let serverData):
                Self.supportContactsMarkdownString(supportContacts: serverData.supportContacts)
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

extension EduVPNCommon.Server {
    static func supportContactsMarkdownString(supportContacts: [String]?) -> LocalizedStringKey {
        guard let supportContacts = supportContacts, !supportContacts.isEmpty else {
            return ""
        }
        let string = supportContacts.map { supportContact in
            if let lastColonIndex = supportContact.lastIndex(of: ":") {
                let textStartIndex = supportContact.index(after: lastColonIndex)
                var text = supportContact[textStartIndex...]
                if text.hasSuffix("/") {
                    text.removeLast()
                }
                return "[\(text)](\(supportContact))"
            } else {
                return supportContact
            }
        }
        .joined(separator: ", ")
        return LocalizedStringKey(string)
    }
}
