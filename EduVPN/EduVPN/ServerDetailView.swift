//
//  ServerDetailView.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

@MainActor
struct ServerDetailView: View {
    @StateObject private var viewModel: ServerDetailViewModel

    @State private var isConnectionInfoShown: Bool = false

    private let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "App"

    init(server: EduVPNCommon.Server, eduVPNCommon: EduVPNCommon, tunnelManager: TunnelManager, notificationManager: NotificationManager) {
        self._viewModel = StateObject(
            wrappedValue:
                ServerDetailViewModel(
                    server: server,
                    eduVPNCommon: eduVPNCommon,
                    tunnelManager: tunnelManager,
                    notificationManager: notificationManager
                )
        )
    }

    var body: some View {
        VStack {
            Spacer()
                .frame(height: 20)
            VStack {
                Text(viewModel.server.displayName)
                    .font(.headline)
                    .fontWeight(.bold)
                Text(viewModel.server.supportContacts)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }.frame(minHeight: 100)
            Spacer()
                .frame(height: 10)
            Image(viewModel.state.imageResource)
            VStack {
                Text(viewModel.state.description)
                    .font(.headline)
                Text(viewModel.sessionValidityMessage)
                    .font(.subheadline)
                    .fontWeight(.light)
                    .foregroundStyle(.secondary)
            }.frame(minHeight: 60)
            Toggle("", isOn: $viewModel.isConnectionToggleOn)
                .toggleStyle(SwitchToggleStyle(tint: .green))
                .frame(height: 30)
                .disabled(!viewModel.isConnectionToggleEnabled)
            Spacer()
            ServerDetailAdditionalControl(viewModel: viewModel)
                .frame(height: isConnectionInfoShown ? 0 : 40)
                .opacity(isConnectionInfoShown ? 0 : 1)
                .animation(.easeOut, value: isConnectionInfoShown)
            VStack {
                Divider()
                Button {
                    if isConnectionInfoShown {
                        isConnectionInfoShown = false
                        viewModel.stopUpdatingConnectionInfo()
                    } else {
                        isConnectionInfoShown = true
                        viewModel.startUpdatingConnectionInfo()
                    }
                } label: {
                    HStack {
                        Text("Connection Info")
                        Spacer()
                        Image(systemName: isConnectionInfoShown ? "chevron.down" : "chevron.up")
                    }
                    .padding(10)
                }
                .buttonStyle(.borderless)
                .padding(10)
                .frame(height: 30)
                ConnectionInfoView(viewModel: viewModel)
                .frame(height: isConnectionInfoShown ? 100 : 0)
                .opacity(isConnectionInfoShown ? 1 : 0)
            }
            .padding(5)
            .opacity((viewModel.connectionStatus == .connected) ? 1 : 0)
            .animation(.easeOut, value: isConnectionInfoShown)
            .onChange(of: viewModel.connectionStatus) { status in
                if viewModel.connectionStatus != .connected {
                    isConnectionInfoShown = false
                }
            }
        }
        .navigationBarBackButtonHidden(!viewModel.canGoBack)
        .onAppear {
            if !viewModel.isVPNOn() {
                beginConnectionFlow()
            }
        }
        .alert(isPresented: viewModel.notificationManager.$shouldShowNotificationPrePromptAlert) {
            Alert(
                title: Text("Would you like to be notified when the current session is about to expire?"),
                message: Text("You can change this option later in Settings"),
                primaryButton:
                        .default(
                            Text("Notify"),
                            action: { viewModel.notificationManager.userWantsToBeNotifiedInPrePrompt() }
                        ),
                secondaryButton:
                        .cancel(
                            Text("Cancel"),
                            action: {
                                viewModel.notificationManager.userDoesntWantToBeNotifiedInPrePrompt()
                            }
                        )
            )
        }
        .alert(isPresented: viewModel.notificationManager.$shouldShowNotificationPleaseAllowAlert) {
            Alert(
                title: Text(
                    NSLocalizedString(
                        "Please Allow Notifications",
                        comment: "Alert title asking user to see the macOS notification"
                    )
                ),
                message: Text(
                    NSLocalizedString(
                        """
                        If you see a notification about “\(appName)” Notifications \
                        at the top-right of the screen, please click on "Options > Allow" \
                        in that notification to allow notifications from this app.
                        """,
                        comment: "Alert text asking user to see the macOS notification"
                    )
                ),
                dismissButton:
                        .default(
                            Text("OK"),
                            action: {
                                Task {
                                    if let expiresAt = viewModel.sessionExpiresAt {
                                        await viewModel.notificationManager.scheduleSessionExpiryNotifications(
                                            expiresAt: expiresAt,
                                            notificationsAt: viewModel.sessionNotificationsAt
                                        )
                                    }
                                }
                            }
                        )
            )
        }
    }

    func beginConnectionFlow() {
        Task {
            do {
                try await self.viewModel.proceedToConnect()
            } catch {
                NSLog("Error: \(error)")
            }
        }
    }
}

@MainActor
struct ServerDetailAdditionalControl: View {

    @ObservedObject private var viewModel: ServerDetailViewModel

    init(viewModel: ServerDetailViewModel) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
    }

    var body: some View {
        ZStack {
            switch viewModel.state {
                case .proceedingToConnect, .connecting, .disconnecting:
                    ProgressView()
                        .progressViewStyle(.circular)
                case .waitingForProfileSelection, .notConnected:
                    if !viewModel.availableProfiles.isEmpty {
                        Picker("Profile: ", selection: $viewModel.selectedProfileId) {
                            ForEach(viewModel.availableProfiles, id: \.0) {
                                Text($0.1.displayName?.stringForCurrentLanguage() ?? "Unknown").tag($0.0)
                            }
                        }
                        .padding(.horizontal)
                        .onChange(of: viewModel.selectedProfileId) { value in
                            if viewModel.state != .waitingForProfileSelection {
                                do {
                                    try viewModel.commitSelectedProfileId()
                                } catch {
                                    #error("TODO")
                                }
                            }
                        }
                    }
                case .connected:
                    if viewModel.isRenewButtonShown {
                        Button("Renew Session") {
                            Task {
                                do {
                                    try await viewModel.renewSession()
                                } catch {
                                    NSLog("Error: \(error)")
                                }
                            }
                        }
                    }
                default:
                    EmptyView()
            }
        }
    }
}

@MainActor
struct ConnectionInfoView : View {
    @ObservedObject private var viewModel: ServerDetailViewModel

    init(viewModel: ServerDetailViewModel) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
    }

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading) {
                Text("DURATION")
                Text(viewModel.connectionInfo?.duration ?? "")
                    .fontWeight(.light)
                    .textSelection(.enabled)
                Text("")
                    .fontWeight(.light)
                    .font(.caption)
                Text("DATA TRANSFERRED")
                Text(viewModel.connectionInfo?.dataTransferred ?? "")
                    .fontWeight(.light)
                    .textSelection(.enabled)
            }
            VStack(alignment: .leading) {
                Text("PROFILE")
                Text(viewModel.connectionInfo?.profileName?.stringForCurrentLanguage() ?? "")
                    .fontWeight(.light)
                    .textSelection(.enabled)
                Text(viewModel.connectionInfo?.vpnProtocol == nil ? "" : "(\((viewModel.connectionInfo?.vpnProtocol)!))")
                    .fontWeight(.light)
                    .font(.caption)
                    .textSelection(.enabled)
                Text("ADDRESS")
                Text(viewModel.connectionInfo?.addresses ?? "")
                    .fontWeight(.light)
                    .textSelection(.enabled)
            }
        }
    }
}
