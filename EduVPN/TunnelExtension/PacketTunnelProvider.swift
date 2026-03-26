//
//  PacketTunnelProvider.swift
//  TunnelExtension
//
//  Copyright © 2020-2021 The Commons Conservancy. All rights reserved.
//

import Foundation
import NetworkExtension

enum PacketTunnelProviderError: Error {
    case unableToGetSharedLogLocation
    case savedProtocolConfigurationIsInvalid
    case adapterError(Error)
    case connectionAttemptFromOSNotAllowed
    case sessionExpired
}

protocol TunnelAdapterInterface: AnyObject {
    func start(packetTunnelProvider: NEPacketTunnelProvider, options: StartTunnelOptions, completionHandler: @escaping (Error?) -> Void)
    func stop(completionHandler: @escaping (Error?) -> Void)
    func wake()
    func sleep(completionHandler: @escaping () -> Void)
    func getTransferredByteCount(completionHandler: @escaping (TransferredByteCount?) -> Void)
    func networkAddresses() -> [String]?
}

#if !targetEnvironment(simulator)
class PacketTunnelProvider: NEPacketTunnelProvider {

    var adapterInterface: TunnelAdapterInterface?
    var logger: Logger?
    var connectedDate: Date?

    private var timer: DispatchSourceTimer?
    private var timerQueue = DispatchQueue(label: "StopTunnelOnExpiryTimerQueue", qos: .background)

    override var reasserting: Bool {
        didSet {
            if reasserting {
                connectedDate = nil
            } else {
                connectedDate = Date()
            }
        }
    }

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        guard let protocolConfiguration = self.protocolConfiguration as? NETunnelProviderProtocol,
              let providerConfiguration = protocolConfiguration.providerConfiguration,
              let appGroup = providerConfiguration[ProviderConfigurationKeys.appGroup.rawValue] as? String else {
            NSLog("Invalid provider configuration for the tunnel")
            completionHandler(PacketTunnelProviderError.savedProtocolConfigurationIsInvalid)
            return
        }

        let startTunnelOptions = StartTunnelOptions(options: options ?? [:])

        guard let parentURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            completionHandler(PacketTunnelProviderError.unableToGetSharedLogLocation)
            return
        }
        let logFileURL = parentURL.appendingPathComponent("debug.log")
        let tempLogFileURL = parentURL.appendingPathComponent("temp.log")
        let logger = Logger(appComponent: .tunnelExtension,
                            logFileURL: logFileURL,
                            tempFileURL: tempLogFileURL,
                            shouldTruncateTillLogSeparator: true,
                            canAppendLogSeparatorOnInit: true)
        logger.logAppVersion()

        // We don't log VendorData because it could contain sensitive info
        let optionsString = (options == nil) ? "nil" : String(describing: options!.filter { $0.key != "VendorData" })
        logger.log("startTunnel (options: \(optionsString))")

        self.logger = logger

        let vpnProtocolString = providerConfiguration[ProviderConfigurationKeys.vpnProtocol.rawValue] as? String
        logger.log("VPN protocol is \(vpnProtocolString ?? "unknown")")

        if startTunnelOptions.isStartedByApp {
            logger.log("Tunnel is started through the app")
        } else {
            logger.log("Tunnel is not started through the app")
        }

        if !startTunnelOptions.isStartedByApp {
            if protocolConfiguration.preventConnectionInitiatedOutsideApp {
                Darwin.sleep(1) // Show "Connecting..." state
                logger.log("Not allowing starting tunnel from outside the app")
                completionHandler(PacketTunnelProviderError.connectionAttemptFromOSNotAllowed)
                return
            }
        }

        let adapterInterface: TunnelAdapterInterface
        switch protocolConfiguration.vpnProtocol {
            case .wireGuard, .wireGuardProxy:
            guard let wgQuickConfig = providerConfiguration[ProviderConfigurationKeys.wireGuardConfig.rawValue] as? String else {
                logger.log("WireGuard config not available")
                completionHandler(PacketTunnelProviderError.savedProtocolConfigurationIsInvalid)
                return
            }
            guard let wgAdapterInterface = WireGuardAdapterInterface(wgQuickConfig: wgQuickConfig, logger: logger) else {
                logger.log("Cannot create WireGuardAdapterInterface")
                completionHandler(PacketTunnelProviderError.savedProtocolConfigurationIsInvalid)
                return
            }
            adapterInterface = wgAdapterInterface
        case .openVPN:
            guard let tunnelKitConfigJson = providerConfiguration[ProviderConfigurationKeys.tunnelKitOpenVPNProviderConfig.rawValue] as? Data else {
                logger.log("TunnelKit OpenVPN provider config (JSON) not available")
                completionHandler(PacketTunnelProviderError.savedProtocolConfigurationIsInvalid)
                return
            }
            guard let openVPNAdapterInterface = OpenVPNAdapterInterface(tunnelKitConfigJson: tunnelKitConfigJson,
                                                                        username: protocolConfiguration.username,
                                                                        passwordReference: protocolConfiguration.passwordReference,
                                                                        logger: logger) else {
                logger.log("Cannot create OpenVPNAdapterInterface")
                completionHandler(PacketTunnelProviderError.savedProtocolConfigurationIsInvalid)
                return
            }
            adapterInterface = openVPNAdapterInterface
        default:
            logger.log("No VPN config is available")
            completionHandler(PacketTunnelProviderError.savedProtocolConfigurationIsInvalid)
            return
        }
        self.adapterInterface = adapterInterface

        adapterInterface.start(packetTunnelProvider: self, options: startTunnelOptions) { error in
            if let error = error {
                logger.log("Error while starting tunnel: \(error.localizedDescription)")
            } else {
                self.scheduleStopTunnelOnSessionExpiry()
            }
            self.connectedDate = Date()
            completionHandler(error)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        logger?.log("stopTunnel (reason code: \(reason.rawValue))")
        descheduleStopTunnelOnSessionExpiry()
        adapterInterface?.stop { error in
            if let error = error {
                self.logger?.log("Failed to stop adapter: \(error.localizedDescription)")
            }
            self.logger?.closeLogFile()
            completionHandler()

            #if os(macOS)
            // HACK: We have to kill the tunnel process ourselves because of a macOS bug
            exit(0)
            #endif
        }
    }

    override func wake() {
        logger?.reopenLogFile()
        logger?.log("Wake")
        if self.stopTunnelIfSessionHasExpired() {
            // If tunnel is getting killed, no need to wake the adapter
            return
        }
        adapterInterface?.wake()
    }

    override func sleep(completionHandler: @escaping () -> Void) {
        logger?.log("Sleep")
        adapterInterface?.sleep(completionHandler: completionHandler)
        logger?.closeLogFile()
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)? = nil) {
        guard messageData.count == 1, let code = TunnelMessageCode(rawValue: messageData[0]) else {
            completionHandler?(nil)
            return
        }

        switch code {
        case .getTransferredByteCount:
            adapterInterface?.getTransferredByteCount { transferredByteCount in
                completionHandler?(transferredByteCount?.data)
            }
        case .getNetworkAddresses:
            guard let addresses = adapterInterface?.networkAddresses() else {
                completionHandler?(nil)
                return
            }
            let encoder = JSONEncoder()
            completionHandler?(try? encoder.encode(addresses))
        case .flushLog:
            if let logger = logger {
                logger.flush()
            }
            completionHandler?(Data())
        case .getConnectedDate:
            completionHandler?(connectedDate?.toData())
        case .getLog:
            if let logger = logger {
                logger.flush()
                completionHandler?(logger.getLog())
            } else {
                completionHandler?(nil)
            }
        }
    }

    func stopTunnelIfSessionHasExpired() -> Bool {
        guard let protocolConfiguration = self.protocolConfiguration as? NETunnelProviderProtocol,
              let providerConfiguration = protocolConfiguration.providerConfiguration,
              let sessionExpiresAtUnixTimeStamp = providerConfiguration[ProviderConfigurationKeys.sessionExpiresAt.rawValue] as? Int64 else {
                  return false
        }
        let sessionExpiresAt = Date(timeIntervalSince1970: TimeInterval(sessionExpiresAtUnixTimeStamp))
        let timeIntervalToSessionExpiry = sessionExpiresAt.timeIntervalSinceNow
        if timeIntervalToSessionExpiry < 1 {
            logger?.log("stopTunnelIfSessionHasExpired: Stopping tunnel since session has expired")
            logger?.flush()
            self.cancelTunnelWithError(PacketTunnelProviderError.sessionExpired)
            return true
        } else {
            logger?.log("stopTunnelIfSessionHasExpired: Session has not expired")
        }
        return false
    }

    func scheduleStopTunnelOnSessionExpiry() {
        guard let protocolConfiguration = self.protocolConfiguration as? NETunnelProviderProtocol,
              let providerConfiguration = protocolConfiguration.providerConfiguration,
              let sessionExpiresAtUnixTimeStamp = providerConfiguration[ProviderConfigurationKeys.sessionExpiresAt.rawValue] as? Int64 else {
                  logger?.log("Cannot find session expiry time. Not scheduling stop tunnel on session expiry.")
                  return
        }
        let sessionExpiresAt = Date(timeIntervalSince1970: TimeInterval(sessionExpiresAtUnixTimeStamp))
        let timeIntervalToSessionExpiry = sessionExpiresAt.timeIntervalSinceNow
        if timeIntervalToSessionExpiry < 1 {
            logger?.log("Stopping tunnel because the session expired already")
            logger?.flush()
            self.cancelTunnelWithError(PacketTunnelProviderError.sessionExpired)
        } else {
            // We don't use an NSTimer here because:
            // https://developer.apple.com/forums/thread/687170
            let timer = DispatchSource.makeTimerSource(queue: self.timerQueue)
            timer.schedule(deadline: .now() + sessionExpiresAt.timeIntervalSinceNow, leeway: .seconds(1))
            timer.setEventHandler { [weak self] in
                guard let self = self else { return }
                self.timer = nil
                logger?.log("Stopping tunnel because the session expired")
                logger?.flush()
                self.cancelTunnelWithError(PacketTunnelProviderError.sessionExpired)
            }
            timer.resume()
            self.timer = timer
            logger?.log("Scheduled stop tunnel on session expiry at \(sessionExpiresAt) (local time \(localTime(date: sessionExpiresAt)))")
        }
    }

    func descheduleStopTunnelOnSessionExpiry() {
        self.timer?.cancel()
        self.timer = nil
        logger?.log("Descheduled stop tunnel on session expiry")
    }

    func localTime(date: Date) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.timeZone = TimeZone.current
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss ZZZ"
        return dateFormatter.string(from: date)
    }
}
#endif
