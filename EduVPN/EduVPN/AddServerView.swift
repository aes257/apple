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
    private let isAnyServerAdded: Bool
    let dismissWith: () -> ()

    @FocusState private var focusedField: FocusableField?

    @State private var isServerURLValid: Bool = false

    @State private var isAlertPresented: Bool = false
    @State private var alertError: AlertError? = nil

    init(eduVPNCommon: EduVPNCommon,
         isAnyServerAdded: Bool,
         dismissWith: @escaping () -> ()) {
        self.eduVPNCommon = eduVPNCommon
        self.isAnyServerAdded = isAnyServerAdded
        self.dismissWith = dismissWith
    }

    var body: some View {
        VStack {
            Image("AddServerTopImage")
            TextField("Server URL", text: $serverURL)
                .focused($focusedField, equals: .serverURLString)
                .onSubmit {
                    if isServerURLValid {
                        addServer()
                    }
                }
                .padding()
            Button("Add Server") {
                if isServerURLValid {
                    addServer()
                }
            }
            .disabled(!isServerURLValid)
        }
        .navigationBarBackButtonHidden(!isAnyServerAdded)
        .onAppear {
            focusedField = .serverURLString
        }
        .onChange(of: serverURL) { value in
            self.isServerURLValid = (serverURL.count(where: { $0 == "."}) >= 2)
        }
        .alert(isPresented: $isAlertPresented, error: alertError)
    }

    func addServer() {
        Task {
            do {
                try await eduVPNCommon.addServer(serverType: .custom, serverId: serverURL)
                dismissWith()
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
