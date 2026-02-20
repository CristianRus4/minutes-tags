//
//  RootNavigationView.swift
//  slateapp
//
//  Created by Declan Gessel2 on 6/5/24.
//

import SwiftUI
import RevenueCat
import FirebaseAuth
import PostHog
import AppsFlyerLib
import AppTrackingTransparency

struct NavigateToMinutesInfo: Hashable {
    let minutesID: String
    let searchQuery: String?
}

struct RootNavigationView: View {
    
    @ObservedObject private var authStore = AuthStore.shared
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var purchasesManager = PurchasesManager.shared

    @State var initialLoadComplete = false
    
    @State var isShowingFeedbackAlert = false
    @State var isShowingFeedbackSheet = false

    var body: some View {
        Group {
            if !initialLoadComplete {
                LogoSplashScreen()
            } else {
                NavigationStack(path: $navManager.path) {
                    Group {
                        if authStore.loginState == .signedOut {
                            HomePageView(isShowingFeedbackAlert: $isShowingFeedbackAlert)
                                .navigationBarBackButtonHidden(true)
                        } else {
                            WelcomeView()
                        }
                    }
                        .navigationDestination(for: ViewType.self) { view in
                            switch view {
                            case .Onboarding:
                                OnboardingView()
                                    .navigationBarBackButtonHidden(true)
                            case .PaywallView:
                                // Use dynamic paywall if available
                                    DynamicPaywallView(configuration: purchasesManager.paywallConfiguration)
                                        .navigationBarBackButtonHidden(true)
                                
                            case .HomePage:
                                HomePageView(isShowingFeedbackAlert: $isShowingFeedbackAlert)
                                    .navigationBarBackButtonHidden(true)
                            case .AudioRecordingView:
                                AudioRecordingView()
                                    .navigationBarTitleDisplayMode(.inline)
                                    .navigationBarBackButtonHidden()
                            case .UploadVideoView:
                                UploadVideoView()
                                    .navigationBarTitleDisplayMode(.inline)
                                    .navigationBarBackButtonHidden()
                            case .AddYoutubeView:
                                AddYoutubeVideoView()
                                    .navigationBarTitleDisplayMode(.inline)
                            case .SettingsView:
                                SettingsView()
                            }
                            
                        }
                        .navigationDestination(for: NavigateToMinutesInfo.self) { navigateToMinutesInfo in
                            MinutesView(minutesID: navigateToMinutesInfo.minutesID, searchQuery: navigateToMinutesInfo.searchQuery, isShowingFeedbackAlert: $isShowingFeedbackAlert)
                                .navigationBarTitleDisplayMode(.inline)
                        }
                }
            }
        }
        .onChange(of: authStore.loginState) { newValue in
            // When sign-in completes, go to home if we're still at root
            if newValue == .signedIn && navManager.path.isEmpty {
                navManager.path.append(ViewType.HomePage)
            }
        }
        .onAppear {
            // NOTE: wer're doing all this stuff on a background thread as an attempt to avoid freezing / hangs which started after building with Xcode 26 for iOS 26
            Task {
                Purchases.configure(withAPIKey: "appl_VEScyluWZJBwmhTQGmXtKNPAXHI", appUserID: Auth.auth().currentUser?.uid)
                //print("App user id: ", Auth.auth().currentUser?.uid ?? "NIL")
                Purchases.shared.attribution.enableAdServicesAttributionTokenCollection()
                
                let _ = try? await purchasesManager.syncPurchasesIfNeeded()
                
                // Automatically collect the $idfa, $idfv, and $ip values
                Purchases.shared.attribution.collectDeviceIdentifiers()
                
                // Set the Appsflyer Id
                Purchases.shared.attribution.setAppsflyerID(AppsFlyerLib.shared().getAppsFlyerUID())
                
                print("loginState",  authStore.loginState)
                if authStore.loginState == .signedOut {
                    print("signed out. staying on sign in page")
                    initialLoadComplete = true
                } else {
                    DispatchQueue.main.async {
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            navManager.path.append(ViewType.HomePage)
                            initialLoadComplete = true
                        }
                    }
                    
                    //update PostHog paidstatus
                    purchasesManager.checkIfUnlimited { isUnlimited in
                        if isUnlimited == true {
                            if (Auth.auth().currentUser != nil) {
                                print("entitlement active. Taking to home.")
                                PostHogSDK.shared.identify(Auth.auth().currentUser!.uid, userProperties: ["email": Auth.auth().currentUser?.email ?? "none", "paidStatus": "unlimited"])
                            } else {
                                print("Auth currentUser is nil!")
                            }
                        } else {
                            if (Auth.auth().currentUser != nil) {
                                PostHogSDK.shared.identify(Auth.auth().currentUser!.uid, userProperties: ["email": Auth.auth().currentUser?.email ?? "none", "paidStatus": "free"])
                            }
                        }
                    }
                }
                
                purchasesManager.getOfferingsAndConfigurePaywall()
                
                requestTrackingAndStartAppsFlyer {
                    // only show the Notifications Permission alert if the user is already logged in
                    if ((Auth.auth().currentUser) != nil) {
                        // show the Notifications Permission alert after a slight delay — so that the alerts don't conflict
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                            requestNotificationPermission()
                        }
                    }
                }
            }
        }
    }
}

func requestNotificationPermission(completion: ((Bool) -> Void)? = nil) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if granted {
                print("Notification permission granted")
                DispatchQueue.main.async {
                    UIApplication.shared.registerForRemoteNotifications()
                }
            } else {
                print("Notification permission denied")
                completion?(granted)
            }
            
            DispatchQueue.main.async {
                completion?(granted)
            }
        }
    }

func requestTrackingAndStartAppsFlyer(completion: @escaping ()->Void) {
    
    AppsFlyerLib.shared().start()
    if #available(iOS 14, *) {
        ATTrackingManager.requestTrackingAuthorization { (status) in
            switch status {
            case .denied:
                print("AuthorizationSatus is denied")
            case .notDetermined:
                print("AuthorizationSatus is notDetermined")
            case .restricted:
                print("AuthorizationSatus is restricted")
            case .authorized:
                print("AuthorizationSatus is authorized")
            @unknown default:
                fatalError("Invalid authorization status")
            }
            // Automatically collect the $idfa, $idfv, and $ip values
            Purchases.shared.attribution.collectDeviceIdentifiers()

            // Set the Appsflyer Id
            Purchases.shared.attribution.setAppsflyerID(AppsFlyerLib.shared().getAppsFlyerUID())
            
            DispatchQueue.main.async {
                completion()
            }
        }
    }
}

#Preview {
    RootNavigationView()
}
