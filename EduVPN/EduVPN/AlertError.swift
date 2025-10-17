//
//  AlertError.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

import EduVPNCommon
import SwiftUI

enum AlertError: LocalizedError, Equatable {
    case appError(String)
    case eduVPNCommonError(EduVPNCommonError)

    var errorDescription: String? { "Error" }

    var sourceString: String {
        switch self {
            case .appError: return ""
            case .eduVPNCommonError(let error):
                switch error {
                    case .libeduvpncommonError:
                        return "(Source: Common Lib)"
                    default:
                        return "(Source: Common Lib Usage)"
                }
        }
    }

    var shouldShowToUser: Bool {
        switch self {
            case .eduVPNCommonError(let error):
                return !error.isIgnorable
            default:
                return true
        }
    }

    var failureReason: String? {
        switch self {
            case .appError(let reason):
                return reason
            case .eduVPNCommonError(let error):
                return error.localizedErrorMessage
        }
    }

    init (_ error: Error) {
        if let eduVPNCommonError = error as? EduVPNCommonError {
            self = .eduVPNCommonError(eduVPNCommonError)
        } else {
            self = .appError(String(describing: error))
        }
    }
}

extension View {
    nonisolated public func alert<E>(isPresented: Binding<Bool>, error: E?) -> some View where E : LocalizedError {
        return alert(
            isPresented: isPresented,
            error: error,
            actions: { _ in },
            message: { error in Text(error.failureReason ?? "Unknown error") })
    }
}
