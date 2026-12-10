//
//  MainViewModel.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

import AuthenticationServices
import Combine
import EduVPNCommon
import SwiftUI

@MainActor
class MainViewModel: ObservableObject {
    struct Section: Identifiable {
        let serverType: EduVPNCommon.ServerType
        let servers: [EduVPNCommon.Server]
        let isPreConfigured: Bool

        var title: String {
            if isPreConfigured {
                return NSLocalizedString("Pre-configured Servers", comment: "list view section header")
            }
            return serverType.description
        }

        var id: String {
            if isPreConfigured {
                return "PCS"
            }
            return serverType.serverTypeId
        }
    }

    @AppStorage(UserDefaultsKeys.disableAutoConnectAtLaunchKey.rawValue) private var disableAutoConnectAtLaunch: Bool = false

    @Published var sections: [Section] = []
    @Published var hasServers: Bool = false
    @Published var hasSecureInternetServer: Bool = false
    @Published var isTunnelManagerInitialized: Bool = false
    @Published var navigationPath = NavigationPath()

    @Published var isAuthInProgress: Bool = false
    @Published var isMigratingDataFromPreviousVersion: Bool = false

    @Published var availableSecureInternetCountryCodes: [String] = []
    @Published var savedSecureInternetCountryCode: String? = nil
    @Published var savedSecureInternetOrgId: String? = nil
    @Published var selectedSecureInternetCountryCode: String? = nil
    var secureInternetServerData: EduVPNCommon.SecureInternetServerData?

    @Published var alertError: AlertError? = nil

    let presentationContextProvider = ASWebAuthenticationPresentationContextProvider()
    @State var webAuthSession: ASWebAuthenticationSession?

    var tunnelManager: TunnelManager? = nil
    @ObservedObject var notificationManager: NotificationManager

    var currentServerDetailViewModel: ServerDetailViewModel?

    var clientId: String {
        self.eduVPNCommon.clientId
    }

    public let eduVPNCommon: EduVPNCommon
    public let logger: Logger
    public let networkMonitor: NetworkMonitor

    public let updateManager: UpdateManager
    public let preConfiguredServersManager: PreConfiguredServersManager

    private var navigationPathObserver: AnyCancellable?
    private var alertErrorObserver: AnyCancellable?
    private var networkMonitorAutoConnectObserver: AnyCancellable?
    private var SystemExtensionActivationStateObserver: AnyCancellable?

    #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
    private var systemExtensionHelper: SystemExtensionHelper
    @Published var isSystemExtensionActivationControlsShown: Bool = false
    @Published var isSystemExtensionActivationProceedButtonShown: Bool = false
    @Published var isSystemExtensionActivationInstructionsShown: Bool = false
    #else
    let isSystemExtensionActivationControlsShown: Bool = false
    let isSystemExtensionActivationProceedButtonShown: Bool = false
    let isSystemExtensionActivationInstructionsShown: Bool = false
    #endif

    public var urlOpener: ((URL) -> Void)? = nil
    private var isEnsuredThatPreConfiguredServersAreAdded = false

    enum PublisherError: Error {
        case timeoutWaitingForNetworkConnectivity
    }

    init() {
        self.eduVPNCommon = EduVPNCommon.shared
        self.logger = Self.createLogger()

        logger.log("MainViewModel.init")

        self.networkMonitor = NetworkMonitor()
        self.updateManager = UpdateManager(clientId: self.eduVPNCommon.clientId, logger: self.logger)
        self.preConfiguredServersManager = PreConfiguredServersManager(logger: self.logger)

        self._notificationManager = ObservedObject(wrappedValue: NotificationManager(logger: logger))

        #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
        self.systemExtensionHelper = SystemExtensionHelper(logger: logger)
        #endif

        eduVPNCommon.delegate = self
        eduVPNCommon.listUpdateDelegate = self
        networkMonitor.logger = logger
        EduVPNCommon.logCallback = { [weak self] in self?.logger.log($0) }

        #if os(macOS)
        MenuBridge.shared.mainViewModel = self
        #endif

        let stateFilePath = eduVPNCommon.eduVPNCommonConfigStateFilePath
        let hasCurrentVersionData = FileManager.default.fileExists(atPath: stateFilePath)
        Task {
            self.logger.log("About to register with eduvpn-common")
            await self.eduVPNCommon.register()
            self.logger.log("Registered with eduvpn-common")
            if !hasCurrentVersionData && DataMigration.hasOldAppData() {
                await MainActor.run {
                    self.isMigratingDataFromPreviousVersion = true
                }
                await DataMigration.migrate(logger: logger)
                await self.update()
                await MainActor.run {
                    self.isMigratingDataFromPreviousVersion = false
                }
            } else {
                await self.update()
            }
        }

        self.navigationPathObserver = self.$navigationPath.sink { [weak self] path in
            guard let self = self else { return }
            // We might be here at launch time.
            // Don't make eduvpn-common calls till we are registered.
            guard self.eduVPNCommon.isRegistered else { return }
            if path.count == 0 {
                // Used pressed back button
                self.eduVPNCommon.setClientConnectionState(.main)
                self.currentServerDetailViewModel = nil
                self.networkMonitorAutoConnectObserver = nil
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

        #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
        self.SystemExtensionActivationStateObserver = self.systemExtensionHelper.$activationState.sink { activationState in
            self.logger.log("MainViewModel: SystemExtensionActivationState = \(activationState)")
            Task {
                switch activationState {
                case .needsUserApproval:
                    await MainActor.run {
                        self.isSystemExtensionActivationControlsShown = true
                        self.isSystemExtensionActivationProceedButtonShown = false
                        self.isSystemExtensionActivationInstructionsShown = true
                    }
                case .failed(message: let message):
                    await MainActor.run {
                        self.isSystemExtensionActivationControlsShown = true
                        self.isSystemExtensionActivationProceedButtonShown = true
                        self.isSystemExtensionActivationInstructionsShown = false
                        self.alertError = .appError("Installing system extension failed: \(message)")
                    }
                case .notRequested:
                    await MainActor.run {
                        self.logger.log("Setting isSystemExtensionActivationControlsShown to true")
                        self.isSystemExtensionActivationControlsShown = true
                        if self.systemExtensionHelper.hasSystemExtensionBeenEnabled {
                            // We're going to start the request automatically, so don't show the button
                            self.isSystemExtensionActivationProceedButtonShown = false
                        } else {
                            // We're not going to start the request automatically, so show the button
                            self.isSystemExtensionActivationProceedButtonShown = true
                        }
                        self.isSystemExtensionActivationInstructionsShown = false
                    }
                case .activated:
                    await MainActor.run {
                        self.isSystemExtensionActivationControlsShown = false
                        self.isSystemExtensionActivationProceedButtonShown = false
                        self.isSystemExtensionActivationInstructionsShown = false
                    }
                    await self.initializeTunnelManager()
                    self.updateManager.tunnelManager = self.tunnelManager
                }
            }
        }
        self.systemExtensionHelper.requestSystemExtensionActivationIfPreviouslyEnabled()
        #else
        Task {
            await self.initializeTunnelManager()
            self.updateManager.tunnelManager = self.tunnelManager
        }
        #endif
    }

    func serverDetailViewModel(server: EduVPNCommon.Server, shouldAutoConnect: Bool) -> ServerDetailViewModel {
        if let currentServerDetailViewModel = self.currentServerDetailViewModel {
            return currentServerDetailViewModel
        }
        let viewModel = ServerDetailViewModel(
            server: server,
            eduVPNCommon: self.eduVPNCommon,
            logger: self.logger,
            networkMonitor: self.networkMonitor,
            tunnelManager: self.tunnelManager!,
            notificationManager: self.notificationManager,
            updateManager: self.updateManager,
            shouldAutoConnect: shouldAutoConnect
        )
        self.currentServerDetailViewModel = viewModel
        self.networkMonitorAutoConnectObserver = nil

        #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
        viewModel.systemExtensionHelper = self.systemExtensionHelper
        #endif

        return viewModel
    }

    static func createLogger() -> Logger {
        let appBundleId: String = Bundle.main.bundleIdentifier ?? ""
        var parentURL = try? FileManager.default.url(for: .applicationSupportDirectory,
                                                     in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
        #if os(macOS)
        parentURL?.appendPathComponent(appBundleId)
        #endif

        let logFileURL = parentURL?.appendingPathComponent("application.log")
        let tempLogFileURL = parentURL?.appendingPathComponent("temp.log")
        let logger = Logger(appComponent: .containerApp,
                            logFileURL: logFileURL,
                            tempFileURL: tempLogFileURL,
                            shouldTruncateTillLogSeparator: true,
                            canAppendLogSeparatorOnInit: true)
        logger.logAppVersion()
        return logger
    }

    func logged(_ functionName: String, _ alertError: AlertError) -> AlertError {
        if alertError.shouldShowToUser {
            logger.log("Error: MainViewModel: \(functionName): \(alertError.errorDescription ?? ""): \(alertError.failureReason ?? "") \(alertError.sourceString)")
        } else {
            logger.log("Error: MainViewModel: \(functionName): (not shown to the user) \(alertError.errorDescription ?? ""): \(alertError.failureReason ?? "") \(alertError.sourceString)")
        }
        return alertError
    }

    func initializeTunnelManager() async {
        if self.isTunnelManagerInitialized {
            return
        }
        do {
            let tunnelManager = try await TunnelManager.create()
            tunnelManager.logger = self.logger

            if tunnelManager.isOnDemandEnabled() == true {
                logger.log("initializeTunnelManager: On-demand is on -- the tunnel was probably saved by a previous version of the app -- disabling on-demand")
                try? await tunnelManager.disableOnDemand()
            }

            self.tunnelManager = tunnelManager
            self.isTunnelManagerInitialized = true
            if let tunnelManagerSavedServerInfo = tunnelManager.currentServerInfo() {
                logger.log("initializeTunnelManager: tunnelManager has saved server info")
                var isCurrentServerValid: Bool = false
                if let currentServer = try? eduVPNCommon.getCurrentServer() {
                    logger.log("initializeTunnelManager: Have eduvpn-common-stored current server: (\(currentServer.serverType), \(currentServer.serverId))")
                    logger.log("initializeTunnelManager: tunnelManagerServerInfo: (\(tunnelManagerSavedServerInfo.serverType), \(tunnelManagerSavedServerInfo.serverId))")
                    if (tunnelManagerSavedServerInfo.serverType == currentServer.serverType),
                       (tunnelManagerSavedServerInfo.serverId == currentServer.serverId) {
                        logger.log("Same server")
                        isCurrentServerValid = true

                        // Push the server detail view
                        let newViewModel = self.serverDetailViewModel(server: currentServer, shouldAutoConnect: false)
                        self.pushToNavigationPathWithoutAnimation(pathComponent: "server:\(currentServer.uniqueId)")

                        if self.disableAutoConnectAtLaunch {
                            logger.log("disableAutoConnectAtLaunch is set")
                        } else if tunnelManager.isVPNOn() {
                            logger.log("VPN is already on")
                        } else {
                            let autoConnect = tunnelManager.isAutoConnectEnabled()
                            logger.log("Tunnel has autoConnect = \(autoConnect)")
                            if autoConnect {
                                if networkMonitor.isConnectedToNetwork {
                                    logger.log("Auto-connecting to server")
                                    await newViewModel.proceedToConnect()
                                } else {
                                    let maxWaitSeconds = 10
                                    logger.log("Auto-connect is waiting for network to become available (will wait \(maxWaitSeconds) seconds max)")
                                    let start = Date()
                                    self.networkMonitorAutoConnectObserver = networkMonitor.$isConnectedToNetwork
                                        .timeout(.seconds(maxWaitSeconds), scheduler: DispatchQueue.main)
                                        .merge(with: Just(false).delay(for: .seconds(maxWaitSeconds), scheduler: DispatchQueue.main))
                                        .sink { [weak self] value in
                                            if value || Date().timeIntervalSince(start) > (Double(maxWaitSeconds) - 0.1) {
                                                self?.logger.log("Auto-connecting to server (isConnectedToNetwork=\(value))")
                                                Task {
                                                    await newViewModel.proceedToConnect()
                                                }
                                                self?.networkMonitorAutoConnectObserver = nil
                                            }
                                        }
                                }
                            }
                        }
                    } else {
                        logger.log("Different server")
                    }
                }
                if !isCurrentServerValid {
                    try await tunnelManager.disableVPN()
                }
            } else {
                logger.log("initializeTunnelManager: tunnelManager does not have saved server info")
            }
        } catch {
            self.alertError = logged(#function, AlertError(error))
        }
    }

    func addMissingPreConfiguredServers(
        addedCustomServers: [EduVPNCommon.SimpleServerData],
        preConfiguredServersMap: [String:String]) -> Int {
            var numberOfServersAdded = 0
            for preConfiguredServerURLString in preConfiguredServersMap.keys {
                let isAlreadyAdded = addedCustomServers.contains { $0.identifier == preConfiguredServerURLString }
                if !isAlreadyAdded {
                    do {
                        logger.log("addMissingPreConfiguredServers: Adding pre-configured server \(preConfiguredServerURLString)")
                        try eduVPNCommon.addServerNonInteractively(serverType: .custom, serverId: preConfiguredServerURLString)
                        numberOfServersAdded = numberOfServersAdded + 1
                    } catch {
                        self.alertError = logged(#function, AlertError(error))
                    }
                }
            }
            return numberOfServersAdded
    }

    func sortOutPreConfiguredServers(
        addedCustomServers: [EduVPNCommon.SimpleServerData],
        preConfiguredServersMap: [String:String]
    ) -> ([EduVPNCommon.SimpleServerData], [EduVPNCommon.SimpleServerData]) {
        var preConfiguredServers: [EduVPNCommon.SimpleServerData] = []
        var customServers: [EduVPNCommon.SimpleServerData] = []
        for addedCustomServer in addedCustomServers {
            if let preConfiguredServerName = preConfiguredServersMap[addedCustomServer.identifier] {
                if preConfiguredServerName.isEmpty {
                    preConfiguredServers.append(addedCustomServer)
                } else {
                    let server = EduVPNCommon.SimpleServerData(
                        displayName: .stringForAnyLanguage(preConfiguredServerName),
                        identifier: addedCustomServer.identifier,
                        profiles: addedCustomServer.profiles
                    )
                    preConfiguredServers.append(server)
                }
            } else {
                customServers.append(addedCustomServer)
            }
        }
        return (preConfiguredServers, customServers)
    }

    func update() async {
        do {
            var servers = try await eduVPNCommon.listServers()

            var addedCustomServers = servers.customServers ?? []
            let preConfiguredServersMap = self.preConfiguredServersManager.preConfiguredServersMap
            if !isEnsuredThatPreConfiguredServersAreAdded {
                let numberOfServersAdded = addMissingPreConfiguredServers(
                    addedCustomServers: addedCustomServers,
                    preConfiguredServersMap: preConfiguredServersMap)
                if numberOfServersAdded > 0 {
                    servers = try await eduVPNCommon.listServers()
                }
                isEnsuredThatPreConfiguredServersAreAdded = true
            }

            let instituteAccessServers = servers.instituteAccessServers ?? []
            let secureInternetServer = servers.secureInternetServer
            addedCustomServers = servers.customServers ?? []

            let (preConfiguredServers, customServers) = sortOutPreConfiguredServers(
                addedCustomServers: addedCustomServers, preConfiguredServersMap: preConfiguredServersMap)

            var sections: [Section] = []
            if !preConfiguredServers.isEmpty {
                sections.append(
                    Section(
                        serverType: .custom,
                        servers: preConfiguredServers
                            .sorted {
                                ($0.displayName?.stringForCurrentLanguage() ?? "") < ($1.displayName?.stringForCurrentLanguage() ?? "")
                            }
                            .map { .customServer($0) },
                        isPreConfigured: true
                    )
                )
            }
            if !instituteAccessServers.isEmpty {
                sections.append(
                    Section(
                        serverType: .instituteAccess,
                        servers: instituteAccessServers
                            .sorted {
                                ($0.displayName?.stringForCurrentLanguage() ?? "") < ($1.displayName?.stringForCurrentLanguage() ?? "")
                            }
                            .map { .instituteAccessServer($0) },
                        isPreConfigured: false
                    )
                )
            }
            if let secureInternetServer = secureInternetServer {
                sections.append(
                    Section(
                        serverType: .secureInternet,
                        servers: [.secureInternetServer(secureInternetServer)],
                        isPreConfigured: false
                    )
                )
                availableSecureInternetCountryCodes = (secureInternetServer.locations ?? [])
                    .sorted {
                        (Locale.current.localizedString(forRegionCode: $0) ?? "") < (Locale.current.localizedString(forRegionCode: $1) ?? "")
                    }
                savedSecureInternetOrgId = secureInternetServer.identifier
                savedSecureInternetCountryCode = secureInternetServer.countryCode
                selectedSecureInternetCountryCode = secureInternetServer.countryCode
                secureInternetServerData = secureInternetServer
            } else {
                secureInternetServerData = nil
            }
            if !customServers.isEmpty {
                sections.append(
                    Section(
                        serverType: .custom,
                        servers: customServers
                            .sorted { $0.identifier < $1.identifier }
                            .map { .customServer($0) },
                        isPreConfigured: false
                    )
                )
            }

            #if os(macOS)
            MenuBridge.shared.servers = sections
                .map { $0.servers }
                .flatMap { $0 }
            #endif

            self.sections = sections
            self.hasServers = !sections.isEmpty
            self.hasSecureInternetServer = (secureInternetServer != nil)
            if !self.hasServers {
                DispatchQueue.main.async {
                    self.pushToNavigationPathWithoutAnimation(pathComponent: "add")
                }
            }
        } catch {
            self.alertError = logged(#function, AlertError(error))
        }
    }

    func updateSecureInternetLocation() {
        if let selectedCountryCode = self.selectedSecureInternetCountryCode {
            if let savedCountryCode = self.savedSecureInternetCountryCode,
               let savedOrgId = self.savedSecureInternetOrgId {
                if selectedCountryCode != savedCountryCode {
                    do {
                        try eduVPNCommon.setSecureInternetLocation(location: selectedCountryCode, orgId: savedOrgId)
                        self.savedSecureInternetCountryCode = selectedCountryCode
                    } catch {
                        self.alertError = logged(#function, AlertError(error))
                    }
                }
            }
        }
    }

    func removeServer(server: EduVPNCommon.Server) {
        do {
            try eduVPNCommon.removeServer(server: server)
            Task {
                await update()
            }
        } catch {
            self.alertError = logged(#function, AlertError(error))
        }
    }

    func resetNavigationPathWithoutAnimation() {
        if self.navigationPath.count > 0 {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                self.navigationPath.removeLast()
            }
        }
    }

    func pushToNavigationPathWithoutAnimation(pathComponent: String) {
        if self.navigationPath.count == 1 {
            if self.navigationPath == NavigationPath([pathComponent]) {
                // Nothing to do
                return
            }
        }
        assert(self.navigationPath.count == 0)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            while self.navigationPath.count > 0 {
                self.navigationPath.removeLast()
            }
            self.navigationPath.append(pathComponent)
        }
    }

    func requestSystemExtensionActivation() {
        #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
        systemExtensionHelper.requestSystemExtensionActivation()
        #endif
    }
}

extension MainViewModel: EduVPNCommonListUpdateDelegate {
    func listNeedsUpdate() {
        Task {
            await update()
        }
    }
}

extension MainViewModel: EduVPNCommonOAuthDelegate {
    nonisolated func openOAuthURL(_ url: URL) async -> URL? {
        return try? await withCheckedThrowingContinuation { continuation in
            DispatchQueue.main.async {
                let callbackURLScheme = self.clientId
                let webAuthSession = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackURLScheme) { url, error in
                    if let error = error {
                        Task {
                            await MainActor.run {
                                self.logger.log("Error: \(#function): While authenticating: \(error)")
                            }
                        }
                        continuation.resume(throwing: error)
                    } else {
                        if let url = url {
                            continuation.resume(returning: url)
                        } else {
                            Task {
                                await MainActor.run {
                                    self.logger.log("Error: \(#function): Empty URL received from ASWebAuthenticationSession")
                                }
                            }
                            fatalError("Empty URL from ASWebAuthenticationSession") // FIXME
                        }
                    }
                }
                webAuthSession.presentationContextProvider = self.presentationContextProvider

                self.webAuthSession = webAuthSession
                webAuthSession.start()
            }
        }
    }

    nonisolated func startedAuthenticating() {
        Task {
            await MainActor.run {
                self.isAuthInProgress = true
            }
        }
    }

    nonisolated func doneAuthenticating() {
        Task {
            await MainActor.run {
                self.isAuthInProgress = false
                #if os(macOS)
                NSApp.activate(ignoringOtherApps: true)
                #endif
            }
        }
    }

    nonisolated func errorWhenHandlingStateTransition(error: EduVPNCommonError) {
        Task {
            await MainActor.run {
                logger.log("Error: MainViewModel: \(#function): \(error)")
                self.alertError = .eduVPNCommonError(error)
            }
        }
    }
}

class ASWebAuthenticationPresentationContextProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if os(macOS)
        return NSApp.mainWindow ?? NSWindow()
        #elseif os(iOS)
        if let scene = UIApplication.shared.connectedScenes.first,
           let windowSceneDelegate = scene.delegate as? UIWindowSceneDelegate,
           let window = windowSceneDelegate.window,
           let window = window {
            return window
        }
        return UIWindow()
        #endif
    }
}
