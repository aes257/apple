//
//  AddServerView.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

struct AddServerView: View {
    enum FocusableField {
        case serverURLString
    }

    @State private var serverURL = ""

    let eduVPNCommon: EduVPNCommon
    let dismissWith: () -> ()

    @FocusState private var focusableField: FocusableField?

    @State private var isAlertPresented: Bool = false
    @State private var alertError: AlertError? = nil

    init(eduVPNCommon: EduVPNCommon, dismissWith: @escaping () -> ()) {
        self.eduVPNCommon = eduVPNCommon
        self.dismissWith = dismissWith
    }

    var body: some View {
        VStack {
            Image("AddServerTopImage")
            TextField("Server URL", text: $serverURL)
                .focused($focusableField, equals: .serverURLString)
                .onSubmit {
                    addServer()
                }
                .padding()
            Button("Add Server") {
                addServer()
            }
        }
        .onAppear {
            focusableField = .serverURLString
        }
        .alert(isPresented: $isAlertPresented, error: alertError)
    }

    func addServer() {
        Task {
            do {
                if let url = URL(string: serverURL) {
                    try await eduVPNCommon.addServer(serverType: .custom, url: url)
                    dismissWith()
                } else {
                    NSLog("Error: Not a valid url: \(serverURL)")
                    alertError = .appError("Not a valid URL: \(serverURL)")
                    isAlertPresented = true
                }
            } catch {
                if let error = error as? EduVPNCommonError {
                    NSLog("Error: EduVPNCommonError: \(error.localizedDescription)")
                    alertError = .eduVPNCommonError(error)
                    isAlertPresented = true
                } else {
                    NSLog("Error: Unexpected error: \(error)")
                }
            }
        }
    }
}
