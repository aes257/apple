//
//  UpdateAvailableView.swift
//  EduVPN
//

import SwiftUI

@MainActor
struct UpdateAvailableView: View {
    @ObservedObject private var updateManager: UpdateManager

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
                        NSLog("Update clicked")
                    }
                }
                .controlSize(.small)
                Divider()
            }
        }
        .frame(minWidth: 30)
    }
}
