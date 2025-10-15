//
//  NetworkMonitorView.swift
//  EduVPN

import SwiftUI
import Combine

struct NetworkMonitorView: View {
    @ObservedObject private var networkMonitor: NetworkMonitor

    init(networkMonitor: NetworkMonitor) {
        self.networkMonitor = networkMonitor
    }

    var body: some View {
        Text(networkMonitor.isConnectedToNetwork ? "Online" : "No network connectivity")
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .lineLimit(1)
            .opacity(networkMonitor.shouldBannerBeVisible ? 1 : 0)
            .frame(height: networkMonitor.shouldBannerBeVisible ? nil : 0)
            .background(networkMonitor.isConnectedToNetwork ? Color.green.opacity(0.5) : Color.red.opacity(0.5))
            .padding(.top, 1)
    }
}
