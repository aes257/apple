//
//  TunnelManager.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

import EduVPNCommon
import NetworkExtension
import os.log
import TunnelKit
import TunnelKitOpenVPN
import TunnelKitOpenVPNManager
import TunnelKitManager

enum TunnelManagerError: Error {
    case unsupportedVPNProtocol(protocolName: String)
    case cannotStartTunnel
    case cannotStopTunnel
    case cannotSendMessageWhenNotConnected
    case receivedEmptyMessageResponse
}

struct CurrentServerInfo {
    let serverType: EduVPNCommon.ServerType
    let serverId: String
    let profileId: String
    let autoConnect: Bool
}

@MainActor
protocol TunnelManagerProtocol: ObservableObject {
    var logger: Logger? { get set }
    var connectionStatus: NEVPNStatus { get } // Published

    static func create() async throws -> Self

    func saveTunnelProviderProtocolConfiguration(_ configuration: NETunnelProviderProtocol) async throws
    func retrieveTunnelProviderProtocolConfiguration() -> NETunnelProviderProtocol?

    func enableOnDemand() async throws
    func disableOnDemand() async throws
    func startTunnel() async throws
    func stopTunnel() async throws
    func waitUntilConnectedOrDisconnected() async

    func isOnDemandEnabled() -> Bool
    func getConnectionStatus() -> NEVPNStatus // Queried
    func sendProviderMessage(_ messageData: Data) async -> Data?
}

#if !targetEnvironment(simulator)
@MainActor
final class TunnelManager: TunnelManagerProtocol {
    var logger: Logger? = nil
    @Published var connectionStatus: NEVPNStatus = .invalid

    var connectionStatusString: String {
        switch connectionStatus {
            case .connected:
                return "Connected"
            case .disconnected:
                return "Disconnected"
            case .invalid:
                return "Invalid"
            case .reasserting:
                return "Reasserting"
            case .connecting:
                return "Connecting"
            case .disconnecting:
                return "Disconnecting"
            @unknown default:
                return "Unknown"
        }
    }
    private var tunnelProviderManager: NETunnelProviderManager
    private var statusObservationToken: AnyObject?
    private var startTunnelContinuation: CheckedContinuation<Void, Error>?
    private var stopTunnelContinuation: CheckedContinuation<Void, Error>?
    private var waitUntilConnectedOrDisconnectedContinuation: CheckedContinuation<Void, Never>?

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

    static func destroyTunnelManager(_ tunnelManager: TunnelManager) async throws {
        try await tunnelManager.tunnelProviderManager.removeFromPreferences()
    }

    private func startObservingTunnelStatus() {
        statusObservationToken = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange, object: nil,
            queue: OperationQueue.main) { [weak self] notification in
                guard let self = self else { return }
                guard let session = notification.object as? NETunnelProviderSession else { return }

                let status = session.status
                MainActor.assumeIsolated {
                    self.logger?.log("Connection status: \(status)")
                    self.connectionStatus = status
                    if status == .connected {
                        self.startTunnelContinuation?
                            .resume(returning: ())
                        self.stopTunnelContinuation?
                            .resume(throwing: TunnelManagerError.cannotStopTunnel)
                        self.waitUntilConnectedOrDisconnectedContinuation?
                            .resume(returning: ())
                    }
                    if status == .disconnected {
                        self.startTunnelContinuation?
                            .resume(throwing: TunnelManagerError.cannotStartTunnel)
                        self.stopTunnelContinuation?
                            .resume(returning: ())
                        self.waitUntilConnectedOrDisconnectedContinuation?
                            .resume(returning: ())
                    }
                    if status == .connected || status == .disconnected {
                        self.startTunnelContinuation = nil
                        self.stopTunnelContinuation = nil
                        self.waitUntilConnectedOrDisconnectedContinuation = nil
                    }
                }
            }
    }

    func saveTunnelProviderProtocolConfiguration(_ protocolConfiguration: NETunnelProviderProtocol) async throws {
        if let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String {
            tunnelProviderManager.localizedDescription = "\(appName) (Please use the app to turn on this VPN)"
        }
        tunnelProviderManager.protocolConfiguration = protocolConfiguration
        tunnelProviderManager.isEnabled = true
        tunnelProviderManager.isOnDemandEnabled = false
        do {
            try await tunnelProviderManager.saveToPreferences()
        } catch {
            tunnelProviderManager.isOnDemandEnabled = false
            throw error
        }
        // Load back the saved preferences to avoid NEVPNErrorConfigurationInvalid error
        // See: https://developer.apple.com/forums/thread/25928
        try await tunnelProviderManager.loadFromPreferences()
    }

    func retrieveTunnelProviderProtocolConfiguration() -> NETunnelProviderProtocol? {
        tunnelProviderManager.protocolConfiguration as? NETunnelProviderProtocol
    }

    func enableOnDemand() async throws {
        if tunnelProviderManager.isOnDemandEnabled == false {
            tunnelProviderManager.isEnabled = true
            tunnelProviderManager.isOnDemandEnabled = true
            tunnelProviderManager.onDemandRules = [NEOnDemandRuleConnect()]
            do {
                try await tunnelProviderManager.saveToPreferences()
                logger?.log("\(#function): saveToPreferences succeeded. On-demand enabled.")
            } catch {
                logger?.log("\(#function): saveToPreferences failed. Error: \(error)")
                if let vpnError = error as? NEVPNError, vpnError.code == NEVPNError.configurationStale {
                    logger?.log("\(#function): saveToPreferences failed because of stale configuration. Attempting to reload configuration...")
                    try await tunnelProviderManager.loadFromPreferences()
                    logger?.log("\(#function): loadFromPreferences succeeded")
                    if tunnelProviderManager.isOnDemandEnabled == false {
                        tunnelProviderManager.isEnabled = true
                        tunnelProviderManager.isOnDemandEnabled = true
                        tunnelProviderManager.onDemandRules = [NEOnDemandRuleConnect()]
                        try await tunnelProviderManager.saveToPreferences()
                        logger?.log("\(#function): saveToPreferences succeeded after reload and retry, On-demand enabled")
                    }
                } else {
                    throw error
                }
            }
        }
    }

    func disableOnDemand() async throws {
        if tunnelProviderManager.isOnDemandEnabled {
            if let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String {
                tunnelProviderManager.localizedDescription = "\(appName) (Please use the app to turn on this VPN)"
            }
            tunnelProviderManager.isOnDemandEnabled = false
            tunnelProviderManager.onDemandRules = []
            do {
                try await tunnelProviderManager.saveToPreferences()
                logger?.log("\(#function): saveToPreferences succeeded. On-demand disabled.")
            } catch {
                logger?.log("\(#function): saveToPreferences failed. Error: \(error)")
                if let vpnError = error as? NEVPNError, vpnError.code == NEVPNError.configurationStale {
                    logger?.log("\(#function): saveToPreferences failed because of stale configuration. Attempting to reload configuration...")
                    try await tunnelProviderManager.loadFromPreferences()
                    logger?.log("\(#function): loadFromPreferences succeeded")
                    if tunnelProviderManager.isOnDemandEnabled {
                        tunnelProviderManager.isOnDemandEnabled = false
                        tunnelProviderManager.onDemandRules = []
                        try await tunnelProviderManager.saveToPreferences()
                        logger?.log("\(#function): saveToPreferences succeeded after reload and retry, On-demand disabled")
                    }
                } else {
                    throw error
                }
            }
        }
    }

    func startTunnel() async throws {
        let startTunnelOptions = StartTunnelOptions(isStartedByApp: true)
        if let session = tunnelProviderManager.connection as? NETunnelProviderSession {
            try session.startTunnel(options: startTunnelOptions.options)
        }
        return try await withCheckedThrowingContinuation { continuation in
            self.startTunnelContinuation = continuation
        }
    }

    func stopTunnel() async throws {
        #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
        Task {
            await getLogFromTunnelAndWriteToDisk()
            if let session = tunnelProviderManager.connection as? NETunnelProviderSession {
                session.stopTunnel()
            }
            return try await withCheckedThrowingContinuation { continuation in
                self.stopTunnelContinuation = continuation
            }
        }
        #else
        if let session = tunnelProviderManager.connection as? NETunnelProviderSession {
            session.stopTunnel()
        }
        return try await withCheckedThrowingContinuation { continuation in
            self.stopTunnelContinuation = continuation
        }
        #endif
    }

    func waitUntilConnectedOrDisconnected() async {
        switch getConnectionStatus() {
            case .connecting, .disconnecting:
                await withCheckedContinuation { continuation in
                    self.waitUntilConnectedOrDisconnectedContinuation = continuation
                }
            default:
                return
        }
    }

    func isOnDemandEnabled() -> Bool {
        tunnelProviderManager.isOnDemandEnabled
    }

    func getConnectionStatus() -> NEVPNStatus {
        tunnelProviderManager.connection.status
    }

    func sendProviderMessage(_ messageData: Data) async -> Data? {
        guard getConnectionStatus() == .connected else {
            return nil
        }
        guard let session = tunnelProviderManager.connection as? NETunnelProviderSession else {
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

    func getLogFromTunnelAndWriteToDisk() async {
        // When using system extensions, even if we have a shared app group, the tunnel is running as root,
        // and there is no shared file system location. (See: https://developer.apple.com/forums/thread/679370 )
        // So when we close the tunnel, we get the log from the tunnel process, and write it to disk.
        // This will not include the logging of the tunnel closing, which can be accessed by the app
        // only when the tunnel is turned on again.
        let connectionStatus = getConnectionStatus()
        if connectionStatus == .connected || connectionStatus == .reasserting {
            if let logStringUTF8Data = await sendProviderMessage(TunnelMessageCode.getLog.data) {
                do {
                    try writeConnectionLogToDisk(logStringData: logStringUTF8Data)
                } catch {
                    NSLog("Error writing log to disk: \(error)")
                }
            }
        }
    }
}
#endif

#if targetEnvironment(simulator)
@MainActor
final class TunnelManager: TunnelManagerProtocol {
    var logger: Logger? = nil
    @Published var connectionStatus: NEVPNStatus = .invalid
    private var providerProtocolConfiguration: NETunnelProviderProtocol? = nil
    private var _isOnDemandEnabled: Bool = false
    private var waitUntilConnectedOrDisconnectedContinuation: CheckedContinuation<Void, Never>? = nil

    var connectionStatusString: String {
        switch connectionStatus {
            case .connected:
                return "Connected"
            case .disconnected:
                return "Disconnected"
            case .invalid:
                return "Invalid"
            case .reasserting:
                return "Reasserting"
            case .connecting:
                return "Connecting"
            case .disconnecting:
                return "Disconnecting"
            @unknown default:
                return "Unknown"
        }
    }

    static func create() async throws -> TunnelManager {
        return TunnelManager()
    }

    private init() {
        self.connectionStatus = .disconnected
    }

    static func destroyTunnelManager(_ tunnelManager: TunnelManager) async throws {
        // Nothing to do
    }

    func saveTunnelProviderProtocolConfiguration(_ configuration: NETunnelProviderProtocol) async throws {
        self.providerProtocolConfiguration = configuration
        self._isOnDemandEnabled = true
    }

    func retrieveTunnelProviderProtocolConfiguration() -> NETunnelProviderProtocol? {
        self.providerProtocolConfiguration
    }

    func enableOnDemand() async throws {
        self._isOnDemandEnabled = true
    }

    func disableOnDemand() async throws {
        self._isOnDemandEnabled = false
    }

    func startTunnel() async throws {
        self.connectionStatus = .connecting
        try await Task.sleep(for: .seconds(2))
        self.connectionStatus = .connected
        self.waitUntilConnectedOrDisconnectedContinuation?.resume(returning: ())
        self.waitUntilConnectedOrDisconnectedContinuation = nil
    }

    func stopTunnel() async throws {
        self.connectionStatus = .disconnecting
        try await Task.sleep(for: .seconds(2))
        self.connectionStatus = .disconnected
        self.waitUntilConnectedOrDisconnectedContinuation?.resume(returning: ())
        self.waitUntilConnectedOrDisconnectedContinuation = nil
    }

    func waitUntilConnectedOrDisconnected() async {
        switch getConnectionStatus() {
            case .connecting, .disconnecting:
                await withCheckedContinuation { continuation in
                    self.waitUntilConnectedOrDisconnectedContinuation = continuation
                }
            default:
                return
        }
    }

    func isOnDemandEnabled() -> Bool {
        self._isOnDemandEnabled
    }

    func getConnectionStatus() -> NEVPNStatus {
        self.connectionStatus
    }

    func sendProviderMessage(_ messageData: Data) async -> Data? {
        return nil
    }
}
#endif

extension TunnelManagerProtocol {
    func enableVPN(
        vpnConfigInfo: EduVPNCommon.VPNConfigInfo,
        serverType: EduVPNCommon.ServerType,
        serverId: String,
        profileId: String,
        canReconnectWithTCP: Bool,
        sessionExpiresAt: Date
    ) async throws -> Void {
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
            ProviderConfigurationKeys.profileId.rawValue: profileId,
            ProviderConfigurationKeys.canReconnectWithTCP.rawValue: canReconnectWithTCP,
            ProviderConfigurationKeys.preventConnectionInitiatedOutsideApp.rawValue: true,
            ProviderConfigurationKeys.sessionExpiresAt.rawValue: Int64(sessionExpiresAt.timeIntervalSince1970)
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
        try await saveTunnelProviderProtocolConfiguration(protocolConfiguration)

        switch getConnectionStatus() {
            case .connected, .connecting, .reasserting:
                try await self.stopTunnel()
                try await self.startTunnel()
            default:
                try await self.startTunnel()
        }
    }

    private func parseOpenVPNConfig(_ vpnConfig: String) throws -> Data {
        let parseResult = try OpenVPN.ConfigurationParser.parsed(fromContents: vpnConfig)
        var configBuilder = parseResult.configuration.builder()
        configBuilder.tlsSecurityLevel = 3 // See https://github.com/eduvpn/apple/issues/89
        let config = configBuilder.build()
        var providerConfig = OpenVPN.ProviderConfiguration("OpenVPN Config", appGroup: Self.appGroup, configuration: config) // FIXME
        providerConfig.masksPrivateData = false
        let providerConfigJson = try JSONEncoder().encode(providerConfig)
        return providerConfigJson
    }

    public func enableVPN() async throws {
        switch getConnectionStatus() {
            case .connected, .connecting, .reasserting:
                try await self.stopTunnel()
                try await self.startTunnel()
            default:
                try await self.startTunnel()
        }
    }

    public func disableVPN() async throws {
        if isOnDemandEnabled() {
            // This can be true if the tunnel was saved by a previous version of the app
            try await disableOnDemand()
        }
        do {
            switch getConnectionStatus() {
                case .connected, .connecting, .reasserting:
                    return try await self.stopTunnel()
                default:
                    break
            }
        }
    }

    func isVPNOn() -> Bool {
        switch getConnectionStatus() {
            case .connected, .connecting, .reasserting:
                return true
            default:
                return false
        }
    }

    func isAutoConnectEnabled() -> Bool {
        if let protocolConfig = retrieveTunnelProviderProtocolConfiguration(),
           let providerConfig = protocolConfig.providerConfiguration {
            return (providerConfig[ProviderConfigurationKeys.autoConnect.rawValue] as? Bool) ?? false
        }
        return false
    }

    func saveEmptyTunnelProviderProtocolConfiguration() async throws {
        let protocolConfiguration = NETunnelProviderProtocol()
        protocolConfiguration.providerBundleIdentifier = Self.tunnelExtensionBundleId
        protocolConfiguration.serverAddress = ""
        protocolConfiguration.providerConfiguration = [:]
        try await saveTunnelProviderProtocolConfiguration(protocolConfiguration)
    }

    func setAutoConnect(enabled: Bool) async throws {
        guard let tunnelProviderProtocol = retrieveTunnelProviderProtocolConfiguration(),
              let providerConfiguration = tunnelProviderProtocol.providerConfiguration else {
            return
        }
        if ((providerConfiguration[ProviderConfigurationKeys.autoConnect.rawValue] as? Bool) ?? false) != enabled {
            let tunnelProviderProtocolCopy = tunnelProviderProtocol
            var providerConfigurationCopy = providerConfiguration
            providerConfigurationCopy[ProviderConfigurationKeys.autoConnect.rawValue] = enabled
            tunnelProviderProtocolCopy.providerConfiguration = providerConfigurationCopy
            try await saveTunnelProviderProtocolConfiguration(tunnelProviderProtocolCopy)
        }
    }
}

extension TunnelManagerProtocol {
    func currentServerInfo() -> CurrentServerInfo? {
        guard let tunnelProviderProtocol = retrieveTunnelProviderProtocolConfiguration(),
              let providerConfiguration = tunnelProviderProtocol.providerConfiguration,
              let stringValue = providerConfiguration[ProviderConfigurationKeys.serverType.rawValue] as? String,
              let serverType = EduVPNCommon.ServerType(rawValue: stringValue),
              let serverId = providerConfiguration[ProviderConfigurationKeys.serverId.rawValue] as? String,
              let profileId = providerConfiguration[ProviderConfigurationKeys.profileId.rawValue] as? String
        else {
            return nil
        }
        let autoConnect = (providerConfiguration[ProviderConfigurationKeys.autoConnect.rawValue] as? Bool) ?? false
        return CurrentServerInfo(
            serverType: serverType,
            serverId: serverId,
            profileId: profileId,
            autoConnect: autoConnect
        )
    }

    func canReconnectWithTCP() -> Bool {
        if let tunnelProviderProtocol = retrieveTunnelProviderProtocolConfiguration(),
           let providerConfiguration = tunnelProviderProtocol.providerConfiguration {
            return (providerConfiguration[ProviderConfigurationKeys.canReconnectWithTCP.rawValue] as? Bool) ?? false
        } else {
            return false
        }
    }

    func currentVPNProtocol() -> VPNProtocol? {
        guard let tunnelProviderProtocol = retrieveTunnelProviderProtocolConfiguration(),
              let providerConfiguration = tunnelProviderProtocol.providerConfiguration,
              let vpnProtocolString = providerConfiguration[ProviderConfigurationKeys.vpnProtocol.rawValue] as? String
        else {
            return nil
        }
        return VPNProtocol(rawValue: vpnProtocolString)
    }
}

extension TunnelManagerProtocol {
    func getNetworkAddresses() async -> [String] {
        if let reponseData = await sendProviderMessage(TunnelMessageCode.getNetworkAddresses.data) {
            guard let addresses = try? JSONDecoder().decode([String].self, from: reponseData) else {
                return []
            }
            return addresses
        }
        return []
    }

    func getTransferredByteCount() async -> TransferredByteCount? {
        if let responseData = await sendProviderMessage(
            TunnelMessageCode.getTransferredByteCount.data) {
            return TransferredByteCount(from: responseData)
        }
        return nil
    }

    func getConnectedDate() async -> Date? {
        if let responseData = await sendProviderMessage(TunnelMessageCode.getConnectedDate.data) {
            return Date(fromData: responseData)
        }
        return nil
    }

    func getConnectionLog() async -> String? {
        // If the tunnel is connecting, it might connect and start writing
        // to the log file while we attempt to read it here.
        // If the tunnel is disconnecting, it might be writing to the log
        // file while we attempt to read it here.
        await waitUntilConnectedOrDisconnected()

        switch getConnectionStatus() {
            case .connected, .reasserting:
            #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
                // Ask the tunnel process for the log
                if let data = await sendProviderMessage(TunnelMessageCode.getLog.data) {
                    return String(data: data, encoding: .utf8)
                }
                return nil
            #else
                // Ask the tunnel process to flush the log to disk
                _ = await sendProviderMessage(TunnelMessageCode.flushLog.data)
                return readLogFromDisk()
            #endif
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
        do {
            if FileManager.default.fileExists(atPath: debugLogURL.path) {
                let fileContents = (try String(contentsOf: debugLogURL))
                return fileContents
            } else {
                return ""
            }
        } catch {
            return "Error reading log file from disk: \(error)"
        }
    }

    func writeConnectionLogToDisk(logStringData: Data) throws {
        guard let appGroupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Self.appGroup) else {
                return
        }
        let debugLogURL = appGroupURL.appendingPathComponent("debug.log")
        try logStringData.write(to: debugLogURL, options: .atomic)
    }
}

extension TunnelManagerProtocol {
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

extension NEVPNStatus: @retroactive CustomDebugStringConvertible {
    public var debugDescription: String {
        switch self {
            case .invalid: return "invalid"
            case .disconnected: return "disconnected"
            case .connecting: return "connecting"
            case .connected: return "connected"
            case .reasserting: return "reasserting"
            case .disconnecting: return "diconnecting"
            @unknown default: return "unknown"
        }
    }
}
