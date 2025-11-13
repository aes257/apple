//
//  Server.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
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
                Locale.current.localizedString(forRegionCode: serverData.countryCode) ?? serverData.countryCode
        case .customServer(let serverData):
                serverData.displayName?.stringForCurrentLanguage() ?? "Unknown"
        }
    }

    var countryCode: String? {
        switch self {
            case .instituteAccessServer:
                nil
            case .secureInternetServer(let serverData):
                serverData.countryCode
            case .customServer:
                nil
        }
    }

    var displayNameDetail: String {
        switch self {
        case .instituteAccessServer:
                return ""
        case .secureInternetServer(let serverData):
                if let orgName = serverData.displayName?.stringForCurrentLanguage() {
                    return "(via \(orgName))"
                } else {
                    return ""
                }
        case .customServer:
                return ""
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
            if let firstColonIndex = supportContact.firstIndex(of: ":") {
                let scheme = supportContact[..<firstColonIndex]
                if scheme == "mailto" || scheme == "tel" {
                    let emailIdOrPhoneStartIndex = supportContact.index(after: firstColonIndex)
                    let emailIdOrPhone = supportContact[emailIdOrPhoneStartIndex...]
                    return "[\(emailIdOrPhone)](\(supportContact))"
                } else {
                    return "[\(supportContact)](\(supportContact))"
                }
            } else {
                return supportContact
            }
        }
        .joined(separator: ", ")
        return LocalizedStringKey(string)
    }
}
