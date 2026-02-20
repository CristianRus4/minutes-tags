//
//  NavigationManager.swift
//  slateapp
//
//  Created by Declan Gessel2 on 6/5/24.
//
import Foundation
import SwiftUI


class NavigationManager: ObservableObject {
    
    static let shared = NavigationManager()
    
    @Published var path = NavigationPath()
    @Published var showingSignOutToast = false
    
    func returnToRoot() {
        for _ in 0..<path.count {
            path.removeLast();
        }
    }
    
}
enum ViewType {
    case Onboarding
    case PaywallView
    case HomePage
    case AudioRecordingView
    case UploadVideoView
    case AddYoutubeView
    case SettingsView
}
