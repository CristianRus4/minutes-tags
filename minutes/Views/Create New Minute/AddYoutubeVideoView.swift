//
//  AddYoutubeVideoView.swift
//  minutes
//
//  Created by Declan Gessel2 on 6/10/24.
//

import SwiftUI
import FirebaseFirestore
import FirebaseAuth
import PostHog

struct AddYoutubeVideoView: View {
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var purchasesManager = PurchasesManager.shared
    
    @State private var youtubeLink: String = ""
    @State private var additionalInstructions = ""
    @FocusState private var linkIsFocused
    @State private var isLoading = false
    @State private var showErrorAlert = false
    @State private var errorAlertText = "An unknown error occured."
    @State private var selectedOutputLanguageOption: LanguageOption
    @State private var processingStatus: ProcessingStatus = .processing
    
    @State private var backgroundTaskIdentifierForAddingYouTubeVideo: UIBackgroundTaskIdentifier? = .invalid

    init() {
        let defaultLanguage = languageOptions.first!
        
        if let summaryData = UserDefaults.standard.data(forKey: "selectedOutputLanguageOption"),
           let summaryLanguage = try? JSONDecoder().decode(LanguageOption.self, from: summaryData) {
            _selectedOutputLanguageOption = State(initialValue: summaryLanguage)
        } else {
            _selectedOutputLanguageOption = State(initialValue: defaultLanguage)
        }
    }
    
    var body: some View {
        VStack {
            if isLoading {
                VStack {
                    LoadingView(processingStatus: processingStatus, audioSeconds: 30)
                        .padding()
                        .padding()
                    Spacer()
                }
                .transition(.opacity)
            } else {
                VStack (alignment: .leading) {
                    Text("YouTube video notes")
                        .font(.title2)
                        .bold()
                        .padding(.bottom, 5)
                    Text("Paste a YouTube link for transcript & notes:")
                    HStack {
                        TextField("https://...", text: $youtubeLink)
                            .frame(height: 50)
                            .focused($linkIsFocused)
                            .onAppear {
                                linkIsFocused = true
                            }
                            .onTapGesture {
                                linkIsFocused = true
                            }
                        Button(action: {
                            HapticManager.feedback(.action)
                            if let clipboardContent = UIPasteboard.general.string {
                                youtubeLink = clipboardContent
                            }
                        }) {
                            HStack {
                                Image(systemName: "doc.on.clipboard")
                                Text("Tap to Paste")
                                    .padding(.leading, -3)
                            }
                            .font(.caption)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 10)
                            .background(Color.white)
                            .foregroundColor(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .shadow(radius: 1)
                            //                    .shadow(radius: 1)
                            
                        }
                    }
                    .padding(.horizontal, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.gray.opacity(0.1))
                        
                    )
                    
                    //            Text("Additional Instructions:")
                    //                .bold()
                    //            TextField("i.e. use direct quotes", text: $additionalInstructions)
                    //                .frame(height: 50)
                    //                .padding(.horizontal, 10)
                    //                .background(
                    //                    RoundedRectangle(cornerRadius: 10)
                    //                        .fill(Color.gray.opacity(0.1))
                    //                )
                    //
                    //                                Text("Summary Language")
                    //                        .font(.subheadline)
                    //                        .foregroundColor(.black)
                    //                        .bold()
                    //                        .padding(.top, 10)
                    //
                    //                    Picker("Select Summary Language", selection: $selectedOutputLanguageOption) {
                    //                        ForEach(languageOptions) { option in
                    //                            Text(option.languageName).tag(option)
                    //                        }
                    //                    }
                    //                    .pickerStyle(MenuPickerStyle())
                    //                    .onChange(of: selectedOutputLanguageOption) { newValue in
                    //                        HapticManager.feedback(.selection)
                    //                        if let encoded = try? JSONEncoder().encode(newValue) {
                    //                            UserDefaults.standard.set(encoded, forKey: "selectedOutputLanguageOption")
                    //                        }
                    //                    }
                    Spacer()
                    VStack {
                        Group {
                            Text("YouTube Shorts, Live, private, and unlisted videos are not supported. For these formats, use ") +
                            Text("direct file upload")
                                .foregroundColor(.blue)
                            +
                            Text(".")
                        }
                        .multilineTextAlignment(.center)
                        .font(.caption)
                        .foregroundStyle(.gray)
                        .onTapGesture {
                            navManager.path.removeLast()
                            navManager.path.append(ViewType.UploadVideoView)
                        }
                        
                        //TODO: make paidstatus correct
                        RoundWidePrimaryButton(title: "Transcribe & Summarize", backgroundColor: .blue, isFullyRounded: true, isLoading: isLoading) {
                            HapticManager.feedback(.action, prepare: true)
                            PostHogSDK.shared.capture("youtube_video_notes_start_button_tapped")
                            handleYoutubeVideo(videoLink: youtubeLink, selectedLanguageCode: selectedOutputLanguageOption.languageCode, selectedLanguageName: selectedOutputLanguageOption.languageName, customInstructions: additionalInstructions, paidStatus: "unlimited")
                        }
                        .padding(.vertical, 5)
                    }
                }
                .padding()
                .alert(isPresented: $showErrorAlert) {
                    Alert(
                        title: Text("Error"),
                        message: Text(errorAlertText),
                        primaryButton: .cancel(Text("Dismiss")),
                        secondaryButton: .default(Text("Go to File Upload")) {
                            navManager.path.removeLast()
                            navManager.path.append(ViewType.UploadVideoView)
                        }
                    )
                }
            }
        }
        .animation(.easeOut, value: isLoading)
    }

        
    // func handleYoutubeVideo(videoLink: String?, selectedLanguageCode: String = "en", selectedLanguageName: String, customInstructions: String, paidStatus: String, completion: @escaping (MinutesDisplayData?, String?) -> Void) {
    //     guard let videoLink = videoLink, !videoLink.isEmpty else {
    //         print("Please enter a link")
    //         completion(nil, "YouTube video link is empty. Tap 'Paste' to paste text from your clipboard.")
    //         return
    //     }

    //     var videoId: String = ""

    //     if videoLink.contains("youtube.com/shorts") || videoLink.contains("youtu.be/shorts") {
    //         print("YouTube Shorts are not supported.")
    //         completion(nil, "YouTube Shorts are not supported. Try another YouTube video or download the audio file and upload it to the app directly.")
    //         return
    //     } else if videoLink.contains("youtube.com/live") || videoLink.contains("youtu.be/live") {
    //         print("YouTube Live videos are not supported.")
    //         completion(nil, "YouTube Live videos are not supported. Try another YouTube video or download the audio file and upload it to the app directly.")
    //         return
    //     } else if videoLink.contains("youtube.com") {
    //         videoId = videoLink.components(separatedBy: "v=").last ?? ""
    //     } else if videoLink.contains("youtu.be") {
    //         videoId = videoLink.components(separatedBy: "youtu.be/").last ?? ""
    //     } else {
    //         print("Please enter a valid YouTube link.")
    //         completion(nil, "Link is invalid. Please try again or download the audio file and upload it to the app directly.")
    //         return
    //     }

    //     if let ampersandPosition = videoId.firstIndex(of: "&") {
    //         videoId = String(videoId[..<ampersandPosition])
    //     } else if let questionMarkPosition = videoId.firstIndex(of: "?") {
    //         videoId = String(videoId[..<questionMarkPosition])
    //     }

    //     let url = URL(string: "https://server.myminutes.ai/api/transcript/youtube")!
    //     var request = URLRequest(url: url)
    //     request.httpMethod = "POST"
    //     request.addValue("application/json", forHTTPHeaderField: "Content-Type")

    //     let body: [String: Any] = [
    //             "videoId": videoId,
    //             "languageCode": selectedLanguageCode
    //     ]
    //     request.httpBody = try? JSONSerialization.data(withJSONObject: body)

    //     URLSession.shared.dataTask(with: request) { data, response, error in
    //         guard let data = data, error == nil else {
    //             print("Network error: \(error?.localizedDescription ?? "Unknown error")")
    //             return
    //         }
            
    //         if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode != 200 {
    //             print("Server responded with status: \(httpResponse.statusCode)")
    //             return
    //         }
            
    //         do {
    //             if let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
    //                 if let error = json["error"] as? String {
    //                     print("Server responded with error: \(error)")
    //                     completion(nil, "Transcript is unavailable. This could be due to the video being private, unlisted, or too old to be supported. Try a different video, or download the audio file and upload it directly to Minutes AI.")
    //                 } else if let transcriptString = json["transcriptString"] as? String? {
    //                     print("transcriptString", transcriptString)
    //                     var transcriptObj: [TranscriptEntry] = []
    //                     do {
    //                     let jsonDecoder = JSONDecoder()
    //                     if let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any], let transcriptEntriesData = json["transcriptObj"] as? [[String: Any]] {
    //                             let jsonData = try JSONSerialization.data(withJSONObject: transcriptEntriesData)
    //                             let transcriptEntries = try jsonDecoder.decode([TranscriptEntry].self, from: jsonData)
    //                             print("transcriptObj", transcriptEntries)
    //                             transcriptObj = transcriptEntries
    //                         }
    //                      } catch {
    //                         print("JSON error: \(error.localizedDescription)")
    //                         }
    //                     // let transcriptObj = json["transcriptObj"] as? [TranscriptEntry]
             
    //                     print("transcriptObj", transcriptObj)
    //                     let title = json["title"] as? String
    //                     let channel = json["channel"] as? String
    //                     // Parse as Double first, then convert to Float
    //                     let durationSecondsDouble = json["durationSeconds"] as? Double ?? 0.0
    //                     let durationSeconds = Float(durationSecondsDouble)
    //                     print("durationSeconds", durationSeconds)
    //                     print("durationSecondsJSON", json["durationSeconds"])

    //                     print("jsonLOL", json)
    //                     if let transcript = transcriptString, transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
    //                         print("Error: No transcript was found.")
    //                         completion(nil, "There is no transcript available for this Youtube video. Try a different video, or download the video and upload it separately.")
    //                         PostHogSDK.shared.capture("youtube_video_notes_no_transcript_found")
    //                         return
    //                     }
                        
    //                     APIManager.fetchNotesFromTranscript(transcriptObj: transcriptObj, language: selectedLanguageName, paidStatus: paidStatus, recordingDescription: "", recordingAdditionalInstructions: customInstructions, recordingKeywordString: "") { result in
    //                         switch result {
    //                         case .success(let (notes, emoji, title)):
    //                             print("Notes:", notes)
    //                             print("Emoji:", emoji)
    //                             print("Title:", title)

    //                             StorageManager.saveNewMinutesObjectToFirebase(
    //                                 userID: Auth.auth().currentUser?.uid ?? "error",
    //                                 uuidToSave: UUID().uuidString,
    //                                 name: title,
    //                                 emoji: emoji,
    //                                 dateCreated: Date(),
    //                                 durationInSeconds: Int(durationSeconds),
    //                                 transcriptData: TranscriptData(title: title, transcriptObj: transcriptObj, durationSeconds: durationSeconds),
    //                                 notes: notes,
    //                                 chatMessages: [],
    //                                 minuteType: .youtubeVideo,
    //                                 additionalInstructions: customInstructions,
    //                                 youtubeLink: URL(string: videoLink)
    //                             ) { minutesDisplayData in
    //                                 if let minutesDisplayData = minutesDisplayData {
    //                                     // Handle the returned MinutesDisplayData object
    //                                     completion(minutesDisplayData, nil)
    //                                     print("MinutesDisplayData object: \(minutesDisplayData)")
    //                                     // You can update the UI or perform other actions with the minutesDisplayData object here

    //                                 } else {
    //                                     // Handle the error case
    //                                     print("Failed to save MinutesObject to Firebase.")
    //                                     completion(nil, "Failed to save video notes. Please try again.")
    //                                 }
    //                             }

    //                         case .failure(let error):
    //                             var errorMessage: String
    //                             switch error {
    //                             case .networkError(let err):
    //                                 errorMessage = "Network error: \(err.localizedDescription)"
    //                             case .serverError(let code):
    //                                 errorMessage = "Server error with status code: \(code)"
    //                             case .decodingError(let err):
    //                                 errorMessage = "Decoding error: \(err.localizedDescription)"
    //                             case .unexpectedResponse:
    //                                 errorMessage = "Unexpected response from the server"
    //                             case .customError(let message):
    //                                 errorMessage = message
    //                             }
    //                             print("Error: \(errorMessage)")
    //                             completion(nil, errorMessage)
    //                         }
    //                     }
    //                 }
    //             } else {
    //                 print("Received data is not a JSON object.")
    //                 completion(nil, "An error occured. Please try again.")
    //             }
    //         } catch {
    //             print("JSON error: \(error.localizedDescription)")
    //             completion(nil, "An error occured. Please try again.")
    //         }
    //     }.resume()
    // }


    func handleYoutubeVideo(videoLink: String?, selectedLanguageCode: String = "en", selectedLanguageName: String, customInstructions: String, paidStatus: String) {
        print("starting youtube video processing for \(videoLink ?? "unknown")")

        guard let videoLink = videoLink, !videoLink.isEmpty else {
            print("Please enter a link")
//            completion(nil, "YouTube video link is empty. Tap 'Paste' to paste text from your clipboard.")
            errorAlertText = "YouTube video link is empty. Tap 'Paste' to paste text from your clipboard."
            showErrorAlert = true
            isLoading = false
            return
        }

        var videoId: String = ""

        if videoLink.contains("youtube.com/shorts") || videoLink.contains("youtu.be/shorts") {
            print("YouTube Shorts are not supported.")
            errorAlertText = "YouTube Shorts are not supported. Try another YouTube video or download the audio file and upload it to the app directly."
            showErrorAlert = true
            isLoading = false
            return
        } else if videoLink.contains("youtube.com/live") || videoLink.contains("youtu.be/live") {
            print("YouTube Live videos are not supported.")
            errorAlertText = "YouTube Live videos are not supported. Try another YouTube video or download the audio file and upload it to the app directly."
            showErrorAlert = true
            isLoading = false
            return
        } else if videoLink.contains("youtube.com") {
            videoId = videoLink.components(separatedBy: "v=").last ?? ""
        } else if videoLink.contains("youtu.be") {
            videoId = videoLink.components(separatedBy: "youtu.be/").last ?? ""
        } else {
            print("Please enter a valid YouTube link.")
            errorAlertText = "Link is invalid. Please try again or download the audio file and upload it to the app directly."
            showErrorAlert = true
            isLoading = false
            return
        }

        if let ampersandPosition = videoId.firstIndex(of: "&") {
            videoId = String(videoId[..<ampersandPosition])
        } else if let questionMarkPosition = videoId.firstIndex(of: "?") {
            videoId = String(videoId[..<questionMarkPosition])
        }

        Task {
            DispatchQueue.main.async {
                processingStatus = .processing
            }

            if !isLoading {
                isLoading = true
                let uuid = UUID().uuidString
                
                guard let userId = Auth.auth().currentUser?.uid else {
                    print("Error: User ID is nil")
                    isLoading = false
                    return
                }
                
                beginBackgroundTaskForAddingYouTubeVideo()
                
                // Process audio and generate notes
                do {
                    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                        
                        let youtubeLink = "https://www.youtube.com/watch?v=\(videoId)"
                        
                        APIManager.processAudioAndGenerateNotes(
                            userId: userId,
                            audioUrl: youtubeLink,
                            youtubeLink: youtubeLink,
                            dateCreated: Date(),
                            audioDurationSeconds: 0, // zero seconds for YouTube video
                            transcriptLanguageCode: selectedLanguageCode,
                            outputLanguageCode: selectedLanguageCode,
                            recordingDescription: "",
                            additionalInstructions: customInstructions,
                            keywordString: "",
                            minuteType: .youtubeVideo,
                            uuidToSave: uuid,
                            onProgress: { progress in
                                // Handle progress updates here if needed
                                print("Processing \(progress)")
                                // set the progress to the state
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
                                    self.isLoading = false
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
                                    
                                    endBackgroundTaskForAddingYouTubeVideo()
                                }
                            },
                            onCompletion: { displayData, success in
                                DispatchQueue.main.async {
                                    self.isLoading = false
                                    self.navManager.path.removeLast()
                                    let navigateToMinutesInfo = NavigateToMinutesInfo(minutesID: displayData.id, searchQuery: nil)
                                    self.navManager.path.append(navigateToMinutesInfo)
                                    if success {
                                        PostHogSDK.shared.capture("youtube_video_minutes_notes_creation_success")
                                    }
                                    
                                    endBackgroundTaskForAddingYouTubeVideo()
                                    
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
                        self.isLoading = false
                        // Handle error (e.g., show an alert to the user)
                    }
                }
            }
        }
    }
    
    private func beginBackgroundTaskForAddingYouTubeVideo() {
        // begin background task — so that our app can continue processing for up to 30 seconds after the app is backgrounded

        backgroundTaskIdentifierForAddingYouTubeVideo = UIApplication.shared.beginBackgroundTask {
            endBackgroundTaskForAddingYouTubeVideo()
            print("background task time expired")
        }
    }
    
    private func endBackgroundTaskForAddingYouTubeVideo() {
        if let backgroundTaskIdentifier = backgroundTaskIdentifierForAddingYouTubeVideo, backgroundTaskIdentifier != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskIdentifier)
            backgroundTaskIdentifierForAddingYouTubeVideo = .invalid
            print("background task ended")
        }
    }
}

#Preview {
    AddYoutubeVideoView()
}
