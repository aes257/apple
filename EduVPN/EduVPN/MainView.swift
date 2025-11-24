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

    @Binding var isSettingsShown: Bool

    @State private var isTunnelManagerInitialized = false
    @State private var isResetConfirmationAlertShown = false
    @State private var isPrivacyPolicyShown = false

    @State private var isAlertPresented: Bool = false
    @State private var alertError: AlertError? = nil

    private let logger: Logger

    @AppStorage(UserDefaultsKeys.isPrivacyDisclaimerAcceptedKey.rawValue) private var isPrivacyDisclaimerAccepted: Bool = false

    @ObservedObject private var viewModel: MainViewModel

    init(viewModel: MainViewModel, appDelegate: NSObject?, isSettingsShown: Binding<Bool>) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
        self._isSettingsShown = isSettingsShown
        self.logger = viewModel.logger

        #if os(macOS)
        (appDelegate as? AppDelegate)?.logger = viewModel.logger
        #endif

        Task {
            await viewModel.initializeTunnelManager()
            #if os(macOS)
            (appDelegate as? AppDelegate)?.tunnelManager = viewModel.tunnelManager
            #endif
        }
    }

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
                NavigationStack(path: $viewModel.navigationPath) {
                    VStack {
                        NetworkMonitorView(networkMonitor: viewModel.networkMonitor)
                        ScrollViewReader { proxy in
                            List(viewModel.sections) { section in
                                Section {
                                    ForEach(section.servers, id: \.rowId) { server in
                                        NavigationLink(value: "server:\(server.uniqueId)") {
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
                            .listStyle(.plain)
#if os(iOS)
                            .navigationBarTitle("", displayMode: .inline)
#endif
                            .navigationDestination(for: String.self) { linkName in
                                if linkName == "add" {
                                    if ClientConfiguration.isDiscoveryEnabled() {
                                        SearchServerView(
                                            eduVPNCommon: self.eduVPNCommon,
                                            logger: self.logger,
                                            networkMonitor: viewModel.networkMonitor,
                                            isAnyServerAdded: self.viewModel.hasServers,
                                            isSecureInternetServerAdded: self.viewModel.hasSecureInternetServer,
                                            isSettingsShown: $isSettingsShown,
                                            path: $viewModel.navigationPath,
                                            dismissWith: { serverType, serverId in
                                                viewModel.navigationPath.removeLast()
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
                                            networkMonitor: viewModel.networkMonitor,
                                            isAnyServerAdded: viewModel.hasServers,
                                            isSettingsShown: $isSettingsShown,
                                            path: $viewModel.navigationPath,
                                            shouldAutoFocusURLField: !viewModel.shouldAutoPushAddServer,
                                            dismissWith: {
                                                viewModel.shouldAutoPushAddServer = false
                                                viewModel.navigationPath.removeLast()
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
                                            viewModel: viewModel.serverDetailViewModel(server: server),
                                            isSettingsShown: $isSettingsShown,
                                            path: $viewModel.navigationPath
                                        )
                                    }
                                }
                            }
                            .toolbar {
                                MainToolBarContent(
                                    clientId: self.eduVPNCommon.clientId,
                                    isSettingsShown: $isSettingsShown,
                                    path: $viewModel.navigationPath
                                )
                            }
                        }
                    }
                }
            }
            #if os(macOS)
            .frame(minWidth: 320, minHeight: 580)
            #endif
            .onChange(of: viewModel.navigationPath) { value in
                if value.count == 0 {
                    if let currentServerDetailViewModel = self.viewModel.currentServerDetailViewModel,
                       currentServerDetailViewModel.state.isOnState {
                        logger.log("NavigationPath has been set to empty array but currentServerDetailViewModel has a connected server (\(currentServerDetailViewModel.server.uniqueId)) -- resolving the inconsistency by pushing the server to the navigation stack.")
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            viewModel.navigationPath.append("server:\(currentServerDetailViewModel.server.uniqueId)")
                        }
                    } else {
                        // Used pressed back button
                        self.eduVPNCommon.setClientConnectionState(.main)
                        self.viewModel.currentServerDetailViewModel = nil
                    }
                }
            }
            .onChange(of: viewModel.connectedOnInitServer) { value in
                if let value = value {
                    // VPN is on at app launch -- push the server detail view
                    viewModel.navigationPath.append("server:\(value.uniqueId)")
                }
            }
            .onChange(of: viewModel.shouldAutoPushAddServer) { value in
                if value {
                    viewModel.shouldAutoPushAddServer = false
                    viewModel.navigationPath.append("add")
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
            .onChange(of: menuBridge.isNavigationPathUpdateRequired) { isNavigationPathUpdateRequired in
                if isNavigationPathUpdateRequired {
                    if let currentServerDetailViewModel = self.viewModel.currentServerDetailViewModel {
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            if viewModel.navigationPath.count > 0 {
                                viewModel.navigationPath.removeLast()
                            }
                            viewModel.navigationPath.append("server:\(currentServerDetailViewModel.server.uniqueId)")
                        }
                    } else {
                        if viewModel.navigationPath.count > 0 {
                            var transaction = Transaction()
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                if viewModel.navigationPath.count > 0 {
                                    viewModel.navigationPath.removeLast()
                                }
                            }
                        }
                    }
                    menuBridge.isNavigationPathUpdateRequired = false
                }
            }
            .opacity(viewModel.isAuthInProgress || viewModel.isMigratingDataFromPreviousVersion ? 0 : 1)
            .disabled(viewModel.isAuthInProgress || viewModel.isMigratingDataFromPreviousVersion)
            .onAppear {
                if isPrivacyDisclaimerAccepted == false {
                    isPrivacyPolicyShown = true
                }
                if let currentServerDetailViewModel = self.viewModel.currentServerDetailViewModel,
                   currentServerDetailViewModel.state.isOnState {
                    // If we're already connected, we should ensure we're showing the correct view model.
                    // The user might have connected through the status menu while the window was closed.
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        if viewModel.navigationPath.count > 0 {
                            viewModel.navigationPath.removeLast()
                        }
                        viewModel.navigationPath.append("server:\(currentServerDetailViewModel.server.uniqueId)")
                    }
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
                                try eduVPNCommon.deregister()
                                AppDataRemover.removeAllData()
                                eduVPNCommon.register()
                                if viewModel.navigationPath.count > 0 {
                                    var transaction = Transaction()
                                    transaction.disablesAnimations = true
                                    withTransaction(transaction) {
                                        viewModel.navigationPath.removeLast()
                                    }
                                }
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
