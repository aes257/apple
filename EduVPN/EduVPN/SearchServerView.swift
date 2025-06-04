//
//  SearchServerView.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

struct SearchServerView: View {
    enum FocusableField {
        case searchField
    }

    @State private var searchQuery = ""

    let eduVPNCommon: EduVPNCommon
    let dismissWith: () -> ()

    @FocusState private var focusableField: FocusableField?
    @State private var isEditing = false

    @State private var isAlertPresented: Bool = false
    @State private var alertError: AlertError? = nil

    init(eduVPNCommon: EduVPNCommon, dismissWith: @escaping () -> ()) {
        self.eduVPNCommon = eduVPNCommon
        self.dismissWith = dismissWith
    }

    var body: some View {
        VStack {
            TextField(text: $searchQuery, prompt: Text("Search for your institute..."), label: {})
                .padding()
                .focused($focusableField, equals: .searchField)
                .textFieldStyle(.roundedBorder)
                .overlay(alignment: .trailing) {
                    Button {
                        self.searchQuery = ""
                    } label: {
                        Image(systemName: "multiply.circle.fill")
                            .padding(.trailing, 20)
                    }
                    .buttonStyle(.borderless)
                    .opacity(self.searchQuery.isEmpty ? 0 : 1)
                }
            List {
            }
            .scrollContentBackground(.hidden)
            .background(Color.appBackgroundColor)
            .onChange(of: searchQuery) { value in
            }
        }
    }
}
