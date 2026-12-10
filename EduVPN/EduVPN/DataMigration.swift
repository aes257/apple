//
//  DataMigration.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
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
    static func migrate(logger: Logger) async {
        guard let oldAppData = readOldAppData() else { return }
        let eduVPNCommon = EduVPNCommon.shared

        let isDiscoveryEnabled = ClientConfiguration.isDiscoveryEnabled()

        if isDiscoveryEnabled {
            // Migrate secure internet server
            if let oldSecureInternetServer = oldAppData.secureInternetServer {
                do {
                    try eduVPNCommon.addServerNonInteractively(serverType: .secureInternet, serverId: oldSecureInternetServer.orgId)
                    logger.log("\(#function): Migrated secure internet server with orgId \(oldSecureInternetServer.orgId)")
                } catch {
                    logger.log("Error: \(#function): While migrating Secure Internet server (baseURL: \(oldSecureInternetServer.apiBaseURLString), orgId \(oldSecureInternetServer.orgId)): \(error)")
                }
            }

            // Attempt to migrate institute access server without accessing disco server_list.json from the network
            var unmigratedServerBaseURLs: [String] = []
            for simpleServer in oldAppData.simpleServers {
                let serverURLString = simpleServer.baseURLString
                do {
                    try eduVPNCommon.addServerNonInteractively(serverType: .instituteAccess, serverId: serverURLString)
                    logger.log("\(#function): Migrated institute access server with id \(serverURLString) using cached server list")
                } catch {
                    logger.log("Attempt to migrate server \(serverURLString)) as institute access server failed with cached server list (will try again with updated disco list): \(error)")
                    unmigratedServerBaseURLs.append(serverURLString)
                }
            }

            // If some servers are not yet identified as institute access servers, try
            // updating disco server_list.json and retry. Failing that, add as custom server.
            if !unmigratedServerBaseURLs.isEmpty {
                logger.log("\(#function): Updating discovery servers")
                do {
                    _ = try await eduVPNCommon.getDiscoveryServers(searchQuery: "", shouldUseCachedDataOnly: false)
                } catch {
                    logger.log("\(#function): Error updating discovery servers: \(error)")
                }
                logger.log("\(#function): Updated discovery servers")
                for serverURLString in unmigratedServerBaseURLs {
                    do {
                        try eduVPNCommon.addServerNonInteractively(serverType: .instituteAccess, serverId: serverURLString)
                        logger.log("\(#function): Migrated institute access server with id \(serverURLString) using network-updated server list")
                    } catch {
                        logger.log("Attempt to migrate server \(serverURLString)) as institute access server failed with network-updated server list (will try as custom server): \(error)")
                        do {
                            try eduVPNCommon.addServerNonInteractively(serverType: .custom, serverId: serverURLString)
                            logger.log("\(#function): Migrated custom server with id \(serverURLString)")
                        } catch {
                            logger.log("Error: \(#function): While migrating custom server (baseURL: \(serverURLString)): \(error)")
                        }
                    }
                }
            }
        }

        if !isDiscoveryEnabled {
            for simpleServer in oldAppData.simpleServers {
                let serverURLString = simpleServer.baseURLString
                do {
                    try eduVPNCommon.addServerNonInteractively(serverType: .custom, serverId: serverURLString)
                    logger.log("\(#function): Migrated custom server with id \(serverURLString)")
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
