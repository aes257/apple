//
//  ClientConfiguration.swift
//  EduVPN
//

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
}
