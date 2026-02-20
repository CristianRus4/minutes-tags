//
//  AudioRecorder.swift
//  YouUp-IOS
//
//  Created by Derrick Cai on 2/5/23.
//

import Foundation
import Combine
import AVFoundation
import PostHog
import UserNotifications
import UIKit
import AudioToolbox

struct AudioFileBeforeInterruption {
    var audioFilename: String
    var recordingDuration: TimeInterval?
}

struct AudioRecordingAvailability {
    var micPermissionGranted: Bool
    var isAudioInputAvailable: Bool?
}

class AudioRecorder: NSObject, ObservableObject,  AVAudioRecorderDelegate {
    
    static let shared = AudioRecorder()
    
    var audioRecorder: AVAudioRecorder?
    var onFinishedRecording: ((Bool) -> Void)?
    var onErrorEncoding: ((Error?) -> Void)?

    var uuidOfRecording: String?
    var audioFilename: String?
    var audioFilesBeforeLatestInterruption: [AudioFileBeforeInterruption] = []
    var needToRecoverFromInterruption = false // when an interruption occurs, AVAudioRecorder is NOT capable of resuming a recording... so we create a new file
    var startTime: Date?
    var recordingDuration: TimeInterval = 0
    private var shouldProcessRecordingAfterStopping = false
    
    @Published var isPaused = false
    @Published var elapsedTime: TimeInterval = 0 /// the amount of actual recorded time (not including paused time)
    private var elapsedTimeOfCurrentFile: TimeInterval = 0 // we need to keep track of this separately — because due to interruptions, we save separate files after each interruption
    @Published var showSilenceAlert: Bool = false
    @Published var showInterruptionAlert: Bool = false
    @Published var currentRecordingInterruption = false
    @Published var interruptionStartTime: Date?
    @Published var shouldResumeRecordingAfterInterruptionEnds = false
    
    @Published var currentLevel: Float = 0.0 // used for waveform
    private var currentLevelTimer: Timer?
    private var silenceStartTime: Date?
    private var showSilenceAlertTime: Date?
    
    private var liveActivityTimer: Timer?
    
    private let dBFSSilenceThreshold: Float = -35 // the silence threshold — measured in dBFS (decibels relative to full scale) — the full possible range is supposedly –160 dBFS to 0 dBFS, but the logs show -120 when the recorder is paused
    private var maxSilenceDuration: TimeInterval = 30 // 30 seconds // an alert is shown after this duration
    private let initialSilenceAlertInterval: TimeInterval = 30 // 30 seconds // duration which triggers an alert the FIRST time
    private let subsequentSilenceAlertInterval: TimeInterval = 150 // 2 minutes 30 seconds // duration which triggers an alert the AFTER the first time
    
    private var shouldRepeatedlyTryResumeRecording = false // we save this var just so we don't ever run an infinite loop while repeatedly trying to resume recording
    
    @Published var recording: Bool = false { // NOTE: we might be paused, but that's still considered to be in a "recording" state
        didSet {
            print("RECORDING CHANGED: \(recording)")
        }
    }
    
    // MARK: - Audio Session
    
    func setupAudioSession() async throws {
        print("setting up audio session")
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try await Task.detached(priority: .userInitiated) {
                try audioSession.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP, .allowBluetoothA2DP])
                try audioSession.setActive(true)
                try audioSession.setPrefersNoInterruptionsFromSystemAlerts(true)
            }.value
            NotificationCenter.default.removeObserver(self, name:  AVAudioSession.interruptionNotification, object: audioSession)
            NotificationCenter.default.addObserver(self, selector: #selector(handleInterruption), name: AVAudioSession.interruptionNotification, object: audioSession)
        } catch {
            print("Failed to set up audio session: \(error.localizedDescription)")
            PostHogSDK.shared.capture("audio_recorder_init_audio_session_error", properties: ["error": error.localizedDescription])
            try? deactivateAudioSession() // deactivate audio session because setup failed
            throw AudioRecorderError.audioSessionSetupFailed(error)
        }
    }
    
    func deactivateAudioSession() throws {
        shouldRepeatedlyTryResumeRecording = false
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setActive(false)
    }
    
    func checkMicrophonePermission(completion: @escaping (Bool) -> Void) {
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted:
            completion(true)
        case .denied:
            completion(false)
        case .undetermined:
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                DispatchQueue.main.async {
                    completion(granted)
                }
            }
        @unknown default:
            completion(false)
        }
    }
    
    func isAudioInputAvailable() -> Bool {
        let audioSession = AVAudioSession.sharedInstance()
        
        if audioSession.isInputAvailable {
            print("input available!!!")
            return true
        } else {
            print("no input available!!!")
            return false
        }
    }
    
    func checkAudioRecordingAvailability(completion: @escaping (_ audioRecordingAvailability: AudioRecordingAvailability) -> Void) {
        checkMicrophonePermission { granted in
            var isAudioInputAvailable: Bool? = nil // nil by default
            if granted {
                isAudioInputAvailable = self.isAudioInputAvailable()
            } else {
                PostHogSDK.shared.capture("microphone_permission_denied")
            }
            
            let audioRecordingAvailability = AudioRecordingAvailability(micPermissionGranted: granted, isAudioInputAvailable: isAudioInputAvailable)
            
            if false == (granted == true && isAudioInputAvailable == true) {
                try? self.deactivateAudioSession() // deactivate audio session because setup failed because microphone access is denied OR no mic inputs available
            }
            
            completion(audioRecordingAvailability)
        }
    }
    
    // MARK: - Play / Pause / Stop
    
    func startRecording() async -> Error? {
        
        audioFilesBeforeLatestInterruption = [] // reset these because we're beginning a NEW recording from the beginning
        needToRecoverFromInterruption = false
        shouldProcessRecordingAfterStopping = false // reset because we don't want an interruption to trigger a file being uploaded
        DispatchQueue.main.async {
            self.currentRecordingInterruption = false // reset becasue we're we don't want to START in an interrupted state
        }
        
        uuidOfRecording = UUID().uuidString
        startTime = Date()
        
        guard let startTime = startTime else {
            return AudioRecorderError.recordingStartDateFailed
        }
        
        let error = await setupNewAudioRecorderAndRecord(startTime: startTime)
        
        if error == nil {
            DispatchQueue.main.async {
                if #available(iOS 17.0, *) {
                    Task {
                        await LiveActivityManager.shared.startRecordingLiveActivity()
                    }
                }
                
                self.elapsedTime = 0
                self.startLiveActivityTimer()
                
                self.setupCurrentLevelTimer()
            }
        }
        
        return error
    }
    
    private func setupNewAudioRecorderAndRecord(startTime: Date) async -> Error? {
        
        elapsedTimeOfCurrentFile = 0
        
        do {
            guard let documentsDirectory = FileManager.documentsDirectory else {
                fatalError("Documents directory not found")
            }
            let formatter = DateFormatter()
            formatter.dateFormat = "dd-MM-YY_'at'_HH-mm-ss"
            let dateString = formatter.string(from: startTime)
            audioFilename = "\(dateString).m4a"
            guard let audioFilename = audioFilename else {
                throw AudioRecorderError.recordingStartFilenameFailed
            }
            let audioFilepath = documentsDirectory.appendingPathComponent(audioFilename)
            
            try await setupAudioSession()
            
            let settings: [String : Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 16000,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            
            shouldRepeatedlyTryResumeRecording = true
            
            audioRecorder = try AVAudioRecorder(url: audioFilepath, settings: settings)
            guard let audioRecorder = audioRecorder else {
                throw AudioRecorderError.recorderInitializationFailed
            }
            audioRecorder.delegate = self
            
            audioRecorder.isMeteringEnabled = true
            if !audioRecorder.record() {
                print("Failed to start recording")
                
                // Reset audioFilename since record() failed - the file exists but is empty/invalid
                self.audioFilename = nil
                
                let audioSession = AVAudioSession.sharedInstance()
                // Check for specific issues
                if !audioSession.isInputAvailable {
                    print("Audio input is not available")
                    return AudioRecorderError.audioInputNotAvailable
                }
                
                if audioSession.isOtherAudioPlaying {
                    print("Other audio is playing")
                    return AudioRecorderError.otherAudioPlaying
                }
                
                // If we can't determine a specific reason, throw the general error
                throw AudioRecorderError.recordingStartFailed
            }
            
            print("RECORDING FILENAME (start): \(self.audioFilename ?? "")")
            
            DispatchQueue.main.async {
                self.recording = true
                self.isPaused = false
            }
            
            return nil
        } catch let error as AudioRecorderError {
            print("AudioRecorderError: \(error)")
            DispatchQueue.main.async {
                self.isPaused = true
            }
            // Reset audioFilename so stopRecording knows to merge pre-interruption files
            // (the file for this filename was never actually created due to the error)
            // This is the fix arthur suggested for the processing 100% issue. This was added on 12/17/25.
            self.audioFilename = nil
            return error
        } catch {
            print("Unknown error starting recording: \(error)")
            DispatchQueue.main.async {
                self.isPaused = true
            }
            // Reset audioFilename so stopRecording knows to merge pre-interruption files
            // (the file for this filename was never actually created due to the error)
            // This is the fix arthur suggested for the processing 100% issue. This was added on 12/17/25.
            self.audioFilename = nil
            return AudioRecorderError.unknown(error)
        }
    }
    
    func pauseRecording() {
        audioRecorder?.pause()
        isPaused = true
        print("RECORDING PAUSED")
        
        self.stopLiveActivityTimer()
        
        if #available(iOS 17.0, *) {
            Task {
                await LiveActivityManager.shared.updateRecordingActivity(
                    elapsedTime: self.elapsedTime,
                    recordingState: .paused
                )
            }
        }
    }
    
    func pauseRecordingDueToInterruption() {
        audioRecorder?.stop()
        isPaused = true
        print("RECORDING PAUSED DUE TO INTERRUPTION")
        
        self.stopLiveActivityTimer()
        
        if #available(iOS 17.0, *) {
            Task {
                await LiveActivityManager.shared.updateRecordingActivity(
                    elapsedTime: self.elapsedTime,
                    recordingState: .interrupted
                )
            }
        }
        
        if let audioFilename = audioFilename {
            let elapsedTimeOfRecordingBeforeInterruption = elapsedTimeOfCurrentFile
            elapsedTimeOfCurrentFile = 0 // reset this because we're finished writing to this file
            let audioFileBeforeInterruption = AudioFileBeforeInterruption(audioFilename: audioFilename, recordingDuration: elapsedTimeOfRecordingBeforeInterruption)
            self.audioFilesBeforeLatestInterruption.append(audioFileBeforeInterruption)
            
            self.audioFilename = nil // reset this because we're finished writing to this file
            
            print("SAVE AUDIO FILE FROM PRE-INTERRUPTION, duration: \(elapsedTimeOfRecordingBeforeInterruption)")
        }
    }
    
    func resumeRecording() {
        guard currentRecordingInterruption == false else {
            showInterruptionAlert = true
            isPaused = true
            PostHogSDK.shared.capture("audio_recording_resume_failed_still_interrupted")
            return
        }
        
        guard let recorder = audioRecorder else {
            isPaused = true
            PostHogSDK.shared.capture("audio_recording_resume_failed_recorder_nil")
            return
        }
        
        guard recorder.isRecording == false else {
            isPaused = true
            PostHogSDK.shared.capture("audio_recording_resume_failed_already_recording")
            return
        }
        
        Task {
            var recordingResumedSuccessfully = false
            
            if needToRecoverFromInterruption {
                let startTime = Date()
                let error = await self.setupNewAudioRecorderAndRecord(startTime: startTime)
                if error == nil {
                    recordingResumedSuccessfully = true
                } else {
                    recordingResumedSuccessfully = false
                }
                print("RECORDING RESUMED SUCCESSFULLY AFTER INTERRUPTION: \(recordingResumedSuccessfully)")
                
            } else {
                // NOT starting after interruption
                recordingResumedSuccessfully = recorder.record()
                print("RECORDING RESUMED SUCCESSFULLY: \(recordingResumedSuccessfully)")
                print("RECORDING FILENAME (resume): \(self.audioFilename ?? "")")
            }
            
            if recordingResumedSuccessfully == true {
                DispatchQueue.main.async {
                    self.isPaused = false
                    print("RECORDING RESUMED")
                    
                    if self.needToRecoverFromInterruption == false {
                        // update live activity because we are NOT starting from an interruption
                        if #available(iOS 17.0, *) {
                            Task {
                                await LiveActivityManager.shared.updateRecordingActivity(elapsedTime: self.elapsedTime, recordingState: .recording)
                            }
                        }
                    }
                    
                    self.startLiveActivityTimer()
                    
                    self.needToRecoverFromInterruption = false
                }
                
            } else if shouldRepeatedlyTryResumeRecording == true {
                // recording failed, try again
                print("RECORDING RESUME FAILED... TRYING AGAIN")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.resumeRecording()
                }
            }
        }
    }
    
    func stopRecording(shouldProcess: Bool) {
        guard recording == true else {
            PostHogSDK.shared.capture("audio_recording_stop_failed_not_recording")
            return
        }
        
        shouldRepeatedlyTryResumeRecording = false
        
        if shouldProcess == true {
            // we'll process the recording when it's finished stopping
            recordingDuration = audioRecorder?.currentTime ?? 0
            shouldProcessRecordingAfterStopping = true
            
            if audioFilename == nil && audioFilesBeforeLatestInterruption.count > 0 {
                // we have NO current recording, but we have recordings before the latest interruption
                Task {
                    do {
                        // Deactivate audio session before merge to clean up state
                        try? self.deactivateAudioSession()
                        
                        // Small delay to let app state settle after interruption/foreground transition
                        try? await Task.sleep(nanoseconds: 300_000_000) // 0.3 seconds
                        
                        print("MERGE!!!! from stopRecording")
                        let outputFilename = try await AudioRecorder.mergeAudioFiles(audioFilename: self.audioFilename, audioFilesBeforeLatestInterruption: self.audioFilesBeforeLatestInterruption, elapsedTimeOfCurrentFile: elapsedTimeOfCurrentFile)
                        self.audioFilename = outputFilename
                        onFinishedRecording?(true)
                    } catch {
                        print("MERGE (STOP) FAILED!!! \(error.localizedDescription)")
                        PostHogSDK.shared.capture("audio_recorder_stop_merge_audio_files_failed", properties: ["error": error.localizedDescription])
                        
                        // Retry once after a longer delay
                        do {
                            print("MERGE RETRY after failure...")
                            try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 second
                            let outputFilename = try await AudioRecorder.mergeAudioFiles(audioFilename: self.audioFilename, audioFilesBeforeLatestInterruption: self.audioFilesBeforeLatestInterruption, elapsedTimeOfCurrentFile: self.elapsedTimeOfCurrentFile)
                            self.audioFilename = outputFilename
                            onFinishedRecording?(true)
                        } catch {
                            print("MERGE RETRY ALSO FAILED!!! \(error.localizedDescription)")
                            PostHogSDK.shared.capture("audio_recorder_stop_merge_audio_files_retry_failed", properties: ["error": error.localizedDescription])
                            onFinishedRecording?(false)
                        }
                    }
                }
            }
        } else {
            // reset vars because we do NOT want to process the recording when it's finished stopping
            uuidOfRecording = nil
            // NOTE: we don't reset audioFilename because we actually want to delete the file
            startTime = nil
            recordingDuration = 0
            shouldProcessRecordingAfterStopping = false
        }
        
        print("RECORDING STOPPED")
        audioRecorder?.stop()
        recording = false
        isPaused = true
        
        // stop the current level timer
        currentLevelTimer?.invalidate()
        currentLevelTimer = nil
        
        // reset the silence alert interval
        maxSilenceDuration = initialSilenceAlertInterval
        silenceStartTime = nil
        
        interruptionStartTime = nil
        needToRecoverFromInterruption = false
        
        self.stopLiveActivityTimer()
        elapsedTime = 0
        elapsedTimeOfCurrentFile = 0
        
        if #available(iOS 17.0, *) {
            Task {
                await LiveActivityManager.shared.endRecordingActivity()
            }
        }
        
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.showSilenceAlert {
                self.showSilenceAlert = false
                self.showSilenceAlertTime = nil
                print("Dismissing silence alert")
            }
        }
    }
    
    // MARK: - Merge All Audio Files
    
    static func mergeAudioFiles(audioFilename: String?, audioFilesBeforeLatestInterruption: [AudioFileBeforeInterruption], elapsedTimeOfCurrentFile: TimeInterval?) async throws -> String {
        print("MERGE!!!! in function")
        let finalAudioFilename = audioFilename
        guard let documentsDirectory = FileManager.documentsDirectory else {
            fatalError("Documents directory not found")
        }
        let composition = AVMutableComposition()
        guard let compositionTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw NSError(domain: "AudioMerge", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unable to create composition track"])
        }

        var currentTime = CMTime.zero

        // Helper to load an audio file and add it to the composition
        func appendAudioFile(filename: String, expectedDuration: TimeInterval?) async throws {
            let url = documentsDirectory.appendingPathComponent(filename)
            let asset = AVURLAsset(url: url)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            guard let assetTrack = audioTracks.first else {
                return
                // don't throw an error... simply skip this track if no audio is found
                //throw NSError(domain: "AudioMerge", code: -1, userInfo: [NSLocalizedDescriptionKey: "No audio track found in \(filename)"])
            }
            
            let timeRange = try await assetTrack.load(.timeRange)
            let assetDuration = timeRange.duration
            
            // only process if duration is greater than zero
            if assetDuration.seconds > 0 {
                // these logs are used for testing
//                print("filename: \(filename)")
//                print("DURATION non-ZERO!!!!!!!!!!: \(assetDuration)")
                
                try compositionTrack.insertTimeRange(
                    CMTimeRangeMake(start: .zero, duration: assetDuration),
                    of: assetTrack,
                    at: currentTime
                )
                currentTime = CMTimeAdd(currentTime, assetDuration)
            } else {
                PostHogSDK.shared.capture("audio_recorder_merge_audio_zero_duration", properties: ["expected_duration": expectedDuration ?? -1])
                // these logs are used for testing
//                print("filename: \(filename)")
//                print("asset.duration: \(asset.duration)")
//                print("DURATION ZERO!!!!!!!!!!: \(assetDuration)")
            }
        }

        // Add files from the array
        for audioFile in audioFilesBeforeLatestInterruption {
            // only process if duration is greater than zero
            if let recordingDuration = audioFile.recordingDuration, recordingDuration <= 0 {
                // don't do anything... recording duration is 0
            } else {
                // process audio... duration may be `nil` in some cases
                print("ADDING TO ARRAY: \(audioFile.audioFilename), duration: \(audioFile.recordingDuration ?? -1)")
                try await appendAudioFile(filename: audioFile.audioFilename, expectedDuration: audioFile.recordingDuration)
            }
        }

        // Add final file if present
        if let finalFilename = finalAudioFilename {
            try await appendAudioFile(filename: finalFilename, expectedDuration: elapsedTimeOfCurrentFile)
        }

        // Determine output filename
        let outputFilename: String
        if let first = audioFilesBeforeLatestInterruption.first?.audioFilename {
            outputFilename = first
        } else if let finalFilename = finalAudioFilename {
            outputFilename = finalFilename
        } else {
            throw NSError(domain: "AudioMerge", code: -1, userInfo: [NSLocalizedDescriptionKey: "No audio files to merge"])
        }

        // Export to a TEMPORARY file first - don't delete source files until export succeeds
        // This prevents data loss if the export fails
        let tempFilename = "temp_merge_\(UUID().uuidString).m4a"
        let tempURL = documentsDirectory.appendingPathComponent(tempFilename)
        
        // Clean up any existing temp file
        if FileManager.default.fileExists(atPath: tempURL.path) {
            try? FileManager.default.removeItem(at: tempURL)
        }

        // Export to temp file
        guard let exportSession = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw NSError(domain: "AudioMerge", code: -1, userInfo: [NSLocalizedDescriptionKey: "Could not create export session"])
        }
        
        exportSession.outputURL = tempURL
        exportSession.outputFileType = .m4a
        
        try await exportSession.export(to: tempURL, as: .m4a)
        
        // Export succeeded! Now move temp to final location
        let finalURL = documentsDirectory.appendingPathComponent(outputFilename)
        
        // Delete the destination file first if it exists (required for moveItem to succeed)
        if FileManager.default.fileExists(atPath: finalURL.path) {
            try? FileManager.default.removeItem(at: finalURL)
        }
        
        // Move temp file to final location
        try FileManager.default.moveItem(at: tempURL, to: finalURL)
        
        // Move succeeded! Now safe to delete remaining source files
        if let audioFilename = audioFilename, audioFilename != outputFilename {
            let url = documentsDirectory.appendingPathComponent(audioFilename)
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.removeItem(at: url)
            }
        }
        for audioFile in audioFilesBeforeLatestInterruption {
            if audioFile.audioFilename != outputFilename {
                let url = documentsDirectory.appendingPathComponent(audioFile.audioFilename)
                if FileManager.default.fileExists(atPath: url.path) {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
        
        return outputFilename
    }
    
    // MARK: - Vibrate Sound
    
    func playVibrateSound(showSilenceAlert: Bool) {
        if self.audioRecorder?.isRecording ?? false {
            self.pauseRecording()
            // Play the system sound for a strong vibration
            print("Playing vibration sound")
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            // Resume recording after a short delay
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                self.resumeRecording()
                if showSilenceAlert {
                    // need to dispatch after delay because we need time for `isPaused` to be set back to `false` for the alert to be correct
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        self.showSilenceAlert = true
                        self.showSilenceAlertTime = Date()
                    }
                }
            }
        } else {
            print("Playing vibration sound without stopping recording (because we're not currently recording)")
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            if showSilenceAlert {
                self.showSilenceAlert = true
                self.showSilenceAlertTime = Date()
            }
        }
    }
    
    // MARK: - Live Activity Timer
    
    private func startLiveActivityTimer() {
        liveActivityTimer?.invalidate()
        liveActivityTimer = nil
        
        liveActivityTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, let recorder = self.audioRecorder else { return }
            let time = recorder.currentTime
            
            var totalElapsedTimeBeforeLastInterruption: TimeInterval = 0
            for audioFileBeforeInterruption in audioFilesBeforeLatestInterruption {
                totalElapsedTimeBeforeLastInterruption += audioFileBeforeInterruption.recordingDuration ?? 0
                //print("previous duration: \(audioFileBeforeInterruption.recordingDuration ?? 0)")
            }
            
            self.elapsedTime = time + totalElapsedTimeBeforeLastInterruption
            elapsedTimeOfCurrentFile = time
            
            if #available(iOS 17.0, *) {
                Task {
                    
                    var recordingState: RecordingLiveActivityState
                    if self.currentRecordingInterruption {
                        recordingState = .interrupted
                    } else if self.isPaused {
                        recordingState = .paused
                    } else {
                        recordingState = .recording
                    }
                    
                    await LiveActivityManager.shared.updateRecordingActivity(
                        elapsedTime: self.elapsedTime,
                        recordingState: recordingState
                    )
                }
            }
        }
    }
    
    private func stopLiveActivityTimer() {
        liveActivityTimer?.invalidate()
        liveActivityTimer = nil
    }
    
    // MARK: - Current Level
    
    private func setupCurrentLevelTimer() {
        // Clean up any previous timer
        currentLevelTimer?.invalidate()
        currentLevelTimer = nil
        
        // Observe app state changes to adjust interval dynamically
        
        
        NotificationCenter.default.removeObserver(self, name:  UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appEnteredBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        
        NotificationCenter.default.removeObserver(self, name:  UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appWillEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        
        // Start the timer for foreground initially
        adjustCurrentLevelTimer(forBackground: false)
    }
    
    private func adjustCurrentLevelTimer(forBackground isBackground: Bool) {
        currentLevelTimer?.invalidate()
        
        let interval: TimeInterval = isBackground ? 10.0 : 0.1
        
        currentLevelTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            
            self.audioRecorder?.updateMeters()
            
            if isBackground {
                // Background: minimal work
                self.checkIfSilenceDetected()
            } else {
                // Foreground: full work
                if self.isPaused || !self.recording {
                    self.currentLevel = 0.0
                } else if let avg = self.audioRecorder?.averagePower(forChannel: 0) {
                    self.currentLevel = self.normalizeSoundLevel(level: avg)
                }
                
                self.checkIfSilenceDetected()
            }
        }
        
        // Run in common mode so it keeps working during scrolling/UI events
        RunLoop.current.add(currentLevelTimer!, forMode: .common)
    }
    
    private func normalizeSoundLevel(level: Float) -> Float {
        // Convert decibel (-160...0) into 0...1
        let minDb: Float = -80
        if level < minDb {
            return 0.0
        } else {
            return (level + abs(minDb)) / abs(minDb)
        }
    }
    
    // MARK: - Silence Detection
    
    private func checkIfSilenceDetected() {
        guard let audioRecorder = audioRecorder else {
            return
        }
        audioRecorder.updateMeters()
        let peakPower = audioRecorder.peakPower(forChannel: 0)
        //print("Audio peak power: \(peakPower)")
        
        // don't show silence alert if we're mid-interruption
        if !self.currentRecordingInterruption {
            // Check for silence
            if peakPower <= dBFSSilenceThreshold {
                if silenceStartTime == nil {
                    silenceStartTime = Date()
                }
                if let startTime = silenceStartTime, Date().timeIntervalSince(startTime) >= maxSilenceDuration {
                    DispatchQueue.main.async { [weak self] in
                        self?.handleSilenceDetected()
                        print("Handling silence")
                    }
                    silenceStartTime = nil
                }
            } else {
                silenceStartTime = nil
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    // if we've been showing the silence alert for 15 seconds, and the audio is no longer silent, auto-dismiss the silence alert
                    if let showSilenceAlertTime = showSilenceAlertTime, self.showSilenceAlert &&  Date().timeIntervalSince(showSilenceAlertTime) >= 15 {
                        self.showSilenceAlert = false
                        print("Dismissing silence alert")
                    }
                }
            }
        } else {
            // reset silence start time if we're mid-interruption so that an alert doesn't show intantly after interruption ends
            silenceStartTime = nil
        }
    }
    
    private func handleSilenceDetected() {
        if UIApplication.shared.applicationState == .active {
            // App is in foreground
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self = self else { return }
                print("Showing silence alert now, " + String(self.maxSilenceDuration))
                self.playVibrateSound(showSilenceAlert: true)
                PostHogSDK.shared.capture("audio_recording_silence_foreground_detected")
                
                // increase the interval after the first alert
                self.maxSilenceDuration = self.subsequentSilenceAlertInterval
            }
        } else {
            print("app is in background, sending notif")
            // App is in background
            sendSilenceNotification()
            self.showSilenceAlert = true
            self.showSilenceAlertTime = Date()
            PostHogSDK.shared.capture("audio_recording_silence_background_detected")
            
            // increase the interval after the first notification
            maxSilenceDuration = subsequentSilenceAlertInterval
        }
    }
    
    private func sendSilenceNotification() {
        let content = UNMutableNotificationContent()
        content.title = "Forgot to end your recording?"
        content.body = "Minutes detected a period of silence. End the recording to create and save your notes."
        content.sound = .default
        
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
    
    // MARK: - Foreground / Background Notifications
    
    @objc private func appEnteredBackground(notification: Notification) {
        DispatchQueue.main.async {
            guard self.recording == true else { return } // only track levels if we are recording
            
            self.adjustCurrentLevelTimer(forBackground: true)
        }
    }
    
    @objc private func appWillEnterForeground(notification: Notification) {
        DispatchQueue.main.async {
            guard self.recording == true else { return } // only track levels if we are recording
            
            self.adjustCurrentLevelTimer(forBackground: false)
        }
    }
    
    // MARK: - Audio Session Interruption
    
    @objc private func handleInterruption(notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }
        
        DispatchQueue.main.async {
            
            switch type {
            case .began:
                print("INTERRUPTION BEGAN")
                if !self.currentRecordingInterruption {
                    self.currentRecordingInterruption = true
                    self.handleInterruptionBegan()
                }
                PostHogSDK.shared.capture("audio_recording_interruption_began")
            case .ended:
                print("INTERRUPTION ENDED")
               let shouldResumeOption = true
                if self.currentRecordingInterruption {
                    self.handleInterruptionEnded(shouldResumeOption: shouldResumeOption)
                }
                PostHogSDK.shared.capture("audio_recording_interruption_ended")
            @unknown default:
                print("Unknown interruption type")
            }
            
        }
    }
    
    private func handleInterruptionBegan() {
        // Interruption began, stop recording
        DispatchQueue.main.async {
            if self.recording {
                self.interruptionStartTime = Date()
                self.needToRecoverFromInterruption = true
                if !self.isPaused {
                    self.shouldResumeRecordingAfterInterruptionEnds = true
                } else {
                    self.shouldResumeRecordingAfterInterruptionEnds = false
                }
                self.pauseRecordingDueToInterruption()
                self.sendInterruptionNotification()
                self.showInterruptionAlert = true
                self.repeatedlyTryToRecoverFromInterruption()
            } else {
                print("Not recording, no actions taken")
                self.shouldResumeRecordingAfterInterruptionEnds = false
            }
        }
    }
    
    private func handleInterruptionEnded(shouldResumeOption: Bool) {
        // Interruption ended, resume recording if we were recording when the interruption began
        
        print("handleInterruptionEnded, shouldResumeOption: \(shouldResumeOption)")
        print("self.shouldResumeRecordingAfterInterruptionEnds: \(self.shouldResumeRecordingAfterInterruptionEnds)")
        
        DispatchQueue.main.async {
            if shouldResumeOption == true, self.shouldResumeRecordingAfterInterruptionEnds == true, self.currentRecordingInterruption == true {
                self.currentRecordingInterruption = false
                print("RESUMING RECORDING")
                self.resumeRecording()
                self.sendInterruptionEndedNotification()
            } else {
                self.currentRecordingInterruption = false
            }
        }
    }
    
    // NOTE: This is sort of a hack solution — we were receiving 2 back-to-back BEGAN interruption notifications if the app was paused for 8 minutes, but we never received an ENDED notification — so the user was stuck with no ability to resume recording. This automatically retries once per second, and so we're able to recover this way.
    private func repeatedlyTryToRecoverFromInterruption() {
        if currentRecordingInterruption == true {
            Task {
                do {
                    // Test if we can activate the audio session
                    try await self.setupAudioSession()
                    guard AVAudioSession.sharedInstance().isInputAvailable == true else {
                        throw AudioRecorderError.audioInputNotAvailable
                    }
                    
                    // Deactivate the session so setupNewAudioRecorderAndRecord() can activate it fresh
                    // This prevents the "double activation" issue where the second activation fails
                    try? self.deactivateAudioSession()
                    
                    print("SUCCESSFULLY RECOVERED FROM INTERRUPTION!")
                    handleInterruptionEnded(shouldResumeOption: true)
                } catch {
                    //print("error trying to recover from interruption: \(error)")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                        self?.repeatedlyTryToRecoverFromInterruption()
                    }
                }
            }
        }
    }
    
    private func sendInterruptionNotification() {
        let content = UNMutableNotificationContent()
        content.title = "Recording interrupted"
        content.body = "A call or app is using your microphone. Recording is unavailable until interruption ends."
        content.sound = .default
        
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
    
    private func sendInterruptionEndedNotification() {
        let content = UNMutableNotificationContent()
        content.title = "Interruption ended."
        content.body = "Microphone was previously interrupted by another app. Recording is now available."
        content.sound = .default
        
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
    
    // MARK: - AVAudioRecorderDelegate
    
    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        print("audioRecorderDidFinishRecording!!!!!")
        if shouldProcessRecordingAfterStopping {
            guard flag == true else {
                onFinishedRecording?(false)
                
                return
            }
            
            Task {
                do {
                    if audioFilename != nil && audioFilesBeforeLatestInterruption.isEmpty {
                        // we had NO interuptions, finish with the one recording
                        onFinishedRecording?(flag)
                    } else {
                        // we DID have interuptions, so we merge all audio files into one file
                        // Deactivate audio session before merge to clean up state
                        try? self.deactivateAudioSession()
                        
                        // Small delay to let app state settle
                        try? await Task.sleep(nanoseconds: 300_000_000) // 0.3 seconds
                        
                        print("MERGE!!!! from delegate")
                        let outputFilename = try await AudioRecorder.mergeAudioFiles(audioFilename: self.audioFilename, audioFilesBeforeLatestInterruption: self.audioFilesBeforeLatestInterruption, elapsedTimeOfCurrentFile: elapsedTimeOfCurrentFile)
                        self.audioFilename = outputFilename
                        onFinishedRecording?(true)
                    }
                } catch {
                    print("MERGE (DELEGATE) FAILED!!! \(error.localizedDescription)")
                    PostHogSDK.shared.capture("audio_recorder_delegate_merge_audio_files_failed", properties: ["error": error.localizedDescription])
                    
                    // Retry once after a longer delay
                    do {
                        print("MERGE (DELEGATE) RETRY after failure...")
                        try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 second
                        let outputFilename = try await AudioRecorder.mergeAudioFiles(audioFilename: self.audioFilename, audioFilesBeforeLatestInterruption: self.audioFilesBeforeLatestInterruption, elapsedTimeOfCurrentFile: self.elapsedTimeOfCurrentFile)
                        self.audioFilename = outputFilename
                        onFinishedRecording?(true)
                    } catch {
                        print("MERGE (DELEGATE) RETRY ALSO FAILED!!! \(error.localizedDescription)")
                        PostHogSDK.shared.capture("audio_recorder_delegate_merge_audio_files_retry_failed", properties: ["error": error.localizedDescription])
                        onFinishedRecording?(false)
                    }
                }
            }
        }
    }
    
    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: (any Error)?) {
        print("audioRecorderEncodeErrorDidOccur!!!!!")
        onErrorEncoding?(error)
    }
}
