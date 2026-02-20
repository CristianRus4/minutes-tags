//
//  utils.swift
//  minutes
//
//  Created by Derrick Cai on 6/11/24.
//

import Foundation
import UIKit
import StoreKit

var isiOSAppOnMac = ProcessInfo.processInfo.isiOSAppOnMac // iOS app is running on Mac

func formatDuration(seconds: Int) -> String {
       let minutes = seconds / 60
       let remainingSeconds = seconds % 60
       return "\(minutes) min, \(remainingSeconds) sec"
}

func requestReview() {
    if #available(iOS 14.0, *) {
        if let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene {
            SKStoreReviewController.requestReview(in: scene)
        }
    } else {
        // Fallback on earlier versions
        SKStoreReviewController.requestReview()
    }
}

func requestWrittenReview() {
    guard let writeReviewURL = URL(string: "https://apps.apple.com/app/idYOUR_APP_ID?action=write-review")
    else {
        print("Invalid URL")
        return
    }
    
    UIApplication.shared.open(writeReviewURL, options: [:], completionHandler: nil)
}

enum HapticFeedback {
    case selection    // For primary selection actions
    case action      // For general UI actions
    case success     // For successful operations
    case warning     // For warning actions
    case error       // For error states
    
    fileprivate var style: UIImpactFeedbackGenerator.FeedbackStyle {
        switch self {
        case .selection:
            return .medium
        case .action:
            return .light
        case .success:
            return .rigid
        case .warning:
            return .heavy
        case .error:
            return .heavy
        }
    }
}

struct HapticManager {
    static func feedback(_ feedback: HapticFeedback, prepare: Bool = false) {
        let generator = UIImpactFeedbackGenerator(style: feedback.style)
        if prepare {
            generator.prepare()
        }
        generator.impactOccurred()
    }
    
    static func notification(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(type)
    }
}
