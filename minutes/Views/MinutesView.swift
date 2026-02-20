//
//  MinutesView.swift
//  minutes
//
//  Created by Derrick Cai on 6/11/24.
//

import SwiftUI
import FirebaseAuth
import MarkdownUI
import AVFoundation
import PostHog

struct MinutesView: View {
    @ObservedObject private var authStore = AuthStore.shared
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var storageManager = StorageManager.shared
    @ObservedObject private var audioRecorder = AudioRecorder.shared
    @ObservedObject private var remoteConfigManager = RemoteConfigManager.shared
    @ObservedObject private var purchasesManager = PurchasesManager.shared
    
    let minutesID: String
    private var minutesDisplayData: MinutesDisplayData? {
        return storageManager.minutesDisplayDataList.first(where: { $0.id == minutesID })
    }
    @State private var highlightedStringsForName: [HighlightedString] = []
    @State private var highlightedMarkdownString: String? = nil
    let searchQuery: String?
    @State var selectedTab: SelectedTab = .minutes
    @State private var transcriptReady: Bool = false  // needed to access transcript and the ai summary
    @State private var markdownReady: Bool = false
    @State var chatMessages: [ChatMessage] = []
    @State var isEditingName = false
    @State var editedName = ""
    @State private var showErrorAlert = false
    @State private var errorMessage = ""
    
    @State private var audioURL: URL?
    @State private var audioPlayer: AVAudioPlayer?
    @State private var currentTime: TimeInterval = 0
    @State private var timer: Timer?
    @State private var isAudioPlayerReady = false
    @State private var isPlaying = false
    @State private var playbackRate: Float = 1.0
    
    @State private var isExporting = false
    @State private var isRetrying = false
    @State private var toolbarPlayTrigger = false
    
    @State private var showShareSheet = false
    
    @State private var isShowingTagSheet = false
    @State private var isShowingManageTagsSheet = false
    @State private var isShowingNewTagAlert = false
    @State private var newTagName = ""
    
    @Binding var isShowingFeedbackAlert: Bool

    @AppStorage(TagsDebugKeys.suggestionBanner) private var suggestionBannerEnabled = true
    @State private var isTagSuggestionBannerDismissed = false
    
    private var tagsForThisNote: [Tag] {
        storageManager.tags.filter { $0.idsOfMinutesObjects.contains(minutesID) }
    }
    
    private var topFiveTags: [Tag] {
        Array(storageManager.tags.sorted(by: { $0.name.lowercased() < $1.name.lowercased() }).prefix(5))
    }

    private var topFourUserTagsForSuggestionBanner: [Tag] {
        Array(storageManager.tags.sorted(by: { $0.order < $1.order }).prefix(3))
    }

    private var latestMinutesId: String? {
        storageManager.minutesDisplayDataList.max(by: { $0.dateCreated < $1.dateCreated })?.id
    }

    private var shouldShowTagSuggestionBanner: Bool {
        suggestionBannerEnabled &&
        !isTagSuggestionBannerDismissed &&
        latestMinutesId == minutesID &&
        !topFourUserTagsForSuggestionBanner.isEmpty
    }
    
    @ViewBuilder
    private var tagSuggestionBannerView: some View {
        if shouldShowTagSuggestionBanner {
            TagSuggestionBanner(
                tags: topFourUserTagsForSuggestionBanner,
                isSelected: { tag in
                    tag.idsOfMinutesObjects.contains(minutesID)
                },
                onToggleTag: { tag in
                    HapticManager.feedback(.selection)
                    toggleTag(tag)
                },
                onShowMoreTags: {
                    HapticManager.feedback(.action)
                    isShowingTagSheet = true
                },
                onDismiss: {
                    HapticManager.feedback(.action)
                    isTagSuggestionBannerDismissed = true
                    suggestionBannerEnabled = false
                }
            )
        }
    }
    
    @FocusState private var isNameFieldFocused: Bool
    
    @State private var speakerToEdit: String?
    
    @State private var processingStatus: ProcessingStatus = .processing
    
    @State private var backgroundTaskIdentifierForRetryingTranscription: UIBackgroundTaskIdentifier? = .invalid
    
    
    enum SelectedTab {
        case minutes
        case transcript
        case chat
    }
    
    var body: some View {
        ZStack {
            if let minutesDisplayData = minutesDisplayData {
                VStack (alignment: .leading) {
                    if !isEditingName {
                        HStack (alignment: .top) {
                            Button {
                                isEditingName = true
                                editedName = minutesDisplayData.name
                                HapticManager.feedback(.action)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                    isNameFieldFocused = true
                                }
                            } label: {
                                if let _ = searchQuery, !minutesDisplayData.name.isEmpty {
                                    highlightedText(highlightedStrings: highlightedStringsForName)
                                        .bold()
                                        .font(.title2)
                                        .multilineTextAlignment(.leading)
                                        .foregroundStyle(.black)
                                } else {
                                    Text(minutesDisplayData.name.isEmpty ? "Untitled" : minutesDisplayData.name)
                                        .bold()
                                        .font(.title2)
                                        .multilineTextAlignment(.leading)
                                        .foregroundStyle(.black)
                                }
                            }
                            Spacer()
                        }
                        .padding(.bottom, 5)
                    } else {
                        HStack (alignment: .top) {
                            TextField("Minutes title", text: $editedName, onCommit: {
                                updateMinutesName()
                            })
                            .font(.title2)
                            .bold()
                            .focused($isNameFieldFocused)
                            .submitLabel(.done)
                            Spacer()
                            Button {
                                updateMinutesName()
                                HapticManager.feedback(.action)
                            } label: {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.blue)
                                    .font(.title3)
                                    .bold()
                            }
                        }
                        .padding(.bottom, 5)
                        
                    }
                    
                    HStack {
                        Text(minutesDisplayData.dateCreated.formatted())
                        
                        // NOTE: only show duration if it's NOT a YouTube video with zero duration
                        if (minutesDisplayData.minuteType == .youtubeVideo && minutesDisplayData.durationInSeconds == 0) == false {
                            Image(systemName: "circle.fill")
                                .resizable()
                                .frame(width: 5, height: 5)
                            Text(formatDuration(seconds: minutesDisplayData.durationInSeconds))
                        }
                        
                        if let tag = storageManager.tags.first(where: { $0.idsOfMinutesObjects.contains(minutesDisplayData.id) }) {
                            Image(systemName: "circle.fill")
                                .resizable()
                                .frame(width: 5, height: 5)
                            TruncatedTagName(tag: tag)
                        }
                    }
                    .foregroundStyle(.gray)
                    .font(.caption)
                    .padding(.top, -5)
                    
                    ScrollView(.horizontal) {
                        HStack {
                            Button {
                                selectedTab = .minutes
                                HapticManager.feedback(.selection)
                            } label: {
                                HStack {
                                    Image(systemName: "list.bullet")
                                        .resizable()
                                        .frame(width: 14, height: 10)
                                    Text("Minutes")
                                }
                                .padding(.horizontal, 15)
                                .padding(.vertical, 5)
                                .foregroundStyle(selectedTab == .minutes ? .white : .blue)
                                .background(
                                    RoundedRectangle(cornerRadius: 30)
                                        .fill(selectedTab == .minutes ? .blue : .blue.opacity(0.2))
                                )
                            }
                            Button {
                                selectedTab = .transcript
                                HapticManager.feedback(.selection)
                            } label: {
                                HStack {
                                    Image(systemName: "text.bubble")
                                        .resizable()
                                        .frame(width: 15, height: 14)
                                    Text("Transcript")
                                }
                                .padding(.horizontal, 15)
                                .padding(.vertical, 5)
                                .foregroundStyle(selectedTab == .transcript ? .white : .blue)
                                .background(
                                    RoundedRectangle(cornerRadius: 30)
                                        .fill(selectedTab == .transcript ? .blue : .blue.opacity(0.2))
                                )
                            }
                            Button {
                                selectedTab = .chat
                                HapticManager.feedback(.selection)
                            } label: {
                                HStack {
                                    Image(systemName: "message")
                                        .resizable()
                                        .frame(width: 15, height: 14)
                                    Text("Chat")
                                }
                                .padding(.horizontal, 15)
                                .padding(.vertical, 5)
                                .foregroundStyle(selectedTab == .chat ? .white : .blue)
                                .background(
                                    RoundedRectangle(cornerRadius: 30)
                                        .fill(selectedTab == .chat ? .blue : .blue.opacity(0.2))
                                )
                            }
                        }
                        
                    }
                    .padding(.top, 5)
                    
                    Group {
                        if selectedTab == .minutes {
                            
                            if let notes = minutesDisplayData.notes, markdownReady == true {
                                ZStack(alignment: .topLeading) {
                                    ScrollView {
                                        VStack(alignment: .leading) {
                                            if let _ = searchQuery, let highlightedMarkdownString = highlightedMarkdownString {
                                                // show markdown with `code` highlights for the search query
                                                Markdown(highlightedMarkdownString)
                                                    .markdownTextStyle(\.code) {
                                                        FontFamilyVariant(.normal)
                                                        BackgroundColor(.appHighlightBackground)
                                                    }
                                            } else {
                                                // no search query — display Markdown normally
                                                Markdown(notes)
                                            }
                                            
                                            if notes.contains(Constants.transcriptionFailedHeaderText) || notes.contains(Constants.noteGenerationFailedHeaderText) {
                                                Button {
                                                    //try again
                                                    HapticManager.feedback(.action, prepare: true)
                                                    handleAudioRetry(uuidToSave: minutesDisplayData.id)
                                                } label: {
                                                    if isRetrying {
                                                        HStack {
                                                            LoadingView(processingStatus: processingStatus, audioSeconds: Float(minutesDisplayData.durationInSeconds))
                                                                .padding()
                                                        }
                                                        .onAppear {
                                                            UIApplication.shared.isIdleTimerDisabled = true
                                                        }
                                                        .onDisappear {
                                                            UIApplication.shared.isIdleTimerDisabled = false
                                                        }
                                                    } else {
                                                        Text("Retry Transcription & Summary")
                                                            .font(.headline)
                                                            .foregroundColor(.blue)
                                                            .padding()
                                                            .background(Color.white)
                                                            .overlay(
                                                                RoundedRectangle(cornerRadius: 10)
                                                                    .stroke(Color.blue, lineWidth: 2)
                                                            )
                                                            .cornerRadius(10)
                                                            .padding(.top)
                                                    }
                                                }
                                                
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        
                                        Divider()
                                            .foregroundStyle(.gray.opacity(0.3))
                                            .padding(.top, 20)
                                            .padding(.bottom, 10)
                                        FeedbackBanner(minutesDisplayData: minutesDisplayData, minutesText: minutesDisplayData.notes)
                                        tagSuggestionBannerView
                                            .padding(.bottom, 100)
                                    }
                                }
                            } else {
                                
                                Spacer()
                                
                                ProgressView()
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .padding(.top, 16)
                                    .listRowInsets(EdgeInsets())
                                    .listRowBackground(Color.clear)
                                
                                Spacer() // push content to bottom if notes are still loading
                            }
                        } else if selectedTab == .transcript {
                            if let _ = minutesDisplayData.transcriptData, transcriptReady == true {
                                ZStack(alignment: .topLeading) {
                                    TranscriptView(
                                        minutesDisplayData: minutesDisplayData,
                                        searchQuery: searchQuery
                                    )
                                }
                            } else {
                                Spacer()
                                
                                ProgressView()
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .padding(.top, 16)
                                    .listRowInsets(EdgeInsets())
                                    .listRowBackground(Color.clear)
                                
                                Spacer() // push content to bottom if notes are still loading
                            }
                        } else if selectedTab == .chat {
                            VStack(alignment: .center) {
                                ChatView(minutesDisplayData: minutesDisplayData, chatMessages: $chatMessages)
                            }
                        }
                    }
                    .padding(.top, 10)
                }
                if selectedTab != .chat {
                    VStack {
                        Spacer()
                        ReplayBar(
                            minutesDisplayData: minutesDisplayData,
                            isExporting: $isExporting,
                            externalPlayTrigger: $toolbarPlayTrigger
                        )
                    }
                }
                if isExporting {
                    VStack(spacing: 20) {
                        ProgressView()
                        Text("Exporting")
                            .font(.title3)
                            .foregroundStyle(.gray)
                    }
                    .padding(.vertical, 35)
                    .padding(.horizontal, 30)
                    .background {
                        ZStack {
                            RoundedRectangle(cornerRadius: 15)
                                .shadow(color: .black.opacity(0.15), radius: 4)
                                .foregroundStyle(.white)
                            
                            RoundedRectangle(cornerRadius: 15)
                                .foregroundStyle(.gray.opacity(0.1))
                        }
                    }
                }
            } else {
                // no minutes object found — show nothing
                
                // NOTE: we could show that the minutes object has been deleted — which is possible if the user deletes the object on another device while this screen is showing
            }
        }
        .padding(.top)
        .padding(.horizontal)
        .alert("Error", isPresented: $showErrorAlert) {
            Button("OK") {
                showErrorAlert = false
            }
        } message: {
            Text(errorMessage)
        }
        .onAppear {
            highlightFromSearchQueryIfNeeded()
            if selectedTab == .transcript { loadTranscriptAsync() }
            if selectedTab == .minutes { loadMarkdownAsync() }
        }
        .onChange(of: selectedTab) { newTab in
            if newTab == .transcript, !transcriptReady {
                loadTranscriptAsync()
            } else if newTab == .minutes, !markdownReady {
                loadMarkdownAsync()
            }
        }
        .onDisappear {
            let lastFeedbackShownTime = UserDefaults.standard.object(forKey: "lastFeedbackAlertShownTime") as? Date
            let timeSinceLastFeedback = Date().timeIntervalSince(lastFeedbackShownTime ?? .distantPast)
            let hasGivenFeedback = UserDefaults.standard.bool(forKey: "hasGivenFeedback")
            if timeSinceLastFeedback > (60 * 60 * 24), !hasGivenFeedback { // 24 hours in seconds
                isShowingFeedbackAlert = true
                UserDefaults.standard.set(Date(), forKey: "lastFeedbackAlertShownTime")
            }
            if shouldShowTagSuggestionBanner {
                suggestionBannerEnabled = false
            }
            timer?.invalidate()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let minutesDisplayData = minutesDisplayData {
                    // old share menu
                    //ShareMenu(isExporting: $isExporting, minutesDisplayData: minutesDisplayData, audioURL: $audioURL)
                    
                    Button {
                        showShareSheet = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundColor(.blue)
                    }
                    .sheet(isPresented: $showShareSheet) {
                        ShareView(
                            minutesID: minutesDisplayData.id,
                            isPresented: $showShareSheet,
                            isExporting: $isExporting,
                            audioURL: $audioURL
                        )
                    }
                } else {
                    EmptyView()
                }
            }
            if selectedTab != .chat, minutesDisplayData != nil {
                ToolbarItemGroup(placement: .bottomBar) {
                    Menu {
                        ForEach(topFiveTags) { tag in
                            Button {
                                HapticManager.feedback(.selection)
                                toggleTag(tag)
                            } label: {
                                HStack {
                                    Text(tag.name)
                                    if tag.idsOfMinutesObjects.contains(minutesID) {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                        if !storageManager.tags.isEmpty {
                            Divider()
                        }
                        Button {
                            HapticManager.feedback(.action)
                            isShowingTagSheet = true
                        } label: {
                            Label("More tags", systemImage: "tag")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "tag")
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundStyle(.primary)
                            if let first = tagsForThisNote.first?.name, !first.isEmpty {
                                Text(first)
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .lineLimit(1)
                                    .foregroundStyle(.primary)
                                if tagsForThisNote.count > 1 {
                                    Text(", +\(tagsForThisNote.count - 1)")
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.primary)
                                }
                            }
                        }
                    }
                    Spacer()
                    Button {
                        HapticManager.feedback(.action)
                        toolbarPlayTrigger.toggle()
                    } label: {
                        Label("Play", systemImage: "play.fill")
                            .font(.headline)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                }
            }
        }
        .sheet(isPresented: $isShowingTagSheet) {
            NavigationView {
                List {
                    Section {
                        ForEach(storageManager.tags.sorted(by: { $0.name.lowercased() < $1.name.lowercased() })) { tag in
                            HStack {
                                Text(tag.name)
                                    .foregroundColor(.primary)
                                Spacer()
                                if tag.idsOfMinutesObjects.contains(minutesID) {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.primary)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                HapticManager.feedback(.selection)
                                toggleTag(tag)
                            }
                        }
                        if storageManager.tags.isEmpty {
                            Text("No tags created yet")
                                .foregroundColor(.gray)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .navigationTitle("Edit Tags")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Manage Tags") {
                            HapticManager.feedback(.action)
                            isShowingManageTagsSheet = true
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Done") {
                            HapticManager.feedback(.action)
                            isShowingTagSheet = false
                        }
                    }
                    ToolbarItemGroup(placement: .bottomBar) {
                        Spacer()
                        Button("New Tag") {
                            HapticManager.feedback(.action)
                            isShowingNewTagAlert = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .id(minutesID)
        }
        .sheet(isPresented: $isShowingManageTagsSheet) {
            ManageTagsSheet(
                selectedTag: .constant(nil),
                isArranging: .constant(false),
                onCreateTagTapped: {
                    isShowingManageTagsSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        isShowingNewTagAlert = true
                    }
                }
            )
        }
        .alert("Create New Tag", isPresented: $isShowingNewTagAlert) {
            TextField("Tag name", text: $newTagName)
            Button("Cancel", role: .cancel) {
                newTagName = ""
            }
            Button("Create", role: .none) {
                if let processedName = Tag.processTagName(newTagName, existingTags: storageManager.tags) {
                    let tagUserID = Auth.auth().currentUser?.uid ?? ""
                    storageManager.saveNewTagObjectToFirebase(
                        userID: tagUserID,
                        uuidToSave: UUID().uuidString,
                        name: processedName,
                        dateCreated: Date(),
                        idsOfMinutesObjects: []
                    ) { _ in
                        newTagName = ""
                    }
                }
            }
            .disabled(newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Enter a name for your new tag")
        }
    }
    
    // this is done because very long transcripts could cause the UI to hang before showing the detail view
    private func loadTranscriptAsync() {
        // Offload heavy computation
        DispatchQueue.global(qos: .userInitiated).async {
            _ = self.minutesDisplayData?.transcriptData?.groupedTranscriptEntries
            DispatchQueue.main.async {
                self.transcriptReady = true
            }
        }
    }
    
    // this is done because long notes caused the UI to hang before showing the detail view
    private func loadMarkdownAsync() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = self.minutesDisplayData?.notes
            DispatchQueue.main.async {
                self.markdownReady = true
            }
        }
    }
    
    private func highlightFromSearchQueryIfNeeded() {
        guard let minutesDisplayData = minutesDisplayData else {
            return
        }
        
        if let searchQuery = searchQuery {
            highlightedStringsForName = StorageManager.splitIntoHighlightedStrings(minutesDisplayData.name, query: searchQuery)
            highlightedMarkdownString = applyMarkdownHighlighting(to: minutesDisplayData.notes ?? "", query: searchQuery)
        } else {
            highlightedStringsForName = []
        }
    }
    
    func updateMinutesName() {
        // When not logged in (DEBUG skip-auth), pass "" so StorageManager saves locally
        StorageManager.changeMinutesName(userID: Auth.auth().currentUser?.uid ?? "",
                                         minutesID: minutesID,
                                         newName: editedName) { success in
            if success {
                isEditingName = false
                isNameFieldFocused = false
                HapticManager.notification(.success)
            } else {
                errorMessage = "An error occurred. If the problem persists, please contact support@myminutes.ai"
                showErrorAlert = true
                HapticManager.notification(.error)
            }
        }
    }
    
    private func toggleTag(_ tag: Tag) {
        var updatedIdsOfMinutesObjects = tag.idsOfMinutesObjects
        if updatedIdsOfMinutesObjects.contains(minutesID) {
            updatedIdsOfMinutesObjects.removeAll { $0 == minutesID }
        } else {
            updatedIdsOfMinutesObjects.append(minutesID)
        }
        let userID = Auth.auth().currentUser?.uid ?? ""
        storageManager.updateTagMinutesObjects(
            userID: userID,
            tagID: tag.id,
            newIDsOfMinutesObjects: updatedIdsOfMinutesObjects
        ) { _ in }
    }
    
    func handleAudioRetry(uuidToSave: String) {
        
        guard let minutesDisplayData = minutesDisplayData else {
            return
        }
        
        isRetrying = true
        Task {
            DispatchQueue.main.async {
                processingStatus = .processing
            }
            
            beginBackgroundTaskForRetryingTranscription()

            if audioURL == nil {
                print("audioURL is nil.")
                audioURL = await StorageManager.fetchAudioURL(userID: Auth.auth().currentUser?.uid ?? "error", minutesID: minutesID)
            }
            
            guard let userId = Auth.auth().currentUser?.uid else {
                print("Error: User ID is nil")
                isRetrying = false
                return
            }
            
            var selectedTranscriptLanguageOption = languageOptions.first!
            var selectedOutputLanguageOption = languageOptions.first!
            
            if let audioData = UserDefaults.standard.data(forKey: "selectedTranscriptLanguageOption"),
               let audioLanguage = try? JSONDecoder().decode(LanguageOption.self, from: audioData) {
                selectedTranscriptLanguageOption = audioLanguage
            }
            if let audioData = UserDefaults.standard.data(forKey: "selectedOutputLanguageOption"),
               let audioLanguage = try? JSONDecoder().decode(LanguageOption.self, from: audioData) {
                selectedOutputLanguageOption = audioLanguage
            }
            
            do {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    APIManager.processAudioAndGenerateNotes(
                        userId: userId,
                        audioUrl: audioURL?.absoluteString ?? "",
                        dateCreated: minutesDisplayData.dateCreated,
                        audioDurationSeconds: Float(minutesDisplayData.durationInSeconds),
                        transcriptLanguageCode: selectedTranscriptLanguageOption.languageCode,
                        outputLanguageCode: selectedOutputLanguageOption.languageCode,
                        recordingDescription: "",
                        additionalInstructions: "",
                        keywordString: "",
                        minuteType: .uploadedFile,
                        uuidToSave: uuidToSave,
                        onProgress: { progress in
                            print("Processing: \(progress)")
                            // set the state processingStatus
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
                                switch error {
                                case .startTranscriptionAndSummaryTaskError(let message):
                                    PostHogSDK.shared.capture("retry_transcription_summary_error", properties: ["error": message])
                                case .pollMinutesTaskStatusError(let message):
                                    PostHogSDK.shared.capture("retry_poll_minutes_error", properties: ["error": message])
                                case .notesGenerationError(let message):
                                    PostHogSDK.shared.capture("retry_notes_error", properties: ["error": message])
                                case .savingError(let message):
                                    PostHogSDK.shared.capture("retry_saving_error", properties: ["error": message])
                                case .unknownError(let message):
                                    PostHogSDK.shared.capture("retry_unknown_error", properties: ["error": message])
                                }
                                self.isRetrying = false
                                PostHogSDK.shared.capture("transcript_retry_error", properties: ["error_type": String(describing: error)])
                                
                                endBackgroundTaskForRetryingTranscription()
                            }
                        },
                        onCompletion: { displayData, success in
                            if success {
                                DispatchQueue.main.async {
                                    HapticManager.notification(.success)
                                    print("Retry successful")
                                    PostHogSDK.shared.capture("retry_minutes_notes_creation_success")
                                    
                                    // update the number of notes that a user has created
                                    purchasesManager.checkIfUserExceededFreeLimit(userID: userId) { hasExceededFreeLimit in
                                        //
                                    }
                                }
                                continuation.resume()
                            } else {
                                HapticManager.notification(.error)
                                continuation.resume(throwing: NSError(domain: "ProcessingError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Processing failed"]))
                            }
                            DispatchQueue.main.async {
                                self.isRetrying = false
                                
                                endBackgroundTaskForRetryingTranscription()
                            }
                        }
                    )
                }
            } catch {
                print("Error during processing: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    self.isRetrying = false
                    
                    endBackgroundTaskForRetryingTranscription()
                    // Handle error (e.g., show an alert to the user)
                }
            }
        }
    }
    
    private func beginBackgroundTaskForRetryingTranscription() {
        // begin background task — so that our app can continue processing for up to 30 seconds after the app is backgrounded

        backgroundTaskIdentifierForRetryingTranscription = UIApplication.shared.beginBackgroundTask {
            endBackgroundTaskForRetryingTranscription()
            print("background task time expired")
        }
    }
    
    private func endBackgroundTaskForRetryingTranscription() {
        if let backgroundTaskIdentifier = backgroundTaskIdentifierForRetryingTranscription, backgroundTaskIdentifier != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskIdentifier)
            backgroundTaskIdentifierForRetryingTranscription = .invalid
            print("background task ended")
        }
    }
    
    // used to highlight title
    func highlightedText(highlightedStrings: [HighlightedString]) -> Text {
        var attributed = AttributedString()

        for part in highlightedStrings {
            var substring = AttributedString(part.string)
            if part.isHighlighted {
                substring.backgroundColor = .appHighlightBackground
            }
            attributed.append(substring)
        }
        
        return Text(attributed)
    }
    
    // NOTE: we're applying the `code` markdown to text which matches the search query
    func applyMarkdownHighlighting(to text: String, query: String?) -> String {
        guard let query = query, !query.isEmpty else { return text }

        let escapedQuery = NSRegularExpression.escapedPattern(for: query)
        let regexPattern = "(?i)\(escapedQuery)"

        do {
            let regex = try NSRegularExpression(pattern: regexPattern)
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            let matches = regex.matches(in: text, options: [], range: range)

            // Merge adjacent matches
            var mergedRanges: [NSRange] = []
            for match in matches {
                if let last = mergedRanges.last, last.upperBound == match.range.lowerBound {
                    // Extend the last range
                    let newRange = NSRange(location: last.location, length: last.length + match.range.length)
                    mergedRanges[mergedRanges.count - 1] = newRange
                } else {
                    mergedRanges.append(match.range)
                }
            }

            // Apply markdown, from back to front so ranges don't shift
            var highlightedText = text
            for range in mergedRanges.reversed() {
                if let swiftRange = Range(range, in: highlightedText) {
                    let matchedText = highlightedText[swiftRange]
                    let replaced = "`\(matchedText)`"
                    highlightedText.replaceSubrange(swiftRange, with: replaced)
                }
            }

            return highlightedText
        } catch {
            print("Regex error: \(error)")
            return text
        }
    }
}

private struct TagSuggestionBanner: View {
    let tags: [Tag]
    let isSelected: (Tag) -> Bool
    let onToggleTag: (Tag) -> Void
    let onShowMoreTags: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Text("Tag this recording")
                    .font(.headline)
                Spacer()
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tags) { tag in
                        Button {
                            onToggleTag(tag)
                        } label: {
                            Text(tag.name)
                                .font(.caption)
//                                .fontWeight(.regular)
                                .padding(.vertical, 7)
                                .padding(.horizontal, 12)
                                .background(
                                    Capsule()
                                        .fill(isSelected(tag) ? Color.blue.opacity(0.9) : Color.secondary.opacity(0.2))
                                )
                                .foregroundStyle(isSelected(tag) ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                    
                    Button {
                        onShowMoreTags()
                    } label: {
                        HStack(spacing: 4) {
                            Text("More...")
//                            Image(systemName: "chevron.right")
//                                .font(.caption)
//                                .fontWeight(.semibold)
                        }
                        .font(.caption)
//                        .fontWeight(.regular)
                        .padding(.vertical, 7)
                        .padding(.horizontal, 12)
                        .background(
                            Capsule()
                                .fill(Color.secondary.opacity(0.2))
                        )
                        .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 0)
            }
        }
        .padding()
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.blue.opacity(0.05))
        }
    }
}

#Preview {
//    let sampleTranscript = [
//        TranscriptEntry(speakerLabel: "Derrick", start: 0, end: 10, text: "Hi everyone, thanks for joining today's marketing meeting."),
//        TranscriptEntry(speakerLabel: "Sarah", start: 11, end: 20, text: "I wanted to discuss our Q2 campaign performance and plan for Q3."),
//        TranscriptEntry(speakerLabel: "Mike", start: 21, end: 30, text: "The social media engagement has been really strong this quarter."),
//        TranscriptEntry(speakerLabel: "Speaker 2", start: 31, end: 40, text: "Agreed, especially on Instagram. Our pet photos are getting great traction."),
//        TranscriptEntry(speakerLabel: "Speaker 1", start: 41, end: 50, text: "Let's double down on that strategy for Q3 and maybe explore TikTok as well.")
//    ]
//    
//    let singleSpeakerTranscript = [
//        TranscriptEntry(speakerLabel: "Sarah", start: 0, end: 10, text: "Hi everyone, thanks for joining today's marketing meeting."),
//        TranscriptEntry(speakerLabel: "Sarah", start: 11, end: 20, text: "I wanted to discuss our Q2 campaign performance and plan for Q3."),
//        TranscriptEntry(speakerLabel: "Sarah", start: 21, end: 30, text: "The social media engagement has been really strong this quarter."),
//        TranscriptEntry(speakerLabel: "Sarah", start: 31, end: 40, text: "Agreed, especially on Instagram. Our pet photos are getting great traction."),
//        TranscriptEntry(speakerLabel: "Sarah", start: 41, end: 50, text: "Let's double down on that strategy for Q3 and maybe explore TikTok as well.")
//    ]
//    
//    let noSpeakerTranscript = [
//        TranscriptEntry(speakerLabel: nil, start: 0, end: 10, text: "Hi everyone, thanks for joining today's marketing meeting."),
//        TranscriptEntry(speakerLabel: nil, start: 11, end: 20, text: "I wanted to discuss our Q2 campaign performance and plan for Q3."),
//        TranscriptEntry(speakerLabel: nil, start: 21, end: 30, text: "The social media engagement has been really strong this quarter."),
//        TranscriptEntry(speakerLabel: nil, start: 31, end: 40, text: "Agreed, especially on Instagram. Our pet photos are getting great traction."),
//        TranscriptEntry(speakerLabel: nil, start: 41, end: 50, text: "Let's double down on that strategy for Q3 and maybe explore TikTok as well.")
//    ]
    
    NavigationStack {
        MinutesView(
            minutesID: "12345",
            searchQuery: nil,
            selectedTab: .transcript,
            isShowingFeedbackAlert: .constant(false)
        )
    }
}


