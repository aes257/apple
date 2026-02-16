//
//  NotificationManager.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

// Handles local user notifications delivered from/to the app

import Combine
import Foundation
import UserNotifications
import SwiftUI

import os.log
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

protocol NotificationManagerDelegate: AnyObject {
    func notificationManagerDidReceiveRenewSessionRequest(_ notificationManager: NotificationManager)
}

class NotificationManager: NSObject, ObservableObject {
    enum NotificationCategory: String {
        case certificateExpiry
    }

    enum SessionExpiryNotificationAction: String {
        case renewSession
    }

    weak var delegate: NotificationManagerDelegate?

    private static var notificationCenter: UNUserNotificationCenter {
        UNUserNotificationCenter.current()
    }

    private static let sessionAboutToExpireNotificationId = "SessionAboutToExpireNotification"
    private static let sessionHasExpiredNotificationId = "SessionHasExpiredNotification"

    private static let authorizationOptions: UNAuthorizationOptions = [.alert, .sound]

    #if os(macOS)
    private var pleaseAllowNotificationsAlert: NSAlert?
    #endif

    @AppStorage(UserDefaultsKeys.hasAskedUserOnNotifyBeforeSessionExpiryKey.rawValue)
    private var hasAskedUserOnNotifyBeforeSessionExpiry: Bool = false

    @AppStorage(UserDefaultsKeys.shouldNotifyBeforeSessionExpiryKey.rawValue)
    private var shouldNotifySavedValue: Bool = false

    @Published var shouldNotifyToggleValue: Bool = false
    @Published var shouldShowNotificationPrePromptAlert: Bool = false
    @Published var shouldShowNotificationsDisabledMessage: Bool = false
    @Published var isOSPromptingToEnableNotifications: Bool = false
    @Published var isAuthorizedForNotifications: Bool = false
    @Published var isShouldNotifyToggleEnabled: Bool = true

    private let logger: Logger

    private var isAuthorizationForNotificationInProgress: Bool = false

    private var shouldNotifyToggleValueObserver: AnyCancellable?

    init(logger: Logger) {
        self.logger = logger
        super.init()

        logger.log("NotificationManager.init: ")
        logger.log("  shouldNotifySavedValue = \(shouldNotifySavedValue)")
        logger.log("  hasAskedUserOnNotifyBeforeSessionExpiry = \(hasAskedUserOnNotifyBeforeSessionExpiry)")

        Self.notificationCenter.delegate = self

        shouldNotifyToggleValue = shouldNotifySavedValue

        self.setNotificiationCategories()
        if hasAskedUserOnNotifyBeforeSessionExpiry && shouldNotifySavedValue {
            // Make sure we have permissions to show notifications.
            // Ideally, this shouldn't trigger the OS prompt.
            if !self.isAuthorizationForNotificationInProgress {
                Task {
                    let isAuthorized = await self.requestAuthorization()
                    if !isAuthorized {
                        await MainActor.run {
                            shouldNotifyToggleValue = false
                        }
                    }
                }
            }
        }

        self.shouldNotifyToggleValueObserver = $shouldNotifyToggleValue.sink { newValue in
            if newValue == self.shouldNotifySavedValue {
                return
            }
            NSLog("Saving shouldNotifyToggleValue '\(newValue)' to UserDefaults")
            Task {
                if newValue {
                    if !self.isAuthorizationForNotificationInProgress {
                        let isAuthorized = await self.requestAuthorization()
                        if !isAuthorized {
                            await MainActor.run {
                                self.shouldNotifyToggleValue = false
                            }
                        }
                    }
                }

                if self.isShouldNotifyToggleEnabled {
                    await MainActor.run {
                        self.isShouldNotifyToggleEnabled = false
                    }
                }
                Task {
                    try await Task.sleep(for: .seconds(2.1))
                    await MainActor.run {
                        self.isShouldNotifyToggleEnabled = true
                    }
                }

                await MainActor.run {
                    self.shouldNotifySavedValue = newValue
                }

            }
        }
    }

    @MainActor
    func attemptSchedulingSessionExpiryNotifications(expiresAt: Date, notificationsAt: [Date], serverUniqueId: String, serverDisplayName: String) async -> Bool {
        // Called when the user connects to VPN
        logger.log("NotificationManager.attemptSchedulingSessionExpiryNotifications()")
        logger.log("  shouldNotifySavedValue = \(shouldNotifySavedValue)")
        logger.log("  shouldNotifyToggleValue = \(shouldNotifyToggleValue)")
        logger.log("  hasAskedUserOnNotifyBeforeSessionExpiry = \(hasAskedUserOnNotifyBeforeSessionExpiry)")
        if shouldNotifyToggleValue {
            return await scheduleSessionExpiryNotifications(
                expiresAt: expiresAt,
                notificationsAt: notificationsAt,
                serverUniqueId: serverUniqueId,
                serverDisplayName: serverDisplayName
            )
        } else if !hasAskedUserOnNotifyBeforeSessionExpiry {
            // We haven't shown the prompt, and user hasn't enabled
            // notifications in Preferences.
            // Ask the user with a prompt first, then if the user approves,
            // attempt to schedule notifications.
            logger.log("  Showing notifications pre-prompt")
            shouldShowNotificationPrePromptAlert = true
            return false
        }
        logger.log("  Not scheduling notifications")
        return false
    }

    func userWantsToBeNotifiedInPrePrompt() {
        logger.log("NotificationManager.userWantsToBeNotifiedInPrePrompt()")
        shouldNotifyToggleValue = true
        hasAskedUserOnNotifyBeforeSessionExpiry = true
    }

    func userDoesntWantToBeNotifiedInPrePrompt() {
        logger.log("NotificationManager.userDoesntWantToBeNotifiedInPrePrompt()")
        shouldNotifyToggleValue = false
        hasAskedUserOnNotifyBeforeSessionExpiry = true
    }

    func scheduleSessionExpiryNotifications(expiresAt: Date, notificationsAt: [Date], serverUniqueId: String, serverDisplayName: String) async -> Bool {
        logger.log("NotificationManager.scheduleSessionExpiryNotifications()")
        if self.isAuthorizationForNotificationInProgress {
            logger.log("  Authorization in progress. Not scheduling notifications.")
            return false
        }
        let isAuthorized = await self.requestAuthorization()
        logger.log("NotificationManager.scheduleSessionExpiryNotifications(): isAuthorized = \(isAuthorized)")
        if isAuthorized {
            await Self.scheduleSessionExpiryNotifications(
                expiresAt: expiresAt, notificationsAt: notificationsAt,
                serverUniqueId: serverUniqueId, serverDisplayName: serverDisplayName,
                logger: logger)
            return true
        } else {
            await MainActor.run {
                shouldNotifyToggleValue = false
            }
        }
        return false
    }

    func descheduleSessionExpiryNotifications() {
        logger.log("NotificationManager.descheduleSessionExpiryNotifications()")
        Self.notificationCenter.removeAllPendingNotificationRequests()
    }

    func removeAllDisplayedNotifications() {
        logger.log("NotificationManager.removeAllDisplayedNotifications()")
        Self.notificationCenter.removeAllDeliveredNotifications()
    }

    private func setNotificiationCategories() {
        let authorizeAction = UNNotificationAction(
            identifier: SessionExpiryNotificationAction.renewSession.rawValue,
            title: NSString.localizedUserNotificationString(forKey: "Renew Session", arguments: nil),
            options: [.authenticationRequired, .foreground])
        let notificationActions = [authorizeAction]
        let certificateExpiryCategory = UNNotificationCategory(
            identifier: NotificationCategory.certificateExpiry.rawValue,
            actions: notificationActions,
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: "",
            options: [])
        Self.notificationCenter.setNotificationCategories([certificateExpiryCategory])
    }

    private func requestAuthorization() async -> Bool {
        logger.log("NotificationManager.requestAuthorization()")

        assert(self.isAuthorizationForNotificationInProgress == false)
        self.isAuthorizationForNotificationInProgress = true
        defer { self.isAuthorizationForNotificationInProgress = false }

        do {
            let timeoutTask = Task {
                try await Task.sleep(for: .seconds(2))
                await MainActor.run {
                    self.isOSPromptingToEnableNotifications = true
                }
            }
            let isAuthorized = try await Self.notificationCenter.requestAuthorization(options: Self.authorizationOptions)
            await MainActor.run {
                self.isOSPromptingToEnableNotifications = false
                if self.isAuthorizedForNotifications != isAuthorized {
                    self.isAuthorizedForNotifications = isAuthorized
                }
                if self.shouldShowNotificationsDisabledMessage != !isAuthorized {
                    self.shouldShowNotificationsDisabledMessage = !isAuthorized
                }
            }
            timeoutTask.cancel()
            if isAuthorized {
                logger.log("Notifications authorized")
            } else {
                logger.log("Notifications not authorized")
            }
            return isAuthorized
        } catch {
            logger.log("Error when requesting authorization for notifications: \(error)")
            return false
        }
    }

    private static func scheduleSessionExpiryNotifications(expiresAt expiryDate: Date, notificationsAt: [Date], serverUniqueId: String, serverDisplayName: String, logger: Logger) async {
        logger.log("Scheduling \(notificationsAt.count) notifications")
        for (index, notificationAt) in notificationsAt.enumerated() {
            if notificationAt < expiryDate {
                await self.addSessionAboutToExpireNotificationRequest(
                    index: index,
                    expiryDate: expiryDate,
                    timeIntervalToNotification: notificationAt.timeIntervalSinceNow,
                    serverUniqueId: serverUniqueId,
                    serverDisplayName: serverDisplayName,
                    logger: logger
                )
            } else {
                await self.addSessionHasExpiredNotificationRequest(
                    index: index,
                    expiryDate: expiryDate,
                    timeIntervalToNotification: notificationAt.timeIntervalSinceNow,
                    serverUniqueId: serverUniqueId,
                    serverDisplayName: serverDisplayName,
                    logger: logger)
            }
        }
    }

    // We're not using localizedUserNotificationString to set UNMutableNotificationContent.title and
    // UNMutableNotificationContent.body because:
    //   - we need the server name and timestamp to be as per the current locale and
    //     consistent with language of the body string
    //   - when arguments: is not nil, the notifications don't seem to fire.
    //     See: https://openradar.appspot.com/43007245

    private static func addSessionAboutToExpireNotificationRequest(
        index: Int, expiryDate: Date, timeIntervalToNotification: TimeInterval, serverUniqueId: String, serverDisplayName: String, logger: Logger) async {

        guard timeIntervalToNotification > 0 else { return }

        let content = UNMutableNotificationContent()

        let timeLeftFormatter = DateComponentsFormatter()
        timeLeftFormatter.allowedUnits = [.hour, .minute, .second]
        timeLeftFormatter.unitsStyle = .abbreviated

        if let timeLeftString = timeLeftFormatter.string(from: expiryDate.timeIntervalSinceNow - timeIntervalToNotification + 1) {
            content.title = String(
                format: NSLocalizedString(
                    "Your VPN session is expiring in %@",
                    comment: "macOS user notification title"),
                timeLeftString)
        } else {
            content.title = NSLocalizedString(
                "Your VPN session is expiring",
                comment: "macOS user notification title")
        }

        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        content.body = String(
            format: NSLocalizedString(
                "The VPN connection to %@ will expire at %@",
                comment: "macOS user notification detail"),
            serverDisplayName,
            formatter.string(from: expiryDate))

        content.sound = UNNotificationSound.default

        content.categoryIdentifier = NotificationCategory.certificateExpiry.rawValue
        content.threadIdentifier = "\(serverUniqueId)-\(expiryDate.timeIntervalSince1970)"

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: timeIntervalToNotification, repeats: false)
        let request = UNNotificationRequest(identifier: "\(sessionAboutToExpireNotificationId)-\(index)", content: content, trigger: trigger)

        do {
            try await notificationCenter.add(request)
        } catch {
            logger.log("Error scheduling 'Session about to expire' notification: \(error.localizedDescription)")
        }
    }

    private static func addSessionHasExpiredNotificationRequest(
        index: Int, expiryDate: Date, timeIntervalToNotification: TimeInterval, serverUniqueId: String, serverDisplayName: String, logger: Logger) async {

        guard timeIntervalToNotification > 0 else { return }

        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString(
            "Your VPN session has expired",
            comment: "macOS user notification title")

        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        content.body = String(
            format: NSLocalizedString(
                "The VPN connection to %@ expired at %@",
                comment: "macOS user notification detail"),
            serverDisplayName,
            formatter.string(from: expiryDate))

        content.sound = UNNotificationSound.default

        content.categoryIdentifier = NotificationCategory.certificateExpiry.rawValue
        content.threadIdentifier = "\(serverUniqueId)-\(expiryDate.timeIntervalSince1970)"

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: timeIntervalToNotification, repeats: false)
        let request = UNNotificationRequest(identifier: "\(sessionHasExpiredNotificationId)-\(index)", content: content, trigger: trigger)

        do {
            try await notificationCenter.add(request)
        } catch {
            logger.log("Error scheduling 'Session has expired' notification: \(error.localizedDescription)")
        }
    }
}

extension NotificationManager {
    func isSessionExpiryNotificationsEnabled() -> Bool {
        return shouldNotifySavedValue
    }

    func isSessionAboutToExpireNotificationPending() async -> Bool {
        let pendingRequests = await Self.notificationCenter.pendingNotificationRequests()
        let isPending = pendingRequests.contains(where: { $0.identifier == Self.sessionAboutToExpireNotificationId })
        return isPending
    }
}

extension NotificationManager: UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let actionId = response.actionIdentifier
        let categoryId = response.notification.request.content.categoryIdentifier
        if categoryId == NotificationCategory.certificateExpiry.rawValue {
            // User clicked on 'Renew Session' in the notification
            if actionId == SessionExpiryNotificationAction.renewSession.rawValue ||
                // User clicked on the notification itself
                actionId == UNNotificationDefaultActionIdentifier {
                logger.log("Calling notificationManagerDidReceiveRenewSessionRequest on delegate")
                self.delegate?.notificationManagerDidReceiveRenewSessionRequest(self)
            }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        logger.log("Received notification while app is in foreground")
        if notification.request.identifier.starts(with: Self.sessionAboutToExpireNotificationId) {
            completionHandler([.list, .banner])
        } else {
            completionHandler([])
        }
    }
}
