//
//  ClientConfiguration.swift
//  EduVPN
//

import Foundation

class ClientConfiguration {
    public static let supportURLString = [
        "org.eduvpn.app.macos": "https://www.eduvpn.org/",
        "org.eduvpn.app.ios": "https://www.eduvpn.org/",
        "org.letsconnect-vpn.app.macos": "https://letsconnect-vpn.org",
        "org.letsconnect-vpn.app.ios": "https://letsconnect-vpn.org",
        "org.govvpn.app.macos": "https://govroam.nl/diensten2/govvpn/",
        "org.govvpn.app.ios": "https://govroam.nl/diensten2/govvpn/"
    ]
    public static let discoveryEnabledClientIds: [String] = [
        "org.eduvpn.app.ios",
        "org.eduvpn.app.macos"
    ]

    static func isDiscoveryEnabled() -> Bool {
        guard let clientId = (Bundle.main.infoDictionary?["EDUVPN_CLIENT_ID"] as? String) else {
            fatalError("EDUVPN_CLIENT_ID is not configured in xcconfig or Info.plist")
        }
        return discoveryEnabledClientIds.contains(clientId)
    }
}
