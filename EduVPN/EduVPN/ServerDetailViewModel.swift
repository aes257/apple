//
//  ServerDetailViewModel.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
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
        case configuring
        case notConnected
        case connecting
        case testingConnection
        case connected
        case reconnecting
        case disconnecting

        var description: String {
            switch self {
                case .notStarted: return "Not connected"
                case .proceedingToConnect: return NSLocalizedString("Contacting the server...", comment: "connection flow status")
                case .waitingForProfileSelection: return NSLocalizedString("Select a profile", comment: "connection flow status")
                case .configuring: return NSLocalizedString("Configuring...", comment: "connection flow status")
                case .notConnected: return NSLocalizedString("Not connected", comment: "connection flow status")
                case .connecting: return NSLocalizedString("Connecting...", comment: "connection flow status")
                case .testingConnection: return NSLocalizedString("Testing connection...", comment: "connection flow status")
                case .connected: return NSLocalizedString("Connected", comment: "connection flow status")
                case .reconnecting: return NSLocalizedString("Reconnecting...", comment: "connection flow status")
                case .disconnecting: return NSLocalizedString("Disconnecting...", comment: "connection flow status")
            }
        }

        var imageResource: ImageResource {
            switch self {
                case .notStarted, .notConnected, .proceedingToConnect, .waitingForProfileSelection, .configuring:
                    return ImageResource(name: "StatusNotConnected", bundle: .main)
                case .connecting, .reconnecting, .disconnecting, .testingConnection:
                    return ImageResource(name: "StatusConnecting", bundle: .main)
                case .connected:
                    return ImageResource(name: "StatusConnected", bundle: .main)
            }
        }

        var statusImageResourceSuffix: String {
            switch self {
                case .notStarted, .notConnected, .proceedingToConnect, .waitingForProfileSelection, .configuring:
                    return "NotConnected"
                case .connecting, .reconnecting, .disconnecting, .testingConnection:
                    return "Connecting"
                case .connected:
                    return "Connected"
            }
        }

        var isOnState: Bool {
            switch self {
                case .proceedingToConnect, .configuring, .connecting, .testingConnection, .connected:
                    return true
                default:
                    return false
            }
        }
    }

    enum LaunchBehaviour {
        case autoPush
        case autoPushAndConnect
        case noPush
    }

    @Published var server: EduVPNCommon.Server
    let eduVPNCommon: EduVPNCommon
    let tunnelManager: TunnelManager
    let updateManager: UpdateManager
    @ObservedObject var notificationManager: NotificationManager
    private var connectionInfoHelper: ConnectionInfoHelper?

    @Published var isConnectionToggleOn = false
    @Published var isConnectionToggleEnabled = false
    @Published var selectedProfileId = ""
    @Published var canGoBack = true
    @Published var connectionInfo: ConnectionInfoHelper.ConnectionInfo?
    @Published var canReconnectWithTCP = false
    @Published var hasAutomaticallyReconnectedWithTCP = false
    @Published var shouldShowCountryPicker = false
    @Published var availableSecureInternetCountryCodes: [String] = []
    @Published var selectedSecureInternetCountryCode: String? = nil

    static var receivedBytes: UInt64 = 0

    var isConnectionInfoShown = false {
        didSet { processChangeInRequirementOfConnectionInfoUpdates() }
    }
    var isFailoverInProgress = false {
        didSet { processChangeInRequirementOfConnectionInfoUpdates() }
    }

    var shouldReconnectWithTCPIgnoringConnectionTestResult = false

    @Published var state: State = .notStarted {
        didSet(oldValue) {
            guard state != oldValue else { return }
            logger.log("State changed to \(state.description) (from \(oldValue.description))")
            self.isChangingVPNToggleInCode = true
            switch state {
                case .proceedingToConnect, .configuring, .connecting, .connected, .testingConnection, .reconnecting:
                    self.isConnectionToggleOn = true
                case .waitingForProfileSelection, .notStarted:
                    self.isConnectionToggleOn = false
                default:
                    self.isConnectionToggleOn = tunnelManager.isVPNOn()
            }
            self.isChangingVPNToggleInCode = false
            guard state != oldValue else { return }
            switch state {
                case .connecting, .disconnecting:
                    if self.isSessionExpired {
                        self.isConnectionToggleEnabled = true
                    } else {
                        self.isConnectionToggleEnabled = false
                        let savedState = state
                        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(2)) { [weak self] in
                            if self?.state == savedState {
                                self?.isConnectionToggleEnabled = true
                            }
                        }
                    }
                case .proceedingToConnect:
                    self.isConnectionToggleEnabled = false
                    let savedState = state
                    DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(2)) { [weak self] in
                        if self?.state == savedState {
                            self?.isConnectionToggleEnabled = true
                        }
                    }
                case .configuring:
                    self.isConnectionToggleEnabled = false
                default:
                    if self.isReconnectingWithTCP {
                        self.isConnectionToggleEnabled = false
                    } else {
                        self.isConnectionToggleEnabled = true
                    }
            }
            switch state {
                case .connected, .testingConnection:
                    break
                default:
                    if !self.isSessionExpired {
                        isRenewButtonShown = false
                        isValidityMessageShown = false
                    }
            }
            switch state {
                case .connected, .testingConnection:
                    self.eduVPNCommon.setClientConnectionState(.connected)
                case .connecting:
                    self.eduVPNCommon.setClientConnectionState(.connecting)
                case .disconnecting:
                    self.eduVPNCommon.setClientConnectionState(.disconnecting)
                case .notConnected, .notStarted:
                    self.eduVPNCommon.setClientConnectionState(.disconnected)
                default:
                    break
            }
            switch state {
                case .proceedingToConnect, .configuring, .connecting, .testingConnection,
                        .connected, .reconnecting, .disconnecting:
                    self.canGoBack = false
                default:
                    self.canGoBack = true
            }
            #if os(macOS)
            Task {
                await MainActor.run {
                    MenuBridge.shared.activeServerState = self.state
                }
            }
            #endif
        }
    }

    private(set) var availableProfiles: [(String, EduVPNCommon.Profile)] = []
    private(set) var connectionStatus: NEVPNStatus = .invalid
    private(set) var sessionAuthenticatedAt: Date? = nil
    private(set) var sessionExpiresAt: Date? = nil
    private(set) var sessionNotificationsAt: [Date] = []

    @Published var isRenewButtonShown: Bool = false
    @Published var isValidityMessageShown: Bool = false
    @Published var sessionValidityMessage: String = ""
    @Published var isSessionExpired: Bool = false

    @Published var alertError: AlertError? = nil

    private var connectionToggleObserver: AnyCancellable?
    private var connectionStatusObserver: AnyCancellable?
    private var profileSelectionObserver: AnyCancellable?
    private var shouldNotifyToggleValueObserver: AnyCancellable?
    private var isAuthorizedForNotificationsObserver: AnyCancellable?
    private var alertErrorObserver: AnyCancellable?

    private var isChangingVPNToggleInCode = false
    internal var isChangingProfileSelectionInCode = false
    private var isReconnectingWithTCP = false
    private var showRenewButtonTimer: Timer?
    private var showValidityMessageTimer: Timer?
    private var sessionValidityMessageHelper: SessionValidityMessageHelper?
    private var isTurningOnVPNWithinApp = false
    let logger: Logger
    let networkMonitor: NetworkMonitor
    private var vpnProtocol: EduVPNCommon.VPNProtocol? = nil

    #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
    var systemExtensionHelper: SystemExtensionHelper? = nil
    #endif

    init(server: EduVPNCommon.Server, eduVPNCommon: EduVPNCommon, logger: Logger, networkMonitor: NetworkMonitor,
         tunnelManager: TunnelManager, notificationManager: NotificationManager, updateManager: UpdateManager,
         shouldAutoConnect: Bool) {
        self.server = server
        self.eduVPNCommon = eduVPNCommon
        self.logger = logger
        self.networkMonitor = networkMonitor
        self.tunnelManager = tunnelManager
        self.notificationManager = notificationManager
        self.updateManager = updateManager
        self.connectionInfoHelper = nil

        eduVPNCommon.serverDelegate = self
        notificationManager.delegate = self

        logger.log("ServerDetailViewModel.init: Server: \(server.serverId), Connection status: \(tunnelManager.connectionStatusString)")

        self.connectionStatus = tunnelManager.connectionStatus
        self.connectionStatusObserver = tunnelManager.$connectionStatus.sink { status in
            self.connectionStatus = status
            switch status {
                case .connecting:
                    self.state = .connecting
                case .connected:
                    if self.isTurningOnVPNWithinApp {
                        if !self.canReconnectWithTCP { // Account for testing state
                            self.state = .connected
                        }
                    } else {
                        self.state = .connected
                    }
                    self.isTurningOnVPNWithinApp = false
                case .disconnecting:
                    self.state = .disconnecting
                case .disconnected:
                    self.isTurningOnVPNWithinApp = false
                    if self.state != .notStarted {
                        self.state = .notConnected
                    }
                default:
                    break
            }
            if status != .connected {
                self.isConnectionInfoShown = false
            }
        }

        if shouldAutoConnect {
            Task {
                await self.proceedToConnect()
            }
        } else {
            do {
                try updateControlsWithCurrentServer()
            } catch {
                self.alertError = logged(#function, AlertError(error))
            }
        }

        self.connectionToggleObserver = $isConnectionToggleOn.sink { newValue in
            if self.isChangingVPNToggleInCode {
                return
            }
            if newValue {
                Task {
                    if !self.isVPNOn() {
                        await self.proceedToConnect()
                    }
                }
            } else {
                Task {
                    if self.isVPNOn() {
                        if self.state == .testingConnection {
                            self.cancelConnectionTesting()
                        }
                        await self.cancelConnection(nextLaunchBehaviour: .noPush)
                    }
                }
            }
        }

        self.shouldNotifyToggleValueObserver = notificationManager.$shouldNotifyToggleValue.sink { newValue in
            if self.isVPNOn() {
                if newValue {
                    Task {
                        try await Task.sleep(for: .seconds(1))
                        _ = await self.attemptSchedulingSessionExpiryNotifications()
                    }
                } else {
                    self.notificationManager.descheduleSessionExpiryNotifications()
                }
            }
        }

        self.isAuthorizedForNotificationsObserver = notificationManager.$isAuthorizedForNotifications.sink { newValue in
            if self.isVPNOn() && notificationManager.shouldNotifyToggleValue {
                if newValue {
                    Task {
                        try await Task.sleep(for: .seconds(1))
                        _ = await self.attemptSchedulingSessionExpiryNotifications()
                    }
                }
            }
        }

        #if os(macOS)
        self.alertErrorObserver = self.$alertError.sink { alertError in
            if let alertError = alertError {
                if alertError.shouldShowToUser && NSApp.mainWindow == nil {
                    let alert = NSAlert()
                    alert.messageText = alertError.errorDescription ?? "Error"
                    alert.informativeText = alertError.failureReason ?? ""
                    alert.runModal()
                }
            }
        }
        #endif
    }

    func logged(_ functionName: String, _ alertError: AlertError) -> AlertError {
        if alertError.shouldShowToUser {
            logger.log("Error: ServerDetailViewModel: \(functionName): \(alertError.errorDescription ?? ""): \(alertError.failureReason ?? "") \(alertError.sourceString)")
        } else {
            logger.log("Error: ServerDetailViewModel: \(functionName): (not shown to the user) \(alertError.errorDescription ?? ""): \(alertError.failureReason ?? "") \(alertError.sourceString)")
        }
        return alertError
    }

    func isVPNOn() -> Bool {
        tunnelManager.isVPNOn()
    }

    @MainActor
    func proceedToConnect(shouldPreferTCP: Bool = false) async {
        logger.log("\(#function): shouldPreferTCP = \(shouldPreferTCP), state = \(state)")
        do {
            self.isSessionExpired = false
            switch state {
                case .notStarted, .notConnected:
                    self.state = .proceedingToConnect
                    let vpnConfigInfo = try await eduVPNCommon.getConfig(serverType: server.serverType, serverId: server.serverId, shouldPreferTCP: shouldPreferTCP)
                    let currentProfileId = try eduVPNCommon.getCurrentServer().profiles.current
                    let expiryTimes = try eduVPNCommon.getExpiryTimes()

                    self.state = .configuring
                    self.vpnProtocol = vpnConfigInfo.vpnProtocol
                    let expiresAt = Date(timeIntervalSince1970: TimeInterval(expiryTimes.endTime))

                    logger.log("\(#function): Got \(vpnConfigInfo.vpnProtocol) VPN config with shouldFailover = \(vpnConfigInfo.shouldFailover)")
                    let canReconnectWithTCP = vpnConfigInfo.shouldFailover
                    self.canReconnectWithTCP = canReconnectWithTCP
                    self.isTurningOnVPNWithinApp = true
                    #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
                    logger.log("\(#function): Ensuring system extension is activated")
                    let neededUserApproval = try await systemExtensionHelper?.ensureSystemExtensionIsActivated()
                    logger.log("\(#function): Proceeding to call tunnelManager.enableVPN() (neededUserApproval=\(neededUserApproval ?? false))")
                    #endif
                    try await tunnelManager.enableVPN(
                        vpnConfigInfo: vpnConfigInfo,
                        serverType: server.serverType,
                        serverId: server.serverId,
                        profileId: currentProfileId,
                        canReconnectWithTCP: canReconnectWithTCP,
                        sessionExpiresAt: expiresAt
                    )
                    try updateControlsWithCurrentServer()
                    if canReconnectWithTCP {
                        await performFailover(wgQuickConfig: vpnConfigInfo.config)
                    }
                    if self.connectionStatus == .connected {
                        self.state = .connected
                    }
                case .waitingForProfileSelection:
                    if !self.selectedProfileId.isEmpty {
                        try eduVPNCommon.continueFlowAfterProfileSelection(profileId: self.selectedProfileId)
                        self.state = .proceedingToConnect
                    }
                default:
                    break
            }
        } catch {
            if tunnelManager.isVPNOn() {
                self.state = .connected
            } else {
                // Refresh the profile picker before showing the 'not connected' state,
                // so that the user can switch to another profile even if connecting
                // with the current profile fails
                updateProfilePickerWithCurrentServer()
                self.state = .notConnected
            }
            self.alertError = logged(#function, AlertError(error))
        }
    }

    func performFailover(wgQuickConfig: String) async {
        logger.log("ServerDetailViewModel: \(#function)")
        do {
            if let wqQuickConfigData = WqQuickConfigDataExtractor.extractData(fromWgQuickConfig: wgQuickConfig) {
                if !wqQuickConfigData.interfaceAddresses.isEmpty {
                    self.isFailoverInProgress = true
                    self.state = .testingConnection
                    logger.log("ServerDetailViewModel: \(#function): Performing connection test")
                    let hasConnectivity = try await doWeHaveConnectivityOverVPN(
                        interfaceAddresses: wqQuickConfigData.interfaceAddresses,
                        mtu: wqQuickConfigData.mtu,
                        readRxBytes: {
                            return Int64(ServerDetailViewModel.receivedBytes)
                        }
                    )
                    self.isFailoverInProgress = false
                    if hasConnectivity {
                        logger.log("ServerDetailViewModel: \(#function): Connection test passed")
                    }
                    if self.shouldReconnectWithTCPIgnoringConnectionTestResult || !hasConnectivity {
                        logger.log("ServerDetailViewModel: \(#function): Trying to reconnect with TCP.")
                        await reconnectWithTCP()
                        self.shouldReconnectWithTCPIgnoringConnectionTestResult = false
                        if self.vpnProtocol == .wireguardProxy && !hasConnectivity {
                            self.hasAutomaticallyReconnectedWithTCP = true
                        }
                    }
                }
            }
        } catch {
            self.alertError = logged(#function, AlertError(error))
        }
    }

    func doWeHaveConnectivityOverVPN(interfaceAddresses: [String], mtu: Int?, readRxBytes: @convention(c) () -> Int64) async throws -> Bool {
        if let interfaceAddress = interfaceAddresses.first {
            let shouldFailover = try await self.eduVPNCommon.startFailover(interfaceAddress: interfaceAddress, mtu: mtu ?? 1392, readRxBytes: readRxBytes)
            logger.log("\(#function) shouldFailover = \(shouldFailover). Returning \((!shouldFailover))")
            return (!shouldFailover)
        }
        logger.log("\(#function): No interfaceAddress. Returning false.")
        return false
    }

    func cancelConnectionTesting() {
        do {
            try self.eduVPNCommon.cancelFailover()
        } catch {
            self.logger.log("\(#function): Error canceling failover: \(error)")
        }
    }

    func reconnectWithTCP() async {
        logger.log("ServerDetailViewModel: \(#function)")
        self.isReconnectingWithTCP = true
        await cancelConnection()
        self.isReconnectingWithTCP = false
        await proceedToConnect(shouldPreferTCP: true)
    }

    @MainActor
    func configureProfilePicker(with profiles: EduVPNCommon.Profiles) {
        let profilesMap = profiles.map ?? [:]
        let availableProfiles = profilesMap
            .map { ($0.key, $0.value) }
            .sorted {
                // Descending order of priority
                if $0.1.priority != $1.1.priority {
                    return $0.1.priority > $1.1.priority
                }
                // But if priority is the same, alphabetical order of id
                return $0.0 < $1.0
            }
        self.availableProfiles = availableProfiles
        self.isChangingProfileSelectionInCode = true
        if profilesMap[profiles.current] != nil {
            self.selectedProfileId = profiles.current
        } else {
            self.selectedProfileId = availableProfiles.first?.0 ?? ""
        }
        self.isChangingProfileSelectionInCode = false
    }

    /// The server as stored in eduvpn-common, if it's the server handled by this view model.
    ///
    /// eduvpn-common stores the profile list and the chosen profile of a server before
    /// it asks the server for a VPN config, so these are available even when that fails.
    private func storedCurrentServer() -> EduVPNCommon.Server? {
        guard let currentServer = try? eduVPNCommon.getCurrentServer(),
              currentServer.serverType == server.serverType,
              currentServer.serverId == server.serverId else {
            return nil
        }
        return currentServer
    }

    @MainActor
    private func updateProfilePickerWithCurrentServer() {
        if let currentServer = storedCurrentServer() {
            configureProfilePicker(with: currentServer.profiles)
        }
    }

    @MainActor
    private func updateControlsWithCurrentServer() throws {
        logger.log("\(#function)")
        var currentProfileName: EduVPNCommon.LanguageMappedString?
        if let currentServer = storedCurrentServer() {
            currentProfileName = currentServer.profiles.map?[currentServer.profiles.current]?.displayName
            self.configureProfilePicker(with: currentServer.profiles)
        }

        self.canReconnectWithTCP = tunnelManager.canReconnectWithTCP()
        self.isConnectionToggleEnabled = true

        self.isSessionExpired = false
        let expiryTimes = try eduVPNCommon.getExpiryTimes()
        let authenticatedAt = Date(timeIntervalSince1970: TimeInterval(expiryTimes.startTime))
        let expiresAt = Date(timeIntervalSince1970: TimeInterval(expiryTimes.endTime))
        let buttonShowTime = Date(timeIntervalSince1970: TimeInterval(expiryTimes.buttonTime))
        let validityShowTime = Date(timeIntervalSince1970: TimeInterval(expiryTimes.countdownTime))
        logger.log("Session expires at: \(expiresAt)")
        logger.log("Button to be shown at: \(buttonShowTime)")
        logger.log("Session-valid-till to be shown at: \(validityShowTime)")
        scheduleShowRenewSessionButton(at: buttonShowTime)
        scheduleShowValidityMessage(at: validityShowTime)
        self.sessionValidityMessageHelper = SessionValidityMessageHelper(
            expiresAt: expiresAt,
            authenticatedAt: authenticatedAt,
            handler: { status in
                self.sessionValidityMessage = status.localizedText
                if case .expired = status {
                    self.isSessionExpired = true
                }
            }
            )

        self.connectionInfoHelper = ConnectionInfoHelper(
            tunnelManager: tunnelManager,
            profileName: currentProfileName,
            handler: { info in
                self.connectionInfo = info
                Self.receivedBytes = info.receivedBytes
            }
        )

        let notificationsAt = expiryTimes.notificationTimes.map {
            Date(timeIntervalSince1970: TimeInterval($0))
        }

        self.sessionAuthenticatedAt = authenticatedAt
        self.sessionExpiresAt = expiresAt
        self.sessionNotificationsAt = notificationsAt

        self.notificationManager.removeAllDisplayedNotifications()
        Task {
            _ = await self.attemptSchedulingSessionExpiryNotifications()
        }

        eduVPNCommon.setClientGotConfigState()
    }

    func attemptSchedulingSessionExpiryNotifications() async -> Bool {
        if let sessionExpiresAt = self.sessionExpiresAt {
            return await self.notificationManager.attemptSchedulingSessionExpiryNotifications(
                expiresAt: sessionExpiresAt,
                notificationsAt: self.sessionNotificationsAt,
                serverUniqueId: self.server.uniqueId,
                serverDisplayName: self.server.displayName
            )
        }
        return false
    }

    func cancelConnection(forRenewal: Bool = false, nextLaunchBehaviour: LaunchBehaviour = .autoPush) async {
        logger.log("ServerDetailViewModel: \(#function)")
        self.isConnectionToggleEnabled = false
        do {
            let isAlreadyExpired = ((self.sessionExpiresAt?.timeIntervalSinceNow ?? 0) < 0)
            switch state {
                case .proceedingToConnect:
                    eduVPNCommon.cancelCurrentOperation()
                case .connected, .testingConnection, .connecting, .disconnecting:
                    try await tunnelManager.disableVPN()
                    if tunnelManager.isVPNOn() == false {
                        self.sessionValidityMessageHelper = nil
                        self.sessionValidityMessage = ""
                        self.connectionInfoHelper = nil
                        self.sessionAuthenticatedAt = nil
                        self.sessionExpiresAt = nil
                        self.canReconnectWithTCP = false
                        self.hasAutomaticallyReconnectedWithTCP = false
                        self.notificationManager.descheduleSessionExpiryNotifications()
                        self.isRenewButtonShown = false
                        self.showRenewButtonTimer = nil
                    }
                    if !forRenewal && !isAlreadyExpired {
                        do {
                            try await self.eduVPNCommon.cleanup()
                        } catch {
                            logger.log("ServerDetailViewModel: \(#function): Error from eduVPNCommon.cleanup(): \(error)")
                        }
                    }
                    switch nextLaunchBehaviour {
                        case .noPush:
                            do {
                                try await self.tunnelManager.saveEmptyTunnelProviderProtocolConfiguration()
                            } catch {
                                logger.log("ServerDetailViewModel: \(#function): Error from tunnelManager.saveEmptyTunnelProviderProtocolConfiguration(): \(error)")
                            }
                        case .autoPushAndConnect:
                            do {
                                try await self.tunnelManager.setAutoConnect(enabled: true)
                            } catch {
                                logger.log("ServerDetailViewModel: \(#function): Error from tunnelManager.addAutoConnectToTunnelProtocolConfig(): \(error)")
                            }
                        case .autoPush:
                            break
                    }
                default:
                    logger.log("ServerDetailViewModel: \(#function): Nothing to do")
                    break
            }
            self.isConnectionToggleEnabled = true
        } catch {
            self.isConnectionToggleEnabled = true
            self.alertError = logged(#function, AlertError(error))
        }
    }

    private func scheduleShowRenewSessionButton(at showTime: Date) {
        let now = Date().timeIntervalSince1970
        let showAt = showTime.timeIntervalSince1970
        if now < showAt {
            let timer = Timer(fire: showTime, interval: 0, repeats: false) { [weak self] _ in
                guard let self = self else { return }
                Task {
                    await MainActor.run {
                        self.logger.log("Showing renew button")
                        self.isRenewButtonShown = true
                        self.showRenewButtonTimer = nil
                    }
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.showRenewButtonTimer = timer
        } else {
            Task {
                await MainActor.run {
                    self.logger.log("Showing renew button already")
                    self.isRenewButtonShown = true
                    self.showRenewButtonTimer = nil
                }
            }
        }
    }

    private func scheduleShowValidityMessage(at showTime: Date) {
        let now = Date().timeIntervalSince1970
        let showAt = showTime.timeIntervalSince1970
        if now < showAt {
            let timer = Timer(fire: showTime, interval: 0, repeats: false) { [weak self] _ in
                guard let self = self else { return }
                Task {
                    await MainActor.run {
                        self.logger.log("Showing session validity message")
                        self.isValidityMessageShown = true
                        self.showValidityMessageTimer = nil
                    }
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.showValidityMessageTimer = timer
        } else {
            Task {
                await MainActor.run {
                    self.logger.log("Showing session validity message already")
                    self.isValidityMessageShown = true
                    self.showValidityMessageTimer = nil
                }
            }
        }
    }

    func renewSession() async {
        logger.log("ServerDetailViewModel: \(#function)")
        do {
            await self.cancelConnection(forRenewal: true)
            let isRenewed = try await self.eduVPNCommon.renewSession()
            if isRenewed {
                await self.proceedToConnect()
            }
        } catch {
            self.alertError = logged(#function, AlertError(error))
        }
    }

    func processChangeInRequirementOfConnectionInfoUpdates() {
        Self.receivedBytes = 0
        if self.isConnectionInfoShown || self.isFailoverInProgress {
            self.connectionInfoHelper?.startUpdating()
        } else {
            self.connectionInfoHelper?.stopUpdating()
        }
    }

    func handleProfileSelectionChange(profileId: String) {
        logger.log("ServerDetailViewModel.handleProfileSelectionChange(profileId: '\(profileId)')")
        if profileId == "" {
            return
        }
        if tunnelManager.isVPNOn() {
            if let currentServerInfo = tunnelManager.currentServerInfo() {
                if currentServerInfo.serverId == server.serverId && currentServerInfo.profileId == profileId {
                    // Nothing to do
                } else {
                    Task {
                        do {
                            await self.cancelConnection()
                            try self.eduVPNCommon.setProfileId(self.selectedProfileId)
                            await self.proceedToConnect()
                        } catch {
                            self.alertError = logged(#function, AlertError(error))
                        }
                    }
                }
            }
        } else {
            if state != .waitingForProfileSelection && storedCurrentServer()?.profiles.current == profileId {
                // Already the current profile. Nothing to do.
                return
            }
            Task {
                do {
                    try self.eduVPNCommon.setProfileId(self.selectedProfileId)
                    await self.proceedToConnect()
                } catch {
                    self.alertError = logged(#function, AlertError(error))
                }
            }
        }
    }

    func continueFlowAfterLocationSelection(countryCode: String) throws {
        logger.log("ServerDetailViewModel: \(#function)")
        guard self.server.serverType == .secureInternet else {
            return
        }
        try self.eduVPNCommon.continueFlowAfterLocationSelection(countryCode: countryCode)
        do {
            let server = try eduVPNCommon.getCurrentServer()
            self.server = server
        } catch {
            self.alertError = logged(#function, AlertError(error))
        }
    }
}

extension ServerDetailViewModel: EduVPNCommonServerDelegate {
    func errorWhenHandlingStateTransition(error: EduVPNCommonError) {
        logger.log("Error: ServerDetailViewModel(EduVPNCommonServerDelegate): \(#function): \(error)")
        self.alertError = .eduVPNCommonError(error)
    }

    func askForProfileSelection(profiles: EduVPNCommon.Profiles) {
        configureProfilePicker(with: profiles)
        self.state = .waitingForProfileSelection
    }

    func askForLocationSelection(countryCodes: [String]) {
        self.availableSecureInternetCountryCodes = countryCodes
        self.shouldShowCountryPicker = true
    }
}

extension ServerDetailViewModel: NotificationManagerDelegate {
    nonisolated func notificationManagerDidReceiveRenewSessionRequest(
        _ notificationManager: NotificationManager
    ) {
        Task {
            await self.renewSession()
        }
    }
}
