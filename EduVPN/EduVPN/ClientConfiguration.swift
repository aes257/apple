//
//  ClientConfiguration.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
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

    public static let clientAppNameMap: [String: String] = [
        "org.eduvpn.app.macos": "eduVPN",
        "org.eduvpn.app.ios": "eduVPN",
        "org.letsconnect-vpn.app.macos": "Let’s Connect!",
        "org.letsconnect-vpn.app.ios": "Let’s Connect!",
        "org.govvpn.app.macos": "govVPN",
        "org.govvpn.app.ios": "govVPN"
    ]

    public static let privacyStatementMap: [String:String] = [
        "eduVPN" :
            """
            This privacy statement applies to the open source eduVPN VPN software. References to 'we', 'our' and 'us' refer to SURF b.v., while 'you' and 'your' refer to the user of the eduVPN client.

            **Principles and values**

            We believe (the opportunity to have) privacy in a secure way is fundamental but unfortunately also increasingly scarce. eduVPN has been developed with privacy and security in mind since the very beginning of the project because we think privacy and security are inseparable within eduVPN. Educational and/or research institutes can deploy their own eduVPN server and be in control of security and privacy aspects.

            The eduVPN client doesn’t log ANY personal data. Only when apps crash we might get crash logging from for example the Apple App Store.

            **Be aware**

            This app is used to create VPN tunnels to eduVPN servers. We provide meta-data which enables you to find your own educational or research institute easily. We don’t have control of these eduVPN servers,  we only provide open-source software with sane privacy and security defaults. Before you connect a VPN tunnel to an eduVPN server, it is your responsibility to check the privacy and security policy of that particular server.
            """,

        "Let’s Connect!" :
            """
            This privacy statement applies to the open source Let’s Connect! VPN software. References to 'we', 'our' and 'us' refer to Commons Caretakers b.v., while 'you' and 'your' refer to the user of Let’s Connect!. The most recent version of this privacy policy can always be found at https://letsconnect-vpn.org/privacy.html.

            **Principles and values**

            We believe (the opportunity to have) privacy in a secure way is fundamental but unfortunately also increasingly scarce. Let's Connect! strengthens the user's security by allowing users to deploy Let’s Connect! VPN server and connect to this server via the client apps. Let's Connect! has been developed with privacy and security in mind since the very beginning of the project because we think privacy and security are inseparable within Let's Connect!.

            That being said, Let's Connect! software doesn’t log ANY personal data. A user may deploy their own server and turn on/off default server logging. We will never receive any logging. This Let's Connect! client won’t send us ANY personal information. Only when apps crash we might get crash logging from for example the Apple App Store.

            **Be aware**

            This app is used to create VPN tunnels to Let’s Connect! VPN servers. We don’t have control of these servers, or their registration in the app, we only provide open-source client with sane privacy and security defaults. Before you create a VPN tunnel to a Let’s Connect VPN, it is your responsibility to check the privacy and security policy of that particular server.
            """,

        "govVPN" :
            """
            This privacy statement applies to the open source govVPN VPN software. References to 'we', 'our' and 'us' refer to foundation Government Roaming Nederland, while 'you' and 'your' refer to the user of the govVPN client.

            **Principles and values**

            We believe (the opportunity to have) privacy in a secure way is fundamental but unfortunately also increasingly scarce. govVPN has been developed with privacy and security in mind since the very beginning of the project because we think privacy and security are inseparable within govVPN. Governmental organisations can deploy their own govVPN server and be in control of security and privacy aspects.

            The govVPN client doesn’t log ANY personal data. Only when apps crash we might get crash logging from for example the Apple App Store.

            **Be aware**

            This app is used to create VPN tunnels to govVPN servers. We don’t have control of these govVPN servers,  we only provide open-source software with sane privacy and security defaults. Before you connect a VPN tunnel to an govVPN server, it is your responsibility to check the privacy and security policy of that particular server.
            """
        ]

    static func appNameAndPrivacyStatement() -> (String, String) {
        guard let clientId = (Bundle.main.infoDictionary?["EDUVPN_CLIENT_ID"] as? String) else {
            fatalError("EDUVPN_CLIENT_ID is not configured in xcconfig or Info.plist")
        }
        guard let name = clientAppNameMap[clientId] else {
            fatalError("No app name configured for client ID \(clientId)")
        }
        guard let statement = privacyStatementMap[name] else {
            fatalError("No privacy statement configured for '\(name)', for client ID \(clientId)")
        }
        return (name, statement)
    }

    public static let updatesDetectionSignaturePublicKeysMap: [String:[String]] = [
        // TODO: Development keys to be replaced
        "org.eduvpn.app.macos": ["RWT01eLw9EP5I6Sintzd1Z3f8IgIOgrQ/iq2MnOtGHqfEAj/M5Vsz6s0", "RWThbsYU3i1hGJkdswRk+aY9sC/gvx/dunJ2jmyznZOn/JIRmRgBIBCQ"],
        "org.letsconnect-vpn.app.macos": ["RWT01eLw9EP5I6Sintzd1Z3f8IgIOgrQ/iq2MnOtGHqfEAj/M5Vsz6s0"],
        "org.govvpn.app.macos": ["RWT01eLw9EP5I6Sintzd1Z3f8IgIOgrQ/iq2MnOtGHqfEAj/M5Vsz6s0"],
    ]

    static func updatesDetectionSignaturePublicKeys() -> [String] {
        guard let clientId = (Bundle.main.infoDictionary?["EDUVPN_CLIENT_ID"] as? String) else {
            fatalError("EDUVPN_CLIENT_ID is not configured in xcconfig or Info.plist")
        }
        guard let publicKeys = updatesDetectionSignaturePublicKeysMap[clientId] else {
            fatalError("No public key configured for client ID \(clientId)")
        }
        return publicKeys
    }
}
