//
//  DataMigration.swift
//  EduVPN
//

// Migrate data from pre-eduvpn-common datastore to eduvpn-common

import EduVPNCommon
import Foundation

class DataMigration {

    fileprivate struct AddedServers: Decodable {
        var simpleServers: [SimpleServerInstance]
        var secureInternetServer: SecureInternetServerInstance?

        enum CodingKeys: String, CodingKey {
            case simpleServers = "simple_servers"
            case secureInternetServer = "secure_internet_server"
        }

        init() {
            simpleServers = []
            secureInternetServer = nil
        }

        init(migrateFromFilePathURL servers: [SimpleServerInstance]) {
            simpleServers = servers
            secureInternetServer = nil
        }
    }

    protocol ConnectableInstance {
        var localStoragePath: String { get }
    }

    // A ServerInstance represents an EduVPN / Let's Connect server

    protocol ServerInstance: ConnectableInstance {
        var apiBaseURLString: String { get }
        var authBaseURLString: String { get }
    }

    struct SimpleServerInstance: ServerInstance, Decodable {
        let baseURLString: String
        let localStoragePath: String

        var apiBaseURLString: String { baseURLString }
        var authBaseURLString: String { baseURLString }

        enum CodingKeys: String, CodingKey {
            case baseURLString = "base_url"
            case localStoragePath = "local_storage_path"
        }
    }

    struct SecureInternetServerInstance: ServerInstance, Decodable {
        let apiBaseURLString: String
        let authBaseURLString: String
        let orgId: String
        let localStoragePath: String

        enum CodingKeys: String, CodingKey {
            case apiBaseURLString = "api_base_url"
            case authBaseURLString = "auth_base_url"
            case orgId = "org_id"
            case localStoragePath = "local_storage_path"
        }
    }

    static func hasOldAppData() -> Bool {
        guard let storeURL = jsonStoreURL() else { return false }
        return FileManager.default.fileExists(atPath: storeURL.path)
    }

    fileprivate static func readOldAppData() -> AddedServers? {
        guard let storeURL = jsonStoreURL() else { return nil }
        guard FileManager.default.fileExists(atPath: storeURL.path) else { return nil }

        if let data = try? Data(contentsOf: storeURL) {
            do {
                return try JSONDecoder().decode(AddedServers.self, from: data)
            } catch {
                print("Error: \(error)")
                return nil
            }
        }
        return nil
    }

    fileprivate static func deleteOldAppData(logger: Logger) {
        guard let storeDirURL = addedServersDirURL() else { return }
        do {
            try FileManager.default.removeItem(at: storeDirURL)
        } catch {
            logger.log("Error: \(#function): While deleting old app data directory \(storeDirURL): \(error)")
        }
    }

    @MainActor
    static func migrate(logger: Logger, progressCallback: (Double) -> ()) async throws {
        guard let oldAppData = readOldAppData() else { return }
        let eduVPNCommon = EduVPNCommon.shared

        progressCallback(0.1)

        let isDiscoveryEnabled = ClientConfiguration.isDiscoveryEnabled()

        if isDiscoveryEnabled {
            await eduVPNCommon.prepareDiscovery()
        }
        progressCallback(0.5)

        if isDiscoveryEnabled {
            if let oldSecureInternetServer = oldAppData.secureInternetServer {
                logger.log("\(#function): Migrating secure internet server with orgId \(oldSecureInternetServer.orgId)")
                do {
                    try eduVPNCommon.addServerNonInteractively(serverType: .secureInternet, serverId: oldSecureInternetServer.orgId)
                } catch {
                    logger.log("Error: \(#function): While migrating Secure Internet server (baseURL: \(oldSecureInternetServer.apiBaseURLString), orgId \(oldSecureInternetServer.orgId)): \(error)")
                }
            }
        }
        progressCallback(0.6)

        let numberOfSimpleServers = oldAppData.simpleServers.count
        for (index, simpleServer) in oldAppData.simpleServers.enumerated() {
            progressCallback(0.6 + 0.4 * (Double(index) / Double(numberOfSimpleServers)))
            let serverURLString = simpleServer.baseURLString
            let isInstituteAccessServer = isDiscoveryEnabled ? eduVPNCommon.isInstituteAccessServer(baseURLString: serverURLString) : false
            if isInstituteAccessServer {
                logger.log("\(#function): Migrating institute access server with id \(serverURLString)")
                do {
                    try eduVPNCommon.addServerNonInteractively(serverType: .instituteAccess, serverId: serverURLString)
                } catch {
                    logger.log("Error: \(#function): While migrating institute access server (baseURL: \(serverURLString)): \(error)")
                }
            } else {
                logger.log("\(#function): Migrating custom server with id \(serverURLString)")
                do {
                    try eduVPNCommon.addServerNonInteractively(serverType: .custom, serverId: serverURLString)
                } catch {
                    logger.log("Error: \(#function): While migrating custom server (baseURL: \(serverURLString)): \(error)")
                }
            }
        }

        deleteOldAppData(logger: logger)
    }
}

extension DataMigration {
    static func appStorageURL() -> URL? {
        let appBundleId: String = Bundle.main.bundleIdentifier ?? ""
        var storageURL = try? FileManager.default.url(for: .applicationSupportDirectory,
                                                      in: .userDomainMask,
                                                      appropriateFor: nil, create: true)
        #if os(macOS)
        storageURL?.appendPathComponent(appBundleId)
        #endif

        return storageURL
    }

    private static func addedServersDirURL() -> URL? {
        return appStorageURL()?
            .appendingPathComponent("AddedServers")
    }

    private static func jsonStoreURL() -> URL? {
        return addedServersDirURL()?
            .appendingPathComponent("added_servers.json")
    }
}
