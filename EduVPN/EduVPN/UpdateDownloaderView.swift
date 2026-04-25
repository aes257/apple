//
//  UpdateDownloaderView.swift
//  EduVPN
//

import SwiftUI

struct UpdateDownloaderView: View {
    @ObservedObject private var updateManager: UpdateManager
    var dismissWith: () -> Void

    init(updateManager: UpdateManager, dismissWith: @escaping () -> Void) {
        self.updateManager = updateManager
        self.dismissWith = dismissWith
    }

    var body: some View {
        VStack(spacing: 10) {
            if let updateInfo = updateManager.availableUpdateInfo {
                Text("Updating to \(updateInfo.appVersion)")
                    .font(.headline)
                Divider()
                switch updateManager.updateState {
                case .idle:
                    EmptyView()
                case .downloading:
                    ProgressView("Downloading ...", value: updateManager.downloadProgress, total: 1.0)
                        .progressViewStyle(.linear)
                case .verifying:
                    ProgressView("Verifying ...")
                        .progressViewStyle(.linear)
                case .stoppingVPN:
                    ProgressView("Stopping VPN ...")
                        .progressViewStyle(.linear)
                case .error:
                    Text("There was an error while updating.")
                }
                Spacer(minLength: 10)
                Button((updateManager.updateState == .downloading) ? "Cancel" : "Dismiss") {
                    updateManager.cancel()
                    self.dismissWith()
                }
            }
        }
        .padding()
        .onAppear {
            Task {
                await updateManager.beginUpdate()
            }
        }
        .onChange(of: updateManager.isOpeningInstallerPackage) { isOpening in
            if isOpening {
                self.dismissWith()
            }
        }
    }
}
