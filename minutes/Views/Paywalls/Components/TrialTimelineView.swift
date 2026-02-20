//
//  TrialTimelineView.swift
//  minutes
//
//  Created by Dynamic Paywall System
//

import SwiftUI

struct TrialTimelineView: View {
    let trialInfo: TrialInfo?
    let showReminder: Bool
    
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("How your trial works")
                    .font(.title2)
                    .fontWeight(.bold)
                
                VStack(spacing: 0) {
                    // Today - Start trial
                    TrialStepView(
                        iconName: "checkmark.circle.fill",
                        title: "Today",
                        description: "Unlock unlimited AI notes",
                        showDots: showReminder || trialInfo != nil
                    )
                    
                    // Reminder (if enabled)
                    if showReminder, let trialInfo = trialInfo,
                       let reminderDays = calculateReminderDays(trialInfo) {
                        TrialStepView(
                            iconName: "bell.fill",
                            title: "In \(reminderDays) \(reminderDays == 1 ? "day" : "days")",
                            description: "We'll remind you",
                            showDots: true
                        )
                    }
                    
                    // Trial end
                    if let trialInfo = trialInfo {
                        TrialStepView(
                            iconName: "creditcard.fill",
                            title: "In \(trialInfo.formattedDuration)",
                            description: "You'll be charged (cancel anytime before)",
                            showDots: false
                        )
                    }
                }
            }
            .padding(.horizontal, 10)
        }
    }
    
    private func calculateReminderDays(_ trialInfo: TrialInfo) -> Int? {
        // Calculate when the reminder will be sent
        guard let reminderDaysBefore = trialInfo.reminderDaysBefore else {
            return nil
        }
        
        // Convert trial duration to days for calculation
        let totalDays = convertToDays(trialInfo)
        let reminderDay = totalDays - (totalDays - reminderDaysBefore)
        
        return reminderDay
    }
    
    private func convertToDays(_ trialInfo: TrialInfo) -> Int {
        switch trialInfo.unit {
        case .day:
            return trialInfo.duration
        case .week:
            return trialInfo.duration * 7
        case .month:
            return trialInfo.duration * 30
        case .year:
            return trialInfo.duration * 365
        @unknown default:
            return trialInfo.duration
        }
    }
}

#Preview {
    TrialTimelineView(
        trialInfo: TrialInfo(duration: 7, unit: .day, paymentMode: .freeTrial),
        showReminder: true
    )
}
