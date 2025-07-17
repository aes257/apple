//
//  ConnectionInfoHelper.swift
//  EduVPN
//

import Foundation
import EduVPNCommon

@MainActor
class ConnectionInfoHelper: ObservableObject {

    struct ConnectionInfo {
        let duration: String
        let profileName: EduVPNCommon.LanguageMappedString?
        let vpnProtocol: String?
        let receivedBytes: UInt64
        let dataTransferred: String
        let addresses: String
    }

    private var connectedDate: Date?
    private var networkAddresses: [String] = []
    private var transferredByteCount: TransferredByteCount?

    private let tunnelManager: TunnelManager
    private let handler: (ConnectionInfo) -> Void
    private var profileName: EduVPNCommon.LanguageMappedString?
    private var vpnProtocol: String?

    private var timer: Timer? {
        didSet(oldValue) {
            oldValue?.invalidate()
        }
    }
    private var isUpdating = false

    init(tunnelManager: TunnelManager,
         profileName: EduVPNCommon.LanguageMappedString?,
         handler: @escaping (ConnectionInfo) -> Void) {
        self.tunnelManager = tunnelManager
        self.profileName = profileName
        self.handler = handler
        self.vpnProtocol = tunnelManager.currentVPNProtocol()?.rawValue ?? ""
    }

    deinit {
        self.timer = nil // invalidate
    }

    func startUpdating() {
        self.update()
        Task {
            self.connectedDate = await self.tunnelManager.getConnectedDate()
            self.networkAddresses = await self.tunnelManager.getNetworkAddresses()
            self.transferredByteCount = await self.tunnelManager.getTransferredByteCount()
            self.update()

            let timer = Timer(timeInterval: 1 /*second*/, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                Task {
                    await self.setTransferredByteCount(await self.tunnelManager.getTransferredByteCount())
                    await self.update()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    func stopUpdating() {
        self.timer?.invalidate()
        self.timer = nil
        self.update()
    }

    private func setTransferredByteCount(_ transferredByteCount: TransferredByteCount?) {
        self.transferredByteCount = transferredByteCount
    }
}

private extension ConnectionInfoHelper {
    static let durationFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day, .hour, .minute, .second]
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    static let byteCountFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .binary
        return formatter
    }()

    private var connectedDuration: String? {
        guard let connectedDate = self.connectedDate else { return nil }
        return Self.durationFormatter.string(from: connectedDate, to: Date())
    }

    private var downloaded: String? {
        guard let transferredByteCount = transferredByteCount else { return nil }
        return Self.byteCountFormatter.string(fromByteCount: Int64(transferredByteCount.inbound))
    }

    private var uploaded: String? {
        guard let transferredByteCount = transferredByteCount else { return nil }
        return Self.byteCountFormatter.string(fromByteCount: Int64(transferredByteCount.outbound))
    }

    private func update() {
        if isUpdating { return }
        isUpdating = true
        if self.tunnelManager.isVPNOn() {
            let dataTransferredString = String(
                format: NSLocalizedString(
                    "Downloaded: %@\nUploaded: %@", comment: "Connection Info bytes transferred"),
                downloaded ??
                NSLocalizedString("Unknown", comment: "Connection Info bytes transferred"),
                uploaded ??
                NSLocalizedString("Unknown", comment: "Connection Info bytes transferred"))
            let networkAddressString: String = networkAddresses.joined(separator: "\n")
            self.handler(ConnectionInfo(duration: connectedDuration ??
                                        NSLocalizedString(
                                            "Unknown",
                                            comment: "Connection Info duration"),
                                        profileName: profileName,
                                        vpnProtocol: vpnProtocol,
                                        receivedBytes: transferredByteCount?.inbound ?? 0,
                                        dataTransferred: dataTransferredString,
                                        addresses: networkAddressString))
        } else {
            self.handler(ConnectionInfo(duration: "", profileName: nil, vpnProtocol: "", receivedBytes: 0, dataTransferred: "", addresses: ""))
        }
        isUpdating = false
    }
}
