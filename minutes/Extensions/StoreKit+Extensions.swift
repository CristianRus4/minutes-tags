//
//  StoreKit+Extensions.swift
//  minutes
//
//  Created by Ryan Du on 7/14/25.
//

import Foundation
import RevenueCat

extension SubscriptionPeriod.Unit {
    // Helper to get localized string for the unit
    var localizedString: String {
        switch self {
        case .day:
            return "day"
        case .week:
            return "week"
        case .month:
            return "month"
        case .year:
            return "year"
        @unknown default:
            return String(describing: self)
        }
    }
    
    
    var localizedPluralString: String {
        switch self {
        case .day:
            return "days"
        case .week:
            return "weeks"
        case .month:
            return "months"
        case .year:
            return "years"
        @unknown default:
            return String(describing: self) + "s"
        }
    }
}
