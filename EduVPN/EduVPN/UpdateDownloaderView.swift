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
                if updateManager.updateState == .error {
                    Text("There was an error while updating.")
                } else {
                    ProgressView(updateManager.updateState.description, value: updateManager.progressPercentage, total: 100)
                        .progressViewStyle(.linear)
                        .padding()
                }
                Spacer(minLength: 10)
                Button((updateManager.updateState == .downloading || updateManager.updateState == .verifying) ? "Cancel" : "Close") {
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
