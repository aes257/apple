//
//  ServerDetailView.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

@MainActor
struct ServerDetailView: View {
    @StateObject private var viewModel: ServerDetailViewModel

    init(server: EduVPNCommon.Server, eduVPNCommon: EduVPNCommon, tunnelManager: TunnelManager) {
        self._viewModel = StateObject(
            wrappedValue:
                ServerDetailViewModel(
                    server: server,
                    eduVPNCommon: eduVPNCommon,
                    tunnelManager: tunnelManager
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
                .frame(height: 40)
                .disabled(!viewModel.isConnectionToggleEnabled)
            Spacer()
            ServerDetailAdditionalControl(viewModel: viewModel)
                .frame(minHeight: 40)
            Spacer()
        }
        .navigationBarBackButtonHidden(!viewModel.canGoBack)
        .onAppear {
            if !viewModel.isVPNOn() {
                beginConnectionFlow()
            }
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
                case .proceedingToConnect, .turningOnVPN, .turningOffVPN:
                ProgressView()
                    .progressViewStyle(.circular)
            case .waitingForProfileSelection:
                Picker("Profile: ", selection: $viewModel.selectedProfileId) {
                    ForEach(viewModel.availableProfiles, id: \.0) {
                        Text($0.1.displayName?["en"] ?? "Unknown").tag($0.0)
                    }
                }
                .padding()
            case .vpnIsOn:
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
