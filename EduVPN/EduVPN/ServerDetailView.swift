//
//  ServerDetailView.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

@MainActor
struct ServerDetailView: View {
    @ObservedObject private var viewModel: ServerDetailViewModel

    init(viewModel: ServerDetailViewModel) {
        self.viewModel = viewModel
    }

    var body: some View {
        VStack {
            Spacer()
                .frame(height: 20)
            Text(viewModel.server.displayName)
                .font(.headline)
                .fontWeight(.bold)
            Text(viewModel.server.supportContacts)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(viewModel.status.description)
                .font(.headline)
                .fontWeight(.light)
            Toggle("", isOn: $viewModel.isConnectionToggleOn)
                .toggleStyle(SwitchToggleStyle(tint: .green))
                .frame(height: 60)
            Spacer()
            ZStack {
                switch viewModel.status {
                case .startedConnectionFlow, .configuring, .connecting:
                    ProgressView()
                        .progressViewStyle(.circular)
                case .waitingForProfileSelection(let profiles):
                    Picker("Profile: ", selection: $viewModel.selectedProfileId) {
                        ForEach(profiles, id: \.0) {
                            Text($0.1.displayName?["en"] ?? "Unknown").tag($0.0)
                        }
                    }
                    .padding()
                default:
                    EmptyView()
                }
            }
            .frame(minHeight: 40)
            Spacer()
        }
    }
}
