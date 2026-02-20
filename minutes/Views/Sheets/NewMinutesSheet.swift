//
//  NewMinutesSheet.swift
//  minutes
//
//  Created by Declan Gessel2 on 6/10/24.
//

import AVFAudio
import FirebaseAuth
import PostHog
import RevenueCat
import SwiftUI

struct NewMinutesSheet: View {
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var storageManager = StorageManager.shared
    @ObservedObject private var audioRecorder = AudioRecorder.shared
    @ObservedObject private var purchasesManager = PurchasesManager.shared
    
    @Environment(\.presentationMode) var presentationMode
    
    @Binding var sheetHeight: CGFloat
    @State private var selectedLanguage: LanguageOption = languageOptions.first!
    @State private var showMicPermissionAlert = false
    @State private var showUnableToSetupAudioSession = false
    @State private var showNoAudioInputsAvailable = false
    
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("New minutes")
                    .foregroundColor(.black)
                    .fontWeight(.bold)
                    .font(.body)
                Spacer()
                HStack(spacing: 10) {
                    Menu {
                        ForEach(languageOptions) { languageOption in
                            Button {
                                HapticManager.feedback(.action)
                                if let encoded = try? JSONEncoder().encode(languageOption) {
                                    UserDefaults.standard.set(encoded, forKey: "selectedTranscriptLanguageOption")
                                    selectedLanguage = languageOption
                                }
                                if let encoded = try? JSONEncoder().encode(languageOption) {
                                    UserDefaults.standard.set(encoded, forKey: "selectedOutputLanguageOption")
                                }
                            } label: {
                                Text(languageOption.languageName)
                                + Text(selectedLanguage == languageOption ? " (Selected)" : "")
                            }
                        }
                        
                    } label: {
                        Text(selectedLanguage.languageName)
                            .font(.caption)
                            .foregroundStyle(.black.opacity(0.8))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background {
                                RoundedRectangle(cornerRadius: 25)
                                    .stroke(style: StrokeStyle())
                                    .foregroundStyle(.gray.opacity(0.5))
                            }
                    }
                    
                    Button(action: {
                        HapticManager.feedback(.action)
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        ZStack {
                            Image(systemName: "xmark")
                                .foregroundColor(.black)
                        }
                    }
                }
            }
            .padding(.bottom)
            Button(action: {
                HapticManager.feedback(.action)
                startAudioRecording()
            }) {
                HStack {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.9))
                            .frame(width: 25, height: 25)
                        Image(systemName: "mic.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.white)
                            .bold()
                    }
                    Text("Start audio recording")
                        .foregroundColor(.black)
                        .font(.system(size: 16))
                    Spacer()
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.blue.opacity(0.2))
                .cornerRadius(10)
            }
            .alert(
                "Microphone Access Required",
                isPresented: $showMicPermissionAlert,
                actions: {
                    Button("Open Settings", action: openSettings)
                    Button("Cancel", role: .cancel) {}
                },
                message: {
                    Text("Please enable microphone access in Settings to start recording audio.")
                }
            )
            .alert(
                "Microphone unavailable",
                isPresented: $showNoAudioInputsAvailable,
                actions: {
                    Button("OK", role: .cancel) {}
                },
                message: {
                    Text(
                        "Your device's microphone is unavailable, most likely because another app is using the microphone."
                    )
                }
            )
            .alert(
                "Unable to record",
                isPresented: $showUnableToSetupAudioSession,
                actions: {
                    Button("OK", role: .cancel) {}
                },
                message: {
                    Text(
                        "Your device is unable to record, most likely because another app is using the microphone."
                    )
                }
            )
            
            Button(action: {
                HapticManager.feedback(.action)
                checkCanUserCreateMinute { canCreate in
                    if canCreate {
                        navManager.path.append(ViewType.UploadVideoView)
                        presentationMode.wrappedValue.dismiss()
                        PostHogSDK.shared.capture("new_upload_file_button_tapped")
                        
                    } else {
                        showPaywall()
                    }
                }
                // Upload video from Photos action
                
            }) {
                HStack {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.9))
                            .frame(width: 25, height: 25)
                        Image(systemName: "folder.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.white)
                    }
                    Text("Upload from files")
                        .foregroundColor(.black)
                        .font(.system(size: 16))
                    Spacer()
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.blue.opacity(0.2))
                .cornerRadius(10)
            }
            
            Button(action: {
                HapticManager.feedback(.action)
                checkCanUserCreateMinute { canCreate in
                    if canCreate {
                        // Youtube video action
                        navManager.path.append(ViewType.AddYoutubeView)
                        presentationMode.wrappedValue.dismiss()
                        PostHogSDK.shared.capture("new_youtube_link_button_tapped")
                        
                    } else {
                        showPaywall()
                    }
                }
            }) {
                HStack {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.9))
                            .frame(width: 25, height: 25)
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.white)
                    }
                    Text("YouTube Video")
                        .foregroundColor(.black)
                        .font(.system(size: 16))
                    Spacer()
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.blue.opacity(0.2))
                .cornerRadius(10)
            }
        }
        .padding()
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        sheetHeight = proxy.size.height
                    }
            }
        )
        .onAppear {
            if let audioData = UserDefaults.standard.data(forKey: "selectedTranscriptLanguageOption"),
               let audioLanguage = try? JSONDecoder().decode(LanguageOption.self, from: audioData)
            {
                selectedLanguage = audioLanguage
            }
        }
    }
    
    func checkCanUserCreateMinute(completion: @escaping (Bool) -> Void) {
        PostHogSDK.shared.capture("minutes_creation_option_selected")
        purchasesManager.checkIfUnlimited { isUnlimited in
            if isUnlimited == nil {
                // cannot determine "unlimited" status — RevenueCat is probably down
                PostHogSDK.shared.capture("uknown_status_minutes_creation_started")
                completion(true)
            } else if isUnlimited == true {
                // user has "unlimited" entitlement
                PostHogSDK.shared.capture("unlimited_minutes_creation_started")
                completion(true)
            } else if isUnlimited == false {
                // user does NOT have "unlimited" entitlement
                
                guard let userID = Auth.auth().currentUser?.uid else {
                    return // if there's no user ID, return... otherwise the app will crash attempting to access an "empty" document path
                }
                
                purchasesManager.checkIfUserExceededFreeLimit(userID: userID) { hasExceededFreeLimit in
                    if !hasExceededFreeLimit {
                        PostHogSDK.shared.capture(
                            "free_minutes_creation_started",
                            properties: ["notes": purchasesManager.numberOfNotesCreated ?? -1, "freeNotesLimit": purchasesManager.freeNotesLimit]
                        )
                        print("free minutes creation started")
                        completion(true)
                    } else {
                        PostHogSDK.shared.capture(
                            "free_minutes_creation_blocked",
                            properties: ["notes": purchasesManager.numberOfNotesCreated ?? -1, "freeNotesLimit": purchasesManager.freeNotesLimit]
                        )
                        print("free minutes creation blocked")
                        completion(false)
                    }
                }
            }
        }
    }
    
    func startAudioRecording() {
        checkCanUserCreateMinute { canCreate in
            if canCreate {
                Task {
                    do {
                        try await audioRecorder.setupAudioSession()
                        
                        audioRecorder.checkAudioRecordingAvailability { audioRecordingAvailability in
                            
                            if audioRecordingAvailability.micPermissionGranted {
                                if audioRecordingAvailability.isAudioInputAvailable == true {
                                    navigateToAudioRecordingView()
                                } else {
                                    showNoAudioInputsAvailable = true
                                    PostHogSDK.shared.capture("start_audio_recording_no_inputs_available")
                                }
                            } else {
                                showMicPermissionAlert = true
                            }
                        }
                    } catch {
                        showUnableToSetupAudioSession = true
                        PostHogSDK.shared.capture(
                            "start_recording_audio_session_setup_error",
                            properties: ["error": error.localizedDescription]
                        )
                        return
                    }
                }
            } else {
                showPaywall()
            }
        }
    }
    
    private func showPaywall() {
        // request info before showing paywall — we do this always now because an old paywall might be displayed soon after subscription expires
        purchasesManager.getOfferingsAndConfigurePaywall {
            navManager.path.append(ViewType.PaywallView)
            presentationMode.wrappedValue.dismiss()
        }
    }
    
    func openSettings() {
        if let settingsUrl = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(settingsUrl)
        }
    }
    
    func navigateToAudioRecordingView() {
        navManager.path.append(ViewType.AudioRecordingView)
        presentationMode.wrappedValue.dismiss()
        PostHogSDK.shared.capture("new_audio_recording_button_tapped")
    }
}

struct NewMinutesSheetPreviewWrapper: View {
    @State private var sheetHeight: CGFloat = 300
    
    var body: some View {
        Text("hello world")
            .sheet(isPresented: .constant(true)) {
                NewMinutesSheet(sheetHeight: $sheetHeight)
                    .presentationDetents([.height(sheetHeight)])
            }
    }
}

#Preview {
    NewMinutesSheetPreviewWrapper()
}
