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
    private let appName: String
    private let appVersion: String

    @AppStorage(UserDefaultsKeys.isPrivacyDisclaimerAcceptedKey.rawValue) private var isPrivacyDisclaimerAccepted: Bool = false

    @ObservedObject private var viewModel: MainViewModel
    @State private var isSytemExtensionSettingsInstructionsShown: Bool = false
    @State private var isUpdatedAlertShown = false

    init(viewModel: MainViewModel, appDelegate: NSObject?, isSettingsShown: Binding<Bool>) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
        self._isSettingsShown = isSettingsShown
        self.logger = viewModel.logger

        #if os(macOS)
        (appDelegate as? AppDelegate)?.mainViewModel = viewModel
        #endif

        self.appName = (Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String) ?? "eduVPN"
        self.appVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"
    }

    var body: some View {
        ZStack {
            VStack {
                #if os(macOS)
                Text("Please follow the instructions in the Installer window to update \(self.appName).\n\nOnce the new version is installed, if this window is still open, close \(appName) and relaunch it.")
                    .font(.title3)
                    .foregroundColor(Color("RegularUITextColor", bundle: .main))
                    .multilineTextAlignment(.center)
                    .padding(10)
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.bordered)
                #endif
            }
            .opacity(viewModel.updateManager.isOpeningInstallerPackage ? 1 : 0)
            VStack {
                #if os(macOS)
                Text("Please allow \(appName) to activate its network extension")
                    .font(.title3)
                    .foregroundColor(Color("RegularUITextColor", bundle: .main))
                    .multilineTextAlignment(.center)
                    .padding(10)
                    .opacity((viewModel.isSystemExtensionActivationProceedButtonShown || viewModel.isSystemExtensionActivationInstructionsShown)
                             ? 1 : 0)
                VStack(spacing: 10) {
                    if viewModel.isSystemExtensionActivationProceedButtonShown {
                        Button("Proceed") {
                            viewModel.requestSystemExtensionActivation()
                        }
                        .buttonStyle(.borderedProminent)
                    } else if self.isSytemExtensionSettingsInstructionsShown {
                        SystemExtensionSettingsInstructionView()
                            .padding(10)
                        Button("Quit") {
                            NSApp.terminate(nil)
                        }
                        .buttonStyle(.bordered)
                    } else if viewModel.isSystemExtensionActivationInstructionsShown {
                        SystemExtensionActivationAlertInstructionView()
                            .padding(10)
                        HStack {
                            Button("I don't see any alert") {
                                self.isSytemExtensionSettingsInstructionsShown = true
                            }
                        }
                        .buttonStyle(.bordered)
                        Button("Quit") {
                            NSApp.terminate(nil)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(20)
                .frame(minHeight: 250)
                #endif
            }
            .opacity(viewModel.isSystemExtensionActivationControlsShown ? 1 : 0)
            VStack {
                #if os(macOS)
                Text("Authorization Required")
                    .font(.title2)
                    .foregroundColor(Color("BoldUITextColor", bundle: .main))
                Text("This app needs authorization and will open a web browser window. It will proceed when you have completed authorization in the web browser window.")
                    .font(.title3)
                    .foregroundColor(Color("RegularUITextColor", bundle: .main))
                    .multilineTextAlignment(.center)
                    .padding(20)
                #elseif os(iOS)
                Text("Authorizing...")
                    .font(.title3)
                    .foregroundColor(Color("BoldUITextColor", bundle: .main))
                    .padding()
                #endif
                Button("Cancel") {
                    viewModel.eduVPNCommon.cancelAuthenticatingOperation()
                }
            }
            .opacity((viewModel.isAuthInProgress && !viewModel.isSystemExtensionActivationControlsShown) ? 1 : 0)
            VStack {
                Text("Migrating data...")
                    .font(.subheadline)
                ProgressView()
                    .progressViewStyle(.circular)
                    .padding()
            }
            .opacity((viewModel.isMigratingDataFromPreviousVersion && !viewModel.isAuthInProgress && !viewModel.isSystemExtensionActivationControlsShown) ? 1 : 0)
            VStack {
                NavigationStack(path: $viewModel.navigationPath) {
                    VStack {
                        NetworkMonitorView(networkMonitor: viewModel.networkMonitor)
                        UpdateAvailableView(updateManager: viewModel.updateManager)
                        ScrollViewReader { proxy in
                            List(viewModel.sections) { section in
                                Section {
                                    ForEach(section.servers, id: \.rowId) { server in
                                        NavigationLink(value: "server-autoconnect:\(server.uniqueId)") {
                                            HStack {
                                                Text(server.displayName)
                                                    .font(.body)
                                                    .foregroundColor(Color("RegularUITextColor", bundle: .main))
                                                Spacer()
                                                Text(server.isDelisted ? "Delisted" : "")
                                                    .font(.callout)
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
                                                .disabled(section.isPreConfigured)
                                            }
                                        }
                                        .deleteDisabled(section.isPreConfigured)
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
                                            .font(.title3)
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
                                            updateManager: viewModel.updateManager,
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
                                            updateManager: viewModel.updateManager,
                                            isAnyServerAdded: viewModel.hasServers,
                                            isSettingsShown: $isSettingsShown,
                                            path: $viewModel.navigationPath,
                                            shouldAutoFocusURLField: viewModel.hasServers,
                                            dismissWith: {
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
                                            viewModel: viewModel.serverDetailViewModel(server: server, shouldAutoConnect: false),
                                            isSettingsShown: $isSettingsShown,
                                            path: $viewModel.navigationPath
                                        )
                                    }
                                } else if linkName.hasPrefix("server-autoconnect:") {
                                    let servers: [EduVPNCommon.Server] = viewModel.sections
                                        .map { $0.servers }
                                        .flatMap { $0 }
                                    if let server = servers.first(where: { linkName == "server-autoconnect:\($0.uniqueId)" }) {
                                        ServerDetailView(
                                            viewModel: viewModel.serverDetailViewModel(server: server, shouldAutoConnect: true),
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
            .onChange(of: viewModel.selectedSecureInternetCountryCode) { value in
                if value != nil {
                    viewModel.updateSecureInternetLocation()
                    Task {
                        await viewModel.update()
                    }
                }
            }
            .opacity((viewModel.isAuthInProgress ||
                    viewModel.isMigratingDataFromPreviousVersion ||
                    viewModel.isSystemExtensionActivationControlsShown ||
                    viewModel.updateManager.isOpeningInstallerPackage) ? 0 : 1)
            .disabled(viewModel.isAuthInProgress ||
                    viewModel.isMigratingDataFromPreviousVersion ||
                    viewModel.isSystemExtensionActivationControlsShown ||
                    viewModel.updateManager.isOpeningInstallerPackage ||
                    !viewModel.eduVPNCommon.isRegistered ||
                    !viewModel.isTunnelManagerInitialized)
            .onAppear {
                viewModel.urlOpener = { url in
                    openURL(url)
                }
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
                                await eduVPNCommon.register()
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
        .alert("\(self.appName) updated to version \(self.appVersion)", isPresented: $isUpdatedAlertShown) {
            Button("Ok") { }
        } message: {
            Text("You may now close the Installer.")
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
        .onChange(of: viewModel.updateManager.isUpdatedAlertShown) { isUpdatedAlertShown in
            logger.log("viewModel.isUpdatedAlertShown changed to \(isUpdatedAlertShown)")
            if isUpdatedAlertShown {
                self.isUpdatedAlertShown = isUpdatedAlertShown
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

@MainActor
struct SystemExtensionActivationAlertInstructionView: View {
    private let appName: String

    init() {
        self.appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "eduVPN"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if #available(macOS 15.0, *) {
                Text("1. In the macOS alert shown, choose 'Open System Settings'")
                Text("2. In the Settings window, click on the toggle next to '\(appName) (Developer ID)'")
                Text("3. Authorize with your system password, or Touch ID")
            } else if #available(macOS 13.0, *) {
                Text("1. In the macOS alert shown, choose 'Open Security Preferences'")
                Text("2. Under 'Security', look for a message saying: System software from \"\(appName) (Developer ID)\" was blocked from loading.")
                Text("3. Click on 'Allow' next to that message")
                Text("4. Authorize with your system password, or Touch ID")
            }
        }
    }
}

@MainActor
struct SystemExtensionSettingsInstructionView: View {
    @Environment(\.openURL) private var openURL

    private let appName: String

    init() {
        self.appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "eduVPN"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if #available(macOS 26.0, *) {
                Text("1. Open System Settings, and go to General > Login Items & Extensions")
                Button("Open Login Items & Extensions Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                        openURL(url)
                    }
                }
                .controlSize(.small)
                .padding(.leading, 10)
                Text("2. Scroll down to Extensions")
                Text("3. Select the 'By Category' tab")
                Text("4. Click on the \(Image(systemName: "info.circle")) next to 'Network Extensions'")
                Text("5. Click on the toggle next to '\(appName) (Developer ID)'")
                Text("6. Authorize with your system password, or Touch ID")
            } else if #available(macOS 15.0, *) {
                Text("1. Open System Settings, and go to General > Login Items & Extensions")
                Button("Open Login Items & Extensions Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                        openURL(url)
                    }
                }
                .controlSize(.small)
                .padding(.leading, 10)
                Text("2. Scroll down to Extensions")
                Text("3. Click on the \(Image(systemName: "info.circle")) next to 'Network Extensions' under 'Extensions'")
                Text("4. Click on the toggle next to '\(appName) (Developer ID)'")
                Text("5. Authorize with your system password, or Touch ID")
            } else if #available(macOS 13.0, *) {
                Text("1. Open System Settings, and go to Privacy & Security")
                Button("Open Privacy & Security Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.PreferenceSync.Privacy") {
                        openURL(url)
                    }
                }
                .controlSize(.small)
                .padding(.leading, 10)
                Text("2. Scroll down to 'Security'")
                Text("3. Look for a message saying: System software from \"\(appName) (Developer ID)\" was blocked from loading.")
                Text("4. Click on 'Allow' next to that message")
                Text("5. Authorize with your system password, or Touch ID")
            }
        }
    }
}

extension Color {
    static let appBackgroundColor = Color("AppBackgroundColor")
}
