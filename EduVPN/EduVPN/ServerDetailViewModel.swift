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

        var imageResource: ImageResource {
            switch self {
                case .notStarted, .proceedingToConnect, .waitingForProfileSelection, .vpnIsOff:
                    return ImageResource(name: "StatusNotConnected", bundle: .main)
                case .turningOnVPN, .turningOffVPN:
                    return ImageResource(name: "StatusConnecting", bundle: .main)
                case .vpnIsOn:
                    return ImageResource(name: "StatusConnected", bundle: .main)
            }
        }
    }

    let server: EduVPNCommon.Server
    private let eduVPNCommon: EduVPNCommon
    private let tunnelManager: TunnelManager
    let notificationManager: NotificationManager
    private var connectionInfoHelper: ConnectionInfoHelper?

    @Published var isConnectionToggleOn = false
    @Published var isConnectionToggleEnabled = false
    @Published var selectedProfileId = ""
    @Published var canGoBack = true
    @Published var connectionInfo: ConnectionInfoHelper.ConnectionInfo?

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
            switch state {
                case .vpnIsOn:
                    break
                default:
                    isRenewButtonShown = false
            }
            switch state {
                case .vpnIsOn:
                    self.eduVPNCommon.setClientConnectionState(.connected)
                case .turningOnVPN:
                    self.eduVPNCommon.setClientConnectionState(.connecting)
                case .turningOffVPN:
                    self.eduVPNCommon.setClientConnectionState(.disconnecting)
                case .vpnIsOff:
                    self.eduVPNCommon.setClientConnectionState(.disconnected)
                default:
                    break
            }
            switch state {
                case .proceedingToConnect, .vpnIsOn, .turningOnVPN, .turningOffVPN:
                    self.canGoBack = false
                default:
                    self.canGoBack = true
            }
        }
    }

    private(set) var availableProfiles: [(String, EduVPNCommon.Profile)] = []
    private(set) var connectionStatus: NEVPNStatus = .invalid
    private(set) var sessionAuthenticatedAt: Date? = nil
    private(set) var sessionExpiresAt: Date? = nil
    private(set) var sessionNotificationsAt: [Date] = []

    @Published var isRenewButtonShown: Bool = false
    @Published var sessionValidityMessage: String = ""

    private var connectionToggleObserver: AnyCancellable?
    private var connectionStatusObserver: AnyCancellable?
    private var profileSelectionContinuation: CheckedContinuation<String, Never>?
    private var isChangingVPNToggleInCode = false
    private var showRenewButtonTimer: Timer?
    private var sessionValidityMessageHelper: SessionValidityMessageHelper?

    init(server: EduVPNCommon.Server, eduVPNCommon: EduVPNCommon,
         tunnelManager: TunnelManager, notificationManager: NotificationManager) {
        self.server = server
        self.eduVPNCommon = eduVPNCommon
        self.tunnelManager = tunnelManager
        self.notificationManager = notificationManager
        self.connectionInfoHelper = nil

        notificationManager.delegate = self

        self.connectionStatus = tunnelManager.connectionStatus
        self.connectionStatusObserver = tunnelManager.$connectionStatus.sink { status in
            self.connectionStatus = status
            switch status {
                case .connecting:
                    eduVPNCommon.setClientConnectionState(.connecting)
                case .connected:
                    eduVPNCommon.setClientConnectionState(.connected)
                case .disconnecting:
                    eduVPNCommon.setClientConnectionState(.disconnecting)
                case .disconnected:
                    eduVPNCommon.setClientConnectionState(.disconnected)
                default:
                    break
            }
        }

        if tunnelManager.isVPNOn() {
            do {
                try updateControlsWhenVPNTurnsOn()
            } catch {
                NSLog("Error: \(error)")
            }
        }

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

    func isVPNOn() -> Bool {
        tunnelManager.isVPNOn()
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
                        serverId: server.serverId,
                        profileId: selectedProfileId
                    )
                    try updateControlsWhenVPNTurnsOn()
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

    func updateControlsWhenVPNTurnsOn() throws {
        if tunnelManager.isVPNOn() {
            self.state = .vpnIsOn
        } else {
            self.state = .vpnIsOff
        }

        var currentProfileName = ""
        if let currentServer = eduVPNCommon.getCurrentServer() {
            let currentProfileId = currentServer.profiles.current
            currentProfileName = currentServer.profiles.map?[currentProfileId]?.displayName?["en"] ?? ""
        }

        let expiryTimes = try eduVPNCommon.getExpiryTimes()
        let authenticatedAt = Date(timeIntervalSince1970: TimeInterval(expiryTimes.startTime))
        let expiresAt = Date(timeIntervalSince1970: TimeInterval(expiryTimes.endTime))
        let buttonShowTime = Date(timeIntervalSince1970: TimeInterval(expiryTimes.buttonTime))
        scheduleShowRenewSessionButton(at: buttonShowTime)
        self.sessionValidityMessageHelper = SessionValidityMessageHelper(
            expiresAt: expiresAt,
            authenticatedAt: authenticatedAt,
            handler: { status in
                self.sessionValidityMessage = status.localizedText
            }
            )

        self.connectionInfoHelper = ConnectionInfoHelper(
            tunnelManager: tunnelManager,
            profileName: currentProfileName,
            handler: { info in
                self.connectionInfo = info
            }
        )

        let notificationsAt = expiryTimes.notificationTimes.map {
            Date(timeIntervalSince1970: TimeInterval($0))
        }

        self.sessionAuthenticatedAt = authenticatedAt
        self.sessionExpiresAt = expiresAt
        self.sessionNotificationsAt = notificationsAt

        Task {
            await self.notificationManager.attemptSchedulingSessionExpiryNotifications(
                expiresAt: expiresAt,
                notificationsAt: notificationsAt
            )
        }
    }

    func cancelConnection() async throws {
        guard case .vpnIsOn = state else {
            return
        }
        self.state = .turningOffVPN
        try await tunnelManager.disableVPN()
        self.state = .vpnIsOff
        self.sessionValidityMessageHelper = nil
        self.sessionValidityMessage = ""
        self.connectionInfoHelper = nil
        self.sessionAuthenticatedAt = nil
        self.sessionExpiresAt = nil

        Task.detached {
            do {
                try await self.eduVPNCommon.cleanup()
            } catch {
                NSLog("Error while cleaning up server: \(error)")
            }
        }
    }

    func resumeConnection() async throws {
        guard case .vpnIsOff = state else {
            return
        }
        self.state = .turningOnVPN
        try await tunnelManager.enableVPN()

        if tunnelManager.isVPNOn() {
            self.state = .vpnIsOn
            let expiryTimes = try eduVPNCommon.getExpiryTimes()
            let buttonShowTime = Date(timeIntervalSince1970: TimeInterval(expiryTimes.buttonTime))
            scheduleShowRenewSessionButton(at: buttonShowTime)
        } else {
            self.state = .vpnIsOff
        }
    }

    func scheduleShowRenewSessionButton(at showTime: Date) {
        let now = Date().timeIntervalSince1970
        let showAt = showTime.timeIntervalSince1970
        if now < showAt {
            let timer = Timer(fire: showTime, interval: 0, repeats: false) { [weak self] _ in
                guard let self = self else { return }
                Task {
                    await MainActor.run {
                        self.isRenewButtonShown = true
                    }
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.showRenewButtonTimer = timer
        } else {
            self.isRenewButtonShown = true
            self.showRenewButtonTimer = nil
        }
    }

    func renewSession() async throws {
        try await self.cancelConnection()
        try await self.eduVPNCommon.renewSession()
        try await self.proceedToConnect()
    }

    func startUpdatingConnectionInfo() {
        self.connectionInfoHelper?.startUpdating()
    }

    func stopUpdatingConnectionInfo() {
        self.connectionInfoHelper?.stopUpdating()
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

extension ServerDetailViewModel: NotificationManagerDelegate {
    nonisolated func notificationManagerDidReceiveRenewSessionRequest(
        _ notificationManager: NotificationManager
    ) {
        Task {
            do {
                try await self.renewSession()
            } catch {
                NSLog("Error: \(error)")
            }
        }
    }
}
