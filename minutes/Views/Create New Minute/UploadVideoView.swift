//
//  UploadVideo.swift
//  minutes
//
//  Created by Declan Gessel2 on 6/10/24.
//


import SwiftUI
import FirebaseFirestore
import FirebaseAuth
import PostHog
import AVFoundation

struct UploadVideoView: View {
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var purchasesManager = PurchasesManager.shared
    
    @State private var isFilePickerPresented = false
    @State private var additionalInstructions = ""
    @State private var fileName: String? = nil  // State to store the file name
    @State private var isProcessingAudio = false
    @State private var showErrorAlert = false
    @State private var errorMessage = ""
    
    @State private var selectedTranscriptLanguageOption: LanguageOption
    @State private var selectedOutputLanguageOption: LanguageOption
    @State private var audioDuration: Float = 0
    @State private var processingStatus: ProcessingStatus = .processing
    @State private var uploadProgress: Double? = nil
    @State private var showConfirmExitAlert = false
    
    @State private var backgroundTaskIdentifierForUploadingVideo: UIBackgroundTaskIdentifier? = .invalid
    
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass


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
        VStack {
            HStack {
                Spacer()
                Button {
                    HapticManager.feedback(.action)
                    if !isProcessingAudio {
                        navManager.path.removeLast()
                    } else {
                        showConfirmExitAlert = true
                    }
                } label: {
                    Image(systemName: "xmark")
                        .padding(.top)
                        .padding(.horizontal)
                        .foregroundStyle(.gray)
                    
                }
            }
            .alert("⚠️ Warning", isPresented: $showConfirmExitAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Exit", role: .destructive) {
                    isProcessingAudio = false
                    navManager.path.removeLast()
                }
            } message: {
                Text("Audio file processing has already started. Are you sure?")
            }
            
            if isProcessingAudio {
                VStack {
                    LoadingView(processingStatus: processingStatus, audioSeconds: audioDuration, uploadProgress: uploadProgress)
                        .padding()
                        .padding()
                    Spacer()
                }
                .transition(.opacity)
            } else {
                VStack(alignment: .leading) {
                    Text("Upload a file")
                        .font(.title2)
                        .bold()
                        .padding(.bottom, 5)
                    
                    Text("Select a video or audio file for transcript and notes.")
                    
                    Text("Audio Language")
                        .font(.subheadline)
                        .foregroundColor(.black)
                        .bold()
                        .padding(.top, 10)
                    
                    Picker("Select Audio Language", selection: $selectedTranscriptLanguageOption) {
                        ForEach(languageOptions) { option in
                            Text(option.languageName).tag(option)
                        }
                    }
                    .pickerStyle(MenuPickerStyle())
                    .onChange(of: selectedTranscriptLanguageOption) { newValue in
                        HapticManager.feedback(.selection)
                        if let encoded = try? JSONEncoder().encode(newValue) {
                            UserDefaults.standard.set(encoded, forKey: "selectedTranscriptLanguageOption")
                        }
                    }
                    
                    Text("Summary Language")
                        .font(.subheadline)
                        .foregroundColor(.black)
                        .bold()
                        .padding(.top, 10)
                    
                    Picker("Select Summary Language", selection: $selectedOutputLanguageOption) {
                        ForEach(languageOptions) { option in
                            Text(option.languageName).tag(option)
                        }
                    }
                    .pickerStyle(MenuPickerStyle())
                    .onChange(of: selectedOutputLanguageOption) { newValue in
                        HapticManager.feedback(.selection)
                        if let encoded = try? JSONEncoder().encode(newValue) {
                            UserDefaults.standard.set(encoded, forKey: "selectedOutputLanguageOption")
                        }
                    }
                    
                    
                    if let fileName = fileName {
                        HStack {
                            ProgressView()
                                .padding(.horizontal, 10)
                            Text("Transcribing file: \(fileName)")
                                .foregroundStyle(.blue)
                            Spacer()
                        }
                        .padding(.vertical)
                    } else {
                        RoundWidePrimaryButton(title: "Select file", backgroundColor: .blue, isFullyRounded: true) {
                            HapticManager.feedback(.action)
                            isFilePickerPresented = true
                        }
                        
                        .padding(.vertical, 5)
                        .fileImporter(
                            isPresented: $isFilePickerPresented,
                            allowedContentTypes: [.audio, .movie],
                            allowsMultipleSelection: false
                        ) { result in
                            Task {
                                do {
                                    switch result {
                                    case .success(let urls):
                                        if let url = urls.first {
                                            let canAccess = url.startAccessingSecurityScopedResource()
                                            defer { url.stopAccessingSecurityScopedResource() }
                                            
                                            if canAccess {
                                                // Check file type
                                                let supportedTypes = ["mp3", "mp4", "mpeg", "mpga", "m4a", "wav", "webm"]
                                                guard supportedTypes.contains(url.pathExtension.lowercased()) else {
                                                    throw NSError(domain: "FileError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unsupported file type. Please upload a file in one of these formats: mp3, mp4, mpeg, mpga, m4a, wav, or webm."])
                                                }
                                                
                                                // Check file size
                                                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                                                let fileSize = attributes[.size] as? Int64 ?? 0
                                                guard fileSize <= 200 * 1024 * 1024 else { // 200 MB in bytes
                                                    throw NSError(domain: "FileError", code: 2, userInfo: [NSLocalizedDescriptionKey: "The file is too large. Please upload a file smaller than 200 MB."])
                                                }
                                                
                                                // Check file duration
                                                let asset = AVAsset(url: url)
                                                let duration = try await asset.load(.duration)
                                                audioDuration = Float(duration.seconds)
                                                guard duration.seconds >= 0.01 else {
                                                    throw NSError(domain: "FileError", code: 3, userInfo: [NSLocalizedDescriptionKey: "The file is too short. Please upload a file that is at least 0.01 seconds long."])
                                                }
                                                
                                                let fileData = try Data(contentsOf: url)
                                                fileName = url.lastPathComponent
                                                uploadVideo(fileData: fileData, fileName: fileName, duration: Float(duration.seconds))
                                                PostHogSDK.shared.capture("file_uploaded")
                                            } else {
                                                throw NSError(domain: "FileError", code: 4, userInfo: [NSLocalizedDescriptionKey: "Unable to access the file. Please try selecting the file again."])
                                            }
                                        }
                                    case .failure(let error):
                                        throw NSError(domain: "FileError", code: 5, userInfo: [NSLocalizedDescriptionKey: "There was an error selecting the file. Please try again or choose a different file. " + error.localizedDescription])
                                    }
                                } catch {
                                    await MainActor.run {
                                        self.errorMessage = error.localizedDescription
                                        self.showErrorAlert = true
                                    }
                                }
                            }
                        }
                        
                    }
                    //            Text("Additional Instructions:")
                    //                .bold()
                    //            TextField("i.e. use direct quotes", text: $additionalInstructions)
                    //                .padding(.vertical, 15)
                    //                .padding(.horizontal, 10)
                    //                .background(
                    //                    RoundedRectangle(cornerRadius: 10)
                    //                        .fill(Color.gray.opacity(0.1))
                    //                )
                    
                    
                    
                    Spacer()
                }
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = true
                }
                .onDisappear {
                    UIApplication.shared.isIdleTimerDisabled = false
                }
                .alert(isPresented: $showErrorAlert) {
                    Alert(
                        title: Text("Error"),
                        message: Text(errorMessage),
                        dismissButton: .default(Text("OK")) {
                            navManager.path.removeLast()
                        }
                    )
                }
                //        .onAppear {
                //            isFilePickerPresented = true
                //        }
                .padding()
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: isProcessingAudio)
    }
    
    
    // Function to upload video
    func uploadVideo(fileData: Data, fileName: String?, duration: Float) {
        print("Uploading video data for file: \(fileName ?? "unknown")")
        Task {
            DispatchQueue.main.async {
                processingStatus = .processing
            }

            if !isProcessingAudio {
                isProcessingAudio = true
                let uuid = UUID().uuidString
                
                guard let userId = Auth.auth().currentUser?.uid else {
                    print("Error: User ID is nil")
                    isProcessingAudio = false
                    return
                }
                
                beginBackgroundTaskForUploadingVideo()
                
                var downloadUrl = ""
                do {
                    downloadUrl = await StorageManager.saveAudioFromData(
                        userId: userId,
                        data: fileData,
                        uuidToSave: uuid,
                        onProgress: { progress in
                            self.uploadProgress = progress
                        }
                    )
                    DispatchQueue.main.async {
                        self.uploadProgress = nil
                    }
                    if downloadUrl.isEmpty {
                        throw NSError(domain: "UploadError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to save audio data"])
                    }
                } catch {
                    print("Error: Failed to save audio data - \(error.localizedDescription)")
                    isProcessingAudio = false
                    return
                }
                
                // Process audio and generate notes
                do {
                    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                        APIManager.processAudioAndGenerateNotes(
                            userId: userId,
                            audioUrl: downloadUrl,
                            dateCreated: Date(),
                            audioDurationSeconds: duration,
                            transcriptLanguageCode: selectedTranscriptLanguageOption.languageCode,
                            outputLanguageCode: selectedOutputLanguageOption.languageCode,
                            recordingDescription: "",
                            additionalInstructions: additionalInstructions,
                            keywordString: "",
                            minuteType: .uploadedFile,
                            uuidToSave: uuid,
                            onProgress: { progress in
                                self.processingStatus = progress.step
                            },
                            onTranscriptionComplete: { transcriptData in
                                print("Transcription successful: \(transcriptData.transcriptObj)")
                            },
                            onNotesGenerated: { notes, emoji, title in
                                print("Notes:", notes)
                                print("Emoji:", emoji)
                                print("Title:", title)
                            },
                            onError: { error in
                                DispatchQueue.main.async {
                                    self.isProcessingAudio = false
                                    self.fileName = nil
                                    switch error {
                                    case .startTranscriptionAndSummaryTaskError(let message):
                                        PostHogSDK.shared.capture("upload_file_transcription_summary_error", properties: ["error": message])
                                    case .pollMinutesTaskStatusError(let message):
                                        PostHogSDK.shared.capture("upload_file_poll_minutes_error", properties: ["error": message])
                                    case .notesGenerationError(let message):
                                        PostHogSDK.shared.capture("upload_file_notes_error", properties: ["error": message])
                                    case .savingError(let message):
                                        PostHogSDK.shared.capture("upload_file_saving_error", properties: ["error": message])
                                    case .unknownError(let message):
                                        PostHogSDK.shared.capture("upload_file_unknown_error", properties: ["error": message])
                                    }
                                    
                                    endBackgroundTaskForUploadingVideo()
                                }
                            },
                            onCompletion: { displayData, success in
                                DispatchQueue.main.async {
                                    self.isProcessingAudio = false
                                    self.fileName = nil
                                    self.navManager.path.removeLast()
                                    let navigateToMinutesInfo = NavigateToMinutesInfo(minutesID: displayData.id, searchQuery: nil)
                                    self.navManager.path.append(navigateToMinutesInfo)
                                    if success {
                                        PostHogSDK.shared.capture("upload_file_minutes_notes_creation_success")
                                    }
                                    
                                    endBackgroundTaskForUploadingVideo()
                                    
                                    // update the number of notes that a user has created
                                    purchasesManager.checkIfUserExceededFreeLimit(userID: userId) { hasExceededFreeLimit in
                                        //
                                    }
                                }
                                continuation.resume()
                            }
                        )
                    }
                } catch {
                    print("Error during processing: \(error.localizedDescription)")
                    DispatchQueue.main.async {
                        self.isProcessingAudio = false
                        self.fileName = nil
                        // Handle error (e.g., show an alert to the user)
                    }
                }
            }
        }
    }
    
    private func beginBackgroundTaskForUploadingVideo() {
        // begin background task — so that our app can continue processing for up to 30 seconds after the app is backgrounded

        backgroundTaskIdentifierForUploadingVideo = UIApplication.shared.beginBackgroundTask {
            endBackgroundTaskForUploadingVideo()
            print("background task time expired")
        }
    }
    
    private func endBackgroundTaskForUploadingVideo() {
        if let backgroundTaskIdentifier = backgroundTaskIdentifierForUploadingVideo, backgroundTaskIdentifier != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskIdentifier)
            backgroundTaskIdentifierForUploadingVideo = .invalid
            print("background task ended")
        }
    }
}

#Preview {
    UploadVideoView()
}
