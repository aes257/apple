//
//  MainView.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

import AuthenticationServices
import EduVPNCommon
import SwiftUI

struct MainView: View {
    let eduVPNCommon = EduVPNCommon.shared

    @Environment(\.openURL) private var openURL

    #if os(macOS)
    @ObservedObject var menuBridge = MenuBridge.shared
    #endif

    @StateObject var viewModel: MainViewModel

    @Binding var isSettingsShown: Bool

    @State private var isTunnelManagerInitialized = false
    @State private var path = NavigationPath()
    @State private var isResetConfirmationAlertShown = false
    @State private var isPrivacyPolicyShown = false

    @State private var isAlertPresented: Bool = false
    @State private var alertError: AlertError? = nil

    private let logger: Logger
    private let networkMonitor: NetworkMonitor

    @AppStorage(UserDefaultsKeys.isPrivacyDisclaimerAcceptedKey.rawValue) private var isPrivacyDisclaimerAccepted: Bool = false

    #if os(macOS)
    init(eduVPNCommon: EduVPNCommon, logger: Logger, networkMonitor: NetworkMonitor, appDelegate: AppDelegate, isSettingsShown: Binding<Bool>) {
        let viewModel = MainViewModel(eduVPNCommon: eduVPNCommon, logger: logger)
        eduVPNCommon.delegate = viewModel
        eduVPNCommon.listUpdateDelegate = viewModel
        self._viewModel = StateObject(wrappedValue: viewModel)
        self._isSettingsShown = isSettingsShown
        self.logger = logger
        self.networkMonitor = networkMonitor

        appDelegate.logger = logger
        networkMonitor.logger = logger

        Task {
            await viewModel.initializeTunnelManager()
            appDelegate.tunnelManager = viewModel.tunnelManager
        }
    }
    #endif

    #if os(iOS)
    init(eduVPNCommon: EduVPNCommon, logger: Logger, networkMonitor: NetworkMonitor, isSettingsShown: Binding<Bool>) {
        let viewModel = MainViewModel(eduVPNCommon: eduVPNCommon, logger: logger)
        eduVPNCommon.delegate = viewModel
        eduVPNCommon.listUpdateDelegate = viewModel
        self._viewModel = StateObject(wrappedValue: viewModel)
        self._isSettingsShown = isSettingsShown
        self.logger = logger
        self.networkMonitor = networkMonitor

        Task {
            await viewModel.initializeTunnelManager()
        }
    }
    #endif

    var body: some View {
        ZStack {
            VStack {
                #if os(macOS)
                Text("Authorization Required")
                    .font(.custom("OpenSans-Bold", size: 18, relativeTo: .body))
                    .foregroundColor(Color("BoldUITextColor", bundle: .main))
                Text("This app needs authorization and will open your web browser. It will proceed when you have completed authorization in the browser.")
                    .font(.custom("OpenSans-Regular", size: 15, relativeTo: .body))
                    .foregroundColor(Color("RegularUITextColor", bundle: .main))
                    .multilineTextAlignment(.center)
                    .padding(20)
                #elseif os(iOS)
                Text("Authorizing...")
                    .font(.custom("OpenSans-Bold", size: 18, relativeTo: .body))
                    .foregroundColor(Color("BoldUITextColor", bundle: .main))
                    .padding()
                #endif
                Button("Cancel") {
                    viewModel.eduVPNCommon.cancelAuthenticatingOperation()
                }
            }
            .opacity(viewModel.isAuthInProgress ? 1 : 0)
            VStack {
                Text("Migrating data...")
                    .font(.custom("OpenSans-Regular", size: 15, relativeTo: .body))
                ProgressView()
                    .progressViewStyle(.circular)
                    .padding()
            }
            .opacity(viewModel.isMigratingDataFromPreviousVersion ? 1 : 0)
            VStack {
                NavigationStack(path: $path) {
                    VStack {
                        NetworkMonitorView(networkMonitor: self.networkMonitor)
                        ScrollViewReader { proxy in
                            List(viewModel.sections) { section in
                                Section {
                                    ForEach(section.servers, id: \.rowId) { server in
                                        NavigationLink(value: server) {
                                            HStack {
                                                Text(server.displayName)
                                                    .font(.custom("OpenSans-Regular", size: 16, relativeTo: .body))
                                                    .foregroundColor(Color("RegularUITextColor", bundle: .main))
                                                Spacer()
                                                Text(server.isDelisted ? "Delisted" : "")
                                                    .font(.custom("OpenSans-Bold", size: 14, relativeTo: .body))
                                                    .foregroundColor(.secondary)
#if os(macOS)
                                                Image(systemName: "chevron.right")
                                                    .padding(.leading)
#endif
                                            }
                                            .padding(10)
                                            .contextMenu {
                                                Text(server.displayName)
                                                Button {
                                                    viewModel.removeServer(server: server)
                                                    Task {
                                                        await viewModel.update()
                                                    }
                                                } label: {
                                                    Label("Delete", systemImage: "trash")
                                                }
                                            }
                                        }
                                    }
                                    .onDelete { indexSet in
                                        indexSet.reversed().forEach {
                                            let server = section.servers[$0]
                                            viewModel.removeServer(server: server)
                                            Task {
                                                await viewModel.update()
                                            }
                                        }
                                    }
                                } header: {
                                    HStack(alignment: .center, spacing: 0) {
                                        Image(decorative: section.serverType.sectionHeaderImageResourceName)
                                            .padding([.leading, .trailing], 10)
                                        Text(section.title)
                                            .font(.custom("OpenSans-Regular", size: 20, relativeTo: .headline))
                                            .foregroundColor(Color("BoldUITextColor", bundle: .main))
                                            .padding([.trailing], 10)
                                            .frame(minWidth: 160)
                                        Spacer()
                                        if section.serverType == .secureInternet && !viewModel.availableSecureInternetCountryCodes.isEmpty {
                                            CountryPicker(viewModel: viewModel)
                                        }
                                    }
                                    .padding(.vertical, 15)
                                }
                            }
                            .scrollContentBackground(.hidden)
                            .background(Color.appBackgroundColor)
                            .listStyle(.plain)
#if os(iOS)
                            .navigationBarTitle("", displayMode: .inline)
#endif
                            .navigationDestination(for: EduVPNCommon.Server.self) { _server in
                                var server = _server
                                // Fix stale server struct getting passed in here as navigation destination
                                if case .secureInternetServer = server {
                                    if let secureInternetServerData = viewModel.secureInternetServerData {
                                        server = .secureInternetServer(secureInternetServerData)
                                    }
                                }
                                return ServerDetailView(
                                    eduVPNCommon: self.eduVPNCommon,
                                    logger: self.logger,
                                    networkMonitor: self.networkMonitor,
                                    server: server,
                                    tunnelManager: self.viewModel.tunnelManager!,
                                    notificationManager: self.viewModel.notificationManager,
                                    isSettingsShown: $isSettingsShown,
                                    path: $path
                                )
                            }
                            .navigationDestination(for: String.self) { linkName in
                                if linkName == "add" {
                                    if ClientConfiguration.isDiscoveryEnabled() {
                                        SearchServerView(
                                            eduVPNCommon: self.eduVPNCommon,
                                            logger: self.logger,
                                            networkMonitor: self.networkMonitor,
                                            isAnyServerAdded: self.viewModel.hasServers,
                                            isSecureInternetServerAdded: self.viewModel.hasSecureInternetServer,
                                            isSettingsShown: $isSettingsShown,
                                            path: $path,
                                            dismissWith: { serverType, serverId in
                                                path.removeLast()
                                                Task {
                                                    await self.viewModel.update()
                                                    // Ensure the just-added row is visible
                                                    let serverRowId = EduVPNCommon.Server.rowId(serverType, serverId)
                                                    try await Task.sleep(for: .milliseconds(200))
                                                    proxy.scrollTo(serverRowId, anchor: .bottom)
                                                }
                                            }
                                        )
                                    } else {
                                        AddServerView(
                                            eduVPNCommon: self.eduVPNCommon,
                                            logger: self.logger,
                                            networkMonitor: self.networkMonitor,
                                            isAnyServerAdded: viewModel.hasServers,
                                            isSettingsShown: $isSettingsShown,
                                            path: $path,
                                            shouldAutoFocusURLField: !viewModel.shouldAutoPushAddServer,
                                            dismissWith: {
                                                viewModel.shouldAutoPushAddServer = false
                                                path.removeLast()
                                                Task {
                                                    await self.viewModel.update()
                                                }
                                            }
                                        )
                                    }
                                } else if linkName.hasPrefix("server:") {
                                    let servers: [EduVPNCommon.Server] = viewModel.sections
                                        .map { $0.servers }
                                        .flatMap { $0 }
                                    if let server = servers.first(where: { linkName == "server:\($0.uniqueId)" }) {
                                        ServerDetailView(
                                            eduVPNCommon: self.eduVPNCommon,
                                            logger: self.logger,
                                            networkMonitor: self.networkMonitor,
                                            server: server,
                                            tunnelManager: self.viewModel.tunnelManager!,
                                            notificationManager: self.viewModel.notificationManager,
                                            isSettingsShown: $isSettingsShown,
                                            path: $path
                                        )
                                    }
                                }
                            }
                            .toolbar {
                                MainToolBarContent(
                                    clientId: self.eduVPNCommon.clientId,
                                    isSettingsShown: $isSettingsShown,
                                    path: $path
                                )
                            }
                        }
                    }
                }
            }
            #if os(macOS)
            .frame(minWidth: 320, minHeight: 540)
            #endif
            .onChange(of: path) { value in
                if value.count == 0 {
                    // It's a pop-to-root
                    self.eduVPNCommon.setClientConnectionState(.main)
                    #if os(macOS)
                    if menuBridge.activeServerId == nil {
                        if let menuSelectedServerId = menuBridge.menuSelectedServerId {
                            path.append("server:\(menuSelectedServerId)")
                        }
                    }
                    #endif
                }
            }
            .onChange(of: viewModel.connectedOnInitServer) { value in
                if let value = value {
                    // VPN is on at app launch -- push the server detail view
                    path.append(value)
                }
            }
            .onChange(of: viewModel.shouldAutoPushAddServer) { value in
                if value {
                    path.append("add")
                }
            }
            .onChange(of: viewModel.selectedSecureInternetCountryCode) { value in
                if value != nil {
                    viewModel.updateSecureInternetLocation()
                    Task {
                        await viewModel.update()
                    }
                }
            }
            #if os(macOS)
            .onChange(of: menuBridge.menuSelectedServerId) { menuSelectedServerId in
                MainActor.assertIsolated("onChange menuSelectedServerId")
                if menuBridge.activeServerId == nil {
                    if let menuSelectedServerId = menuSelectedServerId {
                        path.append("server:\(menuSelectedServerId)")
                    }
                }
            }
            #endif
            .opacity(viewModel.isAuthInProgress || viewModel.isMigratingDataFromPreviousVersion ? 0 : 1)
            .disabled(viewModel.isAuthInProgress || viewModel.isMigratingDataFromPreviousVersion)
            .onAppear {
                if isPrivacyDisclaimerAccepted == false {
                    isPrivacyPolicyShown = true
                }
            }
            .sheet(isPresented: $isSettingsShown) {
                SettingsView(
                    isSettingsShown: $isSettingsShown,
                    tunnelManager: viewModel.tunnelManager,
                    notificationManager: viewModel.notificationManager,
                    logger: self.logger,
                    onResetClicked: {
                        isResetConfirmationAlertShown = true
                    },
                    onViewPrivacyStatementClicked: {
                        isPrivacyPolicyShown = true
                    }
                )
                .padding()
            }
            .sheet(isPresented: $isPrivacyPolicyShown) {
                PrivacyStatementView(
                    buttonAction: {
                        isPrivacyDisclaimerAccepted = true
                        isPrivacyPolicyShown = false
                    }
                )
            }
            .alert(
                "Are you sure you want to reset the app?",
                isPresented: $isResetConfirmationAlertShown,
                actions: {
                    Button("Reset App") {
                        Task {
                            logger.log("Resetting app...")
                            do {
                                if let tunnelManager = viewModel.tunnelManager {
                                    try await tunnelManager.disableVPN()
                                    try await TunnelManager.destroyTunnelManager(tunnelManager)
                                    await viewModel.initializeTunnelManager()
                                }
                            } catch {
                                logger.log("Error while resetting app: While removing tunnel: \(error)")
                            }
                            do {
                                if path.count > 0 {
                                    var transaction = Transaction()
                                    transaction.disablesAnimations = true
                                    withTransaction(transaction) {
                                        path.removeLast()
                                    }
                                }
                                try eduVPNCommon.deregister()
                                AppDataRemover.removeAllData()
                                eduVPNCommon.register()
                                await viewModel.update()
                            } catch {
                                logger.log("Error while resetting app: \(error)")
                            }
                            logger.log("Resetting app completed")
                        }
                    }
                    Button("Cancel") {
                        logger.log("Reset app was cancelled by the user")
                    }
                },
                message: {
                    Text("All user data and preferences will be removed")
                }
            )
        }
        .disabled(!viewModel.isTunnelManagerInitialized)
        .onChange(of: viewModel.urlToOpen) { url in
            if let url = url {
                #if os(macOS)
                openURL(url)
                #endif
            }
        }
        .alert(isPresented: $isAlertPresented, error: alertError)
        .onChange(of: viewModel.alertError) { alertError in
            if let alertError = alertError, alertError.shouldShowToUser {
                self.alertError = alertError
                self.isAlertPresented = true
            } else {
                self.alertError = nil
            }
        }
        .onChange(of: isAlertPresented) { isAlertPresented in
            if isAlertPresented == false {
                self.alertError = nil
                viewModel.alertError = nil
            }
        }
    }
}

@MainActor
struct CountryPicker: View {
    #if os(iOS)
    @State private var isCountryPickerSheetShown: Bool = false
    #endif

    @ObservedObject private var viewModel: MainViewModel

    init(viewModel: MainViewModel) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
    }

    var body: some View {
        #if os(macOS)
        Picker("", selection: $viewModel.selectedSecureInternetCountryCode) {
            ForEach(viewModel.availableSecureInternetCountryCodes, id: \.self) { cc in
                Text(Locale.current.localizedString(forRegionCode: cc) ?? "Unknown").tag(cc)
            }
        }
        #elseif os(iOS)
        Button {
            isCountryPickerSheetShown = true
        } label: {
            Image(systemName: "location.circle")
                .font(.title)
        }
        .sheet(isPresented: $isCountryPickerSheetShown) {
            NavigationView {
                Form {
                    Picker("Select Location", selection: $viewModel.selectedSecureInternetCountryCode) {
                        ForEach(viewModel.availableSecureInternetCountryCodes, id: \.self) { cc in
                            Text(Locale.current.localizedString(forRegionCode: cc) ?? "Unknown").tag(cc)
                        }
                    }
                    .pickerStyle(.inline)
                    .onChange(of: viewModel.selectedSecureInternetCountryCode) { _ in
                        isCountryPickerSheetShown = false
                    }
                    .navigationBarTitleDisplayMode(.inline)
                }
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text("Secure Internet")
                            .font(.headline)
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            isCountryPickerSheetShown = false
                        }
                    }
                }
            }
        }
        #endif
    }
}

@MainActor
struct PrivacyStatementView: View {
    private let buttonAction: () -> Void
    private let appName: String
    private let statement: String

    init(buttonAction: @escaping () -> Void) {
        self.buttonAction = buttonAction
        (self.appName, self.statement) = ClientConfiguration.appNameAndPrivacyStatement()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack {
                    Text("Privacy Statement")
                        .font(.headline)
                        .padding([.top], 10)
                    Text(appName)
                        .font(.subheadline)
                        .padding(.vertical, 5)
                    Divider()
                    Text(.init(statement))
                        .padding()
                }
            }
            #if os(iOS)
            .navigationBarTitle("", displayMode: .inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("OK") {
                        buttonAction()
                    }
                }
            }
        }
        .interactiveDismissDisabled()
    }
}

extension Color {
    static let appBackgroundColor = Color("AppBackgroundColor")
}
