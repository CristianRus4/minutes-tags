//
//  PaywallModels.swift
//  minutes
//
//  Created by Ryan Du on 7/14/25.
//

import Foundation
import RevenueCat
import StoreKit

// MARK: - Trial Information
struct TrialInfo {
    let duration: Int
    let unit: RevenueCat.SubscriptionPeriod.Unit
    let paymentMode: StoreProductDiscount.PaymentMode
    
    // Computed property for formatted duration
    var formattedDuration: String {
        switch unit {
        case .day:
            return duration == 1 ? "1 day" : "\(duration) days"
        case .week:
            return duration == 1 ? "1 week" : "\(duration) weeks"
        case .month:
            return duration == 1 ? "1 month" : "\(duration) months"
        case .year:
            return duration == 1 ? "1 year" : "\(duration) years"
        @unknown default:
            return "\(duration) \(unit)"
        }
    }
    
    // Calculate when to send reminder notification
    var reminderDaysBefore: Int? {
        let totalDays = convertToDays()
        
        switch totalDays {
        case 3:
            return 2  // Remind 1 day before
        case 7:
            return 5  // Remind 2 days before
        case 14:
            return 12 // Remind 2 days before
        default:
            // For other durations, remind 2 days before if possible
            return totalDays > 2 ? totalDays - 2 : nil
        }
    }
    
    // Helper to convert any duration to days
    private func convertToDays() -> Int {
        switch unit {
        case .day:
            return duration
        case .week:
            return duration * 7
        case .month:
            return duration * 30  // Approximation
        case .year:
            return duration * 365  // Approximation
        @unknown default:
            return duration
        }
    }
}

// MARK: - Layout Configuration
enum PaywallLayout {
    case featureList
    case timeline
}

// MARK: - Paywall Type
enum PaywallType {
    case trial
    case noTrial
}

// MARK: - Visual Style Configuration
struct PaywallStyle {
    let showReminder: Bool
    let layout: PaywallLayout
    let paywallType: PaywallType
    let primaryButtonTitle: String
    let headerTitle: String
    let headerSubtitle: String
    
    // Plan selection text
    var planSelectionText: String {
        switch paywallType {
        case .trial:
            return "Choose a plan for after your trial. Cancel anytime."
        case .noTrial:
            return "Choose a plan that works for you. Cancel anytime."
        }
    }
}

// MARK: - Complete Paywall Configuration
struct DynamicPaywallConfiguration {
    let trialInfo: TrialInfo?
    let monthlyPackage: Package?
    let yearlyPackage: Package?
    let style: PaywallStyle
    let offeringMetadata: [String: Any]
    let freeNotesLimit: Int
    let showPaywallAfterSignIn: Bool
    
    // Helper to get price strings
    var monthlyPrice: String? {
        return monthlyPackage?.storeProduct.localizedPriceString
    }
    
    var yearlyPrice: String? {
        return yearlyPackage?.storeProduct.localizedPriceString
    }
    
    // Calculate savings percentage
    var savingsOnYearlyOption: String? {
        guard
            let monthlyPackage = monthlyPackage,
            let yearlyPackage = yearlyPackage
        else {
            return nil
        }
        
        let monthlyPrice = monthlyPackage.storeProduct.price as NSDecimalNumber
        let yearlyPrice = yearlyPackage.storeProduct.price as NSDecimalNumber
        
        let totalMonthlyCostForYear = monthlyPrice.multiplying(by: 12)
        let savings = totalMonthlyCostForYear.subtracting(yearlyPrice)
        
        guard savings.compare(NSDecimalNumber.zero) == .orderedDescending else {
            return nil
        }
        
        let percentage = savings.dividing(by: totalMonthlyCostForYear).multiplying(by: 100)
        let rounded = NSDecimalNumber(value: round(percentage.doubleValue))
        
        return "Save \(rounded)%"
    }
}

// MARK: - Plan Selection
enum Plan {
    case monthly
    case yearly
}
