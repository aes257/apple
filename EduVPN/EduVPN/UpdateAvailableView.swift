//
//  UpdateAvailableView.swift
//  EduVPN
//

import SwiftUI

@MainActor
struct UpdateAvailableView: View {
    @ObservedObject private var updateManager: UpdateManager
    @State var isDownloaderShown = false
    @Environment(\.openURL) private var openURL

    init(updateManager: UpdateManager) {
        self.updateManager = updateManager
    }

    var body: some View {
        VStack (spacing: 5) {
            if let availableUpdateInfo = updateManager.availableUpdateInfo {
                if updateManager.isCheckingForUpdatesAllowed && updateManager.shouldAutomaticallyCheckForUpdates {
                    #if os(iOS)
                    Divider()
                    #endif
                    HStack(alignment: .center, spacing: 10) {
                        if let changelogURLString = availableUpdateInfo.changelogURLString,
                           let attributedString = try? AttributedString(
                            markdown: "Version [\(availableUpdateInfo.appVersion)](\(changelogURLString)) is available") {
                            Text(attributedString)
                        } else {
                            Text("Version \(availableUpdateInfo.appVersion) is available")
                        }
                        Button("Update") {
                            #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
                            self.isDownloaderShown = true
                            #else
                            if let installURL = URL(string: availableUpdateInfo.installURLString) {
                                openURL(installURL)
                            }
                            #endif
                        }
                    }
                    .controlSize(.small)
                    Divider()
                }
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
        #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
        .sheet(isPresented: $isDownloaderShown) {
            UpdateDownloaderView(updateManager: updateManager, dismissWith: { isDownloaderShown = false })
        }
        #endif
    }
}
