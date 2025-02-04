//
//  TunnelHandler.swift
//  EduVPN
//

import NetworkExtension
import TunnelKit
import TunnelKitOpenVPN
import TunnelKitOpenVPNManager

class TunnelHandler {
    func turnOnThenTurnOff() {
        self.turnOnTunnel { isSuccess in
            if isSuccess {
                NSLog("Starting tunnel succeeded")
                NSLog("Will turn off in 20 seconds")
                DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(20)) { [weak self] in
                    self?.turnOffTunnel()
                }
            }
        }
    }

    func turnOnTunnel(completionHandler: @escaping (Bool) -> Void) {
        NETunnelProviderManager.loadAllFromPreferences { tunnelManagersInSettings, error in
            if let error = error {
                NSLog("Error (loadAllFromPreferences): \(error)")
                completionHandler(false)
                return
            }

            let tunnelManager = tunnelManagersInSettings?.first ?? NETunnelProviderManager()

            // let configStr = ""
            // Can test the tunnel by using one of the following values for protocolConfiguration
            /*
            tunnelManager.protocolConfiguration = Self.tunnelProtocolConfiguration(
                wireGuardConfig: configStr,
                serverName: "server",
                connectionAttemptId: UUID())
            */
            /*
            tunnelManager.protocolConfiguration = try! Self.tunnelProtocolConfiguration(
                openVPNConfig: configStr.split(separator: "\n").map { String($0) },
                connectionAttemptId: UUID(),
                shouldPreventAutomaticConnections: false)
            */

            tunnelManager.isEnabled = true
            // Save the tunnel to preferences.
            // This would modify the existing tunnel, or create a new one.
            tunnelManager.saveToPreferences { error in
                if let error = error {
                    NSLog("Error (saveToPreferences): \(error)")
                    completionHandler(false)
                    return
                }
                // Load it back so we have a valid usable instance.
                tunnelManager.loadFromPreferences { error in
                    if let error = error {
                        NSLog("Error (loadFromPreferences): \(error)")
                        completionHandler(false)
                        return
                    }
                    // At this point, the tunnel is configured.
                    // Attempt to start the tunnel
                    do {
                        NSLog("Starting the tunnel")
                        guard let session = tunnelManager.connection as? NETunnelProviderSession else {
                            fatalError("tunnelManager.connection is invalid")
                        }
                        try session.startTunnel()
                    } catch {
                        NSLog("Error (startTunnel): \(error)")
                        completionHandler(false)
                    }
                    completionHandler(true)
                }
            }
        }
    }
    func turnOffTunnel() {
        NETunnelProviderManager.loadAllFromPreferences { tunnelManagersInSettings, error in
            if let error = error {
                NSLog("Error (loadAllFromPreferences): \(error)")
                return
            }
            if let tunnelManager = tunnelManagersInSettings?.first {
                guard let session = tunnelManager.connection as? NETunnelProviderSession else {
                    fatalError("tunnelManager.connection is invalid")
                }
                switch session.status {
                case .connected, .connecting, .reasserting:
                    NSLog("Stopping the tunnel")
                    session.stopTunnel()
                default:
                    break
                }
            }
        }
    }
}

private extension TunnelHandler {
    static var appBundleId: String {
        guard let appId = Bundle.main.bundleIdentifier else { fatalError("missing bundle id") }
        return appId
    }

    static var tunnelExtensionBundleId: String {
        return "\(appBundleId).TunnelExtension"
    }

    static var appGroup: String {
        return "group.\(appBundleId)"
    }

    static func tunnelProtocolConfiguration(
        openVPNConfig lines: [String], connectionAttemptId: UUID,
        shouldPreventAutomaticConnections: Bool) throws
    -> NETunnelProviderProtocol {
        let filteredLines = lines.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter {
            !$0.isEmpty
        }

        let parseResult = try OpenVPN.ConfigurationParser.parsed(fromLines: filteredLines)

        var configBuilder = parseResult.configuration.builder()
        configBuilder.tlsSecurityLevel = 3 // See https://github.com/eduvpn/apple/issues/89
        let config = configBuilder.build()

        var providerConfig = OpenVPN.ProviderConfiguration("eduVPN", appGroup: appGroup, configuration: config)
        providerConfig.masksPrivateData = false
        let providerConfigJson = try JSONEncoder().encode(providerConfig)

        let protocolConfiguration = NETunnelProviderProtocol()
        protocolConfiguration.providerBundleIdentifier = tunnelExtensionBundleId
        protocolConfiguration.serverAddress = {
            guard let firstRemote = providerConfig.configuration.remotes?.first else {
                return "unspecified"
            }
            return "\(firstRemote.address):\(firstRemote.proto.port)"
        }()

        protocolConfiguration.providerConfiguration = [
            ProviderConfigurationKeys.vpnProtocol.rawValue: VPNProtocol.openVPN.rawValue,
            ProviderConfigurationKeys.tunnelKitOpenVPNProviderConfig.rawValue: providerConfigJson,
            ProviderConfigurationKeys.appGroup.rawValue: appGroup
        ]

#if os(macOS)
        protocolConfiguration.shouldPreventAutomaticConnections = shouldPreventAutomaticConnections
#elseif os(iOS)
        precondition(shouldPreventAutomaticConnections == false)
#endif

        return protocolConfiguration
    }

    static func tunnelProtocolConfiguration(
        wireGuardConfig: String, serverName: String, connectionAttemptId: UUID) -> NETunnelProviderProtocol {
        let protocolConfiguration = NETunnelProviderProtocol()
        protocolConfiguration.providerBundleIdentifier = tunnelExtensionBundleId
        protocolConfiguration.serverAddress = serverName
        protocolConfiguration.providerConfiguration = [
            ProviderConfigurationKeys.vpnProtocol.rawValue: VPNProtocol.wireGuard.rawValue,
            ProviderConfigurationKeys.wireGuardConfig.rawValue: wireGuardConfig,
            ProviderConfigurationKeys.appGroup.rawValue: appGroup
        ]
        return protocolConfiguration
    }
}
