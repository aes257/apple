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
    private let pathMonitor = NWPathMonitor()
    private let workQueue = DispatchQueue(label: "PathMonitorWorkQueue", qos: .utility)
    public var logger: Logger?

    @Published public var isConnectedToNetwork: Bool = true
    @Published public var shouldBannerBeVisible: Bool = false

    init() {
        pathMonitor.pathUpdateHandler = { path in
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
            DispatchQueue.main.async { [weak self] in
                self?.isConnectedToNetwork = isConnectedToNetwork
                if isConnectedToNetwork {
                    DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(1)) { [weak self] in
                        if let self = self {
                            if self.isConnectedToNetwork {
                                self.shouldBannerBeVisible = false
                            }
                        }
                    }
                } else {
                    self?.shouldBannerBeVisible = true
                }
            }
        }

        pathMonitor.start(queue: workQueue)
    }
}
