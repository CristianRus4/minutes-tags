import SwiftUI
import Firebase
import FirebaseCore
import GoogleSignIn
import PostHog
import RevenueCat
import AppsFlyerLib
import AppTrackingTransparency
import FirebaseRemoteConfig

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    
    static var didConfigureFirebase = false
    
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        
        print("didFinishLaunchingWithOptions")
        
        FirebaseApp.configure()
        AppDelegate.didConfigureFirebase = true
        
        application.registerForRemoteNotifications()
        UNUserNotificationCenter.current().delegate = self
        
        //POSTHOG CONFIG
        let POSTHOG_API_KEY = "phc_jNaDqIb163KSb4iuoDn2jYUuTv7LQVRImNbdZ8GaSMV"
        let POSTHOG_HOST = "https://us.i.posthog.com"
        let config = PostHogConfig(apiKey: POSTHOG_API_KEY, host: POSTHOG_HOST)
        PostHogSDK.shared.setup(config)
        
        //APPSFLYER CONFIG
        AppsFlyerLib.shared().appsFlyerDevKey = "TeDnGog4tfnYNsx8AZwaTB"
        AppsFlyerLib.shared().appleAppID = "id6504206467"
        AppsFlyerLib.shared().delegate = self
        AppsFlyerLib.shared().waitForATTUserAuthorization(timeoutInterval: 60)
        
//        //DEBUG
//        AppsFlyerLib.shared().isDebug = true
        
        NotificationCenter.default.addObserver(forName:UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { (_) in
               // Your Code here
            print("Application didEnterBackground")
        }

        return true
    }
    
    func applicationWillEnterForeground(_ application: UIApplication) {
        // set to false so that we will show the alert once per session if necessary, even if it was already shown in another session
        UserDefaults.standard.set(false, forKey: Constants.hasShownCriticalUpdateAlertKey)
        UserDefaults.standard.set(false, forKey: Constants.hasShownMacAppIsBetterAlertKey)
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        
    }

    func application(_ app: UIApplication,
                     open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
      return GIDSignIn.sharedInstance.handle(url)
    }
}

extension AppDelegate: AppsFlyerLibDelegate {
    func onConversionDataSuccess(_ data: [AnyHashable: Any]) {
        // ...
    }
    func onConversionDataFail(_ error: Error) {
        NSLog("[AFSDK] \(error)")
    }
}


@main
struct minutesApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    
    @ObservedObject private var authStore = AuthStore.shared
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var audioRecorder = AudioRecorder.shared
    @ObservedObject private var remoteConfigManager = RemoteConfigManager.shared
    
    @State private var diSetupRemoteConfigManager = false
    
    var body: some Scene {
        WindowGroup {
            SplashScreenView()
                .task {
                    // wait until Firebase has been configured
                    while !AppDelegate.didConfigureFirebase {
                        try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 sec
                    }
                    
                    // set up the Remote Config now that Firebase has been configured
                    if !diSetupRemoteConfigManager {
                        remoteConfigManager.setupIfNeeded()
                        diSetupRemoteConfigManager = true
                    }
                    
                    // end all recording activities upon app launch — in case app was force-quit or crashed
                    if #available(iOS 17.0, *) {
                        await LiveActivityManager.shared.endAllRecordingActivities()
                    }
                }
                .onAppear {
                    authStore.startAuthStateListener(navManager: navManager)
                }
                .onDisappear {
                    authStore.removeAuthStateListener(navManager: navManager)
                }
                .onOpenURL { url in
                    if url.host == "done-recording" { // "Done" button tapped in Live Activity
                        audioRecorder.pauseRecording()
                        PostHogSDK.shared.capture("recording_live_activity_done_tapped")
                    }
                }
        }
    }
}
