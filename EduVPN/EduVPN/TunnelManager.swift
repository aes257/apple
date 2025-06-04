//
//  TunnelManager.swift
//  EduVPN
//

import EduVPNCommon
import NetworkExtension
import os.log
import TunnelKit
import TunnelKitOpenVPN
import TunnelKitOpenVPNManager
import TunnelKitManager

enum TunnelManagerError: Error {
    case tunnelProviderManagerIsUninitialized
    case unsupportedVPNProtocol(protocolName: String)
    case cannotStartTunnel
    case cannotStopTunnel
    case cannotSendMessageWhenNotConnected
    case receivedEmptyMessageResponse
}

@MainActor
class TunnelManager: ObservableObject {

    struct CurrentServerInfo {
        let serverType: EduVPNCommon.ServerType
        let serverId: String
    }

    @Published var connectionStatus: NEVPNStatus = .invalid

    private var tunnelProviderManager: NETunnelProviderManager?
    private var statusObservationToken: AnyObject?
    private var startTunnelContinuation: CheckedContinuation<Void, Error>?
    private var stopTunnelContinuation: CheckedContinuation<Void, Error>?
    private var viewLogContinuation: CheckedContinuation<Void, Never>?

    static func create() async throws -> TunnelManager {
        let tpManagers = try await NETunnelProviderManager.loadAllFromPreferences()
        let tpManager = tpManagers.first ?? NETunnelProviderManager()
        return TunnelManager(tunnelProviderManager: tpManager)
    }

    private init(tunnelProviderManager: NETunnelProviderManager) {
        self.tunnelProviderManager = tunnelProviderManager
        self.connectionStatus = tunnelProviderManager.connection.status
        startObservingTunnelStatus()
    }

    public func currentServerInfo() -> CurrentServerInfo? {
        guard let tunnelProviderProtocol = tunnelProviderManager?.protocolConfiguration as? NETunnelProviderProtocol,
              let providerConfiguration = tunnelProviderProtocol.providerConfiguration,
              let stringValue = providerConfiguration[ProviderConfigurationKeys.serverType.rawValue] as? String,
              let serverType = EduVPNCommon.ServerType(rawValue: stringValue),
              let serverId = providerConfiguration[ProviderConfigurationKeys.serverId.rawValue] as? String
        else {
            return nil
        }
        return CurrentServerInfo(
            serverType: serverType,
            serverId: serverId
        )
    }

    func currentVPNProtocol() -> VPNProtocol? {
        guard let tunnelProviderProtocol = tunnelProviderManager?.protocolConfiguration as? NETunnelProviderProtocol,
              let providerConfiguration = tunnelProviderProtocol.providerConfiguration,
              let vpnProtocolString = providerConfiguration[ProviderConfigurationKeys.vpnProtocol.rawValue] as? String
        else {
            return nil
        }
        return VPNProtocol(rawValue: vpnProtocolString)
    }

    func isVPNOn() -> Bool {
        tunnelProviderManager?.isOnDemandEnabled ?? false
    }

    func startObservingTunnelStatus() {
        statusObservationToken = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange, object: nil,
            queue: OperationQueue.main) { [weak self] notification in
                guard let self = self else { return }
                guard let session = notification.object as? NETunnelProviderSession else { return }

                let status = session.status
                MainActor.assumeIsolated {
                    self.connectionStatus = status
                    if status == .connected {
                        self.startTunnelContinuation?
                            .resume(returning: ())
                        self.stopTunnelContinuation?
                            .resume(throwing: TunnelManagerError.cannotStopTunnel)
                        self.viewLogContinuation?
                            .resume(returning: ())
                    }
                    if status == .disconnected {
                        self.startTunnelContinuation?
                            .resume(throwing: TunnelManagerError.cannotStartTunnel)
                        self.stopTunnelContinuation?
                            .resume(returning: ())
                        self.viewLogContinuation?
                            .resume(returning: ())
                    }
                    if status == .connected || status == .disconnected {
                        self.startTunnelContinuation = nil
                        self.stopTunnelContinuation = nil
                    }
                }
            }
    }
}

extension TunnelManager {
    func enableVPN(
        vpnConfigInfo: EduVPNCommon.VPNConfigInfo,
        serverType: EduVPNCommon.ServerType,
        serverId: String,
        profileId: String
    ) async throws -> Void {
        guard let tunnelProviderManager = self.tunnelProviderManager else {
            throw TunnelManagerError.tunnelProviderManagerIsUninitialized
        }
        let vpnProtocol: VPNProtocol
        switch vpnConfigInfo.vpnProtocol {
            case .openVPN: vpnProtocol = VPNProtocol.openVPN
            case .wireguard: vpnProtocol = VPNProtocol.wireGuard
            case .wireguardProxy: vpnProtocol = VPNProtocol.wireGuardProxy
            default:
                throw TunnelManagerError
                    .unsupportedVPNProtocol(
                        protocolName: vpnConfigInfo.vpnProtocol.description
                    )
        }

        var providerConfiguration: [String: Any] = [
            ProviderConfigurationKeys.vpnProtocol.rawValue: vpnProtocol.rawValue,
            ProviderConfigurationKeys.appGroup.rawValue: Self.appGroup,
            ProviderConfigurationKeys.serverType.rawValue: serverType.rawValue,
            ProviderConfigurationKeys.serverId.rawValue: serverId,
            ProviderConfigurationKeys.profileId.rawValue: profileId
        ]
        switch vpnProtocol {
            case .openVPN:
                let parsedConfigJSONData = try parseOpenVPNConfig(vpnConfigInfo.config)
                providerConfiguration[ProviderConfigurationKeys.tunnelKitOpenVPNProviderConfig.rawValue] = parsedConfigJSONData
            case .wireGuard, .wireGuardProxy:
                providerConfiguration[ProviderConfigurationKeys.wireGuardConfig.rawValue] = vpnConfigInfo.config
        }

        let protocolConfiguration = NETunnelProviderProtocol()
        protocolConfiguration.providerBundleIdentifier = Self.tunnelExtensionBundleId
        protocolConfiguration.serverAddress = serverId
        protocolConfiguration.providerConfiguration = providerConfiguration
        tunnelProviderManager.protocolConfiguration = protocolConfiguration
        tunnelProviderManager.isEnabled = true
        tunnelProviderManager.isOnDemandEnabled = true
        tunnelProviderManager.onDemandRules = [NEOnDemandRuleConnect()]
        try await tunnelProviderManager.saveToPreferences()

        // Load back the saved preferences to avoid NEVPNErrorConfigurationInvalid error
        // See: https://developer.apple.com/forums/thread/25928
        try await tunnelProviderManager.loadFromPreferences()
        do {
            switch tunnelProviderManager.connection.status {
                case .connected, .connecting, .reasserting:
                    try await self.stopTunnel()
                    try await self.startTunnel()
                default:
                    try await self.startTunnel()
            }
        } catch {
            if tunnelProviderManager.isOnDemandEnabled {
                tunnelProviderManager.isOnDemandEnabled = false
                try await tunnelProviderManager.saveToPreferences()
            }
            throw error
        }
    }

    public func enableVPN() async throws {
        guard let tunnelProviderManager = self.tunnelProviderManager else {
            throw TunnelManagerError.tunnelProviderManagerIsUninitialized
        }
        if !tunnelProviderManager.isEnabled || !tunnelProviderManager.isOnDemandEnabled {
            tunnelProviderManager.isEnabled = true
            tunnelProviderManager.isOnDemandEnabled = true
            tunnelProviderManager.onDemandRules = [NEOnDemandRuleConnect()]
            try await tunnelProviderManager.saveToPreferences()
        }
        do {
            switch tunnelProviderManager.connection.status {
                case .connected, .connecting, .reasserting:
                    try await self.stopTunnel()
                    try await self.startTunnel()
                default:
                    try await self.startTunnel()
            }
        } catch {
            if tunnelProviderManager.isOnDemandEnabled {
                tunnelProviderManager.isOnDemandEnabled = false
                try await tunnelProviderManager.saveToPreferences()
            }
            throw error
        }
    }

    public func disableVPN() async throws {
        guard let tunnelProviderManager = self.tunnelProviderManager else {
            throw TunnelManagerError.tunnelProviderManagerIsUninitialized
        }
        if tunnelProviderManager.isOnDemandEnabled {
            tunnelProviderManager.isEnabled = false
            tunnelProviderManager.isOnDemandEnabled = false
            tunnelProviderManager.onDemandRules = []
            try await tunnelProviderManager.saveToPreferences()
        }
        do {
            switch tunnelProviderManager.connection.status {
                case .connected, .connecting, .reasserting:
                    return try await self.stopTunnel()
                default:
                    break
            }
        }
    }
}

private extension TunnelManager {
    func parseOpenVPNConfig(_ vpnConfig: String) throws -> Data {
        let parseResult = try OpenVPN.ConfigurationParser.parsed(fromContents: vpnConfig)
        var configBuilder = parseResult.configuration.builder()
        configBuilder.tlsSecurityLevel = 3 // See https://github.com/eduvpn/apple/issues/89
        let config = configBuilder.build()
        var providerConfig = OpenVPN.ProviderConfiguration("OpenVPN Config", appGroup: Self.appGroup, configuration: config) // FIXME
        providerConfig.masksPrivateData = false
        let providerConfigJson = try JSONEncoder().encode(providerConfig)
        return providerConfigJson
    }
}

private extension TunnelManager {
    func startTunnel() async throws {
        let startTunnelOptions = StartTunnelOptions(isStartedByApp: true)
        if let session = tunnelProviderManager?.connection as? NETunnelProviderSession {
            try session.startTunnel(options: startTunnelOptions.options)
        }
        return try await withCheckedThrowingContinuation { continuation in
            self.startTunnelContinuation = continuation
        }
    }

    func stopTunnel() async throws {
        if let session = tunnelProviderManager?.connection as? NETunnelProviderSession {
            session.stopTunnel()
        }
        return try await withCheckedThrowingContinuation { continuation in
            self.stopTunnelContinuation = continuation
        }
    }
}

private extension TunnelManager {
    static var appBundleId: String {
        guard let appId = Bundle.main.bundleIdentifier else { fatalError("missing bundle id") }
        return appId
    }

    static var tunnelExtensionBundleId: String {
        return "\(appBundleId).TunnelExtension"
    }

    static var appGroup: String {
        // The group specified in com.apple.security.application-groups in our entitlements
        #if os(macOS)
        guard let teamIdentifierPrefix = Bundle.main.infoDictionary?["TeamIdentifierPrefix"] as? String else {
            fatalError("TeamIdentifierPrefix is missing in Info.plist file")
        }
        guard let groupId = Bundle.main.infoDictionary?["GROUP_ID"] as? String else {
            fatalError("GROUP_ID is missing in Info.plist file")
        }
        return "\(teamIdentifierPrefix)\(groupId)"
        #elseif os(iOS)
        return "group.\(appBundleId)"
        #endif
    }
}

extension TunnelManager {
    func getNetworkAddresses() async -> [String] {
        guard let tunnelProviderManager = tunnelProviderManager else {
            fatalError("TunnelManager not initialized yet")
        }
        if let reponseData = await tunnelProviderManager.sendProviderMessage(TunnelMessageCode.getNetworkAddresses.data) {
            guard let addresses = try? JSONDecoder().decode([String].self, from: reponseData) else {
                return []
            }
            return addresses
        }
        return []
    }

    func getTransferredByteCount() async -> TransferredByteCount? {
        guard let tunnelProviderManager = tunnelProviderManager else {
            fatalError("TunnelManager not initialized yet")
        }
        if let responseData = await tunnelProviderManager.sendProviderMessage(
            TunnelMessageCode.getTransferredByteCount.data) {
            return TransferredByteCount(from: responseData)
        }
        return nil
    }

    func getConnectedDate() async -> Date? {
        guard let tunnelProviderManager = tunnelProviderManager else {
            fatalError("TunnelManager not initialized yet")
        }
        if let responseData = await tunnelProviderManager.sendProviderMessage(TunnelMessageCode.getConnectedDate.data) {
            return Date(fromData: responseData)
        }
        return nil
    }
}

extension TunnelManager {
    func getConnectionLog() async -> String? {
        guard let tunnelProviderManager = tunnelProviderManager else {
            return nil
        }
        if tunnelProviderManager.connection.status == .disconnecting {
            // If the tunnel is disconnecting, it might be writing to the log
            // file. So let's wait for it to disconnect, and then read the file.
            await withCheckedContinuation { continuation in
                self.viewLogContinuation = continuation
            }
        }

        switch tunnelProviderManager.connection.status {
            case .connected, .reasserting:
            // Ask the tunnel process for the log
                _ = await tunnelProviderManager.sendProviderMessage(TunnelMessageCode.flushLog.data)
                return readLogFromDisk()
            default:
                return readLogFromDisk()
        }
    }

    func readLogFromDisk() -> String {
        guard let appGroupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Self.appGroup) else {
                return ""
        }
        let debugLogURL = appGroupURL.appendingPathComponent("debug.log")
        return (try? String(contentsOf: debugLogURL)) ?? ""
    }
}

private extension NETunnelProviderManager {
    func sendProviderMessage(_ messageData: Data) async -> Data? {
        guard connection.status == .connected else {
            return nil
        }
        guard let session = connection as? NETunnelProviderSession else {
            fatalError("Tunnel provider connection is not an NETunnelProviderSession")
        }
        return await withCheckedContinuation { continuation in
            do {
                try session.sendProviderMessage(messageData) { responseData in
                    continuation.resume(returning: responseData)
                }
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }
}
