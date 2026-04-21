//
//  UpdateManager.swift
//  EduVPN


import Foundation
import SwiftUI

@MainActor
class UpdateManager: ObservableObject {
    let logger: Logger
    let clientId: String

    struct VersionNumber {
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
    }

    @Published var availableUpdateInfo: UpdateInfo? = nil

    init(clientId: String, logger: Logger) {
        logger.log("UpdatesManager.init()")
        self.logger = logger
        self.clientId = clientId
    }

    func checkForUpdates() async {
        logger.log("UpdatesManager.checkForUpdates()")
        let updateInfos = await getUpdateInfos()
        let updateInfo = findRelevantUpdate(updateInfos: updateInfos)
        if let updateInfo = updateInfo {
            logger.log("UpdatesManager.checkForUpdates(): Found update: \(updateInfo.appVersion)")
        } else {
            logger.log("UpdatesManager.checkForUpdates(): No update found")
        }
        self.availableUpdateInfo = updateInfo
    }

    private func findRelevantUpdate(updateInfos: [UpdateInfo]) -> UpdateInfo? {
        let currentOSVersion = VersionNumber(osVersion: ProcessInfo.processInfo.operatingSystemVersion)
        let currentAppVersion = VersionNumber(string: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "")
        var matchingUpdateAppVersion = VersionNumber(majorVersion: 0, minorVersion: 0, patchVersion: 0)
        var matchingUpdateInfo: UpdateInfo? = nil
        for updateInfo in updateInfos {
            let updateAppVersion = VersionNumber(string: updateInfo.appVersion)
            let minOSVersion = VersionNumber(string: updateInfo.minOSVersion)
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
        let updatesURLs: (URL, URL)? = {
            if let updatesJsonUrlString = Bundle.main.infoDictionary?["UPDATES_JSON_URL"] as? String {
                let updatesJsonUrl = URL(string: "https://\(updatesJsonUrlString)")
                var updatesJsonMinisignUrlStub = (Bundle.main.infoDictionary?["UPDATES_JSON_MINISIG_URL"] as? String) ?? ""
                if updatesJsonMinisignUrlStub.isEmpty {
                    updatesJsonMinisignUrlStub = "\(updatesJsonUrlString).minisig"
                }
                let updatesJsonMinisignUrlString: String = "https://\(updatesJsonMinisignUrlStub)"
                let updatesJsonMinisignURL: URL? = URL(string: updatesJsonMinisignUrlString)
                if let updatesJsonUrl = updatesJsonUrl,
                   let updatesJsonMinisignURL = updatesJsonMinisignURL {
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
                let urlSession = URLSession.shared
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

        if let (updatesJsonUrlData, updatesJsonMinisignURLData) = updatesURLContents {
            let publicKeys = ClientConfiguration.updatesDetectionSignaturePublicKeys()
            for publicKeyString in publicKeys {
                if let publicKey = Data(base64Encoded: publicKeyString) {
                    do {
                        try SignatureHelper.verify(
                            signatureWithMetadata: updatesJsonMinisignURLData,
                            data: updatesJsonUrlData,
                            publicKeyWithMetadata: publicKey)
                        do {
                            let updatesJSONInfo = try JSONDecoder().decode(UpdatesJSONInfo.self, from: updatesJsonUrlData)
                            let savedV = UserDefaults.standard.integer(forKey: UserDefaultsKeys.updatesJsonLastSeenVKey.rawValue)
                            let fetchedV = updatesJSONInfo.v
                            if savedV <= fetchedV {
                                if let appId = Bundle.main.bundleIdentifier {
                                    return updatesJSONInfo.updates[appId] ?? []
                                } else {
                                    return []
                                }
                            } else {
                                logger.log("v in updates.json (\(fetchedV)) is lesser than previously seen value, so ignoring this updates.json")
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
}

struct UpdatesJSONInfo: Decodable {
    var v: Int
    fileprivate var updates: [String:[UpdateInfo]]

    enum CodingKeys: String, CodingKey {
        case v = "v"
        case updates = "updates_v1"
    }
}

struct UpdateInfo: Decodable {
    let appVersion: String
    let minOSVersion: String
    let installerURLString: String
    let minisigURLString: String
    let changelogURLString: String?

    enum CodingKeys: String, CodingKey {
        case appVersion = "app_version"
        case minOSVersion = "min_os_version"
        case installerURLString = "installer_url"
        case minisigURLString = "minisig_url"
        case changelogURLString = "changelog_url"
    }
}
