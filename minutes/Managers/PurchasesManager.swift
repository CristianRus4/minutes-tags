//
//  PurchasesManager.swift
//  minutes
//
//  Created by Brian Schachter on 5/6/25.
//

import Foundation
import SwiftUI
import RevenueCat
import UserNotifications

class PurchasesManager: ObservableObject {
    
    static let shared = PurchasesManager()
    
    // Dynamic paywall configuration with default
    @Published var paywallConfiguration: DynamicPaywallConfiguration = PurchasesManager.defaultPaywallConfiguration
    @Published var isLoadingPaywall = false
    @Published var paywallError: Error?
    @Published var hasLoadedOfferingsAndPaywall = false
    
    @Published var failedToSyncPurchases: Bool? = nil // useful if RevenueCat API is down
    
    @Published var monthlyPackage: Package?
    @Published var yearlyPackage: Package?
    
    @Published var freeNotesLimit: Int = 1
    @Published var showPaywallAfterSignIn: Bool = true
    @Published var numberOfNotesCreated: Int? = nil
    @Published var userHasExceededFreeLimit: Bool = false
    @Published var isUnlimited: Bool? = nil
    @Published var hasLoadedCustomerInfo = false
    
    var monthlyPrice: String? {
        return monthlyPackage?.storeProduct.localizedPriceString
    }
    
    var yearlyPrice: String? {
        return yearlyPackage?.storeProduct.localizedPriceString
    }
    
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
    
    // New dynamic configuration method
    func getOfferingsAndConfigurePaywall(completion: (() -> Void)? = nil) {
        
        DispatchQueue.main.async {
            self.isLoadingPaywall = true
            self.paywallError = nil
        }
        
        // NOTE: wer're doing all this stuff on a background thread as an attempt to avoid freezing / hangs which started after building with Xcode 26 for iOS 26
        DispatchQueue.global(qos: .background).async {
            Purchases.shared.getOfferings { [weak self] offerings, error in
                guard let self = self else { return }
                
                DispatchQueue.main.async {
                    
                    if let error = error {
                        self.paywallError = error
                        self.isLoadingPaywall = false
                        self.configureNoTrialPaywall()
                        completion?()
                        return
                    }
                    
                    guard let currentOffering = offerings?.current else {
                        self.configureNoTrialPaywall()
                        self.isLoadingPaywall = false
                        completion?()
                        return
                    }
                    
                    // Extract packages
                    let packages = currentOffering.availablePackages
                    let monthlyPackage = packages.first { $0.packageType == .monthly }
                    let yearlyPackage = packages.first { $0.packageType == .annual }
                    
                    // Extract trial info from packages
                    let trialInfo = TrialInfoExtractor.extractTrialInfo(from: packages)
                    
                    // Extract metadata
                    let freeNotesLimit = currentOffering.metadata["freeNotesLimit"] as? Int ?? 1
                    self.freeNotesLimit = freeNotesLimit
                    
                    let showPaywallAfterSignIn = currentOffering.metadata["showPaywallAfterSignIn"] as? Bool ?? true
                    self.showPaywallAfterSignIn = showPaywallAfterSignIn
                    
                    DispatchQueue.global(qos: .background).async {
                        
                        // Check trial eligibility
                        self.checkTrialEligibility(for: packages) { isEligible in
                            DispatchQueue.main.async {
                                let effectiveTrialInfo = isEligible ? trialInfo : nil
                                
                                // Determine style using resolver
                                let style = PaywallStyleResolver.resolveStyle(
                                    offering: currentOffering,
                                    trialInfo: effectiveTrialInfo,
                                    isEligibleForTrial: isEligible
                                )
                                
                                // Create configuration
                                self.paywallConfiguration = DynamicPaywallConfiguration(
                                    trialInfo: effectiveTrialInfo,
                                    monthlyPackage: monthlyPackage,
                                    yearlyPackage: yearlyPackage,
                                    style: style,
                                    offeringMetadata: currentOffering.metadata,
                                    freeNotesLimit: freeNotesLimit,
                                    showPaywallAfterSignIn: showPaywallAfterSignIn
                                )
                                
                                
                                self.monthlyPackage = monthlyPackage
                                self.yearlyPackage = yearlyPackage
                                
                                self.isLoadingPaywall = false
                                self.hasLoadedOfferingsAndPaywall = true
                                completion?()
                            }
                        }
                    }
                }
            }

        }
        
    }
    

    func syncPurchasesIfNeeded(forceSync: Bool = false) async throws -> CustomerInfo? {
        // we sync purchases to essentially do "proactive" restore purchases
        let defaults = UserDefaults.standard
        let lastSyncKey = "lastSyncedPurchasesDate"
        let now = Date()
        
        // commenting this out for now because the logic was flawed when RevenueCat API was down
//        var syncedWithinPast24Hours = false
//        if let lastSync = defaults.object(forKey: lastSyncKey) as? Date {
//            let hoursSinceLastSync = now.timeIntervalSince(lastSync) / 3600
//            if hoursSinceLastSync < 24 {
//                // Already synced within the past 24 hours
//                syncedWithinPast24Hours = true
//            }
//        }
        
//        if syncedWithinPast24Hours && forceSync == false && failedToSyncPurchases != true {
//            return nil
//        }
            
        do {
            // Not synced today — do it now
            let customerInfo = try await Purchases.shared.syncPurchases()
            
            DispatchQueue.main.async {
                self.failedToSyncPurchases = false
            }
            
            // Update the last synced date
            defaults.set(now, forKey: lastSyncKey)
            
            let _ = setAndReturnUnlimitedStatus(customerInfo: customerInfo)
            
            return customerInfo
        } catch {
            
            DispatchQueue.main.async {
                self.failedToSyncPurchases = true
            }
            
            throw error
        }
    }
    
    func checkIfUnlimited(completion: @escaping (Bool?) -> Void) {
        if !Purchases.isConfigured {
            completion(nil)
            return
        } // this code will crash if purchases haven't been configured
        
        if failedToSyncPurchases == true { // RevenueCat must be down, proceed with unknown status
            completion(nil)
            return
        }
        
        Purchases.shared.getCustomerInfo { (customerInfo, error) in
            if let customerInfo = customerInfo {
                let isUnlimited = self.setAndReturnUnlimitedStatus(customerInfo: customerInfo)
                completion(isUnlimited)
            } else {
                completion(nil)
            }
        }
    }
    
    func setAndReturnUnlimitedStatus(customerInfo: CustomerInfo) -> Bool {
        var isUnlimited: Bool = false
        if let isActive = customerInfo.entitlements["unlimited"]?.isActive, isActive == true {
            isUnlimited = true
        } else {
            isUnlimited = false
        }
        
        withAnimation {
            DispatchQueue.main.async {
                self.isUnlimited = isUnlimited
                self.hasLoadedCustomerInfo = true
            }
        }
        
        return isUnlimited
    }
    
    func checkIfUserExceededFreeLimit(userID: String, completion: @escaping (Bool) -> Void) {
        DispatchQueue.main.async {
            StorageManager.checkHowManyNotesUserHasCreated(
                userID: userID,
                completion: { notes in
                    
                    self.numberOfNotesCreated = notes
                    
                    if notes < self.freeNotesLimit {
                        self.userHasExceededFreeLimit = false
                    } else {
                        self.userHasExceededFreeLimit = true
                    }
                    
                    completion(self.userHasExceededFreeLimit)
                }
            )
        }
    }
    
    func resetDataAfterSignOut() {
        freeNotesLimit = 1
        numberOfNotesCreated = nil
        userHasExceededFreeLimit = false
        isUnlimited = nil
    }
    
    // MARK: - Private Helper Methods
    
    private func checkTrialEligibility(
        for packages: [Package],
        completion: @escaping (Bool) -> Void
    ) {
        let productIds = packages.compactMap { $0.storeProduct.productIdentifier }
        
        guard !productIds.isEmpty else {
            completion(false)
            return
        }
        
        Purchases.shared.checkTrialOrIntroDiscountEligibility(
            productIdentifiers: Set(productIds).sorted()
        ) { eligibilityDict in
            let isEligible = eligibilityDict.values.contains { $0.status == .eligible }
            completion(isEligible)
        }
    }
    
    private func configureNoTrialPaywall() {
        let style = PaywallStyle(
            showReminder: false,
            layout: .featureList,
            paywallType: .noTrial,
            primaryButtonTitle: "Upgrade",
            headerTitle: "Get unlimited minutes",
            headerSubtitle: "Perfect notes you can trust, without lifting a finger. Powered by Minutes AI."
        )
        
        self.paywallConfiguration = DynamicPaywallConfiguration(
            trialInfo: nil,
            monthlyPackage: nil,
            yearlyPackage: nil,
            style: style,
            offeringMetadata: [:],
            freeNotesLimit: 1,
            showPaywallAfterSignIn: true
        )
    }
    
    // Default paywall configuration
    static let defaultPaywallConfiguration = DynamicPaywallConfiguration(
        trialInfo: nil,
        monthlyPackage: nil,
        yearlyPackage: nil,
        style: PaywallStyle(
            showReminder: false,
            layout: .featureList,
            paywallType: .noTrial,
            primaryButtonTitle: "Upgrade",
            headerTitle: "Get unlimited minutes",
            headerSubtitle: "Perfect notes you can trust, without lifting a finger. Powered by Minutes AI."
        ),
        offeringMetadata: [:],
        freeNotesLimit: 1,
        showPaywallAfterSignIn: true
    )
}

// MARK: TrialNotificationScheduler


extension PurchasesManager {
    
    class TrialNotificationScheduler {
        
        // Schedule a reminder notification for the trial
        static func scheduleReminder(
            for trialInfo: TrialInfo,
            completion: @escaping (Bool) -> Void
        ) {
            // Calculate when to send the reminder
            guard let reminderDays = calculateReminderTiming(trialInfo) else {
                completion(false)
                return
            }
            
            // Create notification content
            let content = UNMutableNotificationContent()
            content.title = "Trial ending soon"
            content.body = getReminderBody(trialInfo, reminderDays: reminderDays)
            content.sound = .default
            
            // Calculate trigger time
            let triggerInterval = TimeInterval(reminderDays * 24 * 60 * 60)
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: triggerInterval,
                repeats: false
            )
            
            // Create request
            let request = UNNotificationRequest(
                identifier: "trialReminder",
                content: content,
                trigger: trigger
            )
            
            // Schedule notification
            UNUserNotificationCenter.current().add(request) { error in
                if let error = error {
                    print("Error scheduling trial reminder: \(error)")
                    completion(false)
                } else {
                    print("Successfully scheduled trial reminder for \(reminderDays) days from now")
                    completion(true)
                }
            }
        }
        
        // Calculate when to send the reminder based on trial duration
        private static func calculateReminderTiming(_ trialInfo: TrialInfo) -> Int? {
            // Use the built-in calculation from TrialInfo
            return trialInfo.reminderDaysBefore
        }
        
        // Generate appropriate reminder message
        private static func getReminderBody(
            _ trialInfo: TrialInfo,
            reminderDays: Int
        ) -> String {
            let totalDays = convertToDays(trialInfo)
            let daysLeft = totalDays - reminderDays
            
            if daysLeft == 1 {
                return "You have 1 day left of your free trial. Cancel anytime in Settings > Subscriptions."
            } else {
                return "You have \(daysLeft) days left of your free trial. Cancel anytime in Settings > Subscriptions."
            }
        }
        
        // Convert trial duration to days
        private static func convertToDays(_ trialInfo: TrialInfo) -> Int {
            switch trialInfo.unit {
            case .day:
                return trialInfo.duration
            case .week:
                return trialInfo.duration * 7
            case .month:
                return trialInfo.duration * 30  // Approximation
            case .year:
                return trialInfo.duration * 365  // Approximation
            @unknown default:
                return trialInfo.duration
            }
        }
        
        // Check if notifications are enabled
        static func checkNotificationPermission(completion: @escaping (Bool) -> Void) {
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                DispatchQueue.main.async {
                    completion(settings.authorizationStatus == .authorized)
                }
            }
        }
        
        // Schedule reminder with permission check
        static func scheduleReminderWithPermissionCheck(
            for trialInfo: TrialInfo,
            completion: @escaping (Bool) -> Void
        ) {
            checkNotificationPermission { isAuthorized in
                if isAuthorized {
                    scheduleReminder(for: trialInfo, completion: completion)
                } else {
                    completion(false)
                }
            }
        }
        
        // Cancel any existing trial reminders
        static func cancelTrialReminders() {
            UNUserNotificationCenter.current().removePendingNotificationRequests(
                withIdentifiers: ["trialReminder"]
            )
        }
    }

}


//MARK: PaywallStyleResolver
extension PurchasesManager {
    class PaywallStyleResolver {
        
        // Resolve the paywall style based on offering and trial information
        static func resolveStyle(
            offering: Offering?,
            trialInfo: TrialInfo?,
            isEligibleForTrial: Bool
        ) -> PaywallStyle {
            // Extract metadata
            let metadata = offering?.metadata ?? [:]
            
            // Check if reminder should be shown
            let showReminder = metadata["showReminder"] as? Bool ?? false
            
            // Determine layout type
            let layout = determineLayout(metadata: metadata, showReminder: showReminder, isEligibleForTrial: isEligibleForTrial)
            
            // Determine button and header text based on trial eligibility
            let texts = determineTexts(trialInfo: trialInfo, isEligibleForTrial: isEligibleForTrial)
            
            // Determine paywall type
            let paywallType: PaywallType = (trialInfo != nil && isEligibleForTrial) ? .trial : .noTrial
            
            return PaywallStyle(
                showReminder: showReminder,
                layout: layout,
                paywallType: paywallType,
                primaryButtonTitle: texts.buttonTitle,
                headerTitle: texts.headerTitle,
                headerSubtitle: texts.headerSubtitle
            )
        }
        
        // Determine which layout to use
        private static func determineLayout(
            metadata: [String: Any],
            showReminder: Bool,isEligibleForTrial: Bool
        ) -> PaywallLayout {
            // if not eligible for trial then always show featureList
            if !isEligibleForTrial {
                return .featureList
            }
            
            // Check if layout is explicitly specified in metadata
            if let layoutType = metadata["layoutType"] as? String {
                switch layoutType.lowercased() {
                case "timeline":
                    return .timeline
                case "featurelist", "features":
                    return .featureList
                default:
                    break
                }
            }
            
            // Default behavior: use timeline for reminder paywalls
            if showReminder {
                return .timeline
            }
            
            // Default to feature list for non-reminder paywalls
            return .featureList
        }
        
        // Determine text content based on trial information
        private static func determineTexts(
            trialInfo: TrialInfo?,
            isEligibleForTrial: Bool
        ) -> (buttonTitle: String, headerTitle: String, headerSubtitle: String) {
            
            if let trialInfo = trialInfo, isEligibleForTrial {
                // User is eligible for a trial
                return (
                    buttonTitle: "Start free trial",
                    headerTitle: "Try \(trialInfo.formattedDuration) free",
                    headerSubtitle: "Perfect notes you can trust, without lifting a finger. Powered by Minutes AI."
                )
            } else {
                // No trial available or user is not eligible
                return (
                    buttonTitle: "Upgrade",
                    headerTitle: "Get unlimited minutes",
                    headerSubtitle: "Perfect notes you can trust, without lifting a finger. Powered by Minutes AI."
                )
            }
        }
        
        // Check if the offering indicates a specific paywall variant
        static func shouldUseReminderFeature(offering: Offering?) -> Bool {
            guard let metadata = offering?.metadata else { return false }
            return metadata["showReminder"] as? Bool ?? false
        }
        
        // Extract custom feature list from metadata if available
        static func extractCustomFeatures(from offering: Offering?) -> [(String, String)]? {
            guard let metadata = offering?.metadata,
                  let features = metadata["features"] as? [[String: String]] else {
                return nil
            }
            
            return features.compactMap { feature in
                guard let icon = feature["icon"],
                      let text = feature["text"] else {
                    return nil
                }
                return (icon, text)
            }
        }
        
        // Default feature list if none provided
        static var defaultFeatures: [(String, String)] {
            return [
                ("infinity", "**Unlimited** AI note-taking minutes"),
                ("video.fill", "**File Uploads** to AI notes"),
                ("play.rectangle.fill", "**Youtube Videos** to AI notes"),
                ("message.fill", "**Chat** with notes, audio, and videos"),
                ("bolt.fill", "**Priority access** to top-tier AI models")
            ]
        }
    }

}


// MARK: TrialInfoExtractor
extension PurchasesManager {
    class TrialInfoExtractor {
        
        // Extract trial information from a RevenueCat Package
        static func extractTrialInfo(from package: Package) -> TrialInfo? {
            // Get the introductory discount (trial offer)
            guard let discount = package.storeProduct.introductoryDiscount else {
                return nil
            }
            
            // Only process free trials
            guard discount.paymentMode == .freeTrial else {
                return nil
            }
            
            // Extract the subscription period
            let period = discount.subscriptionPeriod
            
            return TrialInfo(
                duration: period.value,
                unit: period.unit,
                paymentMode: discount.paymentMode
            )
        }
        
        // Extract trial info from an array of packages (returns first found)
        static func extractTrialInfo(from packages: [Package]) -> TrialInfo? {
            for package in packages {
                if let trialInfo = extractTrialInfo(from: package) {
                    return trialInfo
                }
            }
            return nil
        }
        
        // Check if any package in the array has a trial
        static func hasTrialOffer(in packages: [Package]) -> Bool {
            return packages.contains { package in
                package.storeProduct.introductoryDiscount?.paymentMode == .freeTrial
            }
        }
        
        // Format price string with trial information
        static func formatPriceWithTrial(_ price: String?, trialInfo: TrialInfo?) -> String {
            guard let price = price else { return "" }
            
            if let trialInfo = trialInfo {
                return "\(trialInfo.formattedDuration) free, \(price)"
            } else {
                return price
            }
        }
    }

    
}
