//
//  UpdateManager.swift
//  EduVPN

import CryptoKit
import Foundation
import SwiftUI

@MainActor
class UpdateManager: NSObject, ObservableObject {
    let logger: Logger
    let clientId: String

    struct VersionNumber: CustomStringConvertible {
        let majorVersion: Int
        let minorVersion: Int
        let patchVersion: Int

        init(majorVersion: Int, minorVersion: Int, patchVersion: Int) {
            self.majorVersion = majorVersion
            self.minorVersion = minorVersion
            self.patchVersion = patchVersion
        }

        init(string: String) {
            var components = string.split(separator: ".")
                .map { Int($0) ?? 0 }
            if components.count > 3 {
                components.removeLast(components.count - 3)
            }
            while components.count < 3 {
                components.append(0)
            }
            precondition(components.count == 3)
            majorVersion = components[0]
            minorVersion = components[1]
            patchVersion = components[2]
        }

        init(osVersion: OperatingSystemVersion) {
            majorVersion = osVersion.majorVersion
            minorVersion = osVersion.minorVersion
            patchVersion = osVersion.patchVersion
        }

        func isValid() -> Bool {
            majorVersion > 0 || minorVersion > 0 || patchVersion > 0
        }

        static func <(first: VersionNumber, second: VersionNumber) -> Bool {
            if (first.majorVersion < second.majorVersion) {
                return true
            } else if (first.majorVersion > second.majorVersion) {
                return false
            }
            precondition(first.majorVersion == second.majorVersion)
            if (first.minorVersion < second.minorVersion) {
                return true
            } else if (first.minorVersion > second.minorVersion) {
                return false
            }
            precondition(first.minorVersion == second.minorVersion)
            if (first.patchVersion < second.patchVersion) {
                return true
            } else if (first.patchVersion > second.patchVersion) {
                return false
            }
            precondition(first.patchVersion == second.patchVersion)
            return false
        }

        static func >=(first: VersionNumber, second: VersionNumber) -> Bool {
            !(first < second)
        }

        var description: String {
            return "\(majorVersion).\(minorVersion).\(patchVersion)"
        }
    }

    enum UpdateState {
        case idle
        case downloading
        case verifying
        case verified
        case error

        var description: String {
            switch self {
                case .idle: " "
                case .downloading: "Downloading ..."
                case .verifying: "Verifying ..."
                case .verified: "Verified"
                case .error: "Error"
            }
        }

        var progressAtStart: Float {
            switch self {
                case .idle: 0
                case .downloading: 0
                case .verifying: 60
                case .verified: 100
                case .error: 0
            }
        }

        var progressShare: Float {
            switch self {
                case .idle: 0
                case .downloading: 60
                case .verifying: 40
                case .verified: 100
                case .error: 0
            }
        }
    }

    @AppStorage(UserDefaultsKeys.shouldAutomaticallyCheckForUpdatesKey.rawValue)
    internal var shouldAutomaticallyCheckForUpdates: Bool = true
    @AppStorage(UserDefaultsKeys.isCheckingForUpdatesAllowedKey.rawValue)
    internal var isCheckingForUpdatesAllowed: Bool = true

    @Published var isCheckingForUpdatesMessageShown = false
    @Published var isNoUpdatesMessageShown = false
    @Published var availableUpdateInfo: UpdateInfo? = nil

    @Published var updateState: UpdateState = .idle {
        didSet {
            self.progressPercentage = updateState.progressAtStart
            if updateState == .downloading {
                self.downloadProgress = 0
            }
            if updateState == .verifying {
                self.verifyProgress = 0
            }
        }
    }
    @Published var progressPercentage: Float = 0.0
    @Published var isOpeningInstallerPackage = false
    @Published var isUpdatedAlertShown = false

    private var isCheckingForUpdates = false

    #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
    private lazy var installerDownloadURLSession = URLSession(configuration: .ephemeral,
                                                              delegate: self,
                                                              delegateQueue: nil)
    #else
    struct PersistedUpdateInfo {
        let appVersion: VersionNumber
        let minimumOSVersion: VersionNumber
        let releaseDate: Date
    }
    #endif

    private var installerDownloadTask: URLSessionDownloadTask?
    private var installerVerifyTask: Task<Data, any Error>?
    private var timer: Timer?
    private var installerLocationURL: URL?

    private var downloadProgress: Float = 0 {
        didSet {
            if self.updateState == .downloading {
                self.progressPercentage = updateState.progressAtStart + (downloadProgress * updateState.progressShare)
            }
        }
    }

    private var verifyProgress: Float = 0 {
        didSet {
            if self.updateState == .verifying {
                self.progressPercentage = updateState.progressAtStart + (verifyProgress * updateState.progressShare)
            }
        }
    }

    public var tunnelManager: TunnelManager? = nil

    init(clientId: String, logger: Logger) {
        logger.log("UpdateManager.init()")
        self.logger = logger
        self.clientId = clientId
        super.init()
        self.beginPeriodicallyCheckingForUpdatesImplicit()
        #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(2)) {
            self.showMessageIfOpenedFromInstaller()
        }
        #endif
    }

    func showMessageIfOpenedFromInstaller() {
        logger.log("UpdateManager.\(#function)")
        let currentAppVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
        let lastLaunchedAppVersion = UserDefaults.standard.string(forKey: UserDefaultsKeys.lastLaunchedAppVersionKey.rawValue) ?? ""
        if CommandLine.arguments.contains("-from_installer") {
            logger.log("\(#function): lastLaunchedAppVersion = '\(lastLaunchedAppVersion)', currentAppVersion = '\(currentAppVersion)'")
            #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
            let isUpdated = (lastLaunchedAppVersion != "" && currentAppVersion != lastLaunchedAppVersion)
            if isUpdated {
                self.isUpdatedAlertShown = true
                Self.clearDownloadedInstallerPackages()
            }
            #endif
        }
        UserDefaults.standard.setValue(currentAppVersion, forKey: UserDefaultsKeys.lastLaunchedAppVersionKey.rawValue)
    }

    func beginPeriodicallyCheckingForUpdatesImplicit() {
        logger.log("UpdateManager.\(#function)")
        #if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
        let repeatInterval: TimeInterval = 60 * 60 // one hour
        #else
        let repeatInterval: TimeInterval = 60 * 60 * 24 // one day
        #endif
        Task {
            try await Task.sleep(nanoseconds: 5_000_000_000)
            await self.checkForUpdates(isAutomatic: true)
            let timer = Timer(timeInterval: repeatInterval, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                Task {
                    await self.checkForUpdates(isAutomatic: true)
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    private func checkForUpdates(isAutomatic: Bool) async {
        logger.log("UpdateManager.checkForUpdates(isAutomatic: \(isAutomatic))")
        #if !BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
        precondition(isAutomatic == true)
        #endif
        guard isCheckingForUpdatesAllowed else {
            self.logger.log("UpdateManager.checkForUpdates(): Checking for updates is disallowed. Aborting.")
            return
        }
        if isAutomatic && !shouldAutomaticallyCheckForUpdates {
            self.logger.log("UpdateManager.checkForUpdates(): Automatically checking for updates is disabled. Aborting.")
            return
        }
        guard !isCheckingForUpdates else {
            self.logger.log("UpdateManager.checkForUpdates(): Already checking")
            return
        }
        self.isCheckingForUpdates = true
        let updateInfo = await findUpdate()
        if let updateInfo = updateInfo {
            logger.log("UpdateManager.checkForUpdates(): Found update: \(updateInfo.appVersion)")
        } else {
            logger.log("UpdateManager.checkForUpdates(): No update found")
        }
        self.availableUpdateInfo = updateInfo
        self.isCheckingForUpdates = false
    }
}

#if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
extension UpdateManager {
    func beginCheckForUpdatesExplicit() {
        logger.log("UpdateManager.\(#function)")
        self.isCheckingForUpdatesMessageShown = true
        self.isNoUpdatesMessageShown = false
        Task {
            await self.checkForUpdates(isAutomatic: false)
            self.isCheckingForUpdatesMessageShown = false
            if self.availableUpdateInfo == nil {
                self.isNoUpdatesMessageShown = true
                try await Task.sleep(nanoseconds: 2_000_000_000)
                self.isNoUpdatesMessageShown = false
            }
        }
    }

    func beginDownloadAndVerifyUpdate() async {
        logger.log("UpdateManager.\(#function)")
        guard let updateInfo = self.availableUpdateInfo else {
            return
        }
        let currentOSVersion = VersionNumber(osVersion: ProcessInfo.processInfo.operatingSystemVersion)
        let minOSVersion = VersionNumber(string: updateInfo.minOSVersion)
        guard currentOSVersion >= minOSVersion else {
            self.logger.log("\(#function): Aborting update to version \(updateInfo.appVersion) because it requires OS version \(updateInfo.minOSVersion). Current OS version is \(currentOSVersion).")
            return
        }

        self.isOpeningInstallerPackage = false
        if let installerURL = URL(string: updateInfo.installURLString) {
            if let localURL = Self.localTargetURL(for: installerURL) {
                if FileManager.default.fileExists(atPath: localURL.path) {
                    self.logger.log("Using already download package file.")
                    installerDownloadCompleted(installerLocationURL: localURL)
                } else {
                    self.logger.log("Starting download of package file from \(installerURL.absoluteString)")
                    self.updateState = .downloading
                    self.installerLocationURL = nil
                    let task = installerDownloadURLSession.downloadTask(with: installerURL)
                    self.installerDownloadTask = task
                    task.resume()
                }
            } else {
                self.logger.log("Unable to get local target URL. Aborting update.")
                self.updateState = .error
                return
            }
        }
    }

    func cancel() {
        logger.log("UpdateManager.\(#function)")
        logger.log("\(#function): Cancelling update")
        self.installerDownloadTask?.cancel()
        self.installerVerifyTask?.cancel()
    }

    func beginOpeningInstaller() async {
        logger.log("UpdateManager.\(#function)")
        guard let installerLocationURL = self.installerLocationURL else {
            self.logger.log("\(#function): installerLocationURL is not set")
            return
        }
        if let tunnelManager = tunnelManager, tunnelManager.isVPNOn() {
            self.updateState = .verified
            do {
                try await tunnelManager.disableVPN()
            } catch {
                logger.log("\(#function): Error stopping VPN: \(error)")
                self.updateState = .error
            }
        }
        await MainActor.run {
            self.logger.log("\(#function): Opening installer")
            self.isOpeningInstallerPackage = true
            self.updateState = .idle
            NSWorkspace.shared.open(installerLocationURL)
        }
    }

    func installerDownloadCompleted(installerLocationURL: URL?) {
        logger.log("UpdateManager.\(#function)")
        self.installerDownloadTask = nil
        if let installerLocationURL = installerLocationURL {
            Task {
                let isVerified = await verifyInstallerPackageFile(localFileURL: installerLocationURL)
                if isVerified {
                    self.logger.log("\(#function): Installer verified.")
                    self.installerLocationURL = installerLocationURL
                    self.updateState = .verified
                } else {
                    self.logger.log("\(#function): Installer verification failed.")
                    self.updateState = .error
                }
            }
        } else {
            self.logger.log("\(#function): Installer download failed.")
            self.updateState = .error
        }
    }

    nonisolated static func localTargetURL(for installerPackageURL: URL) -> URL? {
        let fileManager = FileManager.default
        guard let applicationSupportURL = try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true) else {
            return nil
        }
        let updatesDirURL = applicationSupportURL.appendingPathComponent("update")
        return updatesDirURL.appendingPathComponent(installerPackageURL.lastPathComponent)
    }

    static func clearDownloadedInstallerPackages() {
        let fileManager = FileManager.default
        guard let applicationSupportURL = try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true) else {
            return
        }
        let updatesDirURL = applicationSupportURL.appendingPathComponent("update")
        if let fileURLs = try? fileManager.contentsOfDirectory(at: updatesDirURL, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
            for fileURL in fileURLs {
                try? fileManager.removeItem(at: fileURL) // Deletes items individually
            }
        }
    }

    private func findUpdate() async -> UpdateInfo? {
        let updateInfos = await getUpdateInfos()
        let updateInfo = findRelevantUpdate(updateInfos: updateInfos)
        return updateInfo
    }

    private func findRelevantUpdate(updateInfos: [UpdateInfo]) -> UpdateInfo? {
        let currentOSVersion = VersionNumber(osVersion: ProcessInfo.processInfo.operatingSystemVersion)
        let currentAppVersion = VersionNumber(string: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "")
        logger.log("findRelevantUpdate: Current app version is \(currentAppVersion), OS version is \(currentOSVersion)")
        var matchingUpdateAppVersion = VersionNumber(majorVersion: 0, minorVersion: 0, patchVersion: 0)
        var matchingUpdateInfo: UpdateInfo? = nil
        for updateInfo in updateInfos {
            let updateAppVersion = VersionNumber(string: updateInfo.appVersion)
            let minOSVersion = VersionNumber(string: updateInfo.minOSVersion)
            logger.log("findRelevantUpdate: updates.json has version \(updateAppVersion)")
            if currentOSVersion >= minOSVersion {
                // Update is installable in current OS
                if updateAppVersion.isValid() && updateAppVersion >= matchingUpdateAppVersion {
                    // Pick the latest
                    matchingUpdateAppVersion = updateAppVersion
                    matchingUpdateInfo = updateInfo
                }
            }
        }
        if let matchingUpdateInfo = matchingUpdateInfo, matchingUpdateAppVersion.isValid() {
            if (currentAppVersion < matchingUpdateAppVersion) {
                return matchingUpdateInfo
            }
        }
        return nil
    }

    private func getUpdateInfos() async -> [UpdateInfo] {
        logger.log("\(#function)")
        let updatesURLs: (URL, URL)? = {
            if let updatesJsonUrlString = Bundle.main.infoDictionary?["UPDATES_JSON_URL"] as? String, !updatesJsonUrlString.isEmpty {
                let updatesJsonUrl: URL? = {
                    if updatesJsonUrlString.starts(with: "localhost") {
                        return URL(string: "http://\(updatesJsonUrlString)")
                    } else {
                        return URL(string: "https://\(updatesJsonUrlString)")
                    }
                }()
                var updatesJsonMinisignUrlStub = (Bundle.main.infoDictionary?["UPDATES_JSON_MINISIG_URL"] as? String) ?? ""
                if updatesJsonMinisignUrlStub.isEmpty {
                    updatesJsonMinisignUrlStub = "\(updatesJsonUrlString).minisig"
                }
                let updatesJsonMinisignUrlString: String = {
                    if updatesJsonMinisignUrlStub.starts(with: "localhost") {
                        return "http://\(updatesJsonMinisignUrlStub)"
                    } else {
                        return "https://\(updatesJsonMinisignUrlStub)"
                    }
                }()
                let updatesJsonMinisignURL: URL? = URL(string: updatesJsonMinisignUrlString)
                if let updatesJsonUrl = updatesJsonUrl,
                   let updatesJsonMinisignURL = updatesJsonMinisignURL {
                    logger.log("\(#function): About to fetch \(updatesJsonUrl.absoluteString) and \(updatesJsonMinisignURL.absoluteString)")
                    return (updatesJsonUrl, updatesJsonMinisignURL)
                } else {
                    logger.log("Error: One or both of the updates JSON URLs is / are malformed:")
                    logger.log("    \(updatesJsonUrlString)")
                    logger.log("    \(updatesJsonMinisignUrlString)")
                }
            } else {
                logger.log("Error: UPDATES_JSON_URL not defined in Info.plist. Please check the xcconfig file.")
            }
            return nil
        }()

        let updatesURLContents: (Data, Data)? = await {
            if let updatesURLs = updatesURLs {
                let (updatesJsonUrl, updatesJsonMinisignURL) = updatesURLs
                let urlSessionConfig = URLSessionConfiguration.ephemeral
                urlSessionConfig.urlCache = nil
                urlSessionConfig.requestCachePolicy = .reloadIgnoringCacheData
                let urlSession = URLSession(configuration: urlSessionConfig)
                do {
                    let (updatesJsonUrlData, _) = try await urlSession.data(from: updatesJsonUrl)
                    let (updatesJsonMinisignURLData, _) = try await urlSession.data(from: updatesJsonMinisignURL)
                    let updatesJsonMinisignSignature = try SignatureHelper.minisignSignatureFromFile(data: updatesJsonMinisignURLData)
                    return (updatesJsonUrlData, updatesJsonMinisignSignature)
                } catch {
                    logger.log("Error fetching updates.json or signature file: \(error)")
                }
            }
            return nil
        }()

        if let (updatesJsonUrlData, updatesJsonMinisignSignature) = updatesURLContents {
            let publicKeys = ClientConfiguration.updatesDetectionSignaturePublicKeys()
            for publicKeyString in publicKeys {
                if let publicKey = Data(base64Encoded: publicKeyString) {
                    do {
                        try SignatureHelper.verify(
                            signatureWithMetadata: updatesJsonMinisignSignature,
                            data: updatesJsonUrlData,
                            publicKeyWithMetadata: publicKey)
                        logger.log("updates.json signature validated with public key '\(publicKeyString)'")
                        do {
                            let updatesJSONInfo = try JSONDecoder().decode([String:[UpdateInfo]].self, from: updatesJsonUrlData)
                            if let appId = Bundle.main.bundleIdentifier {
                                return updatesJSONInfo[appId] ?? []
                            } else {
                                return []
                            }
                        } catch {
                            logger.log("Error parsing updates.json: \(error)")
                        }
                    } catch {
                        logger.log("updates.json signature did not validate with public key '\(publicKeyString)': \(error)")
                    }
                } else {
                    logger.log("Public key '\(publicKeyString)' is not in base64 encoding")
                }
            }
        }
        return []
    }

    func verifyInstallerPackageFile(localFileURL: URL) async -> Bool {
        self.logger.log("\(#function): Attempting to verify \(localFileURL.lastPathComponent)")
        self.updateState = .verifying
        guard let updateInfo = availableUpdateInfo else {
            self.logger.log("\(#function): No available update info")
            self.updateState = .error
            return false
        }

        guard let expectedSha256HashHexString = updateInfo.sha256HashHexString else {
            self.logger.log("\(#function): No sha256 hash available in update info")
            self.updateState = .error
            return false
        }

        var fileSize: Int? = nil
        do {
            let fileResourceValues = try localFileURL.resourceValues(forKeys: [.fileSizeKey])
            fileSize = fileResourceValues.fileSize
        } catch {
            Task {
                await MainActor.run {
                    self.logger.log("\(#function): Unable to get file size for \(localFileURL.path()): \(error)")
                    self.installerDownloadCompleted(installerLocationURL: nil)
                }
            }
            return false
        }

        guard let fileSizeValue = fileSize else {
            Task {
                await MainActor.run {
                    self.logger.log("\(#function): Downloaded package file size can't be determined. There was probably an error during download.")
                    self.installerDownloadCompleted(installerLocationURL: nil)
                }
            }
            return false
        }

        let task = Task.detached(priority: .background) {
            let fileHandle = try FileHandle(forReadingFrom: localFileURL)
            defer {
                do {
                    try fileHandle.close()
                } catch {
                    // Nothing to do
                }
            }
            do {
                var hasher = SHA256()
                var readByteCount = 0
                while let data = try fileHandle.read(upToCount: 4096) {
                    try Task.checkCancellation()
                    hasher.update(data: data)
                    readByteCount += data.count
                    Task { [readByteCount] in
                        await MainActor.run {
                            self.verifyProgress = (fileSizeValue > 0) ? (Float(readByteCount) * 0.9 / Float(fileSizeValue)) : 0
                        }
                    }
                }
                try Task.checkCancellation()
                let digest: Data = Data(hasher.finalize())
                return digest
            } catch {
                return Data()
            }
        }
        self.installerVerifyTask = task
        let computedHash = (try? await task.value) ?? Data()

        if computedHash.count == 32 {
            let computedHashString = computedHash.map { String(format: "%02x", $0) }.joined()
            let expectedHashString = expectedSha256HashHexString.lowercased()
            let isVerified: Bool =  (computedHashString == expectedHashString)
            if isVerified {
                logger.log("Installer validated with sha256 comparison")
            } else {
                logger.log("Installer not validated. Expected hash '\(expectedHashString)', computed hash '\(computedHashString)'")
            }
            return isVerified
        }

        return false
    }
}
#endif

#if !BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
extension UpdateManager {
    func findUpdate() async -> UpdateInfo? {
        let bundleIdentifier: String? = Bundle.main.bundleIdentifier
        guard let bundleId = bundleIdentifier else {
            logger.log("\(#function): Bundle ID not found")
            return nil
        }
        guard let encodedBundleId = bundleId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else {
            logger.log("\(#function): Bundle ID cannot be percent encoded")
            return nil
        }
        let itunesQueryURLString = "https://itunes.apple.com/lookup?bundleId=\(encodedBundleId)"
        guard let itunesQueryURL = URL(string: itunesQueryURLString) else {
            logger.log("\(#function): Cannot form URL with urlString: \(itunesQueryURLString)")
            return nil
        }
        let urlSessionConfig = URLSessionConfiguration.ephemeral
        urlSessionConfig.urlCache = nil
        urlSessionConfig.requestCachePolicy = .reloadIgnoringCacheData
        let urlSession = URLSession(configuration: urlSessionConfig)
        logger.log("\(#function): Fetching \(itunesQueryURLString)")
        do {
            let (queryResultData, _) = try await urlSession.data(from: itunesQueryURL)
            let queryResult = try JSONDecoder().decode(AppStoreQueryResult.self, from: queryResultData)
            let updateInfo = findUpdateFromQueryResult(queryResult: queryResult, bundleId: bundleId)
            self.availableUpdateInfo = updateInfo
            return updateInfo
        } catch {
            logger.log("Error fetching App Store query URL (\(itunesQueryURLString)): \(error)")
        }
        return nil
    }

    func findUpdateFromQueryResult(queryResult: AppStoreQueryResult, bundleId: String) -> UpdateInfo? {
        guard queryResult.resultCount > 0 else {
            logger.log("\(#function): resultCount == \(queryResult.resultCount). Assuming no update.")
            return nil
        }
        guard let result = queryResult.results.filter({ $0.bundleId == bundleId }).first else {
            logger.log("\(#function): queryResult.results doesn't contain a result with a matching bundle id. Assuming no update.")
            return nil
        }
        let currentAppVersion = VersionNumber(string: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "")
        let currentOSVersion = VersionNumber(osVersion: ProcessInfo.processInfo.operatingSystemVersion)
        let persistedUpdateInfo: PersistedUpdateInfo? = {
            if let persistedUpdateInfoString = UserDefaults.standard.string(forKey: UserDefaultsKeys.lastKnownValidUpdate.rawValue) {
                let components = persistedUpdateInfoString.split(separator: ",")
                if components.count == 3 {
                    let appVersion = VersionNumber(string: String(components[0]))
                    let minOSVersion = VersionNumber(string: String(components[1]))
                    if let releaseDate = ISO8601DateFormatter().date(from: String(components[2])) {
                        if minOSVersion.isValid() && currentOSVersion >= minOSVersion {
                            if appVersion.isValid() && (currentAppVersion < appVersion) {
                                return PersistedUpdateInfo(appVersion: appVersion, minimumOSVersion: minOSVersion, releaseDate: releaseDate)
                            }
                        }
                    }
                }
            }
            return nil
        }()
        logger.log("\(#function): appStoreUpdateInfo = \(result)")
        logger.log("\(#function): currentAppVersion = \(currentAppVersion)")
        logger.log("\(#function): currentOSVersion = \(currentOSVersion)")
        logger.log("\(#function): persistedUpdateInfo = \(String(describing: persistedUpdateInfo))")
        let (updateInfoToReturn, shouldPersistUpdateInfo) = findUpdateWith(
            appStoreUpdateInfo: result,
            currentAppVersion: currentAppVersion,
            currentOSVersion: currentOSVersion,
            currentDate: Date(),
            persistedUpdateInfo: persistedUpdateInfo)
        logger.log("\(#function): updateInfoToReturn = \(String(describing: updateInfoToReturn))")
        logger.log("\(#function): shouldPersistUpdateInfo = \(shouldPersistUpdateInfo)")
        if shouldPersistUpdateInfo && (updateInfoToReturn != nil) {
            let infoString = "\(result.version),\(result.minimumOsVersion),\(result.currentVersionReleaseDate)"
            UserDefaults.standard.set(infoString, forKey: UserDefaultsKeys.lastKnownValidUpdate.rawValue)
        }
        return updateInfoToReturn
    }

    func findUpdateWith(appStoreUpdateInfo: AppStoreUpdateInfo,
                        currentAppVersion: VersionNumber,
                        currentOSVersion: VersionNumber,
                        currentDate: Date,
                        persistedUpdateInfo: PersistedUpdateInfo?) -> (UpdateInfo?, Bool) {
        guard let updateReleaseDate = ISO8601DateFormatter().date(from: appStoreUpdateInfo.currentVersionReleaseDate) else {
            logger.log("\(#function): Unable to parse currentVersionReleaseDate '\(appStoreUpdateInfo.currentVersionReleaseDate)' in App Store lookup result as a date. Assuming no update.")
            return (nil, false)
        }
        let updateAppVersion = VersionNumber(string: appStoreUpdateInfo.version)
        let updateOSVersion = VersionNumber(string: appStoreUpdateInfo.minimumOsVersion)
        let validUpdateInfo: UpdateInfo? = {
            if updateOSVersion.isValid() && currentOSVersion >= updateOSVersion {
                // Update is installable in current OS
                if updateAppVersion.isValid() && (currentAppVersion < updateAppVersion) {
                    // Update version is valid and higher than current app version
                    return UpdateInfo(
                        appVersion: appStoreUpdateInfo.version,
                        minOSVersion: appStoreUpdateInfo.minimumOsVersion,
                        installURLString: appStoreUpdateInfo.trackViewUrl,
                        sha256HashHexString: nil, changelogURLString: nil
                    )
                }
            }
            return nil
        }()
        let earliestKnownValidUpdateInfo: PersistedUpdateInfo? = {
            if let persistedUpdateInfo = persistedUpdateInfo {
                let persistedMinOSVersion = persistedUpdateInfo.minimumOSVersion
                let persistedAppVersion = persistedUpdateInfo.appVersion
                let persistedReleaseDate = persistedUpdateInfo.releaseDate
                if persistedMinOSVersion.isValid() && currentOSVersion >= persistedMinOSVersion {
                    if persistedAppVersion.isValid() && (currentAppVersion < persistedAppVersion) {
                        return PersistedUpdateInfo(
                            appVersion: persistedAppVersion,
                            minimumOSVersion: persistedMinOSVersion,
                            releaseDate: persistedReleaseDate)
                    }
                }
            }
            return nil
        }()
        // If the persisted update info is not applicable anymore, overwrite it with the current valid one
        let shouldPersist = ((earliestKnownValidUpdateInfo == nil) && (validUpdateInfo != nil))
        // If currently available update was released a month back, we can show that it is available
        if currentDate.timeIntervalSince(updateReleaseDate) > (60 * 60 * 24 * 30) /* 1 month */ {
            return (validUpdateInfo, shouldPersist)
        }
        // If an earlier known update was released a month back, we can show the currently available update
        if let earliestKnownValidUpdateInfo = earliestKnownValidUpdateInfo {
            if currentDate.timeIntervalSince(earliestKnownValidUpdateInfo.releaseDate) > (60 * 60 * 24 * 30) /* 1 month */ {
                return (validUpdateInfo, shouldPersist)
            }
        }
        return (nil, false)
    }
}
#endif

#if BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
extension UpdateManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        Task {
            await MainActor.run {
                self.downloadProgress = Float(totalBytesWritten) / Float(totalBytesExpectedToWrite)
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error = error {
            Task {
                await MainActor.run {
                    if task.taskIdentifier == self.installerDownloadTask?.taskIdentifier {
                        self.logger.log("Error downloading installer package from \(task.originalRequest?.url?.absoluteString ?? ""): \(error.localizedDescription)")
                        self.updateState = .error
                    }
                }
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let response = (downloadTask.response as? HTTPURLResponse) {
            if response.statusCode != 200 {
                Task {
                    await MainActor.run {
                        self.logger.log("Download URL response status code is \(response.statusCode). Download failed.")
                        self.installerDownloadCompleted(installerLocationURL: nil)
                    }
                }
                return
            }
        } else {
            Task {
                await MainActor.run {
                    self.logger.log("Unable to get download URL response. Download failed.")
                    self.installerDownloadCompleted(installerLocationURL: nil)
                }
            }
            return
        }

        guard let installerPackageURL = downloadTask.originalRequest?.url,
              let targetURL = Self.localTargetURL(for: installerPackageURL) else {
            Task {
                await MainActor.run {
                    self.logger.log("Unable to get download URL filename. Download failed.")
                    self.installerDownloadCompleted(installerLocationURL: nil)
                }
            }
            return
        }

        let fileManager = FileManager.default

        guard let attributes = try? fileManager.attributesOfItem(atPath: location.path()) else {
            Task {
                await MainActor.run {
                    self.logger.log("Downloaded package file size can't be determined. There was probably an error during download.")
                    self.installerDownloadCompleted(installerLocationURL: nil)
                }
            }
            return
        }

        guard let fileSize = attributes[.size] as? NSNumber else {
            Task {
                await MainActor.run {
                    self.logger.log("Downloaded package file size can't be determined. There was probably an error during download.")
                    self.installerDownloadCompleted(installerLocationURL: nil)
                }
            }
            return
        }

        if fileSize.intValue < 1024 {
            Task {
                await MainActor.run {
                    self.logger.log("Downloaded package file size is too less (\(fileSize) bytes). There was probably an error during download.")
                    self.installerDownloadCompleted(installerLocationURL: nil)
                }
            }
            return
        }

        if fileManager.fileExists(atPath: targetURL.path) {
            do {
                try fileManager.removeItem(at: targetURL)
            } catch {
                Task {
                    await MainActor.run {
                        self.logger.log("Unable to remove existing installer package: \(error)")
                        self.installerDownloadCompleted(installerLocationURL: nil)
                    }
                }
                return
            }
        }
        do {
            try fileManager.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.moveItem(at: location, to: targetURL)
            Task {
                await MainActor.run {
                    if downloadTask.taskIdentifier == self.installerDownloadTask?.taskIdentifier {
                        self.installerDownloadCompleted(installerLocationURL: targetURL)
                    }
                }
            }
        } catch {
            Task {
                await MainActor.run {
                    if downloadTask.taskIdentifier == self.installerDownloadTask?.taskIdentifier {
                        self.logger.log("Error saving installer package: \(error)")
                        self.installerDownloadCompleted(installerLocationURL: nil)
                    }
                }
            }
            return
        }
    }
}
#endif

struct UpdateInfo: Decodable {
    let appVersion: String
    let minOSVersion: String
    let installURLString: String
    let sha256HashHexString: String?
    let changelogURLString: String?

    enum CodingKeys: String, CodingKey {
        case appVersion = "app_version"
        case minOSVersion = "min_os_version"
        case installURLString = "installer_url"
        case sha256HashHexString = "sha256_hash"
        case changelogURLString = "changelog_url"
    }
}

struct AppStoreQueryResult: Decodable {
    let resultCount: Int
    let results: [AppStoreUpdateInfo]
}

struct AppStoreUpdateInfo: Decodable {
    let bundleId: String
    let currentVersionReleaseDate: String
    let minimumOsVersion: String
    let trackViewUrl: String
    let version: String
}
