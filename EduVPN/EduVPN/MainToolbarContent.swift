//
//  MainToolbarContent.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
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
                .padding(7)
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
