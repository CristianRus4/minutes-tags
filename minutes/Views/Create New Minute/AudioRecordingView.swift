//
//  AudioRecordingView.swift
//  minutes
//
//  Created by Derrick Cai on 8/18/24.
//

import SwiftUI
import PostHog
import FirebaseAuth
import AVFoundation

struct AudioRecordingView: View {
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var storageManager = StorageManager.shared
    @ObservedObject private var audioRecorder = AudioRecorder.shared
    @ObservedObject private var purchasesManager = PurchasesManager.shared
    
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    
    @State private var isRecording = false
    @State private var isSaving = false
    
    @State var recordingDescription = ""
    @State var recordingKeywordString = ""
    @State var recordingAdditionalInstructions = ""
    
    @State private var animate = false
    @State var isConverting = false
    
    @State private var selectedTranscriptLanguageOption: LanguageOption
    @State private var selectedOutputLanguageOption: LanguageOption
    
    @State private var showRecordingErrorOverlay: Bool = false
    @State private var showInterruptionOverlay: Bool = false
    @State private var recordingErrorAlertMessage: String = ""
    @State var showAudioRecordingSettingsSheet = false
    
    @State private var showConfirmExitAlert: Bool = false
    @State private var showSavingErrorAlert = false
    @State private var savingErrorAlertTitle = "Saving Error"
    @State private var savingErrorAlertMessage = "Unknown saving error. Please try again."
    @State private var forceBackToHomeScreen = false // if the recording was saved locally but a later step fails, we force the user back to the home screen, and we automatically retry upload & transcription
    @State private var didUserExitWhileSaving = false
    
    @State private var processingStatus: ProcessingStatus = .processing
    
    @State private var isShowingFeedbackSheet = false

    init() {
        let defaultLanguage = languageOptions.first!
        
        if let audioData = UserDefaults.standard.data(forKey: "selectedTranscriptLanguageOption"),
           let audioLanguage = try? JSONDecoder().decode(LanguageOption.self, from: audioData) {
            _selectedTranscriptLanguageOption = State(initialValue: audioLanguage)
        } else {
            _selectedTranscriptLanguageOption = State(initialValue: defaultLanguage)
        }
        
        if let summaryData = UserDefaults.standard.data(forKey: "selectedOutputLanguageOption"),
           let summaryLanguage = try? JSONDecoder().decode(LanguageOption.self, from: summaryData) {
            _selectedOutputLanguageOption = State(initialValue: summaryLanguage)
        } else {
            _selectedOutputLanguageOption = State(initialValue: defaultLanguage)
        }
    }
    
    var body: some View {
        ZStack {
            VStack {
                HStack {
                    Spacer()
                    Button {
                        //confirm leave
                        HapticManager.feedback(.action)
                        showConfirmExitAlert = true
                    } label: {
                        Image(systemName: "xmark")
                            .padding(.top)
                            .padding(.horizontal)
                            .foregroundStyle(.gray)
                    }
                }
                .alert(isSaving ? "Exit?" : "⚠️ Warning", isPresented: $showConfirmExitAlert) {
                    Button("Cancel", role: .cancel) {}
                    Button("Exit", role: .destructive) {
                        let uuidOfRecording = audioRecorder.uuidOfRecording
                        let audioFilename = audioRecorder.audioFilename
                        isRecording = false
                        audioRecorder.stopRecording(shouldProcess: false)
                        
                        if isSaving == false { // if we's NOT saving, then delete the audio file... but if we're already in the saving/processing state, keep the file so that we can try again to upload and process later
                            if let uuidOfRecording = uuidOfRecording {
                                storageManager.markPendingUploadRecordedAudioFileAsCompleted(uuidOfRecording: uuidOfRecording)
                            }
                            if let audioFilename = audioFilename {
                                storageManager.deleteLocalRecordedAudioFile(audioFilename: audioFilename)
                            }
                        } else {
                            didUserExitWhileSaving = true
                        }
                        
                        navigateBackToHomeScreen()
                    }
                } message: {
                    Text(isSaving ? "The recording will continue processing in the background" : "Exiting the page will discard your recording. Are you sure?")
                }
                
                HStack(alignment: .center) {
                    Spacer()
                    Image("Logo")
                        .resizable()
                        .frame(width: 20, height: 20)
                    
                    Text("Minutes AI")
                        .font(horizontalSizeClass == .regular ? .title3 : .body)
                        .fontWeight(.bold)
                        .foregroundColor(.black)
                    Spacer()
                    
                }
                
                // Toggle button for Pause/Resume
                if !isConverting {
                    Spacer()

                    VStack {
                        Button(action: {
                            HapticManager.feedback(.action)
                            if audioRecorder.isPaused {
                                audioRecorder.resumeRecording()
                            } else {
                                audioRecorder.pauseRecording()
                                PostHogSDK.shared.capture("audio_recording_paused")
                            }
                        }) {
                            ZStack {
                                ZStack {
                                    Circle()
                                        .fill(Color.blue)
                                        .frame(width: horizontalSizeClass == .regular ? 250 : 150, height: horizontalSizeClass == .regular ? 250 : 150)
                                        .scaleEffect(animate ? 2 : 0.8)
                                        .opacity(animate ? 0 : 0.3)
                                        .animation(Animation.easeOut(duration: 2).repeatForever(autoreverses: false), value: animate)
                                        .padding(.vertical, 60)
                                }
                                .opacity(audioRecorder.isPaused ? 0 : 1)
                                
                                if audioRecorder.isPaused {
                                    Circle()
                                        .stroke(Color.blue, lineWidth: 1)
                                        .frame(width: horizontalSizeClass == .regular ? 250 : 150, height: horizontalSizeClass == .regular ? 250 : 150)

                                    Image(systemName: "mic")
                                        .resizable()
                                        .frame(width: horizontalSizeClass == .regular ? 35 : 20, height: horizontalSizeClass == .regular ? 50 : 30)
                                        .foregroundStyle(.blue)
                                } else {
                                    Circle()
                                        .fill(Color.blue)
                                        .frame(width: horizontalSizeClass == .regular ? 250 : 150, height: horizontalSizeClass == .regular ? 250 : 150)
                                    
                                    Image(systemName: "mic")
                                        .resizable()
                                        .frame(width: horizontalSizeClass == .regular ? 35 : 20, height: horizontalSizeClass == .regular ? 50 : 30)
                                        .foregroundStyle(.white)
                                }
                            }
                            
                        }
                        .padding(.top, 20)
                        .onAppear{
                            animate = true
                        }
                        
                        Text(formattedTime(audioRecorder.elapsedTime))
                            .font(horizontalSizeClass == .regular ? .title3 : .body)
                            .bold()
                            .monospacedDigit()
                        
                        AudioRecordingWaveform(level: audioRecorder.currentLevel)
                            .frame(height: 40)
                        
                        Text(audioRecorder.isPaused ? "Recording paused" : "Tap to stop recording...")
                            .font(horizontalSizeClass == .regular ? .title3 : .body)
                            .padding(.top, horizontalSizeClass == .regular ? 30 : 10)
                            .foregroundStyle(.gray)
                        
                        if audioRecorder.currentRecordingInterruption {
                            HStack(spacing: 15) {
                                Image(systemName: "mic.badge.xmark")
                                    .resizable()
                                    .frame(width: 25, height: 25)
                                    .foregroundStyle(.red)
                                Text(audioRecorder.shouldResumeRecordingAfterInterruptionEnds ? "Another app is using your microphone. Recording will resume when interruption ends." : "Another app is using your microphone. Recording is unavailable until interruption ends.")
                                    .font(.caption)
                                    .multilineTextAlignment(.leading)
                                    .foregroundStyle(.black)
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical)
                            .background {
                                RoundedRectangle(cornerRadius: 15)
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 2)
                            }
                            .padding()
                        }
                    }
                } else {
                    LoadingView(processingStatus: processingStatus, audioSeconds: Float(audioRecorder.audioRecorder?.currentTime ?? 0))
                        .padding()
                        .padding()
                        .transition(.opacity)
                }
                
                Spacer()
                
                if audioRecorder.isPaused {
                    if !isConverting {
                        VStack(spacing: 5) {
                            Button {
                                HapticManager.feedback(.action)
                                print("opening prompt & language sheet")
                                showAudioRecordingSettingsSheet = true
                                PostHogSDK.shared.capture("prompt_and_language_sheet_opened")
                                
                            } label: {
                                HStack {
                                    Text("Prompt & Language")
                                    Image(systemName: "gearshape")
                                }
                            }
                            RoundWidePrimaryButton (title: "Transcribe & Summarize", isLoading: isConverting) {
                                HapticManager.feedback(.action, prepare: true)
                                storageManager.beginBackgroundTaskForSavingRecording()
                                print("converting recording to notes")
                                isConverting = true
                                audioRecorder.stopRecording(shouldProcess: true)
                                // NOTE: processing is triggered by the audioRecorder.audioRecorder's delegate method
                                PostHogSDK.shared.capture("convert_recording_to_notes_button_tapped")
                            }
                            .frame(maxWidth: 600)
                            .padding()
                        }
                    }
                } else {
                    VStack(spacing: 5) {
                        
                        RoundWidePrimaryButton (title: "Transcribe & Summarize", isLoading: isConverting) {
                            print("dummy button pressed")
                        }
                        .opacity(0)
                        
                        Button {
                            HapticManager.feedback(.action)
                            print("opening prompt & language sheet")
                            showAudioRecordingSettingsSheet = true
                            PostHogSDK.shared.capture("prompt_and_language_sheet_opened")
                            
                        } label: {
                            HStack {
                                Text("Prompt & Language")
                                Image(systemName: "gearshape")
                            }
                            .padding()
                        }
                    }
                    
                }
            }
            .animation(.easeOut(duration: 0.3), value: isConverting)
            if showRecordingErrorOverlay {
                ErrorOverlayView(recordingErrorAlertMessage: recordingErrorAlertMessage)
                    .onAppear {
                        audioRecorder.playVibrateSound(showSilenceAlert: false)
                    }
            } else if audioRecorder.showInterruptionAlert {
                InterruptionOverlayView (showInterruptionOverlay: $audioRecorder.showInterruptionAlert)
            }
        }
        .sheet(isPresented: $showAudioRecordingSettingsSheet, content: {
            AudioRecordingSettingsSheet(isPresented: $showAudioRecordingSettingsSheet, recordingDescription: $recordingDescription, recordingKeywordString: $recordingKeywordString, selectedTranscriptLanguageOption: $selectedTranscriptLanguageOption, selectedOutputLanguageOption: $selectedOutputLanguageOption)
        })
        .sheet(isPresented: $audioRecorder.showSilenceAlert) {
            SilenceDetectedSheet(isPresented: $audioRecorder.showSilenceAlert, isRecording: !audioRecorder.isPaused)
                .presentationDetents([.fraction(0.35)])
        }
        .sheet(isPresented: $isShowingFeedbackSheet) {
            GiveFeedbackSheet()
        }
        .alert(savingErrorAlertTitle, isPresented: $showSavingErrorAlert) {
            if forceBackToHomeScreen {
                Button("OK", role: .cancel) {
                    isRecording = false
                    navigateBackToHomeScreen()
                }
            } else {
                Button("Dismiss", role: .cancel) {
                    
                }
                Button("Contact Support") {
                    isShowingFeedbackSheet = true
                }
            }
        } message: {
            Text(savingErrorAlertMessage)
        }
        .onAppear {
            if !isRecording {
                Task {
                    if let error = await self.audioRecorder.startRecording() {
                        print("Error starting recording: \(error)")
                        PostHogSDK.shared.capture("start_audio_recording_error", properties: ["error": error.localizedDescription])
                        // Handle the error, e.g., show an alert to the user
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            print("attempting to show error overlay")
                            recordingErrorAlertMessage = "Error details: \(error.localizedDescription)"
                            showRecordingErrorOverlay = true
                            isRecording = false
                        }
                    } else {
                        PostHogSDK.shared.capture("audio_recording_started")
                        isRecording = true
                    }
                }
            } else {
                DispatchQueue.main.async {
                    recordingErrorAlertMessage = "An unknown error occured. Recording start/stop error."
                    showRecordingErrorOverlay = true
                    isRecording = false
                }
            }
            
            audioRecorder.onFinishedRecording = { success in
                handleRecorderFinishedRecording(success: success)
            }
            
            audioRecorder.onErrorEncoding = { error in
                handleErrorEncoding(error: error)
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }
    
    private func formattedTime(_ seconds: TimeInterval) -> String {
        let totalSeconds = Int(seconds)
        let hrs = totalSeconds / 3600
        let mins = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60

        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        } else {
            return String(format: "%02d:%02d", mins, secs)
        }
    }
    
    private func handleRecorderFinishedRecording(success: Bool) {
        print("handleRecorderFinishedRecording — success: \(success)")
        
        guard success == true else {
            isSaving = false
            isConverting = false
            savingErrorAlertTitle = "Saving Error"
            savingErrorAlertMessage = "Something went wrong, please try again. Contact support if the issue persists."
            forceBackToHomeScreen = false
            showSavingErrorAlert = true
            PostHogSDK.shared.capture("audio_recording_recorder_finishing_error")
            
            storageManager.endBackgroundTaskForSavingRecording()
            
            return
        }
        
        convertRecordingToNotes()
    }
    
    private func handleErrorEncoding(error: Error?) {
        let errorMessage = error?.localizedDescription ?? "Unknown error"
        print("Encoding error occurred: \(errorMessage)")
        
        isSaving = false
        isConverting = false
        savingErrorAlertTitle = "Saving Error"
        savingErrorAlertMessage = "Something went wrong, please try again. Contact support if the issue persists."
        forceBackToHomeScreen = false
        showSavingErrorAlert = true
        PostHogSDK.shared.capture("audio_recording_encoding_error", properties: ["error": errorMessage])
    }
    
    private func convertRecordingToNotes() {
        Task {
            DispatchQueue.main.async {
                processingStatus = .processing
            }
            
            guard isSaving == false else {
                return
            }
            
            isSaving = true
            isConverting = true
            print("starting")
            
            guard let uuidOfRecording = audioRecorder.uuidOfRecording else {
                print("Error: UUID of recording is nil")
                DispatchQueue.main.async {
                    isSaving = false
                    isConverting = false
                    savingErrorAlertTitle = "Saving Error"
                    savingErrorAlertMessage = "Something went wrong, please try again. Contact support if the issue persists."
                    forceBackToHomeScreen = false
                    showSavingErrorAlert = true
                    PostHogSDK.shared.capture("audio_recording_uuid_of_recording_error")
                }
                return
            }
            
            guard let audioFilename = audioRecorder.audioFilename else {
                print("Error: filename of recording is nil")
                DispatchQueue.main.async {
                    isSaving = false
                    isConverting = false
                    savingErrorAlertTitle = "Saving Error"
                    savingErrorAlertMessage = "Something went wrong, please try again. Contact support if the issue persists."
                    forceBackToHomeScreen = false
                    showSavingErrorAlert = true
                    PostHogSDK.shared.capture("audio_recording_filename_error")
                }
                return
            }
            
            guard let audioStartTime = audioRecorder.startTime else {
                print("Error: start time of recording is nil")
                DispatchQueue.main.async {
                    isSaving = false
                    isConverting = false
                    savingErrorAlertTitle = "Saving Error"
                    savingErrorAlertMessage = "Something went wrong, please try again. Contact support if the issue persists."
                    forceBackToHomeScreen = false
                    showSavingErrorAlert = true
                    PostHogSDK.shared.capture("audio_recording_start_time_error")
                }
                return
            }
            
            var recordingDuration = audioRecorder.recordingDuration // use audio recorder's duration by defeault... it ends up being a split second shorter than AVAsset's duration value
            // get audio duration via AVAsset
            guard let documentsDirectory = FileManager.documentsDirectory else {
                fatalError("Documents directory not found")
            }
            let audioFilepath = documentsDirectory.appendingPathComponent(audioFilename)
            let asset = AVAsset(url: audioFilepath)
            do {
                let duration = try await asset.load(.duration)
                recordingDuration = CMTimeGetSeconds(duration)
            } catch {
                PostHogSDK.shared.capture("audio_recording_asset_duration_failed", properties: ["error": "\(error.localizedDescription)"])
            }
            
            // NOTE: this should essentially never happen... the user should be forced back to the login screen if they're not logged in
            guard let userId = Auth.auth().currentUser?.uid else {
                print("Error: User ID is nil")
                DispatchQueue.main.async {
                    isSaving = false
                    isConverting = false
                    savingErrorAlertTitle = "Saving Error"
                    savingErrorAlertMessage = "Not logged in. Make sure you're connected to the internet. Contact support if the issue persists."
                    forceBackToHomeScreen = true
                    showSavingErrorAlert = true
                    PostHogSDK.shared.capture("audio_recording_user_id_error")
                }
                return
            }
            
            storageManager.processAudioRecordingAndGenerateNotes(
                userId: userId,
                audioFilename: audioFilename,
                audioDownloadURL: nil,
                dateCreated: audioStartTime,
                audioDurationSeconds: recordingDuration,
                transcriptLanguageCode: selectedTranscriptLanguageOption.languageCode,
                outputLanguageCode: selectedOutputLanguageOption.languageCode,
                recordingDescription: recordingDescription,
                additionalInstructions: recordingAdditionalInstructions,
                keywordString: recordingKeywordString,
                minuteType: .audioRecording,
                uuidToSave: uuidOfRecording) { progress in
                    // Handle progress updates here if needed
                    print("processing \(progress)")
                    // set the progress to the state
                    self.processingStatus = progress.step
                } onTranscriptionComplete: { transcriptData in
                    print("Transcription successful: \(transcriptData.transcriptObj)")
                } onNotesGenerated: { notes, emoji, title in
                    print("Notes:", notes)
                    print("Emoji:", emoji)
                    print("Title:", title)
                } onError: { error in
                    
                    isSaving = false
                    isConverting = false
                    
                    storageManager.endBackgroundTaskForSavingRecording()
                    
                    guard didUserExitWhileSaving == false else {
                        return // if the user has already left this screen, don't show errors
                    }
                    
                    showSavingErrorAlert = true
                    
                    // Note: we stay on this screen if audio file is unreachable — so that hopefull the user can try again
                    switch error {
                    case SaveAudioError.localFileNotReachableNoError:
                        savingErrorAlertTitle = "Saving Error"
                        savingErrorAlertMessage = "Something went wrong, please try again. Contact support if the issue persists."
                        forceBackToHomeScreen = false
                    case SaveAudioError.localFileNotReachable(_):
                        savingErrorAlertTitle = "Saving Error"
                        savingErrorAlertMessage = "Something went wrong, please try again. Contact support if the issue persists."
                        forceBackToHomeScreen = false
                    default:
                        savingErrorAlertTitle = "Audio processing unsuccessful"
                        self.savingErrorAlertMessage = "Your recording has been saved. Processing will automatically retry."
                        forceBackToHomeScreen = true
                    }
                } onCompletion: { displayData, success in
                    self.isSaving = false
                    self.isConverting = false
                    
                    // only do navigation to details view if the user is still on this screen
                    if didUserExitWhileSaving == false {
                        navigateBackToHomeScreen()
                        let navigateToMinutesInfo = NavigateToMinutesInfo(minutesID: displayData.id, searchQuery: nil)
                        self.navManager.path.append(navigateToMinutesInfo) // show screen with details
                    }
                    
                    storageManager.endBackgroundTaskForSavingRecording()
                    
                    // update the number of notes that a user has created
                    purchasesManager.checkIfUserExceededFreeLimit(userID: userId) { hasExceededFreeLimit in
                        //
                    }
                }
        }
    }
    
    private func navigateBackToHomeScreen() {
        try? self.audioRecorder.deactivateAudioSession()
        self.navManager.path.removeLast()
    }
}

#Preview {
    AudioRecordingView()
}
