//
//  ServerDetailView.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

import EduVPNCommon
import SwiftUI

@MainActor
struct ServerDetailView: View {
    @StateObject private var viewModel: ServerDetailViewModel

    #if os(macOS)
    @ObservedObject var menuBridge = MenuBridge.shared
    #endif

    @Environment(\.verticalSizeClass) var verticalSizeClass

    @State private var isAlertPresented: Bool = false
    @State private var alertError: AlertError? = nil

    let eduVPNCommon: EduVPNCommon
    @ObservedObject var notificationManager: NotificationManager
    @State var shouldShowNotificationPleaseAllowAlert: Bool = false

    @Binding var isSettingsShown: Bool
    @Binding var path: NavigationPath

    @Environment(\.dismiss) private var dismiss

    private let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "App"
    private let logger: Logger
    private let networkMonitor: NetworkMonitor

    init(
        eduVPNCommon: EduVPNCommon,
        logger: Logger,
        networkMonitor: NetworkMonitor,
        server: EduVPNCommon.Server,
        tunnelManager: TunnelManager,
        notificationManager: NotificationManager,
        isSettingsShown: Binding<Bool>,
        path: Binding<NavigationPath>
    ) {
        self.eduVPNCommon = eduVPNCommon
        self.logger = logger
        self.networkMonitor = networkMonitor
        self.notificationManager = notificationManager
        self._viewModel = StateObject(
            wrappedValue:
                ServerDetailViewModel(
                    server: server,
                    eduVPNCommon: eduVPNCommon,
                    logger: logger,
                    networkMonitor: networkMonitor,
                    tunnelManager: tunnelManager,
                    notificationManager: notificationManager
                )
        )
        self._isSettingsShown = isSettingsShown
        self._path = path
    }

    #if os(macOS)
    var textFont: Font = .custom("OpenSans-Regular", size: 13, relativeTo: .body)
    var boldTextFont: Font = .custom("OpenSans-Bold", size: 13, relativeTo: .body)
    var bigTextFont: Font = .custom("OpenSans-Regular", size: 15, relativeTo: .body)
    #elseif os(iOS)
    var textFont: Font = .custom("OpenSans-Regular", size: 16, relativeTo: .body)
    var boldTextFont: Font = .custom("OpenSans-Bold", size: 15, relativeTo: .body)
    var bigTextFont: Font = .custom("OpenSans-Regular", size: 17, relativeTo: .body)
    #endif

    var body: some View {
        VStack(alignment: .center) {
            NetworkMonitorView(networkMonitor: self.networkMonitor)
            if verticalSizeClass == .compact {
                ServerDetailHeaderView(viewModel: viewModel)
            } else {
                Spacer()
                    .frame(minHeight: 2, maxHeight: 5)
                ServerDetailHeaderView(viewModel: viewModel)
                    .frame(minHeight: 80, maxHeight: 100)
                Spacer()
                    .frame(minHeight: 5, maxHeight: 10)
                Image(viewModel.state.imageResource)
            }
            VStack(spacing: verticalSizeClass == .compact ? 0 : nil) {
                HStack {
                    Text(viewModel.state.description)
                        .font(bigTextFont)
                    if viewModel.state == .testingConnection {
                        Button("Cancel") {
                            viewModel.cancelConnectionTesting()
                        }
                        .controlSize(.small)
                    }
                }
                .frame(minHeight: 50)
                Text(viewModel.sessionValidityMessage)
                    .font(textFont)
                    .foregroundStyle(.secondary)
                    .opacity(viewModel.isValidityMessageShown ? 1 : 0)
            }.frame(minHeight: verticalSizeClass == .compact ? nil : 60)
            Toggle("", isOn: $viewModel.isConnectionToggleOn)
                .toggleStyle(SwitchToggleStyle(tint: .green))
                .labelsHidden()
                .frame(minHeight: 16, maxHeight: 30)
                .disabled(!viewModel.isConnectionToggleEnabled)
            Spacer()
            #if os(macOS)
            ServerDetailAdditionalControl(viewModel: viewModel)
                .frame(height: viewModel.isConnectionInfoShown ? 0 : 160)
                .opacity(viewModel.isConnectionInfoShown ? 0 : 1)
                .animation(.snappy, value: viewModel.isConnectionInfoShown)
            VStack(spacing: 0) {
                Divider()
                Button {
                    if viewModel.isConnectionInfoShown {
                        viewModel.isConnectionInfoShown = false
                    } else {
                        viewModel.isConnectionInfoShown = true
                    }
                } label: {
                    HStack {
                        Text("Connection Info")
                            .font(textFont)
                        Spacer()
                        Image(systemName: viewModel.isConnectionInfoShown ? "chevron.down" : "chevron.up")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderless)
                .padding(10)
                .frame(height: 40)
                ConnectionInfoView(viewModel: viewModel)
                    .frame(height: viewModel.isConnectionInfoShown ? 160 : 0)
                    .opacity(viewModel.isConnectionInfoShown ? 1 : 0)
            }
            .padding(5)
            .opacity((viewModel.state == .connected) ? 1 : 0)
            .animation(.easeOut, value: viewModel.isConnectionInfoShown)
            #elseif os(iOS)
            ServerDetailAdditionalControl(viewModel: viewModel)
            VStack {
                Divider()
                Button {
                    viewModel.isConnectionInfoShown = true
                } label: {
                    HStack {
                        Text("Connection Info")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .padding()
                    .font(textFont)
                }
                .sheet(isPresented: $viewModel.isConnectionInfoShown) {
                    NavigationView {
                        ConnectionInfoView(viewModel: viewModel)
                            .toolbar {
                                ToolbarItem(placement: .principal) {
                                    Text("Connection Info")
                                        .font(.headline)
                                }
                                ToolbarItem(placement: .primaryAction) {
                                    Button("Close") {
                                        viewModel.isConnectionInfoShown = false
                                    }
                                }
                            }
                    }
                }
                Divider()
            }
            .opacity((viewModel.state == .connected) ? 1 : 0)
            #endif
        }
        .toolbar {
            MainToolBarContent(
                clientId: self.eduVPNCommon.clientId,
                isSettingsShown: $isSettingsShown,
                path: $path
            )
        }
        .navigationBarBackButtonHidden(!viewModel.canGoBack)
        .onAppear {
            let isVPNOn = viewModel.isVPNOn()
            if !isVPNOn {
                beginConnectionFlow()
            }
            #if os(macOS)
            menuBridge.activeServerDetailViewModel = viewModel
            menuBridge.activeServerId = viewModel.server.uniqueId
            #endif
        }
        .onDisappear {
            #if os(macOS)
            menuBridge.activeServerDetailViewModel = nil
            menuBridge.activeServerId = nil
            #endif
        }
        #if os(macOS)
        .onChange(of: menuBridge.activeServerId) { activeServerId in
            if activeServerId == nil {
                dismiss()
            }
        }
        #endif
        .alert(isPresented: $isAlertPresented, error: alertError)
        .sheet(isPresented: $viewModel.shouldShowCountryPicker) {
            NavigationStack {
                Form {
                    Picker("Select Location:", selection: $viewModel.selectedSecureInternetCountryCode) {
                        ForEach(viewModel.availableSecureInternetCountryCodes, id: \.self) { cc in
                            Text(Locale.current.localizedString(forRegionCode: cc) ?? "Unknown").tag(cc)
                        }
                    }
                    .padding()
                    .interactiveDismissDisabled()
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            let countryCode = viewModel.server.countryCode ?? ""
                            do {
                                try viewModel.continueFlowAfterLocationSelection(countryCode: countryCode)
                                viewModel.shouldShowCountryPicker = false
                            } catch {
                                logger.log("Error continuing after cancelling select location by setting country code as \(countryCode): \(error)")
                                self.alertError = AlertError(error)
                            }
                        }
                    }
                }
            }
        }
        .onChange(of: viewModel.selectedSecureInternetCountryCode) { value in
            if let countryCode = value {
                do {
                    try viewModel.continueFlowAfterLocationSelection(countryCode: countryCode)
                    self.viewModel.shouldShowCountryPicker = false
                } catch {
                    logger.log("Error continuing after selecting location as \(countryCode): \(error)")
                    self.alertError = AlertError(error)
                }
            }
        }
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
        .alert("Want to be notified before this VPN session expires?", isPresented: $notificationManager.shouldShowNotificationPrePromptAlert) {
            Button("Notify") {
                notificationManager.userWantsToBeNotifiedInPrePrompt()
            }
            Button("Cancel") {
                notificationManager.userDoesntWantToBeNotifiedInPrePrompt()
            }
        } message: {
            Text("You can change this option later in Settings")
        }
        #if os(macOS)
        .alert("Please allow notifications", isPresented: $notificationManager.isOSPromptingToEnableNotifications) {
            Button("Ok") {
            }
        } message: {
            Text(
                """
                At the top-right of your screen, in the notification about 
                **\(appName) Notifications**, please choose: "Options" > "Allow".
                """
            )
        }
        #endif
    }

    func beginConnectionFlow() {
        logger.log("ServerDetailView: \(#function)")
        Task {
            await self.viewModel.proceedToConnect()
        }
    }
}

@MainActor
struct ServerDetailHeaderView: View {
    @ObservedObject private var viewModel: ServerDetailViewModel
    @Environment(\.verticalSizeClass) var verticalSizeClass

    #if os(macOS)
    var headlineFont: Font = .custom("OpenSans-Bold", size: 16, relativeTo: .headline)
    var subheadlineFont: Font = .custom("OpenSans-Regular", size: 12, relativeTo: .subheadline)
    #elseif os(iOS)
    var headlineFont: Font = .custom("OpenSans-Bold", size: 20, relativeTo: .headline)
    var subheadlineFont: Font = .custom("OpenSans-Regular", size: 15, relativeTo: .subheadline)
    #endif

    init(viewModel: ServerDetailViewModel) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
    }

    var body: some View {
        VStack(alignment: .center, spacing: 2) {
            HStack(spacing: 5) {
                if let countryCode = viewModel.server.countryCode {
                    Image(decorative: "CountryFlag_\(countryCode)")
                }
                Text(viewModel.server.displayName)
                    .font(headlineFont)
                    .foregroundColor(Color("BoldUITextColor", bundle: .main))
            }
            if verticalSizeClass != .compact {
                Text(viewModel.server.displayNameDetail)
                    .font(subheadlineFont)
            }
            if viewModel.server.hasSupportContacts {
                HStack(spacing: 5) {
                    Text("Support:")
                    Text(viewModel.server.supportContactsString)
                }
                .font(subheadlineFont)
            }
        }
    }
}

@MainActor
struct ServerDetailAdditionalControl: View {
    @State private var isProtocolAutoSwitchedPopoverShown: Bool = false

    @ObservedObject private var viewModel: ServerDetailViewModel
    @Environment(\.verticalSizeClass) var verticalSizeClass

    init(viewModel: ServerDetailViewModel) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
    }

    #if os(macOS)
    var textFont: Font = .custom("OpenSans-Regular", size: 12, relativeTo: .body)
    #elseif os(iOS)
    var textFont: Font = .custom("OpenSans-Regular", size: 14, relativeTo: .body)
    #endif

    var body: some View {
        VStack {
            ZStack {
                switch (viewModel.isRenewButtonShown, viewModel.state) {
                    case (true, _):
                        Button("Renew Session") {
                            Task {
                                await viewModel.renewSession()
                            }
                        }
                    case (false, .proceedingToConnect), (false, .connecting), (false, .disconnecting), (false, .testingConnection):
                        ProgressView()
                            .progressViewStyle(.circular)
                            .controlSize(.large)
                    default:
                        EmptyView()
                }
            }
            .frame(height: verticalSizeClass == .compact ? nil : 60)
            ZStack {
                switch viewModel.state {
                    case .waitingForProfileSelection, .notConnected, .connected, .connecting, .testingConnection, .disconnecting, .reconnecting:
                        if !viewModel.availableProfiles.isEmpty {
                            VStack {
                                #if os(macOS)
                                Picker("Profile: ", selection: $viewModel.selectedProfileId) {
                                    ForEach(viewModel.availableProfiles, id: \.0) {
                                        Text($0.1.displayName?.stringForCurrentLanguage() ?? "Unknown").tag($0.0)
                                    }
                                }
                                .padding(.horizontal)
                                #elseif os(iOS)
                                Divider()
                                HStack {
                                    Text("Profile: ")
                                    Spacer()
                                    Picker("", selection: $viewModel.selectedProfileId) {
                                        ForEach(viewModel.availableProfiles, id: \.0) {
                                            Text($0.1.displayName?.stringForCurrentLanguage() ?? "Unknown").tag($0.0)
                                        }
                                    }
                                }
                                .padding(.horizontal, 20)
                                Divider()
                                #endif
                            }
                            .onChange(of: viewModel.selectedProfileId) { value in
                                if viewModel.state != .waitingForProfileSelection {
                                    Task {
                                        await viewModel.commitSelectedProfileId()
                                    }
                                }
                            }
                            .disabled(viewModel.state == .connecting ||
                                      viewModel.state == .testingConnection ||
                                      viewModel.state == .disconnecting ||
                                      viewModel.state == .reconnecting)
                        }
                    default:
                        EmptyView()
                }
            }
            .frame(height: verticalSizeClass == .compact ? nil : 60)
            ZStack {
                if (viewModel.state == .connected && viewModel.hasAutomaticallyReconnectedWithTCP) {
                    HStack(alignment: .center) {
                        Text("VPN Protocol has been switched")
                            .font(textFont)
                        if #available(iOS 16.4, macOS 13.3, *) {
                            Button {
                                isProtocolAutoSwitchedPopoverShown.toggle()
                            } label: {
                                Image(systemName: "info.circle.fill")
                            }
                            .buttonStyle(.borderless)
                            .popover(isPresented: $isProtocolAutoSwitchedPopoverShown) {
                                Text("We have switched to a new VPN protocol as the previous protocol was blocked by the network")
                                    .font(textFont)
                                    .multilineTextAlignment(.center)
                                    .padding()
                                    #if os(iOS)
                                    .frame(minHeight: 150)
                                    .fixedSize(horizontal: false, vertical: true)
                                    #endif
                                    .presentationCompactAdaptation(.popover)
                            }
                        } else {
                            // If presentationCompactAdaptation is not available,
                            // we don't show the info button that shows the popover with
                            // detailed info
                        }
                    }
                } else {
                    EmptyView()
                }
            }
            .frame(height: verticalSizeClass == .compact ? nil : 60)
        }
    }
}

#if os(macOS)
@MainActor
struct ConnectionInfoView : View {
    @ObservedObject private var viewModel: ServerDetailViewModel

    var fieldNameFont: Font = .custom("OpenSans-Bold", size: 12, relativeTo: .body)
    var fieldValueFont: Font = .custom("OpenSans-Regular", size: 13, relativeTo: .body)

    init(viewModel: ServerDetailViewModel) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
    }

    var body: some View {
        VStack {
            HStack(alignment: .top) {
                VStack(alignment: .leading) {
                    Text("Duration")
                        .font(fieldNameFont)
                    Text(viewModel.connectionInfo?.duration ?? "")
                        .font(fieldValueFont)
                        .textSelection(.enabled)
                        .padding(.bottom, 5)
                    Text("Data Transferred")
                        .font(fieldNameFont)
                    Text("Up: \(viewModel.connectionInfo?.dataTransferredUp ?? "")\nDown: \(viewModel.connectionInfo?.dataTransferredDown ?? "")")
                        .font(fieldValueFont)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading) {
                    Text("VPN Protocol")
                        .font(fieldNameFont)
                    Text(viewModel.connectionInfo?.vpnProtocol ?? "Unknown")
                        .font(fieldValueFont)
                        .textSelection(.enabled)
                        .padding(.bottom, 5)
                    Text("Address")
                        .font(fieldNameFont)
                    Text(viewModel.connectionInfo?.addresses ?? "")
                        .font(fieldValueFont)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity)
            if viewModel.canReconnectWithTCP {
                VStack(spacing: 2) {
                    Text("Connectivity problems? Try switching to TCP")
                        .padding([.top], 2)
                        .font(fieldValueFont)
                    Button("Reconnect with TCP") {
                        Task {
                            await viewModel.reconnectWithTCP()
                        }
                    }
                }
            }
        }
    }
}
#elseif os(iOS)
@MainActor
struct ConnectionInfoView : View {
    @ObservedObject private var viewModel: ServerDetailViewModel

    var fieldNameFont: Font = .custom("OpenSans-Bold", size: 15, relativeTo: .body)
    var fieldValueFont: Font = .custom("OpenSans-Regular", size: 16, relativeTo: .body)

    init(viewModel: ServerDetailViewModel) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Text("Profile")
                        .font(fieldNameFont)
                    Spacer()
                    Text(viewModel.connectionInfo?.profileName?.stringForCurrentLanguage() ?? "")
                        .font(fieldValueFont)
                }
                HStack {
                    Text("VPN Protocol")
                        .font(fieldNameFont)
                    Spacer()
                    Text(viewModel.connectionInfo?.vpnProtocol ?? "Unknown")
                        .font(fieldValueFont)
                }
                if viewModel.canReconnectWithTCP {
                    Text("Connectivity problems? Try switching to TCP")
                        .font(fieldNameFont)
                        .multilineTextAlignment(.center)
                    HStack {
                        Spacer()
                        Button("Reconnect with TCP") {
                            Task {
                                await viewModel.reconnectWithTCP()
                            }
                        }
                        Spacer()
                    }
                }
            }

            Section {
                HStack {
                    Text("Duration")
                        .font(fieldNameFont)
                    Spacer()
                    Text(viewModel.connectionInfo?.duration ?? "Unknown")
                        .font(fieldValueFont)
                }
                HStack {
                    Text("Data Uploaded")
                        .font(fieldNameFont)
                    Spacer()
                    Text(viewModel.connectionInfo?.dataTransferredUp ?? "")
                        .font(fieldValueFont)
                }
                HStack {
                    Text("Data Downloaded")
                        .font(fieldNameFont)
                    Spacer()
                    Text(viewModel.connectionInfo?.dataTransferredDown ?? "")
                        .font(fieldValueFont)
                }
            }

            if let addresses = viewModel.connectionInfo?.addresses {
                Section {
                    HStack {
                        Text("Address")
                            .font(fieldNameFont)
                        Spacer()
                    }
                    HStack {
                        Text(addresses)
                            .font(fieldValueFont)
                    }
                }
            }
        }
    }
}
#endif
