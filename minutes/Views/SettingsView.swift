//
//  SettingsView.swift
//  minutes
//
//  Created by Derrick Cai on 8/23/24.
//

import SwiftUI
import FirebaseAuth
import StoreKit
import RevenueCat
import RevenueCatUI
import PostHog
import AuthenticationServices

/// UserDefaults keys for Tags Debug (debug-only preferences).
enum TagsDebugKeys {
    static let hideEnglishNotes = "debugHideEnglishNotes"
    static let hideFrenchNotes = "debugHideFrenchNotes"
    static let hideSpanishNotes = "debugHideSpanishNotes"
    static let hidePillCount = "debugHidePillCount"
    /// Comma-separated UUID strings of tag ids to hide in the UI for debugging.
    static let hiddenTagIds = "debugHiddenTagIds"
    static let suggestionBanner = "debugSuggestionBanner"
    static let startTaggingBannerEnabled = "debugStartTaggingBannerEnabled"
    static let startTaggingBannerCompleted = "debugStartTaggingBannerCompleted"
}

struct SettingsView: View {
    
    @ObservedObject private var authStore = AuthStore.shared
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var storageManager = StorageManager.shared

    @State private var userEmail: String = ""
    
    @AppStorage(TagsDebugKeys.hideEnglishNotes) private var hideEnglishNotes = false
    @AppStorage(TagsDebugKeys.hideFrenchNotes) private var hideFrenchNotes = false
    @AppStorage(TagsDebugKeys.hideSpanishNotes) private var hideSpanishNotes = false
    @AppStorage(TagsDebugKeys.hidePillCount) private var hidePillCount = false
    @AppStorage(TagsDebugKeys.suggestionBanner) private var suggestionBanner = true
    @AppStorage(TagsDebugKeys.startTaggingBannerEnabled) private var startTaggingBannerEnabled = true
    @AppStorage(TagsDebugKeys.startTaggingBannerCompleted) private var startTaggingBannerCompleted = false
    
    @State private var showHideTagsSheet = false
    
    @State var alertMessage: String = ""
    @State var showDeleteAlert = false
    @State var showAlert = false
    @State var selectedTranscriptLanguageOption: LanguageOption = languageOptions.first!
    @State var selectedOutputLanguageOption: LanguageOption = languageOptions.first!
    
    @State private var showFeedbackSheet = false
    @State private var showSubscriptionError = false
    @State private var isCustomerCenterPresented = false
    @State private var showReauthAlert = false
    @State private var showSIWAReauthAlert = false
    @State private var isShareSheetShowing = false
    @State private var showRecoverLostMinutesSheet = false

    var body: some View {
        List {
            Section(header: Text("Notes")) {
              
                Picker("Transcript Language", selection: $selectedTranscriptLanguageOption) {
                    ForEach(languageOptions, id: \.self) { language in
                        Text(language.languageName).tag(language)
                    }
                }
                .onChange(of: selectedTranscriptLanguageOption) { newValue in
                    HapticManager.feedback(.selection)
                    if let encoded = try? JSONEncoder().encode(newValue) {
                        UserDefaults.standard.set(encoded, forKey: "selectedTranscriptLanguageOption")
                    }
                }
                
                Picker("Notes Language", selection: $selectedOutputLanguageOption) {
                    ForEach(languageOptions, id: \.self) { language in
                        Text(language.languageName).tag(language)
                    }
                }
                .onChange(of: selectedOutputLanguageOption) { newValue in
                    HapticManager.feedback(.selection)
                    if let encoded = try? JSONEncoder().encode(newValue) {
                        UserDefaults.standard.set(encoded, forKey: "selectedOutputLanguageOption")
                    }
                }
            }
            .onAppear {
                if let audioData = UserDefaults.standard.data(forKey: "selectedTranscriptLanguageOption"),
                   let audioLanguage = try? JSONDecoder().decode(LanguageOption.self, from: audioData) {
                    selectedTranscriptLanguageOption = audioLanguage
                }
                if let audioData = UserDefaults.standard.data(forKey: "selectedOutputLanguageOption"),
                   let audioLanguage = try? JSONDecoder().decode(LanguageOption.self, from: audioData) {
                    selectedOutputLanguageOption = audioLanguage
                }
                
            }
            
            Section(header: Text("Support")) {
                Button {
                    HapticManager.feedback(.action)
                    PostHogSDK.shared.capture("settings_give_feedback_tapped")
                    showFeedbackSheet = true
                } label: {
                    SettingsItemView(iconName: "bubble.left.fill", title: "Give feedback", color: .blue)
                }
                Button {
                    HapticManager.feedback(.action)
                    PostHogSDK.shared.capture("settings_contact_us_tapped")
                    UIApplication.shared.open(URL(string: "mailto:support@myminutes.ai")!)
                } label: {
                    SettingsItemView(iconName: "envelope.fill", title: "Contact us", color: .orange)
                }
                Button {
                    HapticManager.feedback(.action)
                    PostHogSDK.shared.capture("settings_write_review_tapped")
                    UIApplication.shared.open(Constants.writeAReviewURL)
                } label: {
                    SettingsItemView(iconName: "star.fill", title: "Leave a review", color: .appHighlightBackground)
                }
                Button {
                    HapticManager.feedback(.action)
                    PostHogSDK.shared.capture("settings_share_app_tapped")
                    isShareSheetShowing = true
                } label: {
                    SettingsItemView(iconName: "square.and.arrow.up", title: "Share the app", color: .teal)
                }
            }
            Section(header: Text("Recovery")) {
                Button {
                    HapticManager.feedback(.action)
                    PostHogSDK.shared.capture("settings_recover_lost_minutes_tapped")
                    showRecoverLostMinutesSheet = true
                } label: {
                    SettingsItemView(iconName: "arrow.counterclockwise", title: "Recover lost recordings", color: .purple)
                }
            }
            Section(header: Text("Legal")) {
                Button {
                    HapticManager.feedback(.action)
                    UIApplication.shared.open(URL(string: "https://legal.myminutes.ai/privacy-policy")!)
                } label: {
                    SettingsItemView(iconName: "shield.lefthalf.fill", title: "Privacy policy", color: .green)
                }
                Button {
                    HapticManager.feedback(.action)
                    UIApplication.shared.open(URL(string: "https://legal.myminutes.ai/terms-of-use")!)
                } label: {
                    SettingsItemView(iconName: "doc.text.fill", title: "Terms of service", color: .green)
                }
            }

            Section(header: Text("Tags Debug")) {
                Toggle("Hide English notes", isOn: $hideEnglishNotes)
                Toggle("Hide French notes", isOn: $hideFrenchNotes)
                Toggle("Hide Spanish notes", isOn: $hideSpanishNotes)
                Toggle("Hide count", isOn: $hidePillCount)
                Toggle("Suggestion banner", isOn: $suggestionBanner)
                Toggle("Start tagging banner", isOn: $startTaggingBannerEnabled)
                Button("Hide existing tags") {
                    HapticManager.feedback(.action)
                    showHideTagsSheet = true
                }
            }
            
            Section(header: Text("Account")) {
                Text("Email: \(userEmail)")
                
                Button {
                    isCustomerCenterPresented = true
//                    Task {
//                        do {
//                            if let scene = UIApplication.shared.connectedScenes.first(where: { $0 is UIWindowScene }) as? UIWindowScene {
//                                try await AppStore.showManageSubscriptions(in: scene)
//                            }
//                        } catch {
//                            print("Failed to open subscription management: \(error)")
//                            showSubscriptionError = true
//                        }
//                    }
                } label: {
                    SettingsItemView(iconName: "person.fill", title: "Manage subscription")
                }
                .sheet(isPresented: $isCustomerCenterPresented, content: {
                    CustomerCenterView()
                })


                Button {
                    Task {
                        authStore.logout()
                        storageManager.stopRealTimeListeners()
                        navManager.returnToRoot()
                    }
                } label: {
                    SettingsItemView(iconName: "arrow.right.square.fill", title: "Sign out", color: .gray)
                }
            }
            Section (header: Text("⚠️ Danger Zone")) {
                Button {
                    // Add confirmation alert before deleting account
                    showDeleteAlert = true
                } label: {
                    SettingsItemView(iconName: "xmark.bin.fill", title: "Delete account", color: .red)
                }
                .alert("Delete Account", isPresented: $showDeleteAlert, actions: {
                    Button("Manage Subscription", action: {
                        isCustomerCenterPresented = true
                    })
                    Button("Delete Account", role: .destructive, action: {
                        prepForDeletingAccount()
                    })
                    Button("Cancel", role: .cancel, action: {
                        // cancel
                    })
                }) {
                    Text("Before deleting your account:\n\n1. If you have an active subscription, you must cancel it manually to avoid future charges.\n\n2. All your data will be permanently deleted.\n\nWould you like to proceed?")
                }
            }
        }
        .listStyle(InsetGroupedListStyle())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: loadUserEmail)
        .alert(isPresented: $showAlert) {
            Alert(title: Text("Error"), message: Text(alertMessage), dismissButton: .default(Text("OK")))
        }
        .sheet(isPresented: $showFeedbackSheet, content: {
            GiveFeedbackSheet()
        })
        .sheet(isPresented: $isShareSheetShowing) {
            ShareSheet(activityItems: [Constants.shareTheAppURL])
        }
        .alert(isPresented: $showSubscriptionError) {
            Alert(
                title: Text("Subscription Management Unavailable"),
                message: Text("Unable to open subscription management. You can manage your subscription through the App Store app."),
                dismissButton: .default(Text("OK"))
            )
        }
        .alert("Reauthentication Required", isPresented: $showReauthAlert) {
            Button("OK") {
                Task {
                    authStore.logout()
                    storageManager.stopRealTimeListeners()
                    navManager.returnToRoot()
                }
            }
        } message: {
            Text("For security reasons, please sign in again before deleting your account.")
        }
        .alert("Reauthentication Required", isPresented: $showSIWAReauthAlert) {
            Button("OK") {
                Task {
                    promptUserToReauthenticateSIWABeforeDeletingAccount()
                }
            }
        } message: {
            Text("In order to delete your account, you'll be asked to reauthenticate with your Apple account.")
        }
        .sheet(isPresented: $showRecoverLostMinutesSheet) {
            RecoverLostMinutesSheet(isPresented: $showRecoverLostMinutesSheet)
        }
        .sheet(isPresented: $showHideTagsSheet) {
            HideExistingTagsSheet()
        }
    }
    
    private func loadUserEmail() {
        userEmail = Auth.auth().currentUser?.email ?? "(No email)"
    }
    
    func requestReview() {
            if #available(iOS 14.0, *) {
                if let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene {
                    SKStoreReviewController.requestReview(in: scene)
                }
            } else {
                // Fallback on earlier versions
                SKStoreReviewController.requestReview()
            }
    }
    
    private func prepForDeletingAccount() {
        guard let user = Auth.auth().currentUser else {
            return
        }
        
        let userHasAppleProvider = user.providerData.contains { userInfo in
            userInfo.providerID == LogInProvider.apple.rawValue
        }
        
        if userHasAppleProvider {
            // first, we revoke the token for "Sign in with Apple"
            showSIWAReauthAlert = true
        } else {
            // simply delete account, because user does NOT use "Sign in with Apple"
            deleteAccount()
        }
    }
    
    private func promptUserToReauthenticateSIWABeforeDeletingAccount() {
        Task {
            let success = await authStore.loginWithApple(shouldDeleteAccount: true)
            
            if success == true {
                deleteAccount()
            }
        }
    }

    private func deleteAccount() {
        HapticManager.feedback(.warning)
        authStore.deleteAccount { error in
            if let error = error {
                if let error = error as NSError?, error.code == AuthErrorCode.requiresRecentLogin.rawValue {
                    showReauthAlert = true
                    HapticManager.notification(.error)
                } else if let authError = error as? AuthError, authError == .notLoggedIn {
                    showReauthAlert = true
                    HapticManager.notification(.error)
                } else {
                    alertMessage = "Error deleting account: \(error.localizedDescription)"
                    showAlert = true
                    HapticManager.notification(.error)
                }
            } else {
                // account successfully deleted
                HapticManager.notification(.success)
                showDeleteSuccessAlert()
            }
        }
        storageManager.stopRealTimeListeners()
    }
    
    private func showDeleteSuccessAlert() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { // Add a short delay
            if let rootVC = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows })
                .first(where: { $0.isKeyWindow })?.rootViewController {
                
                let alert = UIAlertController(title: "Account Deleted", message: "Your account has been successfully deleted.", preferredStyle: .alert)
                let okAction = UIAlertAction(title: "OK", style: .default, handler: nil)
                alert.addAction(okAction)
                
                rootVC.present(alert, animated: true)
            }
        }
    }
}



struct SettingsItemView: View {
    var iconName: String
    var title: String
    var arrow: Bool?
    var color: Color = .gray // Gray is the default color


    var body: some View {
        HStack {
            RoundedRectangle(cornerRadius: 5)
                .frame(width: 30, height: 30)
                .foregroundColor(color)
                .overlay(
                    Image(systemName: iconName)
                        .foregroundColor(.white)
                        .scaleEffect(0.8)
                )
            Text(title)
                .foregroundColor(Color.black)
                //.font(.system(size: 16, design: .serif))
            Spacer()
            if arrow ?? false {
                Image(systemName: "arrow.up.right")
                    .foregroundColor(.gray)
            } else {
                Image(systemName: "chevron.right")
                    .foregroundColor(.gray)
            }
        }
        
    }
    
    
}

/// Sheet to choose which existing tags to hide for debugging (simulates "no tags" or fewer tags).
struct HideExistingTagsSheet: View {
    @ObservedObject private var storageManager = StorageManager.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TagsDebugKeys.hiddenTagIds) private var hiddenTagIdsString = ""
    
    private var hiddenTagIdSet: Set<String> {
        let trimmed = hiddenTagIdsString.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }
        return Set(trimmed.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) })
    }
    
    private func isHidden(_ tag: Tag) -> Bool {
        hiddenTagIdSet.contains(tag.id.uuidString)
    }
    
    private func toggleHidden(_ tag: Tag) {
        var set = hiddenTagIdSet
        if set.contains(tag.id.uuidString) {
            set.remove(tag.id.uuidString)
        } else {
            set.insert(tag.id.uuidString)
        }
        hiddenTagIdsString = set.sorted().joined(separator: ",")
    }
    
    var body: some View {
        NavigationView {
            Group {
                if storageManager.tags.isEmpty {
                    Text("No tags yet")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(storageManager.tags.sorted(by: { $0.name.lowercased() < $1.name.lowercased() })) { tag in
                            Button {
                                HapticManager.feedback(.selection)
                                toggleHidden(tag)
                            } label: {
                                HStack {
                                    Text(tag.name)
                                    Spacer()
                                    if isHidden(tag) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(.accentColor)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Hide existing tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        HapticManager.feedback(.action)
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    NavigationView {
        SettingsView()
    }
}
