//
//  NotificationManager.swift
//  EduVPN

// Handles local user notifications delivered from/to the app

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
    private var shouldNotifyBeforeSessionExpiry: Bool = false

    @Published var shouldShowNotificationPrePromptAlert: Bool = false
    @Published var shouldShowNotificationsDisabledMessage: Bool = false

    override init() {
        super.init()

        NSLog("NotificationManager.init: ")
        NSLog("  hasAskedUserOnNotifyBeforeSessionExpiry = \(hasAskedUserOnNotifyBeforeSessionExpiry)")
        NSLog("  shouldNotifyBeforeSessionExpiry = \(shouldNotifyBeforeSessionExpiry)")

        Self.notificationCenter.delegate = self

        self.setNotificiationCategories()
        if hasAskedUserOnNotifyBeforeSessionExpiry && shouldNotifyBeforeSessionExpiry {
            // Make sure we have permissions to show notifications.
            // Ideally, this shouldn't trigger the OS prompt.
            Task {
                let isAuthorized = await Self.requestAuthorization()
                if !isAuthorized {
                    await MainActor.run {
                        shouldNotifyBeforeSessionExpiry = false
                    }
                }
            }
        }
    }

    @MainActor
    func attemptSchedulingSessionExpiryNotifications(expiresAt: Date, notificationsAt: [Date]) async -> Bool {
        // Called when the user connects to VPN
        NSLog("NotificationManager.attemptSchedulingSessionExpiryNotifications()")
        NSLog("  shouldNotifyBeforeSessionExpiry = \(shouldNotifyBeforeSessionExpiry)")
        NSLog("  hasAskedUserOnNotifyBeforeSessionExpiry = \(hasAskedUserOnNotifyBeforeSessionExpiry)")
        if shouldNotifyBeforeSessionExpiry {
            await scheduleSessionExpiryNotifications(expiresAt: expiresAt, notificationsAt: notificationsAt)
            return true
        } else if !hasAskedUserOnNotifyBeforeSessionExpiry {
            // We haven't shown the prompt, and user hasn't enabled
            // notifications in Preferences.
            // Ask the user with a prompt first, then if the user approves,
            // attempt to schedule notifications.
            shouldShowNotificationPrePromptAlert = true
            return false
        }
        return false
    }

    func userWantsToBeNotifiedInPrePrompt() {
        NSLog("NotificationManager.userWantsToBeNotifiedInPrePrompt()")
        shouldNotifyBeforeSessionExpiry = true
        hasAskedUserOnNotifyBeforeSessionExpiry = true
    }

    func userDoesntWantToBeNotifiedInPrePrompt() {
        NSLog("NotificationManager.userDoesntWantToBeNotifiedInPrePrompt()")
        shouldNotifyBeforeSessionExpiry = false
        hasAskedUserOnNotifyBeforeSessionExpiry = true
    }

    func scheduleSessionExpiryNotifications(expiresAt: Date, notificationsAt: [Date]) async {
        NSLog("NotificationManager.scheduleSessionExpiryNotifications()")
        let isAuthorized = await Self.requestAuthorization()
        if isAuthorized {
            await Self.scheduleSessionExpiryNotifications(
                expiresAt: expiresAt, notificationsAt: notificationsAt)
        } else {
            shouldNotifyBeforeSessionExpiry = false
        }
    }

    func descheduleSessionExpiryNotifications() {
        Self.notificationCenter.removeAllPendingNotificationRequests()
        NSLog("Certificate expiry notifications descheduled")
    }

    func enableSessionExpiryNotifications() async -> Bool {
        let isAuthorized = await Self.requestAuthorization()
        await MainActor.run {
            if isAuthorized {
                shouldShowNotificationsDisabledMessage = false
            } else {
                shouldNotifyBeforeSessionExpiry = false
                shouldShowNotificationsDisabledMessage = true
            }
        }
        return isAuthorized
    }

    func disableSessionExpiryNotifications() {
        shouldNotifyBeforeSessionExpiry = false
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

    private static func requestAuthorization() async -> Bool {
        NSLog("NotificationManager.requestAuthorization()")
        var granted = false
        do {
            granted = try await notificationCenter.requestAuthorization(options: authorizationOptions)
            if granted {
                NSLog("Notifications authorized")
            } else {
                NSLog("Notifications not authorized")
            }
        } catch {
            NSLog("Error when requesting authorization for notifications: \(error)")
        }
        return granted
    }

    private static func scheduleSessionExpiryNotifications(expiresAt expiryDate: Date, notificationsAt: [Date]) async {
        for (index, notificationAt) in notificationsAt.enumerated() {
            if notificationAt < expiryDate {
                await self.addSessionAboutToExpireNotificationRequest(
                    index: index,
                    expiryDate: expiryDate,
                    timeIntervalToNotification: notificationAt.timeIntervalSinceNow)
            } else {
                await self.addSessionHasExpiredNotificationRequest(
                    index: index,
                    expiryDate: expiryDate,
                    timeIntervalToNotification: notificationAt.timeIntervalSinceNow)
            }
        }
    }

    private static func addSessionAboutToExpireNotificationRequest(
        index: Int, expiryDate: Date, timeIntervalToNotification: TimeInterval) async {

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
            NSLog("Scheduled 'Session about to expire' notification to fire in \(timeIntervalToNotification) seconds")
        } catch {
            NSLog("Error scheduling 'Session about to expire' notification: \(error.localizedDescription)")
        }
    }

    private static func addSessionHasExpiredNotificationRequest(
        index: Int, expiryDate: Date, timeIntervalToNotification: TimeInterval) async {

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
            NSLog("Scheduled 'Session has expired' notification to fire in \(timeIntervalToNotification) seconds")
        } catch {
            NSLog("Error scheduling 'Session has expired' notification: \(error.localizedDescription)")
        }
    }
}

extension NotificationManager {
    func isSessionExpiryNotificationsEnabled() -> Bool {
        return shouldNotifyBeforeSessionExpiry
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
                NSLog("Calling notificationManagerDidReceiveRenewSessionRequest on delegate")
                self.delegate?.notificationManagerDidReceiveRenewSessionRequest(self)
            }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        NSLog("Received notification while app is in foreground")
        if notification.request.identifier.starts(with: Self.sessionAboutToExpireNotificationId) {
            completionHandler([.list, .banner])
        } else {
            completionHandler([])
        }
    }
}
