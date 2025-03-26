//
//  ServerDetailViewModel.swift
//  EduVPN
//

import Combine
import EduVPNCommon
import NetworkExtension
import SwiftUI

@MainActor
class ServerDetailViewModel: ObservableObject {

    enum State: Equatable {
        case notStarted
        case proceedingToConnect
        case waitingForProfileSelection
        case turningOnVPN
        case vpnIsOn
        case turningOffVPN
        case vpnIsOff

        var description: String {
            switch self {
                case .notStarted: return "Not started"
                case .proceedingToConnect: return "Contacting the server ..."
                case .waitingForProfileSelection: return "Select a profile and turn on the VPN"
                case .turningOnVPN: return "Turning on VPN ..."
                case .vpnIsOn: return "VPN is On"
                case .turningOffVPN: return "Turning off VPN ..."
                case .vpnIsOff: return "VPN is Off"
            }
        }
    }

    let server: Server
    private let eduVPNCommon: EduVPNCommon
    private let tunnelManager: TunnelManager

    @Published var isConnectionToggleOn = false
    @Published var isConnectionToggleEnabled = false
    @Published var selectedProfileId = ""
    @Published var state: State = .notStarted {
        didSet {
            NSLog("State changed to \(state.description)")
            self.isChangingVPNToggleInCode = true
            switch state {
                case .proceedingToConnect, .turningOnVPN, .vpnIsOn:
                    self.isConnectionToggleOn = true
                case .waitingForProfileSelection, .turningOffVPN, .vpnIsOff:
                    self.isConnectionToggleOn = false
                default:
                    break
            }
            self.isChangingVPNToggleInCode = false
            switch state {
                case .proceedingToConnect, .turningOnVPN, .turningOffVPN:
                    self.isConnectionToggleEnabled = false
                default:
                    self.isConnectionToggleEnabled = true
            }
        }
    }

    private(set) var availableProfiles: [(String, EduVPNCommon.Profile)] = []
    private(set) var vpnStatus: NEVPNStatus = .invalid

    private var connectionToggleObserver: AnyCancellable?
    private var profileSelectionContinuation: CheckedContinuation<String, Never>?
    private var isChangingVPNToggleInCode = false

    init(server: Server, eduVPNCommon: EduVPNCommon, tunnelManager: TunnelManager) {
        self.server = server
        self.eduVPNCommon = eduVPNCommon
        self.tunnelManager = tunnelManager

        self.connectionToggleObserver = $isConnectionToggleOn.sink { newValue in
            if self.isChangingVPNToggleInCode {
                return
            }
            if newValue {
                Task {
                    do {
                        try await self.proceedToConnect()
                    } catch {
                        NSLog("Error: \(error)")
                    }
                }
            } else {
                Task {
                    do {
                        try await self.cancelConnection()
                    } catch {
                        NSLog("Error: \(error)")
                    }
                }
            }
        }
    }

    func proceedToConnect() async throws {
        switch state {
            case .notStarted, .vpnIsOff:
                await MainActor.run {
                    self.state = .proceedingToConnect
                }
                let vpnConfigInfo = try await eduVPNCommon.getConfig(serverType: server.serverType, serverId: server.serverId)
                self.state = .turningOnVPN
                do {
                    try await tunnelManager.enableVPN(
                        vpnConfigInfo: vpnConfigInfo,
                        serverType: server.serverType,
                        serverId: server.serverId
                    )
                    if tunnelManager.isVPNOn() {
                        self.state = .vpnIsOn
                    } else {
                        self.state = .vpnIsOff
                    }
                    let expiryTimes = try eduVPNCommon.getExpiryTimes()
                    NSLog("expiryTimes = \(expiryTimes)")
                } catch {
                    if tunnelManager.isVPNOn() {
                        self.state = .vpnIsOn
                    } else {
                        self.state = .vpnIsOff
                    }
                    throw error
                }
            case .waitingForProfileSelection:
                if let continuation = self.profileSelectionContinuation {
                    if !self.selectedProfileId.isEmpty {
                        continuation.resume(returning: self.selectedProfileId)
                        self.state = .proceedingToConnect
                    }
                }
            default:
                break
        }
    }

    func cancelConnection() async throws {
        guard case .vpnIsOn = state else {
            return
        }
        self.state = .turningOffVPN
        try await tunnelManager.disableVPN()
        self.state = .vpnIsOff
    }

    func renewSession() async {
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
        self.selectedProfileId = {
            if !profiles.current.isEmpty {
                return profiles.current
            }
            return availableProfiles.first?.0 ?? ""
        }()
        self.availableProfiles = availableProfiles
        self.state = .waitingForProfileSelection
        return await withCheckedContinuation { continuation in
            self.profileSelectionContinuation = continuation
        }
    }
}
