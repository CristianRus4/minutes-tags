//
//  RemoteConfigManager.swift
//  minutes
//
//  Created by Brian Schachter on 5/1/25.
//

import FirebaseRemoteConfig
import Combine

class RemoteConfigManager: ObservableObject {
    
    static let shared = RemoteConfigManager()
    
    @Published var siwaMaintenance = false
    @Published var showCriticalUpdateAlert = false
    @Published var appUpdateRequiredForSIWA = false

    private var remoteConfig: RemoteConfig?
    
    private var didCreateRemoteConfig = false

    init() {

    }
    
    // NOTE: we don't set up during `init` because this object gets created before `FirebaseApp.configure()` is called
    func setupIfNeeded() {
        print("setupIfNeeded()")
        if didCreateRemoteConfig == false { // only set up once
            print("setting up remote config")
            remoteConfig = RemoteConfig.remoteConfig()
            let settings = RemoteConfigSettings()
            settings.minimumFetchInterval = 0
            //settings.fetchTimeout = 60
            remoteConfig?.configSettings = settings
            remoteConfig?.setDefaults(fromPlist: "remote_config_defaults")
            
            didCreateRemoteConfig = true
            
            fetchAndActivate()
            setupRealtimeUpdates()
        }
    }

    private func fetchAndActivate() {
        // initial fetch for remote config
        remoteConfig?.fetchAndActivate { [weak self] status, error in
            if let error = error {
                print("❌ Error fetching remote config: \(error.localizedDescription)")
                return
            }
            
            switch status {
            case .successFetchedFromRemote:
                print("✅ New config fetched and activated from Remote Config")
            case .successUsingPreFetchedData:
                print("ℹ️ Pre-existing config activated")
            case .error:
                print("⚠️ Error activating config")
            @unknown default:
                print("Unknown Remote Config status")
            }
            
            self?.updatePublishedValues()
        }
    }

    // NOTE: the real time updates take about 10 minutes — at least in debug builds
    private func setupRealtimeUpdates() {
        remoteConfig?.addOnConfigUpdateListener { [weak self] update, error in
            if let error = error {
                print("Config update error: \(error.localizedDescription)")
                return
            }

            guard let update = update else { return }

            print("Updated keys: \(update.updatedKeys)")
            
            self?.remoteConfig?.activate { changed, error in
                DispatchQueue.main.async {
                    self?.updatePublishedValues()
                }
            }
        }
    }

    private func updatePublishedValues() {
        print("updatePublishedValues")
        DispatchQueue.main.async {
            guard let remoteConfig = self.remoteConfig else { return }
            self.siwaMaintenance = remoteConfig["siwaMaintenance"].boolValue
            
            let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
            
            let lastCriticalUpdateVersion = remoteConfig["lastCriticalUpdate"].stringValue
            if compareVersions(currentVersion, lastCriticalUpdateVersion) == .orderedAscending {
                self.showCriticalUpdateAlert = true
                UserDefaults.standard.set(true, forKey: Constants.hasShownCriticalUpdateAlertKey)
            } else {
                self.showCriticalUpdateAlert = false
            }
            
            let minAppVersionForSIWA = remoteConfig["minAppVersionForSIWA"].stringValue
            if compareVersions(currentVersion, minAppVersionForSIWA) == .orderedAscending {
                self.appUpdateRequiredForSIWA = true
            } else {
                self.appUpdateRequiredForSIWA = false
            }
        }
    }
}
