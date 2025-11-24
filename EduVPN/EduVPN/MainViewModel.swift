//
//  MainViewModel.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

#if os(iOS)
import AuthenticationServices
#endif

import Combine
import EduVPNCommon
import SwiftUI

@MainActor
class MainViewModel: ObservableObject {
    struct Section: Identifiable {
        let serverType: EduVPNCommon.ServerType
        let servers: [EduVPNCommon.Server]

        var title: String { serverType.description }
        var id: EduVPNCommon.ServerType { serverType }
    }

    @Published var sections: [Section] = []
    @Published var hasServers: Bool = false
    @Published var shouldAutoPushAddServer: Bool = false
    @Published var hasSecureInternetServer: Bool = false
    @Published var isTunnelManagerInitialized: Bool = false
    @Published var urlToOpen: URL? = nil
    @Published var navigationPath = NavigationPath()

    @Published var isAuthInProgress: Bool = false
    @Published var isMigratingDataFromPreviousVersion: Bool = false

    @Published var availableSecureInternetCountryCodes: [String] = []
    @Published var savedSecureInternetCountryCode: String? = nil
    @Published var savedSecureInternetOrgId: String? = nil
    @Published var selectedSecureInternetCountryCode: String? = nil
    var secureInternetServerData: EduVPNCommon.SecureInternetServerData?

    @Published var alertError: AlertError? = nil

    #if os(iOS)
    let presentationContextProvider = ASWebAuthenticationPresentationContextProvider()
    @State var webAuthSession: ASWebAuthenticationSession?
    #endif

    var tunnelManager: TunnelManager? = nil
    @ObservedObject var notificationManager: NotificationManager

    var currentServerDetailViewModel: ServerDetailViewModel?

    var clientId: String {
        self.eduVPNCommon.clientId
    }

    public let eduVPNCommon: EduVPNCommon
    public let logger: Logger
    public let networkMonitor: NetworkMonitor

    private var navigationPathObserver: AnyCancellable?

    init() {
        self.eduVPNCommon = EduVPNCommon.shared
        self.logger = Self.createLogger()
        self.networkMonitor = NetworkMonitor()

        logger.log("MainViewModel.init")

        self._notificationManager = ObservedObject(wrappedValue: NotificationManager(logger: logger))

        eduVPNCommon.delegate = self
        eduVPNCommon.listUpdateDelegate = self
        networkMonitor.logger = logger

        #if os(macOS)
        MenuBridge.shared.mainViewModel = self
        #endif

        let stateFilePath = eduVPNCommon.eduVPNCommonConfigStateFilePath
        let hasCurrentVersionData = FileManager.default.fileExists(atPath: stateFilePath)
        if !hasCurrentVersionData && DataMigration.hasOldAppData() {
            self.isMigratingDataFromPreviousVersion = true
            Task {
                try await DataMigration.migrate(logger: logger)
                await self.update()
                self.isMigratingDataFromPreviousVersion = false
            }
        } else {
            Task {
                await self.update()
            }
        }

        self.navigationPathObserver = self.$navigationPath.sink { [weak self] path in
            guard let self = self else { return }
            if path.count == 0 {
                if let currentServerDetailViewModel = self.currentServerDetailViewModel,
                   currentServerDetailViewModel.state.isOnState {
                    logger.log("NavigationPath has been set to empty array but currentServerDetailViewModel has a connected server (\(currentServerDetailViewModel.server.uniqueId)) -- resolving the inconsistency by pushing the server to the navigation stack.")
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        self.navigationPath.append("server:\(currentServerDetailViewModel.server.uniqueId)")
                    }
                } else {
                    // Used pressed back button
                    self.eduVPNCommon.setClientConnectionState(.main)
                    self.currentServerDetailViewModel = nil
                }
            }
        }
    }

    func serverDetailViewModel(server: EduVPNCommon.Server) -> ServerDetailViewModel {
        if let currentServerDetailViewModel = self.currentServerDetailViewModel {
            return currentServerDetailViewModel
        }
        let viewModel = ServerDetailViewModel(
            server: server,
            eduVPNCommon: self.eduVPNCommon,
            logger: self.logger,
            networkMonitor: self.networkMonitor,
            tunnelManager: self.tunnelManager!,
            notificationManager: self.notificationManager
        )
        self.currentServerDetailViewModel = viewModel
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
            self.tunnelManager = tunnelManager
            self.isTunnelManagerInitialized = true
            if tunnelManager.isVPNOn() {
                var isCurrentServerValid: Bool = false
                if let currentServer = try? eduVPNCommon.getCurrentServer() {
                    if let serverInfo = tunnelManager.currentServerInfo() {
                        if (serverInfo.serverType == currentServer.serverType),
                           (serverInfo.serverId == currentServer.serverId) {
                            isCurrentServerValid = true
                            // VPN is on at app launch -- push the server detail view
                            self.navigationPath.append("server:\(currentServer.uniqueId)")
                        }
                    }
                }
                if !isCurrentServerValid {
                    try await tunnelManager.disableVPN()
                }
            }
        } catch {
            self.alertError = logged(#function, AlertError(error))
        }
    }

    func update() async {
        do {
            let servers = try await eduVPNCommon.listServers()
            let instituteAccessServers = servers.instituteAccessServers ?? []
            let secureInternetServer = servers.secureInternetServer
            let customServers = servers.customServers ?? []

            var sections: [Section] = []
            if !instituteAccessServers.isEmpty {
                sections.append(
                    Section(
                        serverType: .instituteAccess,
                        servers: instituteAccessServers
                            .sorted {
                                ($0.displayName?.stringForCurrentLanguage() ?? "") < ($1.displayName?.stringForCurrentLanguage() ?? "")
                            }
                            .map { .instituteAccessServer($0) }
                    )
                )
            }
            if let secureInternetServer = secureInternetServer {
                sections.append(
                    Section(
                        serverType: .secureInternet,
                        servers: [.secureInternetServer(secureInternetServer)]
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
                            .map { .customServer($0) }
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
                    self.shouldAutoPushAddServer = true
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
        precondition(self.navigationPath.count == 0)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            self.navigationPath.append(pathComponent)
        }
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
    #if os(macOS)
    nonisolated func openOAuthURL(_ url: URL) {
        Task {
            await MainActor.run {
                self.urlToOpen = url
            }
        }
    }
    #endif

    #if os(iOS)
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
    #endif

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
                self.urlToOpen = nil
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

#if os(iOS)
class ASWebAuthenticationPresentationContextProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        if let scene = UIApplication.shared.connectedScenes.first,
           let windowSceneDelegate = scene.delegate as? UIWindowSceneDelegate,
           let window = windowSceneDelegate.window,
           let window = window {
            return window
        }
        return UIWindow()
    }
}
#endif
