//
//  AddServerView.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

struct AddServerView: View {
    @State private var serverURL = ""

    let eduVPNCommon: EduVPNCommon
    let dismissWith: () -> ()

    init(eduVPNCommon: EduVPNCommon, dismissWith: @escaping () -> ()) {
        self.eduVPNCommon = eduVPNCommon
        self.dismissWith = dismissWith
    }

    var body: some View {
        VStack {
            Image("AddServerTopImage")
            TextField("Server URL", text: $serverURL)
                .onSubmit {
                    addServer()
                }
                .padding()
            Button("Add Server") {
                addServer()
            }
        }
    }

    func addServer() {
        Task {
            do {
                if let url = URL(string: serverURL) {
                    try await eduVPNCommon.addServer(serverType: .custom, url: url)
                    dismissWith()
                } else {
                    NSLog("Not a valid URL: \(serverURL)")
                }
            } catch {
                NSLog("add server failed: \(error)")
            }
        }
    }
}
