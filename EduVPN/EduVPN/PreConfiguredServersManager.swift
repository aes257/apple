//
//  PreConfiguredServersManager.swift
//  EduVPN
//

import EduVPNCommon
import Foundation

class PreConfiguredServersManager {
    struct PreConfiguredServerInfo: Hashable {
        let name: String
        let serverURL: URL
    }

    private let logger: Logger

    private(set) var preConfiguredServersMap: [String /* URL string */ : String /* name */]

    init(logger: Logger) {
        self.logger = logger

        let preConfiguredServersString = UserDefaults.standard.string(forKey: UserDefaultsKeys.preConfiguredServersKey.rawValue) ?? ""
        if !preConfiguredServersString.isEmpty {
            logger.log("PreConfiguredServersManager.init: preConfiguredServersString = '\(preConfiguredServersString)'")
        }

        self.preConfiguredServersMap = Self.parseServersString(preConfiguredServersString, logger: self.logger)
    }

    static func parseServersString(_ string: String, logger: Logger) -> [String:String] {
        let serverStrings = string.split(separator: ",")
        var serversMap: [String:String] = [:]
        for serverString in serverStrings {
            if let eqPosition = serverString.firstIndex(of: "=") {
                let name = String(serverString[..<eqPosition])
                if let nextPosition = serverString.index(eqPosition, offsetBy: 1, limitedBy: serverString.endIndex) {
                    let urlString = String(serverString[nextPosition...])
                    if let url = URL(string: urlString), url.scheme == "https" {
                        serversMap[url.absoluteString] = name
                    } else {
                        logger.log("PreConfiguredServersManager.parseServersString: Ignoring invalid pre-configured server URL '\(urlString)'")
                    }
                }
            } else {
                let urlString = String(serverString)
                if let url = URL(string: urlString), url.scheme == "https" {
                    serversMap[url.absoluteString] = ""
                } else {
                    logger.log("PreConfiguredServersManager.parseServersString: Ignoring invalid pre-configured server URL '\(urlString)'")
                }
            }
        }
        return serversMap
    }
}
