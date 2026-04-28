//
//  UpdateAvailableView.swift
//  EduVPN
//

import SwiftUI

@MainActor
struct UpdateAvailableView: View {
    @ObservedObject private var updateManager: UpdateManager
    @State var isDownloaderShown = false

    init(updateManager: UpdateManager) {
        self.updateManager = updateManager
    }

    var body: some View {
        VStack (spacing: 5) {
            if let availableUpdateInfo = updateManager.availableUpdateInfo {
                HStack(alignment: .center, spacing: 10) {
                    if let changelogURLString = availableUpdateInfo.changelogURLString,
                       let attributedString = try? AttributedString(
                        markdown: "Version [\(availableUpdateInfo.appVersion)](\(changelogURLString)) is available") {
                        Text(attributedString)
                    } else {
                        Text("Version \(availableUpdateInfo.appVersion) is available")
                    }
                    Button("Update") {
                        self.isDownloaderShown = true
                    }
                }
                .controlSize(.small)
                Divider()
            } else if updateManager.isCheckingForUpdatesMessageShown {
                HStack {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .controlSize(.mini)
                    Text("Checking for updates ...")
                }
                Divider()
            } else if updateManager.isNoUpdatesMessageShown {
                Text("No updates found")
                Divider()
            }
        }
        .frame(minWidth: 30)
        .sheet(isPresented: $isDownloaderShown) {
            UpdateDownloaderView(updateManager: updateManager, dismissWith: { isDownloaderShown = false })
        }
    }
}
