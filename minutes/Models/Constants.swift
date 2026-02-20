//
//  Constants.swift
//  minutes
//
//  Created by Brian Schachter on 5/28/25.
//

import Foundation

class Constants: NSObject {
    
    // MARK: - User Defaults Keys
    
    static let hasShownCriticalUpdateAlertKey = "hasShownCriticalUpdateAlert"
    static let hasShownMacAppIsBetterAlertKey = "hasShownMacAppIsBetterAlert"
    
    static let appStoreID = "6504206467"
    static let writeAReviewURL = URL(string: "https://apps.apple.com/app/id\(appStoreID)?action=write-review")!
    static let appStoreURL = URL(string: "https://apps.apple.com/app/id\(appStoreID)")!
    static let shareTheAppURL = URL(string: "https://myminutes.ai/?utm_source=ios_app&utm_medium=app&utm_campaign=internal_referral")!
    
    static let transcriptionFailedHeaderText = "⚠️ Transcription failed"
    static let noteGenerationFailedHeaderText = "⚠️ Note Generation Failed"
}
