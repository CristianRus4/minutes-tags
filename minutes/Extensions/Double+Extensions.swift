//
//  Double+Extensions.swift
//  minutes
//
//  Created by Brian Schachter on 12/21/24.
//

import Foundation

extension Double {
    func millisecondsToFormattedString() -> String {
        let totalSeconds = self / 1000.0
        let hours = Int(totalSeconds / 3600.0)
        let minutes = Int((totalSeconds.truncatingRemainder(dividingBy: 3600)) / 60.0)
        let seconds = Int(totalSeconds.truncatingRemainder(dividingBy: 60))
        
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%02d:%02d", minutes, seconds)
        }
    }
}
