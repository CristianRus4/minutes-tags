//
//  StartPaywallView.swift
//  slateapp
//
//  Created by Derrick Cai on 6/5/24.
//

import SwiftUI
import RevenueCat
import PostHog
import FirebaseAuth
import AppsFlyerLib

struct PaywallView: View {
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var purchasesManager = PurchasesManager.shared
    
    @State private var showErrorAlert = false
    @State private var errorText = "An error occured"
    @State private var selectedPlan: Plan? = nil
    
    let features = [
        ("infinity", "**Unlimited** AI note-taking minutes"),
        ("video.fill", "**File Uploads** to AI notes"),
        ("play.rectangle.fill", "**Youtube Videos** to AI notes"),
        ("message.fill", "**Chat** with notes, audio, and videos"),
        ("bolt.fill", "**Priority access** to top-tier AI models")
    ]
    
    var body: some View {
        VStack {
            HStack {
                VStack(alignment: .leading) {
                    HStack {
                        HStack{
                            Image("Logo")
                                .resizable()
                                .frame(width: 20, height: 20)
                            
                            Text("minutes")
                            //                    .font(.title)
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
                    
                    Text("Get unlimited minutes")
                        .font(.title)
                        .fontWeight(.bold)
                        .foregroundColor(Color(.black))
                        .padding(.top, 10)
                    
                    Text("Perfect notes you can trust, without lifting a finger. Powered by Minutes AI.")
                        .font(.body)
                        .padding(.top, 3)
                }
                //                .padding(.horizontal)
                
                
                
                Spacer()
                
                
            }
            .padding(.top )
            
            VStack(spacing: 10) {
                ForEach(features, id: \.1) { feature in
                    FeatureRow(imageName: feature.0, text: feature.1)
                }
            }
            .padding(.horizontal, 5)
            .padding(.top, 10)
            
            
            
            
            //            PaywallCarousel()
            
            Spacer()
            
            VStack {
                HStack {
                    Text("Choose a plan that works for you. Cancel anytime.")
                        .font(.caption)
                        .fontWeight(.semibold)
                    Spacer()
                }
                
                let monthlyPrice = purchasesManager.monthlyPrice
                let yearlyPrice = purchasesManager.yearlyPrice
                let savingsOnYearlyOption = purchasesManager.savingsOnYearlyOption
                
                PlanSelectionView(selectedPlan: $selectedPlan, monthlyPrice: monthlyPrice, yearlyPrice: yearlyPrice, savingsOnYearlyOption: savingsOnYearlyOption)
                
                RoundWidePrimaryButton(title: "Upgrade", backgroundColor: .blue) {
                    //action here
                    PostHogSDK.shared.capture("paywall_button_tapped")
                    
                    let package = selectedPlan == .monthly ? purchasesManager.monthlyPackage : purchasesManager.yearlyPackage
                    
                    if let package = package {
                        //start the purchase
                        Purchases.shared.purchase(package: package) { (transaction, customerInfo, error, userCancelled) in
                            
                            if let error = error {
                                print(error.localizedDescription)
                            }
                            if let customerInfo = customerInfo, purchasesManager.setAndReturnUnlimitedStatus(customerInfo: customerInfo) == true {
                                print("Unlimited entitlement granted.")
                                DispatchQueue.main.async {
                                    dismissView()
                                    HapticManager.notification(.success)
                                    PostHogSDK.shared.capture("plan_purchased")
                                }
                                
                                if (Auth.auth().currentUser != nil) {
                                    PostHogSDK.shared.identify(Auth.auth().currentUser!.uid, userProperties: ["email": Auth.auth().currentUser?.email ?? "none", "paidStatus": "unlimited"])
                                    APIManager.updateAccountSubscribedInLoops(email: Auth.auth().currentUser?.email ?? "", isUnlimited: true) { result in
                                        switch result {
                                        case .success(let success):
                                            print("Account subscription update success: \(success)")
                                        case .failure(let error):
                                            print("Error updating account subscription: \(error.localizedDescription)")
                                        }
                                    }
                                }
                            }
                        }
                    } else {
                        showErrorAlert = true
                        errorText = "No available plans"
                    }
                }
                .padding(.bottom, 5)
                .alert(isPresented: $showErrorAlert) {
                    Alert(title: Text("Error"), message: Text(errorText), dismissButton: .default(Text("Dismiss")))
                }
                
                HStack {
                    Link("Terms of Use", destination: URL(string: "https://legal.myminutes.ai/terms-of-use")!)
                        .font(.caption)
                    
                    
                    Spacer()
                    Button {
                        Purchases.shared.restorePurchases { customerInfo, error in
                            if let customerInfo = customerInfo, purchasesManager.setAndReturnUnlimitedStatus(customerInfo: customerInfo) == true {
                                print("Restore successful")
                                dismissView()
                            } else {
                                showErrorAlert = true
                                errorText = "Restore unsuccessful"
                            }
                        }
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
        }
        .padding(.horizontal, 20)
        .onAppear {
            PostHogSDK.shared.capture("paywall_opened")
            
            if purchasesManager.yearlyPackage != nil {
                selectedPlan = .yearly
            } else if purchasesManager.monthlyPackage != nil {
                selectedPlan = .monthly
            } else {
                selectedPlan = nil
                PostHogSDK.shared.capture("paywall_opened_but_no_packages")
            }
        }
    }
    
    private func dismissView() {
        if !navManager.path.isEmpty {
            navManager.path.removeLast()
        }
        
        // request notifications permission after dismissing paywall
        requestNotificationPermission()
    }
}
#Preview {
    PaywallView()
}

struct PlanSelectionView: View {
    @Binding var selectedPlan: Plan?
    var monthlyPrice: String?
    var yearlyPrice: String?
    var savingsOnYearlyOption: String?
    
    var body: some View {
        VStack {
            if let monthlyPrice = monthlyPrice {
                Button {
                    HapticManager.feedback(.selection)
                    selectedPlan = .monthly
                } label: {
                    PlanOptionView(plan: .monthly, price: "\(monthlyPrice) / month", isSelected: selectedPlan == .monthly)
                }
            }
            
            if let yearlyPrice = yearlyPrice {
                Button {
                    HapticManager.feedback(.selection)
                    selectedPlan = .yearly
                    
                } label: {
                    PlanOptionView(plan: .yearly, price: "\(yearlyPrice) / year", savings: savingsOnYearlyOption, isSelected: selectedPlan == .yearly)
                    
                }
            }
        }
    }
}

struct PlanOptionView: View {
    let plan: Plan
    let price: String
    let savings: String?
    let isSelected: Bool
    
    init(plan: Plan, price: String, savings: String? = nil, isSelected: Bool) {
        self.plan = plan
        self.price = price
        self.savings = savings
        self.isSelected = isSelected
    }
    
    var body: some View {
        HStack {
            Text(price)
                .font(.headline)
                .foregroundColor(.black)
            
                .fontWeight(isSelected ? .semibold : .regular)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if let savings = savings {
                Text(savings)
                    .font(.caption)
                    .foregroundColor(.black)
                    .padding(.vertical, 5)
                    .padding(.horizontal, 10)
                    .background(Color.green.opacity(0.5))
                    .cornerRadius(.infinity)
            }
        }
        .padding()
        // .background(isSelected ? Color.blue.opacity(0.1) : Color.clear)
        .cornerRadius(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.blue : Color.gray.opacity(0.3), lineWidth: 1)
        )
    }
}
