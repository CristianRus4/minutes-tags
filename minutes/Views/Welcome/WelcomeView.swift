//
//  WelcomeView.swift
//  slateapp
//
//  Created by Declan Gessel2 on 6/5/24.
//

import SwiftUI
import PostHog
import FirebaseAuth
import RevenueCat

struct WelcomeView: View {
    @ObservedObject private var authStore = AuthStore.shared
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var storageManager = StorageManager.shared
    @ObservedObject private var audioRecorder = AudioRecorder.shared
    @ObservedObject private var remoteConfigManager = RemoteConfigManager.shared
    @ObservedObject private var purchasesManager = PurchasesManager.shared
    
    @ObservedObject var viewModel = WelcomeViewModel()
    
    @State private var showSignInWithAppleMaintenanceAlert = false
    @State private var showAlertForAppUpdateRequiredForSIWA = false
    
    func handleSuccessfulSignIn() {
        //REVENUECAT CUSTOMER CONFIG
        if ((Auth.auth().currentUser) != nil) {
            Purchases.shared.logIn(Auth.auth().currentUser!.uid) { (customerInfo, created, error) in
                
                // customerInfo updated for my_app_user_id
                print("RevenueCat logged in.")
                
                Task {
                    do {
                        if let customerInfo = try await purchasesManager.syncPurchasesIfNeeded(forceSync: true) { // force sync because it's a new log in
                            let isUnlimited = purchasesManager.setAndReturnUnlimitedStatus(customerInfo: customerInfo)
                            goToHomeAfterLoginOrShowPaywall(isUnlimited: isUnlimited)
                        }
                    } catch {
                        print("Error syncing purchases")
                        
                        // don't show paywall... go straight to home page because we're unsure if user is unlimited (because RevenueCat call failed)
                        
                        // use the customer info without synced purchases
                        goToHomeAfterLoginOrShowPaywall(isUnlimited: nil)
                    }
                }
                
                // Call createContactInLoops
                APIManager.createContactInLoops(email: Auth.auth().currentUser?.email ?? "", userId: Auth.auth().currentUser?.uid ?? "") { result in
                    switch result {
                    case .success(let success):
                        print("Contact creation in Loops success: \(success)")
                    case .failure(let error):
                        print("Error creating contact in Loops: \(error.localizedDescription)")
                    }
                }
                
            }
            
        } else {
            // user id is nil, can't sign in
            authStore.stopLoadingIndicator()
        }
    }
    
    private func goToHomeAfterLoginOrShowPaywall(isUnlimited: Bool?) {
        if isUnlimited == true || isUnlimited == nil { // possibly can be nil if RevenueCat call failed
            //take to app
            print("User is unlimited. taking to home.")
            navManager.path.append(ViewType.HomePage)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { // delay so that that buttons don't reappear while Welcome screen is visible
                authStore.stopLoadingIndicator()
            }
            PostHogSDK.shared.identify(Auth.auth().currentUser!.uid,
                                       userProperties: ["email": Auth.auth().currentUser?.email ?? "none", "paidStatus" : "unlimited"])
            
            // request notifications permission immediately — if we're not showing the paywall
            requestNotificationPermission()
        } else {
            //paywall
            print ("user is not unlimited. going to paywall")
            purchasesManager.getOfferingsAndConfigurePaywall {
                navManager.path.append(ViewType.HomePage)
                
                if purchasesManager.showPaywallAfterSignIn {
                    navManager.path.append(ViewType.PaywallView)
                } else {
                    // request notifications permission immediately — if we're not showing the paywall
                    requestNotificationPermission()
                }
                
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { // delay so that that buttons don't reappear while Welcome screen is visible
                    authStore.stopLoadingIndicator()
                }
                PostHogSDK.shared.identify(Auth.auth().currentUser!.uid,
                                           userProperties: ["email": Auth.auth().currentUser?.email ?? "none", "paidStatus" : "free"])
                
            }
        }
    }
    
    let maxWidth: CGFloat = 600
    
    var body: some View {
        GeometryReader { geometry in
            VStack {
                Spacer()
                HStack{
                    Image("Logo")
                        .resizable()
                        .frame(width: 20, height: 20)
                    
                    Text("minutes")
                        .font(UIDevice.current.userInterfaceIdiom == .pad ? .title2 : .body)
                    
                    //                    .font(.title)
                        .fontWeight(.bold)
                        .foregroundColor(.black)
                }
                HStack{
                    
                    Text("Instant notes from audio and video, ")
                        .foregroundColor(.black) + //this
                    Text("done with AI")
                        .foregroundColor(.blue)
                    
                }
                .font(UIDevice.current.userInterfaceIdiom == .pad ? .largeTitle : .title)
                .fontWeight(.bold)
                .padding(.horizontal, 30)
                .multilineTextAlignment(.center)
                .frame(maxWidth: min(geometry.size.width, maxWidth))
                
                
                Spacer()
                
                ZStack {
                    VStack {
                        VStack {
                            // Google Sign In Button
                            Button(action: {
                                HapticManager.feedback(.action, prepare: true)
                                Task {
                                    let success = await viewModel.loginWithGoogle(authStore: self.authStore)
                                    print("success from google on view", success)
                                    if (success) {
                                        handleSuccessfulSignIn()
                                        // Save the current auth provider so that the user can be reminded which option they chose next time they log in
                                        UserDefaults.standard.set(LogInProvider.google.rawValue, forKey: LogInProvider.lastUsedLoginProviderKey)
                                    } else {
                                        HapticManager.notification(.error)
                                        authStore.stopLoadingIndicator() // failed to sign in with Google
                                    }
                                }
                                PostHogSDK.shared.capture("google_sign_in_button_tapped")
                            }) {
                                HStack(spacing: 6) {
                                    Image("GoogleLogo")
                                        .resizable()
                                        .frame(width: 15, height: 15)
                                    Text("Sign in with Google")
                                        .foregroundColor(.black)
                                        .font(.system(size: 21))
                                        .fontWeight(.medium)
                                }
                            }
                            .frame(maxWidth: min(geometry.size.width, maxWidth), maxHeight: 55)
                            .background(
                                RoundedRectangle(cornerRadius: .infinity)
                                    .stroke(Color.gray, lineWidth: 2)
                            )
                            .cornerRadius(.infinity)
                            
                            SignInWithAppleButton()
                                .frame(maxWidth: min(geometry.size.width, maxWidth), maxHeight: 55)
                                .cornerRadius(.infinity)
                                .onTapGesture {
                                    HapticManager.feedback(.action, prepare: true)
#if DEBUG
                                    // NOTE: we allow login ALWAYS in debug mode — so that I can test the process
                                    attemptAppleLogin()
#else
                                    if remoteConfigManager.siwaMaintenance == true {
                                        // show maintenance alert because "Sign in with Apple" is currently undergoing maintenance
                                        showSignInWithAppleMaintenanceAlert = true
                                    } else if remoteConfigManager.appUpdateRequiredForSIWA == true {
                                        // show alert because "Sign in with Apple" requires an app update
                                        showAlertForAppUpdateRequiredForSIWA = true
                                    } else {
                                        attemptAppleLogin()
                                    }
#endif
                                    PostHogSDK.shared.capture("apple_sign_in_button_tapped")
                                }
                            
                            if let lastUsedLoginProvider = UserDefaults.standard.string(forKey: LogInProvider.lastUsedLoginProviderKey) {
                                if lastUsedLoginProvider == LogInProvider.apple.rawValue {
                                    Text("(Previously signed in with Apple)")
                                        .padding(.top, 8)
                                } else if lastUsedLoginProvider == LogInProvider.google.rawValue {
                                    Text("(Previously signed in with Google)")
                                        .padding(.top, 8)
                                }
                            }
                            Button(action: {
                                HapticManager.feedback(.action, prepare: true)
                                navManager.path.append(ViewType.HomePage)
                            }) {
                                Text("Skip login")
                                    .foregroundColor(.gray)
                                    .font(.system(size: 16))
                            }
                            .padding(.top, 16)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.bottom, 30)
                    .opacity(authStore.showLoadingIndicatorWhileSigningIn ? 0 : 1) // hide sign-in buttons when loading
                    
                    // loading indicator appears while signing in to Firebase
                    if authStore.showLoadingIndicatorWhileSigningIn {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle())
                            .scaleEffect(1.5)
                            .padding()
                    }
                }
            }
            // Other components
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 30)
            
        }
        .alert(isPresented: $showSignInWithAppleMaintenanceAlert) {
            Alert(title: Text("Sign in with Apple\ntemporarily unavailable"), message: Text("Sign in with Apple is temporarily unavailable while the app is undergoing maintenance. Please try again later."), dismissButton: .default(Text("OK")))
        }
        .alert(isPresented: $showAlertForAppUpdateRequiredForSIWA) {
            Alert(title: Text("App update required"),
                  message: Text("An app update is necessary to Sign in with Apple."),
                  primaryButton: .default(Text("Update"), action: {
                if let url = URL(string: "https://apps.apple.com/us/app/minutes-ai-notes-transcript/id6504206467") {
                    UIApplication.shared.open(url)
                }
            }),
                  secondaryButton: .cancel(Text("Dismiss")))
        }
    }
    
    private func attemptAppleLogin() {
        Task {
            let success = await viewModel.loginWithApple(authStore: self.authStore)
            print("success from apple on view", success)
            if (success) {
                handleSuccessfulSignIn()
                // Save the current auth provider so that the user can be reminded which option they chose next time they log in
                UserDefaults.standard.set(LogInProvider.apple.rawValue, forKey: LogInProvider.lastUsedLoginProviderKey)
            } else {
                HapticManager.notification(.error)
                authStore.stopLoadingIndicator() // sign in with Apple failed
            }
        }
    }
}

#Preview {
    WelcomeView()
}
