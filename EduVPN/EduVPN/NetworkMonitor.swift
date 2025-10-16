//
//  NetworkMonitor.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

import Combine
import Network
import Foundation

@MainActor
class NetworkMonitor: ObservableObject {
    private var pathMonitor: NWPathMonitor?
    public var logger: Logger?

    @Published public var isConnectedToNetwork: Bool = true
    @Published public var shouldBannerBeVisible: Bool = false

    init() {
        let pathMonitor = NWPathMonitor()
        self.pathMonitor = pathMonitor

        pathMonitor.pathUpdateHandler = { path in
            Task {
                await self.pathUpdated(path)
            }
        }
        pathMonitor.start(queue: .main)
    }

    private func pathUpdated(_ path: NWPath) {
        self.logger?.log("\(#function): path status: \(path.status), available interfaces: \(path.availableInterfaces)")
        Task {
            await MainActor.run {
                let isConnectedToNetwork: Bool = {
                    if (path.status == .satisfied || path.status == .requiresConnection) {
                        let isPhysicalInterfaceAvailable = path.availableInterfaces.contains(
                            where: { $0.type == .wifi || $0.type == .wiredEthernet || $0.type == .cellular }
                        )
                        return isPhysicalInterfaceAvailable
                    } else {
                        return false
                    }
                }()
                if self.isConnectedToNetwork == isConnectedToNetwork {
                    // Nothing to do
                    return
                }
                self.isConnectedToNetwork = isConnectedToNetwork
                if isConnectedToNetwork {
                    Task {
                        try? await Task.sleep(for: .seconds(1))
                        if isConnectedToNetwork {
                            self.shouldBannerBeVisible = false
                        }
                    }
                } else {
                    self.shouldBannerBeVisible = true
                }
            }
        }
    }
}
