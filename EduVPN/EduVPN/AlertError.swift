//
//  AlertError.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

enum AlertError: LocalizedError {
    case appError(String)
    case eduVPNCommonError(EduVPNCommonError)

    var errorDescription: String? {
        switch self {
            case .appError: return "App Error"
            case .eduVPNCommonError(let error):
                switch error {
                    case .libeduvpncommonError:
                        return "Common Lib Error"
                    default:
                        return "Common Lib Usage Error"
                }
        }
    }

    var failureReason: String? {
        switch self {
            case .appError(let reason):
                return reason
            case .eduVPNCommonError(let error):
                return error.localizedDescription
        }
    }
}
