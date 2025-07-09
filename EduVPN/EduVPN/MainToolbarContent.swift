//
//  MainToolbarContent.swift
//  EduVPN
//

import SwiftUI

struct MainToolBarContent: ToolbarContent {
    let clientId: String

    @Binding var isSettingsShown: Bool
    @Binding var path: NavigationPath

    @Environment(\.openURL) private var openURL

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .principal) {
            Image(decorative: "TopBarLogo_\(clientId)")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxHeight: 24)
        }
        ToolbarItemGroup(placement: .navigation) {
            if path.count == 0 {
                Button("Add", systemImage: "plus") {
                    path.append(String("add"))
                }
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                isSettingsShown = true
            } label: {
                Image(systemName: "gearshape")
            }
            Button {
                if let urlString = ClientConfiguration.supportURLString[clientId],
                   let url = URL(string: urlString) {
                    NSLog("Opening app support URL: \(url.absoluteString)")
                    openURL(url)
                } else {
                    NSLog("App support URL not found")
                }
            } label: {
                Image(systemName: "questionmark.circle")
            }
        }

    }
}
