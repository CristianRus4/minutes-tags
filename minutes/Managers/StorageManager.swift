//
//  StorageManager.swift
//  slateapp
//
//  Created by Declan Gessel2 on 6/6/24.
//

import AVFAudio
import FirebaseFirestore
import FirebaseStorage
import Foundation
import PostHog
import RevenueCat

struct PendingUploadRecordedAudioFile: Codable {
    var uuid: String
    var fileName: String
    var createdAt: Date
    var recordingDuration: TimeInterval
    var transcriptLanguageCode: String
    var outputLanguageCode: String
    var recordingDescription: String
    var additionalInstructions: String
    var keywordString: String
    var downloadURL: String? // only available after upload finishes
    var processingStatus: ProcessingStatus?
    var currentlyUploadingOrProcessing: Bool = false // to indicate if the app is currently trying to upload or process this file
}

class StorageManager: ObservableObject {
    
    static let shared = StorageManager()
    
    private static let pendingUploadRecordedAudioFilesFileName = "pending_upload_recorded_audio_files.json"
    
    @Published private(set) var pendingUploadRecordedAudioFiles: [PendingUploadRecordedAudioFile] = []
    
    // Batch update tracking to prevent excessive updates during initial load
    private var isInitialLoading: Bool = false
    private var pendingBatchUpdates: [String: (notes: String?, transcript: TranscriptData?)] = [:]
    private var batchUpdateWorkItem: DispatchWorkItem?
    
    @Published private(set) var minutesDisplayDataList: [MinutesDisplayData] = []
    @Published private(set) var minutesDisplayDataListHasLoaded: Bool = false
    @Published private(set) var tags: [Tag] = []
    @Published private(set) var hasLoadedTags: Bool = false
    
    // We toggle this every time a data change is made in order to fix a bug on App Store builds where the home screen was not refreshing automatically
    @Published var refreshHack = false
    
    private var minutesListener: ListenerRegistration? // Firestore listener for Minutes collection
    private var notesAndTranscriptsListeners:
    [String: (notes: ListenerRegistration?, transcript: ListenerRegistration?)] = [:] // the String is the minutes ID
    
    // Cache for newly created minutes to prevent incomplete data from being shown
    private var newlyCreatedMinutesCache: [String: (notes: String?, transcript: TranscriptData?)] = [:]
    private var tagsListener: ListenerRegistration? // Firestore listener for Minutes collection
    private var userID: String? // used to keep track of what user we're listening for changes on
    
    
    init() {
        fetchPendingUploadRecordedAudioFiles()
    }
    
    // MARK: - Public functions
    
    @MainActor
    func addPendingUploadRecordedAudioFile(_ pendingUploadRecordedAudioFile: PendingUploadRecordedAudioFile) {
        // if it's not already pending, add it to the list
        if pendingUploadRecordedAudioFiles.contains(where: {
            $0.uuid == pendingUploadRecordedAudioFile.uuid
        }) == false {
            var updatedPendingFiles = pendingUploadRecordedAudioFiles
            updatedPendingFiles.append(pendingUploadRecordedAudioFile)
            Task {
                await savePendingUploadRecordedAudioFilesToDisk(updatedPendingFiles)
            }
            pendingUploadRecordedAudioFiles = updatedPendingFiles
            
            refreshHack.toggle()
        }
    }
    
    func addDownloadURLForRecordedAudioFile(uuidOfRecording: String, downloadURL: String) {
        // if it's not already pending, add it to the list
        if let index = pendingUploadRecordedAudioFiles.firstIndex(where: { $0.uuid == uuidOfRecording }) {
            pendingUploadRecordedAudioFiles[index].downloadURL = downloadURL
            Task {
                await savePendingUploadRecordedAudioFilesToDisk(pendingUploadRecordedAudioFiles)
            }
        }
    }
    
    func markPendingUploadRecordedAudioFileAsCurrentlyProcessing(uuidOfRecording: String, currentlyProcessing: Bool) {
        if let index = pendingUploadRecordedAudioFiles.firstIndex(where: { $0.uuid == uuidOfRecording }) {
            pendingUploadRecordedAudioFiles[index].currentlyUploadingOrProcessing = currentlyProcessing
        }
        
        refreshHack.toggle()
    }
    
    func markPendingUploadRecordedAudioFileAsCompleted(uuidOfRecording: String) {
        var updatedPendingFiles = pendingUploadRecordedAudioFiles
        updatedPendingFiles.removeAll(where: { $0.uuid == uuidOfRecording })
        Task {
            await savePendingUploadRecordedAudioFilesToDisk(updatedPendingFiles)
        }
        pendingUploadRecordedAudioFiles = updatedPendingFiles
        
        refreshHack.toggle()
    }
    
    
    func deleteLocalRecordedAudioFile(audioFilename: String) {
        guard let documentsDirectory = FileManager.documentsDirectory else {
            fatalError("Documents directory not found")
        }
        let audioFilepath = documentsDirectory.appendingPathComponent(audioFilename)
        
        do {
            try FileManager.default.removeItem(at: audioFilepath)
        } catch {
            PostHogSDK.shared.capture(
                "delete_local_recorded_audio_file_error", properties: ["error": error.localizedDescription]
            )
        }
    }
    
    func processAudioRecordingAndGenerateNotes(
        userId: String,
        audioFilename: String,
        audioDownloadURL: String?,
        dateCreated: Date,
        audioDurationSeconds: TimeInterval,
        transcriptLanguageCode: String,
        outputLanguageCode: String,
        recordingDescription: String,
        additionalInstructions: String,
        keywordString: String,
        minuteType: MinuteType,
        uuidToSave: String,
        onProgress: @escaping (MinutesTaskProgress) -> Void,
        onTranscriptionComplete: @escaping (TranscriptData) -> Void,
        onNotesGenerated: @escaping (String, String, String) -> Void,
        onError: @escaping (Error) -> Void,
        onCompletion: @escaping (MinutesDisplayData, Bool) -> Void
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            // START - check if audio file is reachable
            // NOTE: this is no longer necessary — our code for "cleaning up" old files was accidentally deleting the CURRENT recording BEDORE it was finished saving
            guard let documentsDirectory = FileManager.documentsDirectory else {
                fatalError("Documents directory not found")
            }
            let audioFilepath = documentsDirectory.appendingPathComponent(audioFilename)
            let audioFilepathWithResolvedSymlinks = audioFilepath.resolvingSymlinksInPath() // resolve symlinks as an assumption that it might cause Firebase's check to fail
            
            do {
                let isReachable = try audioFilepathWithResolvedSymlinks.checkResourceIsReachable()
                if !isReachable {
                    // local file not reachable... (no error)
                    PostHogSDK.shared.capture(
                        "audio_recording_local_file_not_reachable",
                        properties: ["error": "No error, audioDurationSeconds: \(audioDurationSeconds)"]
                    )
                    
                    if self.pendingUploadRecordedAudioFiles.contains(where: { $0.uuid == uuidToSave }) == true {
                        // mark it as "completed" if it's pending but we have no audio file
                        DispatchQueue.main.async {
                            self.markPendingUploadRecordedAudioFileAsCompleted(uuidOfRecording: uuidToSave)
                        }
                    }
                    
                    DispatchQueue.main.async {
                        let saveError = SaveAudioError.localFileNotReachableNoError
                        onError(saveError)
                    }
                    return
                }
            } catch {
                // local file not reachable...
                PostHogSDK.shared.capture(
                    "audio_recording_local_file_not_reachable",
                    properties: [
                        "error": "\(error.localizedDescription), audioDurationSeconds: \(audioDurationSeconds)",
                    ]
                )
                
                if self.pendingUploadRecordedAudioFiles.contains(where: { $0.uuid == uuidToSave }) == true {
                    // mark it as "completed" if it's pending but we have no audio file
                    DispatchQueue.main.async {
                        self.markPendingUploadRecordedAudioFileAsCompleted(uuidOfRecording: uuidToSave)
                    }
                }
                
                DispatchQueue.main.async {
                    let saveError = SaveAudioError.localFileNotReachable(error)
                    onError(saveError)
                }
                return
            }
            // END - check if audio file is reachable
            
            // save the audio file as pending (if it's not already pending)
            if self.pendingUploadRecordedAudioFiles.contains(where: { $0.uuid == uuidToSave }) == false {
                let pendingUploadRecordedAudioFile = PendingUploadRecordedAudioFile(
                    uuid: uuidToSave,
                    fileName: audioFilename,
                    createdAt: dateCreated,
                    recordingDuration: audioDurationSeconds,
                    transcriptLanguageCode: transcriptLanguageCode,
                    outputLanguageCode: outputLanguageCode,
                    recordingDescription: recordingDescription,
                    additionalInstructions: additionalInstructions,
                    keywordString: keywordString,
                    downloadURL: nil,
                    processingStatus: .processing,
                    currentlyUploadingOrProcessing: true
                )
                DispatchQueue.main.async {
                    self.addPendingUploadRecordedAudioFile(pendingUploadRecordedAudioFile)
                }
            } else {
                DispatchQueue.main.async {
                    if self.pendingUploadRecordedAudioFiles.contains(where: { $0.uuid == uuidToSave }) == true {
                        self.markPendingUploadRecordedAudioFileAsCurrentlyProcessing(
                            uuidOfRecording: uuidToSave, currentlyProcessing: true
                        )
                    }
                }
            }
            
            var downloadURL: String? = audioDownloadURL
            
            // upload file if it's NOT already uploaded
            
            if downloadURL == nil {
                do {
                    downloadURL = try await StorageManager.saveAudio(
                        userId: userId, audioFilename: audioFilename, uuidToSave: uuidToSave
                    )
                } catch {
                    DispatchQueue.main.async {
                        if self.pendingUploadRecordedAudioFiles.contains(where: { $0.uuid == uuidToSave }) == true {
                            self.markPendingUploadRecordedAudioFileAsCurrentlyProcessing(
                                uuidOfRecording: uuidToSave, currentlyProcessing: false
                            )
                        }
                        onError(error)
                        var errorDescription = ""
                        if let saveError = error as? SaveAudioError {
                            errorDescription = saveError.localizedDescription
                        } else {
                            errorDescription = error.localizedDescription
                        }
                        print("Error saving audio: \(errorDescription)")
                        PostHogSDK.shared.capture(
                            "audio_recording_save_audio_error",
                            properties: [
                                "error": "\(errorDescription), audioDurationSeconds: \(audioDurationSeconds)",
                            ]
                        )
                    }
                    return
                }
            }
            
            guard let downloadURL = downloadURL else {
                if self.pendingUploadRecordedAudioFiles.contains(where: { $0.uuid == uuidToSave }) == true {
                    self.markPendingUploadRecordedAudioFileAsCurrentlyProcessing(
                        uuidOfRecording: uuidToSave, currentlyProcessing: false
                    )
                }
                onError(SaveAudioError.downloadURLNil)
                return
            }
            print("Audio successfully saved and uploaded. URL: \(downloadURL)")
            
            DispatchQueue.main.async {
                self.addDownloadURLForRecordedAudioFile(
                    uuidOfRecording: uuidToSave, downloadURL: downloadURL
                )
            }
            
            // process audio and generate notes
            
            APIManager.processAudioAndGenerateNotes(
                userId: userId,
                audioUrl: downloadURL,
                dateCreated: dateCreated,
                audioDurationSeconds: Float(audioDurationSeconds),
                transcriptLanguageCode: transcriptLanguageCode,
                outputLanguageCode: outputLanguageCode,
                recordingDescription: recordingDescription,
                additionalInstructions: additionalInstructions,
                keywordString: keywordString,
                minuteType: minuteType,
                uuidToSave: uuidToSave
            ) { progress in
                DispatchQueue.main.async {
                    if let index = self.pendingUploadRecordedAudioFiles.firstIndex(where: {
                        $0.uuid == uuidToSave
                    }) {
                        self.pendingUploadRecordedAudioFiles[index].processingStatus = progress.step
                    }
                    onProgress(progress)
                }
            } onTranscriptionComplete: { transcriptData in
                DispatchQueue.main.async {
                    onTranscriptionComplete(transcriptData)
                }
            } onNotesGenerated: { notes, emoji, title in
                DispatchQueue.main.async {
                    onNotesGenerated(notes, emoji, title)
                }
            } onError: { error in
                DispatchQueue.main.async {
                    if self.pendingUploadRecordedAudioFiles.contains(where: { $0.uuid == uuidToSave }) == true {
                        self.markPendingUploadRecordedAudioFileAsCurrentlyProcessing(
                            uuidOfRecording: uuidToSave, currentlyProcessing: false
                        )
                    }
                    onError(error)
                    
                    switch error {
                    case let .startTranscriptionAndSummaryTaskError(message):
                        PostHogSDK.shared.capture(
                            "audio_recording_transcription_summary_error", properties: ["error": message]
                        )
                    case let .pollMinutesTaskStatusError(message):
                        PostHogSDK.shared.capture(
                            "audio_recording_poll_minutes_error", properties: ["error": message]
                        )
                    case let .notesGenerationError(message):
                        PostHogSDK.shared.capture("audio_recording_notes_error", properties: ["error": message])
                    case let .savingError(message):
                        PostHogSDK.shared.capture(
                            "audio_recording_saving_error", properties: ["error": message]
                        )
                    case let .unknownError(message):
                        PostHogSDK.shared.capture(
                            "audio_recording_unknown_error", properties: ["error": message]
                        )
                    }
                }
            } onCompletion: { displayData, success in
                DispatchQueue.main.async {
                    if self.pendingUploadRecordedAudioFiles.contains(where: { $0.uuid == uuidToSave }) == true {
                        // mark it as "completed" if it's pending but we have no audio file
                        DispatchQueue.main.async {
                            self.markPendingUploadRecordedAudioFileAsCompleted(uuidOfRecording: uuidToSave)
                        }
                    }
                    self.deleteLocalRecordedAudioFile(audioFilename: audioFilename)
                    
                    onCompletion(displayData, success)
                    if success {
                        PostHogSDK.shared.capture("audio_recording_minutes_notes_creation_success")
                    }
                    
                    self.refreshHack.toggle()
                }
            }
        }
    }
    
    func resetDataAfterSignOut() {
        stopRealTimeListeners()
        self.minutesDisplayDataList = []
        self.minutesDisplayDataListHasLoaded = false
        self.tags = []
        self.hasLoadedTags = false
        self.userID = nil
    }
    
    
    // MARK: - Background task for saving recording
    
    private var backgroundTaskIdentifierForSavingRecording: UIBackgroundTaskIdentifier? = .invalid
    
    func beginBackgroundTaskForSavingRecording() {
        // begin background task — so that our app can continue processing for up to 30 seconds after the app is backgrounded
        // in particular, we want to be sure that the audio file is properly closed and saved
        
        backgroundTaskIdentifierForSavingRecording = UIApplication.shared.beginBackgroundTask {
            self.endBackgroundTaskForSavingRecording()
            print("background task time expired")
        }
    }
    
    func endBackgroundTaskForSavingRecording() {
        if let backgroundTaskIdentifier = backgroundTaskIdentifierForSavingRecording, backgroundTaskIdentifier != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskIdentifier)
            backgroundTaskIdentifierForSavingRecording = .invalid
            print("background task ended")
        }
    }
    
    /// Returns sample transcript and summary (notes) for debug sample notes. Keeps content short and name-based for searchability.
    private static func sampleTranscriptAndNotes(name: String, durationInSeconds: Int) -> (TranscriptData, String) {
        let duration = Float(durationInSeconds)
        let segmentDuration = duration / 4
        let entries: [TranscriptEntry] = [
            TranscriptEntry(speakerLabel: "Speaker 1", start: 0, end: Double(segmentDuration), text: "Thanks everyone for joining. Let's get started with \(name)."),
            TranscriptEntry(speakerLabel: "Speaker 2", start: Double(segmentDuration), end: Double(segmentDuration * 2), text: "I've prepared a few points to cover today. First, the main objectives and timeline."),
            TranscriptEntry(speakerLabel: "Speaker 1", start: Double(segmentDuration * 2), end: Double(segmentDuration * 3), text: "That works. We should also align on next steps and owners before we wrap."),
            TranscriptEntry(speakerLabel: "Speaker 2", start: Double(segmentDuration * 3), end: Double(duration), text: "Agreed. I'll send a follow-up with the action items from this discussion."),
        ]
        let transcriptData = TranscriptData(title: name, transcriptObj: entries, durationSeconds: duration)
        let summary = "Summary: Key discussion points and outcomes from \(name). Action items and next steps to be shared in follow-up."
        return (transcriptData, summary)
    }

    /// Loads hardcoded sample notes and tags for testing (e.g. tags UI). Includes sample transcript and summary; no Firebase, no audio.
    func loadSampleDataForDebug() {
        let calendar = Calendar.current
        let now = Date()
        func makeSample(id: String, name: String, emoji: String, day: Int, duration: Int, type: MinuteType, youtubeLink: String? = nil, isLinkEnabled: Bool = false) -> MinutesDisplayData {
            let (transcriptData, notes) = Self.sampleTranscriptAndNotes(name: name, durationInSeconds: duration)
            return MinutesDisplayData(id: id, name: name, emoji: emoji, dateCreated: calendar.date(byAdding: .day, value: day, to: now)!, durationInSeconds: duration, transcriptData: transcriptData, notes: notes, minuteType: type, additionalInstructions: nil, youtubeLink: youtubeLink, isLinkEnabled: isLinkEnabled)
        }
        let sampleNotes: [MinutesDisplayData] = [
            makeSample(id: "sample-01", name: "Q4 Planning Kickoff", emoji: "📋", day: 0, duration: 3240, type: .audioRecording),
            makeSample(id: "sample-02", name: "Product Roadmap Review", emoji: "🗺️", day: -2, duration: 4560, type: .audioRecording),
            makeSample(id: "sample-03", name: "Design Team Standup", emoji: "🎨", day: -3, duration: 900, type: .audioRecording),
            makeSample(id: "sample-04", name: "Customer Discovery Call - Acme", emoji: "📞", day: -4, duration: 2100, type: .audioRecording),
            makeSample(id: "sample-05", name: "Intro to SwiftUI (YouTube)", emoji: "📺", day: -5, duration: 3600, type: .youtubeVideo, youtubeLink: "https://youtube.com/watch?v=example", isLinkEnabled: true),
            makeSample(id: "sample-06", name: "Engineering All-Hands", emoji: "👷", day: -6, duration: 2700, type: .audioRecording),
            makeSample(id: "sample-07", name: "Marketing Meeting Notes", emoji: "📢", day: -7, duration: 1800, type: .audioRecording),
            makeSample(id: "sample-08", name: "Uploaded: Board deck walkthrough", emoji: "📄", day: -8, duration: 2400, type: .uploadedFile),
            makeSample(id: "sample-09", name: "1:1 with Sarah", emoji: "🤝", day: -9, duration: 1500, type: .audioRecording),
            makeSample(id: "sample-10", name: "Sprint Retrospective", emoji: "🔄", day: -10, duration: 3600, type: .audioRecording),
            makeSample(id: "sample-11", name: "Legal contract review", emoji: "⚖️", day: -11, duration: 4200, type: .audioRecording),
            makeSample(id: "sample-12", name: "Podcast clip - leadership tips", emoji: "🎧", day: -12, duration: 1200, type: .uploadedFile),
            makeSample(id: "sample-13", name: "Stakeholder Update", emoji: "📊", day: -13, duration: 1980, type: .audioRecording),
            makeSample(id: "sample-14", name: "Competitive analysis call", emoji: "🔍", day: -14, duration: 2760, type: .audioRecording),
            makeSample(id: "sample-15", name: "Tutorial: API design (YouTube)", emoji: "🛠️", day: -15, duration: 5400, type: .youtubeVideo),
            makeSample(id: "sample-16", name: "Interview debrief", emoji: "💼", day: -16, duration: 2400, type: .audioRecording),
            makeSample(id: "sample-17", name: "Weekly sync - Design & Eng", emoji: "⚡", day: -17, duration: 2700, type: .audioRecording),
            makeSample(id: "sample-18", name: "Voice memo - feature ideas", emoji: "💡", day: -18, duration: 420, type: .audioRecording),
            makeSample(id: "sample-19", name: "Conference talk recap", emoji: "🎤", day: -19, duration: 3900, type: .uploadedFile),
            makeSample(id: "sample-20", name: "Budget planning meeting", emoji: "💰", day: -20, duration: 3300, type: .audioRecording),
            // Spanish sample notes
            makeSample(id: "sample-es-01", name: "Reunión de planificación Q4", emoji: "📋", day: -21, duration: 3240, type: .audioRecording),
            makeSample(id: "sample-es-02", name: "Revisión del roadmap de producto", emoji: "🗺️", day: -22, duration: 2700, type: .audioRecording),
            makeSample(id: "sample-es-03", name: "Llamada con el cliente - Acme", emoji: "📞", day: -23, duration: 2100, type: .audioRecording),
            makeSample(id: "sample-es-04", name: "Resumen de la reunión de marketing", emoji: "📢", day: -24, duration: 1800, type: .audioRecording),
            makeSample(id: "sample-es-05", name: "Notas del sprint retrospectivo", emoji: "🔄", day: -25, duration: 3600, type: .audioRecording),
            // French sample notes
            makeSample(id: "sample-fr-01", name: "Kick-off planification T4", emoji: "📋", day: -26, duration: 3180, type: .audioRecording),
            makeSample(id: "sample-fr-02", name: "Revue de la feuille de route", emoji: "🗺️", day: -27, duration: 2700, type: .audioRecording),
            makeSample(id: "sample-fr-03", name: "Appel découverte client - Acme", emoji: "📞", day: -28, duration: 2100, type: .audioRecording),
            makeSample(id: "sample-fr-04", name: "Notes de la réunion marketing", emoji: "📢", day: -29, duration: 1800, type: .audioRecording),
            makeSample(id: "sample-fr-05", name: "Rétrospective de sprint", emoji: "🔄", day: -30, duration: 3600, type: .audioRecording),
        ]
        let sampleTags: [Tag] = [
            Tag(id: UUID(), name: "Work", dateCreated: now, idsOfMinutesObjects: ["sample-02", "sample-06", "sample-07", "sample-10", "sample-13", "sample-17", "sample-20"], order: 0),
            Tag(id: UUID(), name: "Meeting", dateCreated: now, idsOfMinutesObjects: ["sample-03", "sample-04", "sample-06", "sample-09", "sample-10", "sample-14", "sample-16", "sample-17"], order: 1),
            Tag(id: UUID(), name: "Learn", dateCreated: now, idsOfMinutesObjects: ["sample-05", "sample-12", "sample-15"], order: 2),
        ]
        // Apply any previously saved local overrides (from past edits in debug mode)
        var notesToShow = sampleNotes
        var tagsToShow = sampleTags
        if let overridesData = UserDefaults.standard.data(forKey: Self.debugLocalMinutesOverridesKey),
           let overrides = try? JSONDecoder().decode([String: DebugLocalMinutesOverride].self, from: overridesData) {
            notesToShow = notesToShow.map { note in
                guard let o = overrides[note.id] else { return note }
                return MinutesDisplayData(id: note.id, name: o.name, emoji: o.emoji, dateCreated: note.dateCreated, durationInSeconds: note.durationInSeconds, transcriptData: note.transcriptData, notes: note.notes, minuteType: note.minuteType, additionalInstructions: note.additionalInstructions, youtubeLink: note.youtubeLink, isLinkEnabled: note.isLinkEnabled)
            }
        }
        if let tagsData = UserDefaults.standard.data(forKey: Self.debugLocalTagsKey),
           let persisted = try? JSONDecoder().decode([DebugLocalTagPersistence].self, from: tagsData),
           !persisted.isEmpty {
            tagsToShow = persisted.map { Tag(id: UUID(uuidString: $0.id) ?? UUID(), name: $0.name, dateCreated: Date(timeIntervalSince1970: $0.dateCreated), idsOfMinutesObjects: $0.idsOfMinutesObjects, order: $0.order) }
        }
        DispatchQueue.main.async { [weak self] in
            self?.minutesDisplayDataList = notesToShow
            self?.minutesDisplayDataListHasLoaded = true
            self?.tags = tagsToShow
            self?.hasLoadedTags = true
            self?.refreshHack.toggle()
        }
    }
    
    private static let debugLocalMinutesOverridesKey = "debugLocalMinutesOverrides"
    private static let debugLocalTagsKey = "debugLocalTags"
    
    private struct DebugLocalMinutesOverride: Codable {
        let name: String
        let emoji: String
    }
    
    private struct DebugLocalTagPersistence: Codable {
        let id: String
        let name: String
        let dateCreated: Double
        let idsOfMinutesObjects: [String]
        let order: Int
    }
    
    /// Update a note's name locally and persist (DEBUG, no Firebase user).
    func applyLocalMinutesName(minutesID: String, newName: String) {
        guard let index = minutesDisplayDataList.firstIndex(where: { $0.id == minutesID }) else { return }
        let existing = minutesDisplayDataList[index]
        let updated = MinutesDisplayData(id: existing.id, name: newName, emoji: existing.emoji, dateCreated: existing.dateCreated, durationInSeconds: existing.durationInSeconds, transcriptData: existing.transcriptData, notes: existing.notes, minuteType: existing.minuteType, additionalInstructions: existing.additionalInstructions, youtubeLink: existing.youtubeLink, isLinkEnabled: existing.isLinkEnabled)
        var list = minutesDisplayDataList
        list[index] = updated
        minutesDisplayDataList = list
        saveLocalMinutesOverrides()
    }
    
    /// Update a note's emoji locally and persist (DEBUG, no Firebase user).
    func applyLocalMinutesEmoji(minutesID: String, newEmoji: String) {
        guard !newEmoji.isEmpty, let index = minutesDisplayDataList.firstIndex(where: { $0.id == minutesID }) else { return }
        let existing = minutesDisplayDataList[index]
        let singleChar = String(newEmoji.prefix(1))
        let updated = MinutesDisplayData(id: existing.id, name: existing.name, emoji: singleChar, dateCreated: existing.dateCreated, durationInSeconds: existing.durationInSeconds, transcriptData: existing.transcriptData, notes: existing.notes, minuteType: existing.minuteType, additionalInstructions: existing.additionalInstructions, youtubeLink: existing.youtubeLink, isLinkEnabled: existing.isLinkEnabled)
        var list = minutesDisplayDataList
        list[index] = updated
        minutesDisplayDataList = list
        saveLocalMinutesOverrides()
    }
    
    private func saveLocalMinutesOverrides() {
        let overrides = Dictionary(uniqueKeysWithValues: minutesDisplayDataList.map { ($0.id, DebugLocalMinutesOverride(name: $0.name, emoji: $0.emoji)) })
        if let data = try? JSONEncoder().encode(overrides) {
            UserDefaults.standard.set(data, forKey: Self.debugLocalMinutesOverridesKey)
        }
        refreshHack.toggle()
    }
    
    private func saveLocalTags() {
        let persisted = tags.map { DebugLocalTagPersistence(id: $0.id.uuidString, name: $0.name, dateCreated: $0.dateCreated.timeIntervalSince1970, idsOfMinutesObjects: $0.idsOfMinutesObjects, order: $0.order) }
        if let data = try? JSONEncoder().encode(persisted) {
            UserDefaults.standard.set(data, forKey: Self.debugLocalTagsKey)
        }
        refreshHack.toggle()
    }
    
    func applyLocalTagName(tagID: UUID, newName: String) -> Tag? {
        guard let index = tags.firstIndex(where: { $0.id == tagID }) else { return nil }
        let old = tags[index]
        let updated = Tag(id: old.id, name: newName, dateCreated: old.dateCreated, idsOfMinutesObjects: old.idsOfMinutesObjects, order: old.order)
        var list = tags
        list[index] = updated
        tags = list
        saveLocalTags()
        return updated
    }
    
    func applyLocalTagMinutesObjects(tagID: UUID, newIDsOfMinutesObjects: [String]) -> Tag? {
        guard let index = tags.firstIndex(where: { $0.id == tagID }) else { return nil }
        let old = tags[index]
        let updated = Tag(id: old.id, name: old.name, dateCreated: old.dateCreated, idsOfMinutesObjects: newIDsOfMinutesObjects, order: old.order)
        var list = tags
        list[index] = updated
        tags = list
        saveLocalTags()
        return updated
    }
    
    func applyLocalDeleteTag(tagID: UUID) -> Bool {
        guard let index = tags.firstIndex(where: { $0.id == tagID }) else { return false }
        var list = tags
        list.remove(at: index)
        for i in list.indices where list[i].order > index {
            let t = list[i]
            list[i] = Tag(id: t.id, name: t.name, dateCreated: t.dateCreated, idsOfMinutesObjects: t.idsOfMinutesObjects, order: t.order - 1)
        }
        tags = list
        saveLocalTags()
        return true
    }
    
    func applyLocalTagOrder(tagID: UUID, newOrder: Int) -> Bool {
        guard let currentIndex = tags.firstIndex(where: { $0.id == tagID }) else { return false }
        var list = tags
        let tag = list.remove(at: currentIndex)
        list.insert(tag, at: min(newOrder, list.count))
        list = list.enumerated().map { i, t in Tag(id: t.id, name: t.name, dateCreated: t.dateCreated, idsOfMinutesObjects: t.idsOfMinutesObjects, order: i) }
        tags = list
        saveLocalTags()
        return true
    }
    
    func applyLocalSaveNewTag(name: String, idsOfMinutesObjects: [String]) -> Tag? {
        let tag = Tag(id: UUID(), name: name, dateCreated: Date(), idsOfMinutesObjects: idsOfMinutesObjects, order: tags.count)
        tags.append(tag)
        saveLocalTags()
        return tag
    }
    
    // MARK: - Public functions - Real Time Listeners for Minutes
    
    func needsToStartRealTimeListeners(userID: String) -> Bool {
        if minutesListener == nil || self.userID != userID || tagsListener == nil {
            return true
        } else {
            return false
        }
    }
    
    func startRealTimeListenerForMinutes(userID: String, completion: @escaping (Error?) -> Void) {
        let db = Firestore.firestore()
        guard minutesListener == nil || self.userID != userID else {
            // check if to if minutes are loaded but tags are NOT loaded before returning
            if tagsListener == nil {
                startRealTimeListenerForTags(userID: userID) { error in
                    completion(error)
                }
            } else {
                // mark it as "completed" because we're not doing an initial loading of minutes
                completion(nil)
            }
            
            return
        }
        
        minutesDisplayDataListHasLoaded = false // make sure that we're marked as "not yet loaded" before starting the real-time listener
        
        // clear the listener in case we have an old one
        // NOTE: this is probably overkill, but this will keep us extra safe — in case we logged out and back in as a different user without clearing the old listener
        stopRealTimeListeners()
        
        self.userID = userID
        
        let minutesRef = db.collection("users").document(userID).collection("minutes")
        minutesListener = minutesRef.addSnapshotListener { [weak self] snapshot, error in
            guard let self = self else {
                completion(MinutesListenerError.selfNotAvailable)
                return
            }
            
            DispatchQueue.global(qos: .background).async {
                
                if let error = error {
                    print("Error listening to minutes: \(error)")
                    completion(error)
                }
                
                let documents = snapshot?.documents ?? []
                
                var updatedMinutesList: [MinutesDisplayData] = []
                
                for document in documents {
                    let minutesID = document.documentID
                    
                    // Preserve existing notes and transcript data if available
                    let existingData = self.minutesDisplayDataList.first { $0.id == minutesID }
                    
                    let newMinutes = self.parseMinutesDocument(document, existingData: existingData)
                    updatedMinutesList.append(newMinutes)
                }
                
                DispatchQueue.main.async {
                    
                    // Stop listeners for removed minutes
                    self.cleanupOldRealTimeListeners(newMinutesList: updatedMinutesList)
                    
                    // Set initial loading flag if this is the first load
                    if !self.minutesDisplayDataListHasLoaded {
                        self.isInitialLoading = true
                        self.pendingBatchUpdates.removeAll()
                    }
                    
                    // Assign updated list
                    self.minutesDisplayDataList = updatedMinutesList
                    self.minutesDisplayDataListHasLoaded = true
                    // this creates tons of logs — only use to troubleshoot
                    //print("resetting minutesDisplayDataList by snapshot update")
                    
                    // Start listeners for new minutes
                    self.startRealTimeListenersForNotesAndTranscripts()
                    
                    // If this was initial loading, schedule batch update processing
                    if self.isInitialLoading {
                        // Cancel any existing batch work item
                        self.batchUpdateWorkItem?.cancel()
                        
                        // Schedule batch processing after a delay to allow all listeners to fire
                        let workItem = DispatchWorkItem { [weak self] in
                            self?.processBatchUpdates()
                        }
                        self.batchUpdateWorkItem = workItem
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: workItem)
                    }
                    
                    self.refreshHack.toggle()
                    
                    completion(error)
                }
            }
        }
        
        startRealTimeListenerForTags(userID: userID) { error in
            completion(error)
        }
    }
    
    private func startRealTimeListenerForTags(userID: String, completion: @escaping (Error?) -> Void) {
        let db = Firestore.firestore()
        
        // listen for tags
        
        let tagsRef = db.collection("users").document(userID).collection("tags")
        
        tagsListener = tagsRef.addSnapshotListener { [weak self] snapshot, error in
            guard let self = self else {
                completion(MinutesListenerError.selfNotAvailable)
                return
            }
            
            DispatchQueue.global(qos: .background).async {
                
                if let error = error {
                    print("Error listening to minutes: \(error)")
                    completion(error)
                }
                
                let documents = snapshot?.documents ?? []
                
                var updatedTags: [Tag] = []
                
                for document in documents {
                    let data = document.data()
                    if let idString = data["id"] as? String,
                       let id = UUID(uuidString: idString),
                       let name = data["name"] as? String,
                       let dateCreated = (data["dateCreated"] as? Timestamp)?.dateValue(),
                       let idsOfMinutesObjects = data["idsOfMinutesObjects"] as? [String]
                    {
                        let order = data["order"] as? Int ?? updatedTags.count // Default to current count if no order exists
                        let tag = Tag(
                            id: id, name: name, dateCreated: dateCreated,
                            idsOfMinutesObjects: idsOfMinutesObjects, order: order
                        )
                        
                        updatedTags.append(tag)
                    }
                }
                
                // Sort by order
                updatedTags.sort { $0.order < $1.order }
                
                DispatchQueue.main.async {
                    
                    self.tags = updatedTags
                    self.hasLoadedTags = true
                    
                    self.refreshHack.toggle()
                    
                    completion(error)
                }
            }
        }
    }
    
    private func parseMinutesDocument(
        _ document: QueryDocumentSnapshot, existingData: MinutesDisplayData?
    ) -> MinutesDisplayData {
        let data = document.data()
        let idString = document.documentID
        let id = idString
        
        let name = data["name"] as? String ?? "Unknown"
        let emoji = data["emoji"] as? String ?? "📄"
        let dateCreated = (data["dateCreated"] as? Timestamp)?.dateValue() ?? Date()
        let durationInSeconds = data["durationInSeconds"] as? Int ?? 0
        let minuteTypeRawValue = data["minuteType"] as? String ?? "default"
        let minuteType = MinuteType(rawValue: minuteTypeRawValue) ?? .audioRecording
        let additionalInstructions = data["additionalInstructions"] as? String
        let youtubeLink = data["youtubeLink"] as? String
        let isLinkEnabled = data["isLinkEnabled"] as? Bool ?? false
        
        // Check if we have cached data for newly created minutes
        var transcriptData = existingData?.transcriptData
        var notes = existingData?.notes
        
        if let cachedData = newlyCreatedMinutesCache[id] {
            // Use cached data if available (for newly created minutes)
            transcriptData = cachedData.transcript ?? transcriptData
            notes = cachedData.notes ?? notes
            
            // Clear the cache entry after using it
            // We'll remove it after a delay to ensure all listeners have fired
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
                self?.newlyCreatedMinutesCache.removeValue(forKey: id)
            }
        }
        
        return MinutesDisplayData(
            id: id,
            name: name,
            emoji: emoji,
            dateCreated: dateCreated,
            durationInSeconds: durationInSeconds,
            transcriptData: transcriptData,
            notes: notes,
            minuteType: minuteType,
            additionalInstructions: additionalInstructions,
            youtubeLink: youtubeLink,
            isLinkEnabled: isLinkEnabled
        )
    }
    
    private func startRealTimeListenersForNotesAndTranscripts() {
        let db = Firestore.firestore()
        guard let userID = userID else { return }
        
        for minutes in minutesDisplayDataList {
            let minutesID = minutes.id
            
            if notesAndTranscriptsListeners[minutesID] != nil {
                continue // Skip if listener already exists
            }
            
            let notesRef = db.collection("users").document(userID).collection("minutes").document(
                minutesID
            ).collection("data").document("noteData")
            let transcriptRef = db.collection("users").document(userID).collection("minutes").document(
                minutesID
            ).collection("data").document("transcriptData")
            
            let notesListener = notesRef.addSnapshotListener { [weak self] snapshot, error in
                guard let self = self else { return }
                
                DispatchQueue.global(qos: .background).async {
                    
                    if let error = error {
                        print("Error listening to notes: \(error)")
                        return
                    }
                    guard let data = snapshot?.data(), let noteText = data["noteText"] as? String else {
                        print("No noteText found for minutesID: \(minutesID)")
                        return
                    }
                    
                    DispatchQueue.main.async {
                        // During initial loading, batch updates
                        if self.isInitialLoading {
                            if self.pendingBatchUpdates[minutesID] != nil {
                                self.pendingBatchUpdates[minutesID]?.notes = noteText
                            } else {
                                self.pendingBatchUpdates[minutesID] = (notes: noteText, transcript: nil)
                            }
                            return
                        }
                        
                        // Normal update when not initial loading
                        var updatedMinutesList: [MinutesDisplayData] = self.minutesDisplayDataList
                        if let index = updatedMinutesList.firstIndex(where: { $0.id == minutesID }) {
                            // this creates tons of logs — only use to troubleshoot
                            //print("resetting minutesDisplayDataList by NOTES snapshot update")
                            updatedMinutesList[index].notes = noteText
                        }
                        self.minutesDisplayDataList = updatedMinutesList
                    }
                }
            }
            
            let transcriptListener = transcriptRef.addSnapshotListener { [weak self] snapshot, error in
                guard let self = self else { return }
                
                DispatchQueue.global(qos: .background).async {
                    
                    if let error = error {
                        print("Error listening to transcript: \(error)")
                        return
                    }
                    guard let data = snapshot?.data() else {
                        print("No transcript data found for minutesID: \(minutesID)")
                        return
                    }
                    
                    do {
                        let jsonData = try JSONSerialization.data(withJSONObject: data, options: [])
                        var transcriptData: TranscriptData?
                        
                        if let decodedTranscript = try? JSONDecoder().decode(TranscriptData.self, from: jsonData) {
                            transcriptData = decodedTranscript
                        } else if let oldFormatData = try? JSONDecoder().decode(
                            OldTranscriptData.self, from: jsonData
                        ) {
                            let newTranscriptObj = oldFormatData.transcriptObj.enumerated().map {
                                index, oldEntry -> TranscriptEntry in
                                let start = oldEntry.timestamp.timeToSeconds()
                                let end: Double =
                                (index + 1 < oldFormatData.transcriptObj.count)
                                ? oldFormatData.transcriptObj[index + 1].timestamp.timeToSeconds() : start + 3
                                return TranscriptEntry(start: start, end: end, text: oldEntry.text)
                            }
                            transcriptData = TranscriptData(
                                title: oldFormatData.title,
                                transcriptObj: newTranscriptObj,
                                durationSeconds: oldFormatData.durationSeconds
                            )
                        } else {
                            print("Failed to decode transcript for minutesID: \(minutesID)")
                        }
                        
                        DispatchQueue.main.async {
                            // During initial loading, batch updates
                            if self.isInitialLoading {
                                if self.pendingBatchUpdates[minutesID] != nil {
                                    self.pendingBatchUpdates[minutesID]?.transcript = transcriptData
                                } else {
                                    self.pendingBatchUpdates[minutesID] = (notes: nil, transcript: transcriptData)
                                }
                                return
                            }
                            
                            // Normal update when not initial loading
                            var updatedMinutesList: [MinutesDisplayData] = self.minutesDisplayDataList
                            if let transcriptData = transcriptData,
                               let index = updatedMinutesList.firstIndex(where: { $0.id == minutesID }) {
                                // this creates tons of logs — only use to troubleshoot
                                //print("resetting minutesDisplayDataList by TRANSCRIPT snapshot update")
                                updatedMinutesList[index].transcriptData = transcriptData
                            }
                            self.minutesDisplayDataList = updatedMinutesList
                        }
                    } catch {
                        print("Error decoding transcript for minutesID: \(minutesID): \(error)")
                    }
                }
            }
            
            // Store listeners
            notesAndTranscriptsListeners[minutesID] = (notesListener, transcriptListener)
        }
    }
    
    // Process all batched updates at once
    private func processBatchUpdates() {
        guard !pendingBatchUpdates.isEmpty else {
            // No updates to process, just end initial loading
            isInitialLoading = false
            return
        }
        
        print("Processing \(pendingBatchUpdates.count) batched updates")
        
        var updatedMinutesList = minutesDisplayDataList
        
        // Apply all pending updates at once
        for (minutesID, updates) in pendingBatchUpdates {
            if let index = updatedMinutesList.firstIndex(where: { $0.id == minutesID }) {
                if let notes = updates.notes {
                    updatedMinutesList[index].notes = notes
                }
                if let transcript = updates.transcript {
                    updatedMinutesList[index].transcriptData = transcript
                }
            }
        }
        
        // Clear pending updates
        pendingBatchUpdates.removeAll()
        
        // End initial loading state
        isInitialLoading = false
        
        // Update the list once with all changes
        minutesDisplayDataList = updatedMinutesList
        
        print("Batch updates completed")
    }
    
    // if we were listening for updates to notes and transcript for a Minutes object which has been deleted, remove those listeners
    private func cleanupOldRealTimeListeners(newMinutesList: [MinutesDisplayData]) {
        let newIDs = Set(newMinutesList.map { $0.id })
        
        for (minutesID, listeners) in notesAndTranscriptsListeners {
            if !newIDs.contains(minutesID) {
                listeners.notes?.remove()
                listeners.transcript?.remove()
                notesAndTranscriptsListeners.removeValue(forKey: minutesID)
            }
        }
    }
    
    func stopRealTimeListeners() {
        minutesListener?.remove()
        minutesListener = nil
        tagsListener?.remove()
        tagsListener = nil
        hasLoadedTags = false
        userID = nil
        
        for (_, listeners) in notesAndTranscriptsListeners {
            listeners.notes?.remove()
            listeners.transcript?.remove()
        }
        notesAndTranscriptsListeners.removeAll()
    }
    
    // MARK: - Public functions - Search
    
    /// Infer language code from note id (e.g. sample-es-* -> "es", sample-fr-* -> "fr", sample-* -> "en").
    private static func inferredLanguageCode(forMinuteId minuteId: String) -> String? {
        if minuteId.hasPrefix("sample-es-") { return "es" }
        if minuteId.hasPrefix("sample-fr-") { return "fr" }
        if minuteId.hasPrefix("sample-") { return "en" }
        return nil
    }
    
    /// Minute ids that belong to the given smart tag (same logic as HomePageView / ManageTagsSheet).
    private func minuteIds(forSmartTagId smartTagId: String) -> Set<String> {
        let notes = minutesDisplayDataList
        let calendar = Calendar.current
        let now = Date()
        switch smartTagId {
        case "date_yesterday":
            let yesterdayStart = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -1, to: now)!)
            let yesterdayEnd = calendar.date(byAdding: .day, value: 1, to: yesterdayStart)!
            return Set(notes.filter { $0.dateCreated >= yesterdayStart && $0.dateCreated < yesterdayEnd }.map(\.id))
        case "date_this_week":
            let thisWeekStart = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now))!
            let thisWeekEnd = calendar.date(byAdding: .weekOfYear, value: 1, to: thisWeekStart)!
            return Set(notes.filter { $0.dateCreated >= thisWeekStart && $0.dateCreated < thisWeekEnd }.map(\.id))
        case "date_last_week":
            let thisWeekStart = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now))!
            let lastWeekStart = calendar.date(byAdding: .weekOfYear, value: -1, to: thisWeekStart)!
            return Set(notes.filter { $0.dateCreated >= lastWeekStart && $0.dateCreated < thisWeekStart }.map(\.id))
        case "date_2_days_ago", "date_3_days_ago", "date_4_days_ago", "date_5_days_ago", "date_6_days_ago":
            guard let daysAgo = Int(smartTagId.replacingOccurrences(of: "date_", with: "").replacingOccurrences(of: "_days_ago", with: "")),
                  let dayStart = calendar.date(byAdding: .day, value: -daysAgo, to: now).map({ calendar.startOfDay(for: $0) }),
                  let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
            return Set(notes.filter { $0.dateCreated >= dayStart && $0.dateCreated < dayEnd }.map(\.id))
        case "type_recording":
            return Set(notes.filter { $0.minuteType == .audioRecording }.map(\.id))
        case "type_file":
            return Set(notes.filter { $0.minuteType == .uploadedFile }.map(\.id))
        case "type_youtube":
            return Set(notes.filter { $0.minuteType == .youtubeVideo }.map(\.id))
        default:
            if smartTagId.hasPrefix("language_") {
                let code = String(smartTagId.dropFirst("language_".count))
                return Set(notes.filter { Self.inferredLanguageCode(forMinuteId: $0.id) == code }.map(\.id))
            }
            return []
        }
    }
    
    private static let smartTagIdAndName: [(id: String, name: String)] = [
        ("date_yesterday", "Yesterday"),
        ("date_this_week", "This week"),
        ("date_last_week", "Last week"),
        ("type_recording", "Recording"),
        ("type_file", "File"),
        ("type_youtube", "YouTube"),
        ("language_en", "English"),
        ("language_es", "Spanish"),
        ("language_fr", "French")
    ]
    
    private func makeSearchResult(from minutes: MinutesDisplayData, nameMatches: Bool, emojiMatches: Bool, noteSnippets: [NoteSnippet], transcriptSnippets: [TranscriptSnippet], query: String) -> SearchResult {
        let searchResultName = SearchResultName(
            fullString: minutes.name,
            highlightedStrings: StorageManager.splitIntoHighlightedStrings(minutes.name, query: query)
        )
        return SearchResult(
            minutesID: minutes.id,
            name: searchResultName,
            emoji: minutes.emoji,
            dateCreated: minutes.dateCreated,
            durationInSeconds: minutes.durationInSeconds,
            minuteType: minutes.minuteType,
            isLinkEnabled: minutes.isLinkEnabled,
            nameMatches: nameMatches,
            emojiMatches: emojiMatches,
            noteSnippets: noteSnippets,
            transcriptSnippets: transcriptSnippets,
            matchingSpeakers: []
        )
    }
    
    func searchMinutes(query: String) async -> [SearchResult] {
        let lowercasedQuery = query.lowercased()
        var resultMinutesIds = Set<String>()
        var results: [SearchResult] = []
        
        for minutes in minutesDisplayDataList {
            let nameMatches = minutes.name.lowercased().contains(lowercasedQuery)
            
            let emojiMatches = lowercasedQuery.contains(minutes.emoji.lowercased())
            
            var transcriptOrNotesFailed = false
            if let notes = minutes.notes,
               notes.contains(Constants.transcriptionFailedHeaderText) || notes.contains(Constants.noteGenerationFailedHeaderText)
            {
                transcriptOrNotesFailed = true
            }
            
            // Extract relevant note snippets
            var noteSnippetsRaw: [String] = []
            if let notes = minutes.notes, transcriptOrNotesFailed == false {
                let plainTextNotes = notes.convertMarkdownToPlainText()
                
                // Split by ". " (period + space) OR new lines
                let sentenceRegex = try! NSRegularExpression(pattern: "(?:\\. |\\n)", options: [])
                let sentenceRanges = sentenceRegex.split(text: plainTextNotes)
                
                let sentences = sentenceRanges.map {
                    (plainTextNotes as NSString).substring(with: $0).trimmingCharacters(
                        in: .whitespacesAndNewlines)
                }
                
                for sentence in sentences {
                    if sentence.lowercased().contains(lowercasedQuery) {
                        noteSnippetsRaw.append(sentence) // Store each match separately
                    }
                }
            }
            
            // Extract matching transcript snippets
            var transcriptSnippetsRaw: [(speakerLabel: String?, snippet: String)] = []
            let matchingSpeakers: [GroupedTranscriptEntry] = [] // NOTE: for now we are not considering speaker labels in search
            
            if let transcriptData = minutes.transcriptData, !transcriptOrNotesFailed {
                // NOTE: for now we are not considering speaker labels in search
                //                let matchingSpeakerEntries = transcriptData.groupedTranscriptEntries().filter { group in
                //                    group.speakerLabel?.lowercased().contains(lowercasedQuery) ?? false
                //                }
                //                matchingSpeakers.append(contentsOf: matchingSpeakerEntries)
                
                for entry in transcriptData.transcriptObj {
                    if entry.text.lowercased().contains(lowercasedQuery) {
                        let snippet = entry.text
                        transcriptSnippetsRaw.append((speakerLabel: entry.speakerLabel, snippet: snippet))
                    }
                }
            }
            
            if nameMatches || emojiMatches || !noteSnippetsRaw.isEmpty || !transcriptSnippetsRaw.isEmpty
                || !matchingSpeakers.isEmpty
            {
                let processedNoteSnippets: [NoteSnippet] = noteSnippetsRaw.map {
                    NoteSnippet(
                        fullString: $0,
                        highlightedStrings: StorageManager.splitIntoHighlightedStrings($0, query: query)
                    )
                }
                
                let processedTranscriptSnippets: [TranscriptSnippet] = transcriptSnippetsRaw.map {
                    TranscriptSnippet(
                        fullString: $0.snippet,
                        speakerLabel: $0.speakerLabel,
                        highlightedStrings: StorageManager.splitIntoHighlightedStrings($0.snippet, query: query)
                    )
                }
                
                let searchResultName = SearchResultName(
                    fullString: minutes.name,
                    highlightedStrings: StorageManager.splitIntoHighlightedStrings(minutes.name, query: query)
                )
                
                let result = makeSearchResult(from: minutes, nameMatches: nameMatches, emojiMatches: emojiMatches, noteSnippets: processedNoteSnippets, transcriptSnippets: processedTranscriptSnippets, query: query)
                results.append(result)
                resultMinutesIds.insert(minutes.id)
            }
        }
        
        // Include notes that have a tag whose name matches the query
        for tag in tags where tag.name.lowercased().contains(lowercasedQuery) {
            for minuteId in tag.idsOfMinutesObjects where !resultMinutesIds.contains(minuteId) {
                guard let minutes = minutesDisplayDataList.first(where: { $0.id == minuteId }) else { continue }
                let result = makeSearchResult(from: minutes, nameMatches: false, emojiMatches: false, noteSnippets: [], transcriptSnippets: [], query: query)
                results.append(result)
                resultMinutesIds.insert(minuteId)
            }
        }
        
        // Include notes that belong to a smart tag whose name matches the query
        for (smartTagId, name) in StorageManager.smartTagIdAndName where name.lowercased().contains(lowercasedQuery) || lowercasedQuery.contains(name.lowercased()) {
            let ids = minuteIds(forSmartTagId: smartTagId)
            for minuteId in ids where !resultMinutesIds.contains(minuteId) {
                guard let minutes = minutesDisplayDataList.first(where: { $0.id == minuteId }) else { continue }
                let result = makeSearchResult(from: minutes, nameMatches: false, emojiMatches: false, noteSnippets: [], transcriptSnippets: [], query: query)
                results.append(result)
                resultMinutesIds.insert(minuteId)
            }
        }
        // Dynamic weekday smart tags (2–6 days ago): match by day name (e.g. "Tuesday")
        let calendar = Calendar.current
        let now = Date()
        let weekdayFormatter = DateFormatter()
        weekdayFormatter.dateFormat = "EEEE"
        for daysAgo in 2...6 {
            guard let dayStart = calendar.date(byAdding: .day, value: -daysAgo, to: now).map({ calendar.startOfDay(for: $0) }) else { continue }
            let dayName = weekdayFormatter.string(from: dayStart)
            guard dayName.lowercased().contains(lowercasedQuery) || lowercasedQuery.contains(dayName.lowercased()) else { continue }
            let smartTagId = "date_\(daysAgo)_days_ago"
            let ids = minuteIds(forSmartTagId: smartTagId)
            for minuteId in ids where !resultMinutesIds.contains(minuteId) {
                guard let minutes = minutesDisplayDataList.first(where: { $0.id == minuteId }) else { continue }
                let result = makeSearchResult(from: minutes, nameMatches: false, emojiMatches: false, noteSnippets: [], transcriptSnippets: [], query: query)
                results.append(result)
                resultMinutesIds.insert(minuteId)
            }
        }
        
        return results.sorted {
            if $0.nameMatches != $1.nameMatches {
                // if the title matches, those search results show up first
                return $0.nameMatches && !$1.nameMatches
            } else {
                // If nameMatches are equal, sort by dateCreated (newest first)
                return $0.dateCreated > $1.dateCreated
            }
        }
    }
    
    static func splitIntoHighlightedStrings(_ text: String, query: String) -> [HighlightedString] {
        guard !query.isEmpty else {
            return [HighlightedString(string: text, isHighlighted: false)]
        }
        
        let lcText = text.lowercased()
        let lcQuery = query.lowercased()
        
        var result: [HighlightedString] = []
        var searchRange = lcText.startIndex ..< lcText.endIndex
        var currentIndex = lcText.startIndex
        
        while let range = lcText.range(of: lcQuery, options: [], range: searchRange) {
            if range.lowerBound > currentIndex {
                let prefix = text[currentIndex ..< range.lowerBound]
                result.append(HighlightedString(string: String(prefix), isHighlighted: false))
            }
            let match = text[range]
            result.append(HighlightedString(string: String(match), isHighlighted: true))
            
            currentIndex = range.upperBound
            searchRange = currentIndex ..< lcText.endIndex
        }
        
        if currentIndex < text.endIndex {
            let suffix = text[currentIndex ..< text.endIndex]
            result.append(HighlightedString(string: String(suffix), isHighlighted: false))
        }
        
        return result
    }
    
    // MARK: - Public functions - Tags
    
    func fetchTagsList(userID: String, completion: @escaping ([Tag]?) -> Void) {
        let db = Firestore.firestore()
        let minutesCollectionRef = db.collection("users").document(userID).collection("tags")
        
        minutesCollectionRef.getDocuments { querySnapshot, error in
            if let error = error {
                print("Error fetching documents: \(error)")
                completion(nil)
                return
            }
            
            guard let documents = querySnapshot?.documents else {
                print("No documents found")
                completion(nil)
                return
            }
            
            var tagsList: [Tag] = []
            
            for document in documents {
                let data = document.data()
                if let idString = data["id"] as? String,
                   let id = UUID(uuidString: idString),
                   let name = data["name"] as? String,
                   let dateCreated = (data["dateCreated"] as? Timestamp)?.dateValue(),
                   let idsOfMinutesObjects = data["idsOfMinutesObjects"] as? [String]
                {
                    let order = data["order"] as? Int ?? tagsList.count // Default to current count if no order exists
                    let tag = Tag(
                        id: id, name: name, dateCreated: dateCreated, idsOfMinutesObjects: idsOfMinutesObjects,
                        order: order
                    )
                    
                    tagsList.append(tag)
                }
            }
            
            // Sort by order
            tagsList.sort { $0.order < $1.order }
            Task { @MainActor in
                self.tags = tagsList
            }
            
            completion(tagsList)
        }
    }
    
    func saveNewTagObjectToFirebase(
        userID: String, uuidToSave: String, name: String, dateCreated: Date,
        idsOfMinutesObjects: [String], completion: @escaping (Tag?) -> Void
    ) {
        if userID.isEmpty {
            let tag = applyLocalSaveNewTag(name: name, idsOfMinutesObjects: idsOfMinutesObjects)
            completion(tag)
            return
        }
        let uuid = UUID(uuidString: uuidToSave) ?? UUID()
        let order = tags.count // New tags go to the end
        
        let tag = Tag(
            id: uuid, name: name, dateCreated: dateCreated, idsOfMinutesObjects: idsOfMinutesObjects,
            order: order
        )
        
        let db = Firestore.firestore()
        let tagDict: [String: Any] = [
            "id": tag.id.uuidString,
            "name": tag.name,
            "dateCreated": tag.dateCreated,
            "idsOfMinutesObjects": tag.idsOfMinutesObjects,
            "order": order,
        ]
        
        let documentRef = db.collection("users").document(userID).collection("tags").document(
            tag.id.uuidString)
        documentRef.setData(tagDict) { error in
            if let error = error {
                print("Error adding document: \(error)")
                completion(nil)
            } else {
                print("Document added with ID: \(documentRef.documentID)")
                completion(tag)
            }
        }
    }
    
    func updateTagName(
        userID: String, tagID: UUID, newName: String, completion: @escaping (Tag?) -> Void
    ) {
        if userID.isEmpty {
            let updated = applyLocalTagName(tagID: tagID, newName: newName)
            completion(updated)
            return
        }
        let db = Firestore.firestore()
        let tagRef = db.collection("users").document(userID).collection("tags").document(
            tagID.uuidString)
        
        tagRef.updateData(["name": newName]) { [weak self] error in
            
            guard let self = self else {
                completion(nil)
                return
            }
            
            if let error = error {
                print("Error updating document: \(error)")
                completion(nil)
            } else {
                print("Document successfully updated")
                Task { @MainActor in
                    if let oldTag = self.tags.first(where: { $0.id == tagID }) {
                        let updatedTag = Tag(
                            id: oldTag.id,
                            name: newName,
                            dateCreated: oldTag.dateCreated,
                            idsOfMinutesObjects: oldTag.idsOfMinutesObjects,
                            order: oldTag.order
                        )
                        
                        completion(updatedTag)
                    }
                }
            }
        }
    }
    
    func updateTagMinutesObjects(
        userID: String, tagID: UUID, newIDsOfMinutesObjects: [String],
        completion: @escaping (Tag?) -> Void
    ) {
        if userID.isEmpty {
            let updated = applyLocalTagMinutesObjects(tagID: tagID, newIDsOfMinutesObjects: newIDsOfMinutesObjects)
            completion(updated)
            return
        }
        let db = Firestore.firestore()
        let tagRef = db.collection("users").document(userID).collection("tags").document(
            tagID.uuidString)
        
        tagRef.updateData(["idsOfMinutesObjects": newIDsOfMinutesObjects]) { [weak self] error in
            
            guard let self = self else {
                completion(nil)
                return
            }
            
            if let error = error {
                print("Error updating document: \(error)")
                completion(nil)
            } else {
                print("Document successfully updated")
                Task { @MainActor in
                    if let oldTag = self.tags.first(where: { $0.id == tagID }) {
                        let updatedTag = Tag(
                            id: oldTag.id,
                            name: oldTag.name,
                            dateCreated: oldTag.dateCreated,
                            idsOfMinutesObjects: newIDsOfMinutesObjects,
                            order: oldTag.order
                        )
                        
                        completion(updatedTag)
                    }
                }
            }
        }
    }
    
    func deleteTag(
        userID: String, tagID: UUID, newIDsOfMinutesObjects _: [String],
        completion: @escaping (Bool) -> Void
    ) {
        if userID.isEmpty {
            completion(applyLocalDeleteTag(tagID: tagID))
            return
        }
        let db = Firestore.firestore()
        let documentRef = db.collection("users").document(userID).collection("tags").document(
            tagID.uuidString)
        
        documentRef.delete { error in
            if let error = error {
                print("Error deleting document: \(error)")
                completion(false)
            } else {
                completion(true)
            }
        }
    }
    
    func updateTagOrder(
        userID: String, tagID: UUID, newOrder: Int, completion: @escaping (Bool) -> Void
    ) {
        if userID.isEmpty {
            completion(applyLocalTagOrder(tagID: tagID, newOrder: newOrder))
            return
        }
        let db = Firestore.firestore()
        let batch = db.batch()
        let tagsRef = db.collection("users").document(userID).collection("tags")
        
        guard let currentTag = tags.first(where: { $0.id == tagID }),
              let oldOrder = tags.firstIndex(where: { $0.id == tagID })
        else {
            completion(false)
            return
        }
        
        // Update all affected tags
        
        if newOrder > oldOrder {
            // Moving tag forward
            for i in oldOrder ... newOrder {
                if i == newOrder {
                    let ref = tagsRef.document(currentTag.id.uuidString)
                    batch.updateData(["order": i], forDocument: ref)
                } else {
                    let tag = tags[i + 1]
                    let ref = tagsRef.document(tag.id.uuidString)
                    batch.updateData(["order": i], forDocument: ref)
                }
            }
        } else {
            // Moving tag backward
            for i in (newOrder ... oldOrder).reversed() {
                if i == newOrder {
                    let ref = tagsRef.document(currentTag.id.uuidString)
                    batch.updateData(["order": i], forDocument: ref)
                } else {
                    let tag = tags[i - 1]
                    let ref = tagsRef.document(tag.id.uuidString)
                    batch.updateData(["order": i], forDocument: ref)
                }
            }
        }
        
        batch.commit { error in
            if let error = error {
                print("Error updating tag orders: \(error)")
                completion(false)
            } else {
                completion(true)
            }
        }
    }
    
    // MARK: - Private functions
    
    private func fetchPendingUploadRecordedAudioFiles() {
        guard let documentsDirectory = FileManager.documentsDirectory else {
            fatalError("Documents directory not found")
        }
        
        let pendingUploadRecordedAudioFilesFileURL = documentsDirectory.appendingPathComponent(
            StorageManager.pendingUploadRecordedAudioFilesFileName)
        do {
            let data = try Data(contentsOf: pendingUploadRecordedAudioFilesFileURL)
            let pendingUploadRecordedAudioFiles = try JSONDecoder().decode(
                [PendingUploadRecordedAudioFile].self, from: data
            )
            self.pendingUploadRecordedAudioFiles = pendingUploadRecordedAudioFiles
        } catch {
            print("Error loading pending upload recorded audio files: \(error)")
            pendingUploadRecordedAudioFiles = []
        }
    }
    
    private func savePendingUploadRecordedAudioFilesToDisk(
        _ pendingUploadRecordedAudioFiles: [PendingUploadRecordedAudioFile]
    ) async {
        guard let documentsDirectory = FileManager.documentsDirectory else {
            fatalError("Documents directory not found")
        }
        let pendingUploadRecordedAudioFilesFileURL = documentsDirectory.appendingPathComponent(
            StorageManager.pendingUploadRecordedAudioFilesFileName)
        
        // modify array so that no files are saved as "processing" — this is so that when the app restarts, all pending files can resume processing
        let modifiedArray = pendingUploadRecordedAudioFiles.map { file in
            var updatedFile = file
            updatedFile.currentlyUploadingOrProcessing = false
            return updatedFile
        }
        
        do {
            let data = try JSONEncoder().encode(modifiedArray)
            try data.write(to: pendingUploadRecordedAudioFilesFileURL)
        } catch {
            print("Error saving pendingUploadRecordedAudioFiles: \(error)")
        }
    }
    
    // MARK: - Static functions
    
    static func saveAudio(userId: String, audioFilename: String, uuidToSave: String) async throws
    -> String
    {
        let storage = Storage.storage()
        let storageRefAudio = storage.reference().child("\(userId)/savedMinutes/\(uuidToSave).m4a")
        print("Firebase storage path: \(storageRefAudio.fullPath)") // Log the full storage path
        
        guard let documentsDirectory = FileManager.documentsDirectory else {
            fatalError("Documents directory not found")
        }
        let recordingLocalURL = documentsDirectory.appendingPathComponent(audioFilename)
        
        // print("recordingLocalURL: \(recordingLocalURL)")
        
        let recordingLocalURLWithResolvedSymlinks = recordingLocalURL.resolvingSymlinksInPath() // attempt to fix Firebase error with file unreachable - assuming Firebase's contentUploadError() function is causing the error by not resolving symlinks in the path
        
        // print("recordingLocalURLWithResolvedSymlinks: \(recordingLocalURLWithResolvedSymlinks)")
        
        // Upload audio data to Firebase
        do {
            // putFile is supposed to process as a background task, but putData does not
            // see this discussion: https://github.com/firebase/firebase-ios-sdk/issues/147
            let storageMetadata = try await storageRefAudio.putFileAsync(
                from: recordingLocalURLWithResolvedSymlinks)
            // let storageMetadata = try await storageRefAudio.putDataAsync(data, metadata: nil)
            print("Audio saved successfully to Firebase: \(storageMetadata)")
        } catch {
            throw SaveAudioError.uploadingAudioFailed(error)
        }
        
        // Fetch the download URL
        let downloadURL: URL
        do {
            downloadURL = try await storageRefAudio.downloadURL()
            print("Download URL: \(downloadURL)")
        } catch {
            throw SaveAudioError.fetchingDownloadURLFailed(error)
        }
        
        return downloadURL.absoluteString
    }
    
    static func saveAudioFromData(
        userId: String,
        data: Data,
        uuidToSave: String,
        onProgress: ((Double) -> Void)? = nil
    ) async -> String {
        let storage = Storage.storage()
        let storageRefAudio = storage.reference().child("\(userId)/savedMinutes/\(uuidToSave).m4a")
        print("Firebase storage path: \(storageRefAudio.fullPath)")
        
        do {
            print("Data size: \(data.count) bytes")
            if data.isEmpty {
                print("Warning: Audio data is empty before upload.")
            }
            
            if let onProgress = onProgress {
                let downloadURL: String = await withCheckedContinuation { continuation in
                    let uploadTask = storageRefAudio.putData(data, metadata: nil)
                    
                    uploadTask.observe(.progress) { snapshot in
                        if let progress = snapshot.progress, progress.totalUnitCount > 0 {
                            let percent = Double(progress.completedUnitCount) / Double(progress.totalUnitCount)
                            DispatchQueue.main.async {
                                onProgress(percent)
                            }
                        }
                    }
                    
                    uploadTask.observe(.success) { _ in
                        storageRefAudio.downloadURL { url, error in
                            if let url = url {
                                print("Audio saved successfully to Firebase.")
                                print("Download URL: \(url)")
                                continuation.resume(returning: url.absoluteString)
                            } else {
                                print("Could not get download URL: \(error?.localizedDescription ?? "unknown")")
                                continuation.resume(returning: "")
                            }
                        }
                    }
                    
                    uploadTask.observe(.failure) { snapshot in
                        print("Could not save audio: \(snapshot.error?.localizedDescription ?? "unknown")")
                        continuation.resume(returning: "")
                    }
                }
                return downloadURL
            } else {
                let _ = try await storageRefAudio.putDataAsync(data, metadata: nil)
                print("Audio saved successfully to Firebase.")
                let downloadURL = try await storageRefAudio.downloadURL()
                print("Download URL: \(downloadURL)")
                return downloadURL.absoluteString
            }
        } catch {
            print("Could not save audio, saveAudio <LibraryDataManager> : \(error.localizedDescription)")
            return ""
        }
    }
    
    static func saveNewMinutesObjectToFirebase(
        userID: String, uuidToSave: String, name: String, emoji: String, dateCreated: Date,
        durationInSeconds: Int, transcriptData: TranscriptData, notes: String,
        chatMessages: [ChatMessage], minuteType: MinuteType, additionalInstructions: String?,
        youtubeLink: String?, triggerRunId: String, completion: @escaping (MinutesDisplayData?) -> Void
    ) {
        // Create the new MinutesObject
        
        print("saving new minutes object")
        print("notes: ", notes)
        
        let uuid = uuidToSave
        
        let newMinutes = MinutesObject(
            id: uuid,
            name: name,
            emoji: emoji,
            dateCreated: dateCreated,
            durationInSeconds: durationInSeconds,
            transcriptData: transcriptData,
            notes: notes,
            chatMessages: chatMessages,
            minuteType: minuteType,
            additionalInstructions: additionalInstructions,
            youtubeLink: youtubeLink,
            triggerRunId: triggerRunId,
            isLinkEnabled: false
        )
        
        // Get Firestore reference
        let db = Firestore.firestore()
        
        // Convert MinutesObject metadata to dictionary
        let minutesDict: [String: Any] = [
            "id": newMinutes.id,
            "name": newMinutes.name,
            "emoji": newMinutes.emoji,
            "dateCreated": newMinutes.dateCreated,
            "durationInSeconds": newMinutes.durationInSeconds,
            "minuteType": newMinutes.minuteType.rawValue,
            "additionalInstructions": newMinutes.additionalInstructions as Any,
            "youtubeLink": newMinutes.youtubeLink as Any,
            "triggerRunId": triggerRunId,
        ]
        
        // Create a new document reference with an auto-generated ID
        let documentRef = db.collection("users").document(userID).collection("minutes").document(
            newMinutes.id)
        
        // Save the metadata dictionary to Firestore
        documentRef.setData(minutesDict) { error in
            if let error = error {
                print("Error adding document: \(error)")
                completion(nil)
            } else {
                print("Document added with ID: \(documentRef.documentID)")
                
                // Save the transcript data in a subcollection
                let transcriptRef = documentRef.collection("data").document("transcriptData")
                do {
                    let encoder = JSONEncoder()
                    let transcriptData = try encoder.encode(newMinutes.transcriptData)
                    if let transcriptDict = try JSONSerialization.jsonObject(
                        with: transcriptData, options: []
                    ) as? [String: Any] {
                        transcriptRef.setData(transcriptDict) { error in
                            if let error = error {
                                print("Error adding transcript: \(error)")
                            } else {
                                print("Transcript added successfully.")
                            }
                        }
                    }
                } catch {
                    print("Error serializing transcript data: \(error)")
                }
                
                // Save the notes data in a subcollection
                let notesRef = documentRef.collection("data").document("noteData")
                notesRef.setData(["noteText": newMinutes.notes]) { error in
                    if let error = error {
                        print("Error adding notes: \(error)")
                    } else {
                        print("Notes added successfully.")
                    }
                }
                
                // Save the chat messages in a subcollection
                let chatMessagesRef = documentRef.collection("data").document("chatMessages")
                do {
                    let encoder = JSONEncoder()
                    let chatMessagesData = try encoder.encode(newMinutes.chatMessages)
                    if let chatMessagesArray = try JSONSerialization.jsonObject(
                        with: chatMessagesData, options: []
                    ) as? [[String: Any]] {
                        chatMessagesRef.setData(["messages": chatMessagesArray]) { error in
                            if let error = error {
                                print("Error adding chat messages: \(error)")
                            } else {
                                print("Chat messages added successfully.")
                            }
                        }
                    }
                } catch {
                    print("Error serializing chat messages: \(error)")
                }
                
                // Cache the complete data to prevent the real-time listener from showing incomplete data
                StorageManager.shared.newlyCreatedMinutesCache[newMinutes.id] = (
                    notes: newMinutes.notes,
                    transcript: newMinutes.transcriptData
                )
                
                // Create MinutesDisplayData object WITH notes and transcript data
                let minutesDisplayData = MinutesDisplayData(
                    id: newMinutes.id,
                    name: newMinutes.name,
                    emoji: newMinutes.emoji,
                    dateCreated: newMinutes.dateCreated,
                    durationInSeconds: newMinutes.durationInSeconds,
                    transcriptData: newMinutes.transcriptData,  // Include transcript data
                    notes: newMinutes.notes,  // Include notes
                    minuteType: newMinutes.minuteType,
                    additionalInstructions: newMinutes.additionalInstructions,
                    youtubeLink: newMinutes.youtubeLink,
                    isLinkEnabled: newMinutes.isLinkEnabled
                )
                
                // Return the MinutesDisplayData object via the completion handler
                completion(minutesDisplayData)
            }
        }
    }
    
    static func saveUnknownErrorMinutesObject(
        userId: String, uuidToSave: String, dateCreated: Date, durationInSeconds: Int,
        triggerRunId: String, completion: @escaping (MinutesDisplayData?) -> Void
    ) {
        print("saving FAILED NOTES minutes object")
        
        // Note: this text must contain the value of `Constants.transcriptionFailedHeaderText` in order to be handled properly by the app
        let errorText = """
        ### ⚠️ Transcription failed
        
        **What You Can Do:**
        1. You can still replay/download your audio with the button on the bottom right.
        2. If the issue persists, please contact our support team at support@myminutes.ai.
        
        **We apologize for the inconvenience and are here to help!**
        
        """
        
        StorageManager.saveNewMinutesObjectToFirebase(
            userID: userId,
            uuidToSave: uuidToSave,
            name: "Untitled Recording",
            emoji: "🎤",
            dateCreated: dateCreated,
            durationInSeconds: durationInSeconds,
            transcriptData: TranscriptData(
                title: "Untitled Recording",
                transcriptObj: [TranscriptEntry(speakerLabel: nil, start: 0, end: 1, text: errorText)],
                durationSeconds: Float(durationInSeconds)
            ),
            notes: errorText,
            chatMessages: [],
            minuteType: .audioRecording,
            additionalInstructions: "",
            youtubeLink: nil,
            triggerRunId: triggerRunId
        ) { displayData in
            if let displayData = displayData {
                completion(displayData)
            } else {
                print("Failed to save error information")
                completion(nil)
            }
        }
    }
    
    static func fetchMinutesDisplayObjectList(
        userID: String, completion: @escaping ([MinutesDisplayData]?) -> Void
    ) {
        let db = Firestore.firestore()
        let minutesCollectionRef = db.collection("users").document(userID).collection("minutes")
        
        minutesCollectionRef.getDocuments { querySnapshot, error in
            if let error = error {
                print("Error fetching documents: \(error)")
                completion(nil)
                return
            }
            
            guard let documents = querySnapshot?.documents else {
                print("No documents found")
                completion(nil)
                return
            }
            
            var minutesDisplayDataList: [MinutesDisplayData] = []
            let dispatchGroup = DispatchGroup()
            
            for document in documents {
                let data = document.data()
                if let id = data["id"] as? String,
                   let name = data["name"] as? String,
                   let emoji = data["emoji"] as? String,
                   let dateCreated = (data["dateCreated"] as? Timestamp)?.dateValue(),
                   let durationInSeconds = data["durationInSeconds"] as? Int,
                   let minuteTypeRawValue = data["minuteType"] as? String,
                   let minuteType = MinuteType(rawValue: minuteTypeRawValue)
                {
                    let additionalInstructions = data["additionalInstructions"] as? String
                    let youtubeLink = data["youtubeLink"] as? String
                    let isLinkEnabled = data["isLinkEnabled"] as? Bool ?? false
                    
                    var minutesDisplayData = MinutesDisplayData(
                        id: id,
                        name: name,
                        emoji: emoji,
                        dateCreated: dateCreated,
                        durationInSeconds: durationInSeconds,
                        transcriptData: nil,
                        notes: nil,
                        minuteType: minuteType,
                        additionalInstructions: additionalInstructions,
                        youtubeLink: youtubeLink,
                        isLinkEnabled: isLinkEnabled
                    )
                    
                    let minutesID = document.documentID
                    let db = Firestore.firestore()
                    let notesRef = db.collection("users").document(userID).collection("minutes").document(
                        minutesID
                    ).collection("data").document("noteData")
                    let transcriptRef = db.collection("users").document(userID).collection("minutes")
                        .document(minutesID).collection("data").document("transcriptData")
                    
                    // Fetch notes
                    dispatchGroup.enter()
                    notesRef.getDocument { doc, _ in
                        if let doc = doc, doc.exists, let noteText = doc.data()?["noteText"] as? String {
                            minutesDisplayData.notes = noteText
                        } else {
                            print("Notes not found for minutesID: \(minutesID)")
                        }
                        dispatchGroup.leave()
                    }
                    
                    // Fetch transcript
                    dispatchGroup.enter()
                    transcriptRef.getDocument { doc, error in
                        if let doc = doc, doc.exists, let data = doc.data() {
                            do {
                                let jsonData = try JSONSerialization.data(withJSONObject: data, options: [])
                                if let transcriptData = try? JSONDecoder().decode(
                                    TranscriptData.self, from: jsonData
                                ) {
                                    minutesDisplayData.transcriptData = transcriptData
                                } else if let oldFormatData = try? JSONDecoder().decode(
                                    OldTranscriptData.self, from: jsonData
                                ) {
                                    let newTranscriptObj = oldFormatData.transcriptObj.enumerated().map {
                                        index, oldEntry -> TranscriptEntry in
                                        let start = oldEntry.timestamp.timeToSeconds()
                                        // If there's a next entry, use its timestamp as the end
                                        // For the last entry, add a small duration (e.g., 3 seconds)
                                        let end: Double =
                                        (index + 1 < oldFormatData.transcriptObj.count)
                                        ? oldFormatData.transcriptObj[index + 1].timestamp.timeToSeconds() : start + 3
                                        return TranscriptEntry(start: start, end: end, text: oldEntry.text)
                                    }
                                    minutesDisplayData.transcriptData = TranscriptData(
                                        title: oldFormatData.title,
                                        transcriptObj: newTranscriptObj,
                                        durationSeconds: oldFormatData.durationSeconds
                                    )
                                } else {
                                    print("Failed to decode transcript for minutesID: \(minutesID)")
                                }
                            } catch {
                                print("Error decoding transcript for minutesID: \(minutesID): \(error)")
                            }
                        } else {
                            print("Transcript not found for minutesID: \(minutesID)")
                        }
                        dispatchGroup.leave()
                    }
                    
                    minutesDisplayDataList.append(minutesDisplayData)
                }
            }
            
            // Call completion after all async requests finish
            dispatchGroup.notify(queue: .main) {
                completion(minutesDisplayDataList)
            }
        }
    }
    
    static func fetchMinutesNotes(
        userID: String, minutesID: String, completion: @escaping (String?) -> Void
    ) {
        let db = Firestore.firestore()
        let notesRef = db.collection("users").document(userID).collection("minutes").document(minutesID)
            .collection("data").document("noteData")
        
        notesRef.getDocument { document, error in
            if let error = error {
                print("Error fetching notes: \(error)")
                completion(nil)
                return
            }
            
            guard let document = document, document.exists, let data = document.data(),
                  let notes = data["noteText"] as? String
            else {
                print("Notes data does not exist")
                completion(nil)
                return
            }
            
            completion(notes)
        }
    }
    
    static func fetchMinutesTranscript(
        userID: String, minutesID: String, completion: @escaping (TranscriptData?) -> Void
    ) {
        let db = Firestore.firestore()
        let transcriptRef = db.collection("users").document(userID).collection("minutes").document(
            minutesID
        ).collection("data").document("transcriptData")
        
        print("Fetching transcript for userID: \(userID), minutesID: \(minutesID)")
        
        transcriptRef.getDocument { document, error in
            if let error = error {
                print("Error fetching transcript: \(error)")
                completion(nil)
                return
            }
            
            guard let document = document, document.exists, let data = document.data() else {
                print("Transcript data does not exist for userID: \(userID), minutesID: \(minutesID)")
                completion(nil)
                return
            }
            
            print("Transcript document retrieved successfully. Data size: \(data.count) fields")
            
            do {
                let jsonData = try JSONSerialization.data(withJSONObject: data, options: [])
                print("JSON serialization successful. JSON data size: \(jsonData.count) bytes")
                
                // First try to decode with the new format
                if let transcriptData = try? JSONDecoder().decode(TranscriptData.self, from: jsonData) {
                    print("Transcript data decoded successfully with new format")
                    completion(transcriptData)
                    return
                }
                
                // If that fails, try to decode the old format and convert it
                if let oldFormatData = try? JSONDecoder().decode(OldTranscriptData.self, from: jsonData) {
                    print("Transcript data decoded successfully with old format")
                    
                    // Convert old format entries to new format
                    let newTranscriptObj = oldFormatData.transcriptObj.enumerated().map {
                        index, oldEntry -> TranscriptEntry in
                        let start = oldEntry.timestamp.timeToSeconds()
                        let end: Double
                        
                        if index + 1 < oldFormatData.transcriptObj.count {
                            // If there's a next entry, use its timestamp as the end
                            end = oldFormatData.transcriptObj[index + 1].timestamp.timeToSeconds()
                        } else {
                            // For the last entry, add a small duration (e.g., 3 seconds)
                            end = start + 3
                        }
                        
                        return TranscriptEntry(
                            start: start,
                            end: end,
                            text: oldEntry.text
                        )
                    }
                    
                    let convertedTranscriptData = TranscriptData(
                        title: oldFormatData.title,
                        transcriptObj: newTranscriptObj,
                        durationSeconds: oldFormatData.durationSeconds
                    )
                    
                    completion(convertedTranscriptData)
                    return
                }
                
                print("Failed to decode transcript data in either format")
                completion(nil)
                
            } catch {
                print("Error processing transcript data: \(error)")
                completion(nil)
            }
        }
    }
    
    static func fetchMinutesChatMessages(
        userID: String, minutesID: String, completion: @escaping ([ChatMessage]?) -> Void
    ) {
        let db = Firestore.firestore()
        let chatMessagesRef = db.collection("users").document(userID).collection("minutes").document(
            minutesID
        ).collection("data").document("chatMessages")
        
        chatMessagesRef.getDocument { document, error in
            if let error = error {
                print("Error fetching chat messages: \(error)")
                completion(nil)
                return
            }
            
            guard let document = document, document.exists else {
                print("Chat messages document does not exist")
                completion([])
                return
            }
            
            if let chatMessagesData = document.data()?["messages"] as? [[String: Any]] {
                do {
                    let jsonData = try JSONSerialization.data(withJSONObject: chatMessagesData, options: [])
                    let chatMessages = try JSONDecoder().decode([ChatMessage].self, from: jsonData)
                    completion(chatMessages)
                } catch {
                    print("Error decoding chat messages: \(error)")
                    completion(nil)
                }
            } else {
                completion([])
            }
        }
    }
    
    static func saveChatMessages(
        userID: String, minutesID: String, chatMessages: [ChatMessage],
        completion: @escaping (Bool) -> Void
    ) {
        let db = Firestore.firestore()
        let chatMessagesRef = db.collection("users").document(userID).collection("minutes").document(
            minutesID
        ).collection("data").document("chatMessages")
        
        do {
            let encoder = JSONEncoder()
            let chatMessagesData = try encoder.encode(chatMessages)
            if let chatMessagesArray = try JSONSerialization.jsonObject(
                with: chatMessagesData, options: []
            ) as? [[String: Any]] {
                chatMessagesRef.setData(["messages": chatMessagesArray]) { error in
                    if let error = error {
                        print("Error saving chat messages: \(error)")
                        completion(false)
                    } else {
                        print("Chat messages saved successfully.")
                        completion(true)
                    }
                }
            } else {
                print("Error converting chat messages to array")
                completion(false)
            }
        } catch {
            print("Error encoding chat messages: \(error)")
            completion(false)
        }
    }
    
    static func deleteMinutesObjectFromFirebase(
        userID: String, minutesID: String, minuteType: MinuteType, completion: @escaping (Bool) -> Void
    ) {
        let db = Firestore.firestore()
        let documentRef = db.collection("users").document(userID).collection("minutes").document(
            minutesID)
        
        // Function to delete a collection recursively
        func deleteCollection(
            collectionRef: CollectionReference, completion: @escaping (Error?) -> Void
        ) {
            collectionRef.getDocuments { querySnapshot, error in
                if let error = error {
                    completion(error)
                    return
                }
                
                guard let documents = querySnapshot?.documents else {
                    completion(nil)
                    return
                }
                
                let db = Firestore.firestore()
                let batch = db.batch()
                for document in documents {
                    batch.deleteDocument(document.reference)
                }
                
                batch.commit { batchError in
                    if let batchError = batchError {
                        completion(batchError)
                    } else {
                        completion(nil)
                    }
                }
            }
        }
        
        // Delete subcollections first
        let subcollections = ["data/chatMessages/messages"]
        let dispatchGroup = DispatchGroup()
        var deletionError: Error?
        
        for subcollection in subcollections {
            dispatchGroup.enter()
            let subcollectionRef = documentRef.collection(subcollection)
            deleteCollection(collectionRef: subcollectionRef) { error in
                if let error = error {
                    deletionError = error
                }
                dispatchGroup.leave()
            }
        }
        
        dispatchGroup.notify(queue: .main) {
            if let error = deletionError {
                print("Error deleting subcollections: \(error)")
                completion(false)
                return
            }
            
            // Delete the main document and its direct subdocuments
            let subdocuments = ["transcriptData", "noteData", "chatMessages"]
            let batch = db.batch()
            
            for subdocument in subdocuments {
                let subdocumentRef = documentRef.collection("data").document(subdocument)
                batch.deleteDocument(subdocumentRef)
            }
            
            batch.deleteDocument(documentRef)
            
            batch.commit { error in
                if let error = error {
                    print("Error deleting document: \(error)")
                    completion(false)
                } else {
                    print("Document and subcollections deleted successfully.")
                    
                    // Call deleteAudioFileFromFirebaseStorage if minuteType is .audioRecording or .uploadedFile
                    if minuteType == .audioRecording || minuteType == .uploadedFile {
                        Task { @MainActor in
                            deleteAudioFileFromFirebaseStorage(userID: userID, minutesID: minutesID) { success in
                                completion(success)
                            }
                        }
                    } else {
                        completion(true)
                    }
                }
            }
        }
    }
    
    static func fetchAudioURL(userID: String, minutesID: String) async -> URL? {
        let storage = Storage.storage()
        let storageRefAudio = storage.reference().child("\(userID)/savedMinutes/\(minutesID).m4a")
        print("ref", storageRefAudio)
        
        do {
            let downloadURL = try await storageRefAudio.downloadURL()
            print("Audio URL fetched successfully: \(downloadURL)")
            return downloadURL
        } catch {
            print("Error fetching audio URL: \(error.localizedDescription)")
            return nil
        }
    }
    
    static func deleteAudioFileFromFirebaseStorage(
        userID: String, minutesID: String, completion: @escaping (Bool) -> Void
    ) {
        let storage = Storage.storage()
        let storageRefAudio = storage.reference().child("\(userID)/savedMinutes/\(minutesID).m4a")
        
        storageRefAudio.delete { error in
            if let error = error {
                print("Error deleting audio file: \(error)")
                completion(false)
            } else {
                print("Audio file deleted successfully.")
                completion(true)
            }
        }
    }
    
    static func incrementNotesCreated(userID: String, completion: @escaping (Bool) -> Void) {
        let db = Firestore.firestore()
        let userRef = db.collection("users").document(userID)
        
        userRef.setData(
            [
                "notesCreated": FieldValue.increment(Int64(1)),
            ], merge: true
        ) { error in
            if let error = error {
                print("Error updating document: \(error)")
                completion(false)
            } else {
                print("Document successfully updated")
                completion(true)
            }
        }
    }
    
    static func checkHowManyNotesUserHasCreated(userID: String, completion: @escaping (Int) -> Void) {
        let db = Firestore.firestore()
        let userRef = db.collection("users").document(userID)
        
        userRef.getDocument { document, error in
            if let document = document, document.exists {
                let notesCreated = document.data()?["notesCreated"] as? Int ?? 0
                completion(notesCreated)
            } else {
                if let error = error {
                    print("Error fetching document: \(error)")
                }
                completion(0)
            }
        }
    }
    
    static func setFirebaseField(
        userID: String, key: String, value: Any, completion: @escaping (Bool) -> Void
    ) {
        let db = Firestore.firestore()
        let userRef = db.collection("users").document(userID)
        
        userRef.setData([key: value], merge: true) { error in
            if let error = error {
                print("Error updating field \(key): \(error)")
                completion(false)
            } else {
                print("Field \(key) updated successfully.")
                completion(true)
            }
        }
    }
    
    static func changeMinutesName(
        userID: String, minutesID: String, newName: String, completion: @escaping (Bool) -> Void
    ) {
        if userID.isEmpty {
            StorageManager.shared.applyLocalMinutesName(minutesID: minutesID, newName: newName)
            completion(true)
            return
        }
        let db = Firestore.firestore()
        let minutesRef = db.collection("users").document(userID).collection("minutes").document(
            minutesID)
        
        minutesRef.updateData(["name": newName]) { error in
            if let error = error {
                print("Error updating minutes name: \(error)")
                completion(false)
            } else {
                print("Minutes name updated successfully")
                completion(true)
            }
        }
    }
    
    static func changeLinkSharingEnabled(
        userID: String, minutesID: String, linkSharingEnabled: Bool, completion: @escaping (Bool) -> Void
    ) {
        let db = Firestore.firestore()
        let minutesRef = db.collection("users").document(userID).collection("minutes").document(
            minutesID)
        
        minutesRef.updateData(["isLinkEnabled": linkSharingEnabled]) { error in
            if let error = error {
                print("Error updating link sharing enabled: \(error)")
                completion(false)
            } else {
                print("Link sharing enabled updated successfully")
                completion(true)
            }
        }
    }
    
    static func updateSpeakerLabel(
        userID: String, minutesID: String, oldLabel: String, newLabel: String,
        completion: @escaping (Bool) -> Void
    ) {
        let db = Firestore.firestore()
        let transcriptRef = db.collection("users").document(userID).collection("minutes").document(
            minutesID
        ).collection("data").document("transcriptData")
        
        // First fetch the current transcript data
        transcriptRef.getDocument { document, error in
            if let error = error {
                print("Error fetching transcript: \(error)")
                completion(false)
                return
            }
            
            guard let document = document, document.exists,
                  let data = document.data()
            else {
                print("Transcript data does not exist")
                completion(false)
                return
            }
            
            do {
                let jsonData = try JSONSerialization.data(withJSONObject: data, options: [])
                if var transcriptData = try? JSONDecoder().decode(TranscriptData.self, from: jsonData) {
                    // Update speaker labels
                    transcriptData.transcriptObj = transcriptData.transcriptObj.map { entry in
                        var updatedEntry = entry
                        if entry.speakerLabel == oldLabel {
                            updatedEntry.speakerLabel = newLabel
                        }
                        return updatedEntry
                    }
                    
                    // Encode and save the updated transcript data
                    let encoder = JSONEncoder()
                    let updatedData = try encoder.encode(transcriptData)
                    if let updatedDict = try JSONSerialization.jsonObject(with: updatedData, options: [])
                        as? [String: Any]
                    {
                        transcriptRef.setData(updatedDict) { error in
                            if let error = error {
                                print("Error updating transcript: \(error)")
                                completion(false)
                            } else {
                                print("Speaker label updated successfully")
                                completion(true)
                            }
                        }
                    }
                }
            } catch {
                print("Error processing transcript data: \(error)")
                completion(false)
            }
        }
    }
    
    static func formatTranscript(transcriptObj: [TranscriptEntry]) -> String {
        var formattedText = ""
        
        for entry in transcriptObj {
            // Add the text with newline
            formattedText += entry.text + "\n"
        }
        
        return formattedText.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// Add this structure to handle the old format
private struct OldTranscriptEntry: Codable {
    let timestamp: String
    let text: String
}

private struct OldTranscriptData: Codable {
    let title: String
    let transcriptString: String
    let transcriptObj: [OldTranscriptEntry]
    let durationSeconds: Float
}

private extension String {
    func timeToSeconds() -> Double {
        let components = split(separator: ":")
        guard components.count == 3,
              let hours = Double(components[0]),
              let minutes = Double(components[1])
        else {
            return 0
        }
        
        let secondsAndMillis = components[2].split(separator: ",")
        guard secondsAndMillis.count == 2,
              let seconds = Double(secondsAndMillis[0]),
              let millis = Double(secondsAndMillis[1])
        else {
            return 0
        }
        
        return hours * 3600 + minutes * 60 + seconds + millis / 1000
    }
}
