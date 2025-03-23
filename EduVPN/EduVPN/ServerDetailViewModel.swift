//
//  ServerDetailViewModel.swift
//  EduVPN
//

import Combine
import EduVPNCommon
import SwiftUI

@MainActor
class ServerDetailViewModel: ObservableObject {

    enum Status: Equatable {
        case notConnected
        case startedConnectionFlow
        case waitingForProfileSelection([(String, EduVPNCommon.Profile)])
        case configuring
        case connecting
        case connected
        case disconnecting
        case reconnecting

        var description: String {
            switch self {
            case .notConnected: "Not connected"
            case .startedConnectionFlow: "Contacting the server ..."
            case .waitingForProfileSelection: "Select a profile and turn on the VPN"
            case .configuring: "Configuring ..."
            case .connecting: "Connecting ..."
            case .connected: "Connected"
            case .disconnecting: "Disconnecting ..."
            case .reconnecting: "Reconnecting ..."
            @unknown default: "Unknown status"
            }
        }

        static func == (lhs: ServerDetailViewModel.Status, rhs: ServerDetailViewModel.Status) -> Bool {
            switch (lhs, rhs) {
            case (.notConnected, .notConnected): return true
            case (.startedConnectionFlow, .startedConnectionFlow): return true
            case (.waitingForProfileSelection(let lhsProfiles), .waitingForProfileSelection(let rhsProfiles)):
                if (lhsProfiles.count != rhsProfiles.count) {
                    return false
                }
                return zip(lhsProfiles, rhsProfiles)
                    .allSatisfy { $0.0 == $0.1 }
            case (.configuring, .configuring): return true
            case (.connecting, .connecting): return true
            case (.connected, .connected): return true
            case (.disconnecting, .disconnecting): return true
            case (.reconnecting, .reconnecting): return true
            default:
                return false
            }
        }
    }

    let server: Server
    let eduVPNCommon: EduVPNCommon
    let tunnelManager: TunnelManager

    @Published var isConnectionToggleOn = false
    @Published var selectedProfileId = ""
    @Published var status: Status = .notConnected

    private var profilesMap: [String: EduVPNCommon.Profile]?

    private var connectionToggleObserver: AnyCancellable?
    private var profileSelectionContinuation: CheckedContinuation<String, Never>?

    init(server: Server, eduVPNCommon: EduVPNCommon, tunnelManager: TunnelManager) {
        self.server = server
        self.eduVPNCommon = eduVPNCommon
        self.tunnelManager = tunnelManager

        self.connectionToggleObserver = $isConnectionToggleOn.sink { newValue in
            if newValue {
                self.connectionToggleTurnedOn()
            } else {
                self.connectionToggleTurnedOff()
            }
        }

        eduVPNCommon.serverDelegate = self
        beginConnectionProcess()
    }

    func beginConnectionProcess() {
        self.status = .startedConnectionFlow
        Task {
            do {
                let vpnConfigInfo = try await eduVPNCommon.getConfig(serverType: server.serverType, serverId: server.serverId)
                NSLog("vpnConfigInfo = \(vpnConfigInfo)")
                await MainActor.run {
                    self.status = .configuring
                }
                try await tunnelManager.configureVPNTunnel(
                    vpnConfigInfo: vpnConfigInfo,
                    serverType: server.serverType,
                    serverId: server.serverId
                )
            } catch {
                NSLog("Error while attempting to connect to \(server.displayName): \(error)")
            }
        }
    }

    func connectionToggleTurnedOn() {
        NSLog("connectionToggleTurnedOn")
        if case .waitingForProfileSelection = status {
            if let continuation = self.profileSelectionContinuation {
                if !self.selectedProfileId.isEmpty {
                    continuation.resume(returning: self.selectedProfileId)
                    self.status = .startedConnectionFlow
                }
            }
        }
    }

    func connectionToggleTurnedOff() {
        NSLog("connectionToggleTurnedOff")
    }
}

extension ServerDetailViewModel: EduVPNCommonServerDelegate {
    func askForProfileSelection(profiles: EduVPNCommon.Profiles) async -> String {
        let profilesMap = (profiles.map ?? [:])
        let availableProfiles = profilesMap
            .map { ($0.key, $0.value) }
            .sorted {
                // Descending order of priority
                if $0.1.priority != $0.1.priority {
                    return $0.1.priority > $1.1.priority
                }
                // But if priority is the same, alphabetical order of id
                return $0.0 < $1.0
            }
        self.profilesMap = profilesMap
        self.selectedProfileId = {
            if !profiles.current.isEmpty {
                return profiles.current
            }
            return availableProfiles.first?.0 ?? ""
        }()
        self.status = .waitingForProfileSelection(availableProfiles)
        return await withCheckedContinuation { continuation in
            self.profileSelectionContinuation = continuation
        }
    }
}
