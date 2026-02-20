//
//  DynamicPaywallView.swift
//  minutes
//
//  Created by Ryan Du on 7/14/25.
//

import SwiftUI
import RevenueCat
import PostHog
import FirebaseAuth
import AppsFlyerLib

struct DynamicPaywallView: View {
    let configuration: DynamicPaywallConfiguration
    
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var purchasesManager = PurchasesManager.shared
    
    @State private var selectedPlan: Plan? = nil
    @State private var showErrorAlert = false
    @State private var errorText = "An error occurred"
    @State private var showNotificationAccessAlert = false
    @State private var showLoadingIndicatorWhilePurchasing: Bool = false
    
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack {
                    // Header section
                    headerSection
                    
                    // Dynamic content based on layout
                    Group {
                        switch configuration.style.layout {
                        case .featureList:
                            FeatureListView(
                                features: PurchasesManager.PaywallStyleResolver.extractCustomFeatures(from: nil)
                                ?? PurchasesManager.PaywallStyleResolver.defaultFeatures
                            )
                        case .timeline:
                            TrialTimelineView(
                                trialInfo: configuration.trialInfo,
                                showReminder: configuration.style.showReminder
                            )
                        }
                    }
                    .padding(.top, 10)
                    
                    Spacer()
                    
                    // Footer with plan selection and purchase button
                    footerSection
                }
                .frame(minHeight: geometry.size.height) // prevents collapsing on tall screens
                .padding(.horizontal, 20)
            }
            .onAppear {
                configureInitialState()
                trackPaywallOpened()
            }
            .alert(isPresented: $showErrorAlert) {
                Alert(
                    title: Text("Error"),
                    message: Text(errorText),
                    dismissButton: .default(Text("Dismiss"))
                )
            }
            .alert(isPresented: $showNotificationAccessAlert) {
                notificationAccessAlert()
            }
        }
    }
    
    // MARK: - View Components
    
    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading) {
                HStack {
                    HStack{
                        Image("Logo")
                            .resizable()
                            .frame(width: 20, height: 20)
                        
                        Text("minutes")
                            .fontWeight(.bold)
                            .foregroundColor(.black)
                    }
                    Spacer()
                    Button {
                        HapticManager.feedback(.action)
                        PostHogSDK.shared.capture("paywall_closed")
                        dismissView()
                    } label: {
                        Image(systemName: "xmark")
                            .opacity(0.8)
                            .foregroundStyle(.black)
                            .font(.caption)
                    }
                }
                
                Text(configuration.style.headerTitle)
                    .font(.title)
                    .fontWeight(.bold)
                    .foregroundColor(Color(.black))
                    .padding(.top, 10)
                
                Text(configuration.style.headerSubtitle)
                    .font(.body)
                    .padding(.top, 3)
                
               
            }
            
            Spacer()
        }
        .padding(.top)
    }
    
    private var footerSection: some View {
        ZStack {
            VStack {
                HStack {
                    Text(configuration.style.planSelectionText)
                        .font(.caption)
                        .fontWeight(.semibold)
                    Spacer()
                }
                
                // Plan selection
                DynamicPlanSelectionView(
                    selectedPlan: $selectedPlan,
                    configuration: configuration
                )
                
                // Purchase button
                RoundWidePrimaryButton(
                    title: configuration.style.primaryButtonTitle,
                    backgroundColor: .blue
                ) {
                    handlePurchase()
                }
                .padding(.bottom, 5)
                
                // Terms and restore
                HStack {
                    Link("Terms of Use", destination: URL(string: "https://legal.myminutes.ai/terms-of-use")!)
                        .font(.caption)
                    
                    Spacer()
                    
                    Button {
                        restorePurchases()
                    } label: {
                        Text("Restore Purchase")
                            .font(.caption)
                    }
                    
                    Spacer()
                    
                    Link("Privacy Policy", destination: URL(string: "https://legal.myminutes.ai/privacy-policy")!)
                        .font(.caption)
                }
                .padding(.horizontal)
                .foregroundStyle(.gray)
            }
            .opacity(showLoadingIndicatorWhilePurchasing ? 0 : 1) // hide footer section when purchasing
            
            if showLoadingIndicatorWhilePurchasing {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle())
                    .scaleEffect(1.5)
                    .padding()
            }
        }
    }
    
    // MARK: - Helper Methods
    
    private func configureInitialState() {
        // Select yearly plan by default if available, otherwise monthly
        if configuration.yearlyPackage != nil {
            selectedPlan = .yearly
        } else if configuration.monthlyPackage != nil {
            selectedPlan = .monthly
        } else {
            selectedPlan = nil
            PostHogSDK.shared.capture("paywall_opened_but_no_packages")
        }
    }
    
    private func trackPaywallOpened() {
        let eventName = configuration.trialInfo != nil 
            ? "free_trial_paywall_opened" 
            : "paywall_opened"
        PostHogSDK.shared.capture(eventName, properties: [
            "trial_duration": configuration.trialInfo?.formattedDuration ?? "none",
            "layout": String(describing: configuration.style.layout),
            "show_reminder": configuration.style.showReminder
        ])
    }
    
    private func handlePurchase() {
        var package: Package? = nil
        
        if selectedPlan == .monthly {
            package = configuration.monthlyPackage
        } else if selectedPlan == .yearly {
            package = configuration.yearlyPackage
        }
        
        guard let package = package else {
            showError("No available plans")
            return
        }
        
        // Track button tap
        let eventName = configuration.trialInfo != nil 
            ? "free_trial_paywall_button_tapped" 
            : "paywall_button_tapped"
        PostHogSDK.shared.capture(eventName)
        
        // Start purchase
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { // show loading indicator after delay so that footer doesn't disappear immediately while waiting for payment sheet to be shown
            showLoadingIndicatorWhilePurchasing = true
        }
        Purchases.shared.purchase(package: package) { transaction, customerInfo, error, userCancelled in
            if let error = error {
                print(error.localizedDescription)
                HapticManager.notification(.error)
                showError(error.localizedDescription)
                showLoadingIndicatorWhilePurchasing = false
                return
            }
            
            if let customerInfo = customerInfo, purchasesManager.setAndReturnUnlimitedStatus(customerInfo: customerInfo) == true {
                print("Unlimited entitlement granted.")
                handleSuccessfulPurchase()
            }
        }
    }
    
    private func handleSuccessfulPurchase() {
        // Update analytics
        if Auth.auth().currentUser != nil {
            PostHogSDK.shared.identify(
                Auth.auth().currentUser!.uid,
                userProperties: [
                    "email": Auth.auth().currentUser?.email ?? "none",
                    "paidStatus": "unlimited"
                ]
            )
            
            APIManager.updateAccountSubscribedInLoops(
                email: Auth.auth().currentUser?.email ?? "",
                isUnlimited: true
            ) { result in
                switch result {
                case .success(let success):
                    print("Account subscription update success: \(success)")
                case .failure(let error):
                    print("Error updating account subscription: \(error.localizedDescription)")
                }
            }
        }
        
        // Handle reminder scheduling if needed
        if configuration.style.showReminder, let trialInfo = configuration.trialInfo {
            requestNotificationPermission { granted in
                PurchasesManager.TrialNotificationScheduler.scheduleReminderWithPermissionCheck(for: trialInfo) { success in
                    if success {
                        completeSuccessfulPurchase()
                    } else {
                        showNotificationAccessAlert = true
                    }
                }
            }
        } else {
            completeSuccessfulPurchase()
        }
    }
    
    private func completeSuccessfulPurchase() {
        DispatchQueue.main.async {
            showLoadingIndicatorWhilePurchasing = false
            dismissView()
            HapticManager.notification(.success)
            
            let eventName = configuration.trialInfo != nil 
                ? "free_trial_started" 
                : "plan_purchased"
            PostHogSDK.shared.capture(eventName)
        }
    }
    
    private func restorePurchases() {
        Purchases.shared.restorePurchases { customerInfo, error in
            
            if let customerInfo = customerInfo, purchasesManager.setAndReturnUnlimitedStatus(customerInfo: customerInfo) == true {
                print("Restore successful")
                DispatchQueue.main.async {
                    dismissView()
                }
            } else {
                showError("Restore unsuccessful")
            }
        }
    }
    
    private func showError(_ message: String) {
        errorText = message
        showErrorAlert = true
    }
    
    private func dismissView() {
        if !navManager.path.isEmpty {
            navManager.path.removeLast()
        }
        
        // Request notifications permission after dismissing if not reminder paywall
        if !configuration.style.showReminder {
            requestNotificationPermission()
        }
    }
    
    private func notificationAccessAlert() -> Alert {
        Alert(
            title: Text("Enable Notifications"),
            message: Text("Turn on notifications to get a reminder before your trial ends"),
            primaryButton: .default(Text("Open Settings"), action: {
                showNotificationAccessAlert = false
                
                if let trialInfo = configuration.trialInfo {
                    PurchasesManager.TrialNotificationScheduler.scheduleReminder(for: trialInfo) { success in
                        if success {
                            dismissView()
                        } else {
                            showNotificationAccessAlert = true
                        }
                    }
                }
            }),
            secondaryButton: .cancel(Text("Dismiss"), action: {
                dismissView()
            })
        )
    }
}

// MARK: - Plan Selection View
struct DynamicPlanSelectionView: View {
    @Binding var selectedPlan: Plan?
    let configuration: DynamicPaywallConfiguration
    
    var body: some View {
        VStack {
            if let monthlyPrice = configuration.monthlyPrice {
                Button {
                    HapticManager.feedback(.selection)
                    selectedPlan = .monthly
                } label: {
                    let priceText = PurchasesManager.TrialInfoExtractor.formatPriceWithTrial(
                        monthlyPrice + " / month",
                        trialInfo: configuration.trialInfo
                    )
                    PlanOptionView(
                        plan: .monthly,
                        price: priceText,
                        isSelected: selectedPlan == .monthly
                    )
                }
            }
            
            if let yearlyPrice = configuration.yearlyPrice {
                Button {
                    HapticManager.feedback(.selection)
                    selectedPlan = .yearly
                } label: {
                    let priceText = PurchasesManager.TrialInfoExtractor.formatPriceWithTrial(
                        yearlyPrice + " / year",
                        trialInfo: configuration.trialInfo
                    )
                    PlanOptionView(
                        plan: .yearly,
                        price: priceText,
                        savings: configuration.savingsOnYearlyOption,
                        isSelected: selectedPlan == .yearly
                    )
                }
            }
        }
    }
}

#Preview {
    DynamicPaywallView(configuration: DynamicPaywallConfiguration(
        trialInfo: TrialInfo(duration: 7, unit: .day, paymentMode: .freeTrial),
        monthlyPackage: nil,
        yearlyPackage: nil,
        style: PaywallStyle(
            showReminder: false,
            layout: .featureList, paywallType: .trial,
            primaryButtonTitle: "Start free trial",
            headerTitle: "Try 7 days free",
            headerSubtitle: "Perfect notes you can trust"
        ),
        offeringMetadata: [:],
        freeNotesLimit: 1,
        showPaywallAfterSignIn: true
    ))
}
