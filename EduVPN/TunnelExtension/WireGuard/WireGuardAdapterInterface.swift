//
//  WireGuardAdapterInterface.swift
//  TunnelExtension
//
//  Copyright © 2020-2023 The Commons Conservancy. All rights reserved.
//

#if !targetEnvironment(simulator)

import NetworkExtension
import WireGuardKit

class WireGuardAdapterInterface: TunnelAdapterInterface {
    private var configuration: WireGuardKit.TunnelConfiguration
    private var logger: Logger
    private let assumeDefaultRouteIncluded: Bool

    private var adapter: WireGuardAdapter?

    convenience init?(wgQuickConfig: String, assumeDefaultRouteIncluded: Bool, logger: Logger) {
        var parsedWgQuickConfig: TunnelConfiguration? = nil
        do {
            parsedWgQuickConfig = try TunnelConfiguration(fromWgQuickConfig: wgQuickConfig)
        } catch {
            logger.log("Error parsing wg-quick config: \(error)")
        }
        guard let tunnelConfiguration = parsedWgQuickConfig else {
            logger.log("Unable to parse wg-quick config")
            return nil
        }
        self.init(configuration: tunnelConfiguration, assumeDefaultRouteIncluded: assumeDefaultRouteIncluded, logger: logger)
    }

    init(configuration: WireGuardKit.TunnelConfiguration, assumeDefaultRouteIncluded: Bool, logger: Logger) {
        self.configuration = configuration
        self.logger = logger
        self.assumeDefaultRouteIncluded = assumeDefaultRouteIncluded
    }

    func start(packetTunnelProvider: NEPacketTunnelProvider, options: StartTunnelOptions, completionHandler: @escaping (Error?) -> Void) {
        logger.log("Starting WireGuard tunnel")
        let adapter = WireGuardAdapter(
            with: packetTunnelProvider,
            assumeDefaultRouteIncluded: self.assumeDefaultRouteIncluded) { [weak self] _, message in
                self?.logger.log(message)
        }
        adapter.start(tunnelConfiguration: configuration) { [weak self] adapterError in
            if adapterError == nil {
                let interfaceName = self?.adapter?.interfaceName ?? "unknown"
                self?.logger.log("Tunnel interface is \(interfaceName)")
            }
            completionHandler(adapterError)
        }
        self.adapter = adapter
    }

    func stop(completionHandler: @escaping (Error?) -> Void) {
        adapter?.stop(completionHandler: completionHandler)
    }

    func wake() {
        // Nothing to do
    }

    func sleep(completionHandler: @escaping () -> Void) {
        // Mothing to do
    }

    func getTransferredByteCount(completionHandler: @escaping (TransferredByteCount?) -> Void) {
        adapter?.getRuntimeConfiguration { settings in
            if let settings = settings {
                do {
                    let runtimeConfig = try TunnelConfiguration(fromUapiConfig: settings, basedOn: self.configuration)
                    let rxBytesTotal = runtimeConfig.peers.reduce(0) { $0 + ($1.rxBytes ?? 0) }
                    let txBytesTotal = runtimeConfig.peers.reduce(0) { $0 + ($1.txBytes ?? 0) }
                    let transferredByteCount = TransferredByteCount(inbound: rxBytesTotal, outbound: txBytesTotal)
                    completionHandler(transferredByteCount)
                } catch {
                    Task {
                        await MainActor.run {
                            self.logger.log("Error: \(#function): While parsing wg runtime config: \(error)")
                        }
                    }
                    completionHandler(nil)
                }
            } else {
                Task {
                    await MainActor.run {
                        self.logger.log("Error: \(#function): Failed to get wg runtime configuration")
                    }
                }
                completionHandler(nil)
            }
        }
    }

    func networkAddresses() -> [String]? {
        return configuration.interface.addresses.map { "\($0.address)" }
    }
}
#endif
