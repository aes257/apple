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
    func notificationManagerSuppressedSessionAboutToExpireNotification(_ notificationManager: NotificationManager)
    func notificationManagerDidReceiveRenewSessionRequest(_ notificationManager: NotificationManager)
}

// swiftlint:disable:next type_body_length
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

    @AppStorage(UserDefaultsKeys.hasAskedUserOnNotifyBeforeSessionExpiryKey)
    private var hasAskedUserOnNotifyBeforeSessionExpiry: Bool = false
    
    @AppStorage(UserDefaultsKeys.shouldNotifyBeforeSessionExpiryKey)
    private var shouldNotifyBeforeSessionExpiry: Bool = false

    @Binding var shouldShowNotificationPrePromptAlert: Bool
    @Binding var shouldShowNotificationsDisabledAlert: Bool

    var notificationsDisabledAlert: Alert = {
        let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "App"
        return Alert(
            title: Text(
                String(
                    format: NSLocalizedString(
                        "Notifications are disabled for %@",
                        comment: "alert title"),
                    appName)
            ),
            message: Text(
                String(
                    format: NSLocalizedString(
                        "Please enable notifications for ‘%@’ in System Preferences > Notifications > %@",
                        comment: "alert detail"),
                    appName, appName)
            ),
            dismissButton: .default(Text("OK"))
        )
    }()

    override init() {
        self._shouldShowNotificationPrePromptAlert = .constant(false)
        self._shouldShowNotificationsDisabledAlert = .constant(false)

        super.init()

        Self.notificationCenter.delegate = self

        self.setNotificiationCategories()
        if hasAskedUserOnNotifyBeforeSessionExpiry && shouldNotifyBeforeSessionExpiry {
            // Make sure we have permissions to show notifications.
            // Ideally, this shouldn't trigger the OS prompt.
            Task {
                let isAuthorized = await Self.requestAuthorization()
                if !isAuthorized {
                    shouldNotifyBeforeSessionExpiry = false
                }
            }
        }
    }

    /*
    func attemptSchedulingSessionExpiryNotifications(expiryDate: Date, authenticationDate: Date?) async -> Bool {
        // Called when the user connects to VPN
        if !hasAskedUserOnNotifyBeforeSessionExpiry && !shouldNotifyBeforeSessionExpiry {
            // We haven't shown the prompt, and user hasn't enabled
            // notifications in Preferences.
            // Ask the user with a prompt first, then if the user approves,
            // attempt to schedule notifications.
            return Self.showPrePrompt(from: viewController)
                .then { isUserWantsToBeNotified in
                    UserDefaults.standard.hasAskedUserOnNotifyBeforeSessionExpiry = true
                    if isUserWantsToBeNotified {
                        #if os(macOS)
                        self.showPleaseAllowNotificationsAlert(from: viewController)
                        #endif
                        return self.scheduleSessionExpiryNotifications(
                            expiryDate: expiryDate, authenticationDate: authenticationDate,
                            connectionAttemptId: connectionAttemptId)
                            .map { [weak self] isAuthorized in
                                #if os(macOS)
                                self?.hidePleaseAllowNotificationsAlert()
                                #endif
                                UserDefaults.standard.shouldNotifyBeforeSessionExpiry = isAuthorized
                                if !isAuthorized {
                                    Self.showNotificationsDisabledAlert(from: viewController)
                                }
                                return isAuthorized
                            }
                    } else {
                        return Guarantee<Bool>.value(false)
                    }
                }
        } else if userDefaults.shouldNotifyBeforeSessionExpiry {
            // User has chosen to be notified.
            // Attempt to schedule notification.
            return scheduleSessionExpiryNotifications(
                expiryDate: expiryDate, authenticationDate: authenticationDate,
                connectionAttemptId: connectionAttemptId)
        } else {
            // User has chosen to be not notified.
            // Do nothing.
            return Guarantee<Bool>.value(false)
        }
    }

    func scheduleSessionExpiryNotifications(
        expiryDate: Date, authenticationDate: Date?, connectionAttemptId: UUID) -> Guarantee<Bool> {
        return Self.requestAuthorization()
            .then { isAuthorized in
                if isAuthorized {
                    return Self.scheduleSessionExpiryNotifications(
                        expiryDate: expiryDate, authenticationDate: authenticationDate,
                        connectionAttemptId: connectionAttemptId)
                } else {
                    UserDefaults.standard.shouldNotifyBeforeSessionExpiry = false
                    return Guarantee<Bool>.value(false)
                }
            }
    }
     */

    func descheduleSessionExpiryNotifications() {
        Self.notificationCenter.removeAllPendingNotificationRequests()
        NSLog("Certificate expiry notifications descheduled")
    }

    func enableSessionExpiryNotifications() async -> Bool {
        let isAuthorized = await Self.requestAuthorization()
        if isAuthorized {
            shouldNotifyBeforeSessionExpiry = true
        } else {
            shouldNotifyBeforeSessionExpiry = false
            shouldShowNotificationsDisabledAlert = true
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
        NSLog("Requesting authorization for notifications")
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

    /*
    private static func scheduleSessionExpiryNotifications(
        expiryDate: Date, authenticationDate: Date?) async -> Bool {

        os_log("Certificate expires at %{public}@", log: .default, type: .debug, expiryDate as NSDate)

        let minutesToExpiry = Calendar.current.dateComponents([.minute], from: Date(), to: expiryDate).minute ?? 0
        let secondsToExpiry = Calendar.current.dateComponents([.second], from: Date(), to: expiryDate).second ?? 0

        let minutesTillAboutToExpireNotification: Int = {
            // normalNotificationTime is 1 hour before expiry
            let normalNotificationTime = minutesToExpiry - 60
            guard let authenticationDate = authenticationDate,
                  let minutesFromAuthTime = Calendar.current.dateComponents([.minute], from: authenticationDate, to: Date()).minute else {
                      return normalNotificationTime
                  }
            os_log("Last authenticated %{public}d minutes back", log: .default, type: .debug, minutesFromAuthTime)
            // 1 hour before expiry, but should be at least 32 mins since auth time
            let afterBrowserSessionExpires = 30 /* browser session time */ - 2 /* buffer */ - minutesFromAuthTime
            return max(normalNotificationTime, afterBrowserSessionExpires)
        }()

        let secondsTillAboutToExpireNotification: Int = {
            if minutesTillAboutToExpireNotification >= minutesToExpiry {
                let halfTime = (secondsToExpiry / 2) + 1
                os_log("Scheduling 'Session about to expire' notification to fire in %{public}d seconds even though browser auth might not have expired by then because we assume this is a test server.", log: .default, type: .debug, halfTime)
                return halfTime
            } else if minutesTillAboutToExpireNotification < 0 {
                os_log("Scheduling 'Session about to expire' notification to fire 5 seconds from now")
                return 5 // 5 seconds from now
            } else {
                return minutesTillAboutToExpireNotification * 60
            }
        }()

        let secondsTillHasExpiredNotification = max(secondsToExpiry, 0) + 2

        precondition(secondsTillAboutToExpireNotification > 0)
        precondition(secondsTillHasExpiredNotification > 0)

        if secondsTillHasExpiredNotification - secondsTillAboutToExpireNotification > 6 {
            // Schedule both about-to-expire and has-expired notifications
            return firstly {
                self.addSessionAboutToExpireNotificationRequest(
                    expiryDate: expiryDate,
                    secondsToNotification: secondsTillAboutToExpireNotification)
            }.then { isAddedAboutToExpireNotification in
                return self.addSessionHasExpiredNotificationRequest(
                    expiryDate: expiryDate,
                    secondsToNotification: secondsTillHasExpiredNotification)
                    .map { isAddedHasExpiredNotification in
                        return (isAddedAboutToExpireNotification && isAddedHasExpiredNotification)
                    }
            }
        } else {
            // Schedule only has-expired notification
            return self.addSessionHasExpiredNotificationRequest(
                expiryDate: expiryDate,
                secondsToNotification: secondsTillHasExpiredNotification)
        }
    }

    private static func addSessionAboutToExpireNotificationRequest(
        expiryDate: Date,
        secondsToNotification: Int) -> Guarantee<Bool> {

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

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(secondsToNotification), repeats: false)
        let request = UNNotificationRequest(identifier: sessionAboutToExpireNotificationId, content: content, trigger: trigger)

        return Guarantee<Bool> { callback in
            notificationCenter.add(request) { error in
                if let error = error {
                    os_log("Error scheduling 'Session about to expire' notification: %{public}@", log: Log.general, type: .error, error.localizedDescription)
                } else {
                    os_log("'Session about to expire' notification scheduled to fire in %{public}d seconds", log: Log.general, type: .debug, secondsToNotification)
                }
                callback(error == nil)
            }
        }
    }

    private static func addSessionHasExpiredNotificationRequest(
        expiryDate: Date,
        secondsToNotification: Int) -> Guarantee<Bool> {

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

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(secondsToNotification), repeats: false)
        let request = UNNotificationRequest(identifier: sessionHasExpiredNotificationId, content: content, trigger: trigger)

        return Guarantee<Bool> { callback in
            notificationCenter.add(request) { error in
                if let error = error {
                    os_log("Error scheduling 'Session has expired' notification: %{public}@", log: Log.general, type: .error, error.localizedDescription)
                } else {
                    os_log("'Session has expired' notification scheduled to fire in %{public}d seconds", log: Log.general, type: .debug, secondsToNotification)
                }
                callback(error == nil)
            }
        }
    }
    */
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
                self.delegate?.notificationManagerDidReceiveRenewSessionRequest(self)
            }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if notification.request.identifier == Self.sessionAboutToExpireNotificationId {
            // if #available(macOS 11.0, iOS 14.0, *) {
            //     completionHandler([.list, .banner])
            // } else {
                self.delegate?.notificationManagerSuppressedSessionAboutToExpireNotification(self)
            // }
        } else {
            completionHandler([])
        }
    }
}
