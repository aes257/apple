//
//  ServerDetailView.swift
//  EduVPN
//

import SwiftUI

struct ServerDetailView: View {
    let server: AddedServersViewModel.Server
    init(server: AddedServersViewModel.Server) {
        self.server = server
    }

    var body: some View {
        Text(server.displayName)
    }
}
