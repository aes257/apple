//
//  SettingsView.swift
//  EduVPN
//

import SwiftUI

struct SettingsView: View {
    private let isSettingsShown: Binding<Bool>

    init(isSettingsShown: Binding<Bool>) {
        self.isSettingsShown = isSettingsShown
    }

    var body: some View {
        Text("SettingsView")
        Button("Done") {
            isSettingsShown.wrappedValue = false
        }
    }
}
