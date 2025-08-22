//
//  NotificationManager.swift
//  EduVPN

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

    private let logger: Logger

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
            Task {
                let isAuthorized = await Self.requestAuthorization(logger: logger)
                if !isAuthorized {
                    await MainActor.run {
                        shouldNotifyToggleValue = false
                    }
                }
            }
        }

        self.shouldNotifyToggleValueObserver = $shouldNotifyToggleValue.sink { newValue in
            NSLog("Saving shouldNotifyToggleValue '\(newValue)' to UserDefaults")
            self.shouldNotifySavedValue = newValue
            if newValue {
                Task {
                    _ = await self.enableSessionExpiryNotifications()
                }
            }
        }
    }

    @MainActor
    func attemptSchedulingSessionExpiryNotifications(expiresAt: Date, notificationsAt: [Date]) async -> Bool {
        // Called when the user connects to VPN
        logger.log("NotificationManager.attemptSchedulingSessionExpiryNotifications()")
        logger.log("  shouldNotifySavedValue = \(shouldNotifySavedValue)")
        logger.log("  shouldNotifyToggleValue = \(shouldNotifyToggleValue)")
        logger.log("  hasAskedUserOnNotifyBeforeSessionExpiry = \(hasAskedUserOnNotifyBeforeSessionExpiry)")
        if shouldNotifyToggleValue {
            await scheduleSessionExpiryNotifications(expiresAt: expiresAt, notificationsAt: notificationsAt)
            return true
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

    func scheduleSessionExpiryNotifications(expiresAt: Date, notificationsAt: [Date]) async {
        logger.log("NotificationManager.scheduleSessionExpiryNotifications()")
        let isAuthorized = await Self.requestAuthorization(logger: logger)
        if isAuthorized {
            await Self.scheduleSessionExpiryNotifications(
                expiresAt: expiresAt, notificationsAt: notificationsAt, logger: logger)
        } else {
            shouldNotifyToggleValue = false
        }
    }

    func descheduleSessionExpiryNotifications() {
        Self.notificationCenter.removeAllPendingNotificationRequests()
        logger.log("Certificate expiry notifications descheduled")
    }

    func enableSessionExpiryNotifications() async -> Bool {
        let isAuthorized = await Self.requestAuthorization(logger: logger)
        await MainActor.run {
            if isAuthorized {
                shouldShowNotificationsDisabledMessage = false
            } else {
                shouldNotifyToggleValue = false
                shouldShowNotificationsDisabledMessage = true
            }
        }
        return isAuthorized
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

    private static func requestAuthorization(logger: Logger) async -> Bool {
        logger.log("NotificationManager.requestAuthorization()")
        var granted = false
        do {
            granted = try await notificationCenter.requestAuthorization(options: authorizationOptions)
            if granted {
                logger.log("Notifications authorized")
            } else {
                logger.log("Notifications not authorized")
            }
        } catch {
            logger.log("Error when requesting authorization for notifications: \(error)")
        }
        return granted
    }

    private static func scheduleSessionExpiryNotifications(expiresAt expiryDate: Date, notificationsAt: [Date], logger: Logger) async {
        for (index, notificationAt) in notificationsAt.enumerated() {
            if notificationAt < expiryDate {
                await self.addSessionAboutToExpireNotificationRequest(
                    index: index,
                    expiryDate: expiryDate,
                    timeIntervalToNotification: notificationAt.timeIntervalSinceNow,
                    logger: logger
                )
            } else {
                await self.addSessionHasExpiredNotificationRequest(
                    index: index,
                    expiryDate: expiryDate,
                    timeIntervalToNotification: notificationAt.timeIntervalSinceNow, logger: logger)
            }
        }
    }

    private static func addSessionAboutToExpireNotificationRequest(
        index: Int, expiryDate: Date, timeIntervalToNotification: TimeInterval, logger: Logger) async {

        guard timeIntervalToNotification > 0 else { return }

        let content = UNMutableNotificationContent()
        content.title = NSString.localizedUserNotificationString(
            forKey: "Your VPN session is expiring",
            arguments: nil)

        // We're not using localizedUserNotificationString below becuse:
        //   - we need the timestamp to be as per the current locale and
        //     consistent with language of the body string
        //   - when arguments: is not nil, the notifications don't seem to fire.
        //     See: https://openradar.appspot.com/43007245
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        content.body = String(
            format: NSLocalizedString(
                "Session expires at %@",
                comment: "macOS user notification detail"),
            formatter.string(from: expiryDate))

        content.sound = UNNotificationSound.default

        content.categoryIdentifier = NotificationCategory.certificateExpiry.rawValue

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: timeIntervalToNotification, repeats: false)
        let request = UNNotificationRequest(identifier: "\(sessionAboutToExpireNotificationId)-\(index)", content: content, trigger: trigger)

        do {
            try await notificationCenter.add(request)
        } catch {
            logger.log("Error scheduling 'Session about to expire' notification: \(error.localizedDescription)")
        }
    }

    private static func addSessionHasExpiredNotificationRequest(
        index: Int, expiryDate: Date, timeIntervalToNotification: TimeInterval, logger: Logger) async {

        guard timeIntervalToNotification > 0 else { return }

        let content = UNMutableNotificationContent()
        content.title = NSString.localizedUserNotificationString(
            forKey: "Your VPN session has expired",
            arguments: nil)

        // We're not using localizedUserNotificationString below becuse:
        //   - we need the timestamp to be as per the current locale and
        //     consistent with language of the body string
        //   - when arguments: is not nil, the notifications don't seem to fire.
        //     See: https://openradar.appspot.com/43007245
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        content.body = String(
            format: NSLocalizedString(
                "Session expired at %@",
                comment: "macOS user notification detail"),
            formatter.string(from: expiryDate))

        content.sound = UNNotificationSound.default

        content.categoryIdentifier = NotificationCategory.certificateExpiry.rawValue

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
