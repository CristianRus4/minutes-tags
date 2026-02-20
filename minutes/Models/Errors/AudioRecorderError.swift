//
//  AudioRecorderError.swift
//  minutes
//
//  Created by Brian Schachter on 9/30/25.
//

import Foundation

enum AudioRecorderError: LocalizedError {
    case audioSessionSetupFailed(Error)
    case recorderInitializationFailed
    case recordingStartFailed
    case recordingStartDateFailed
    case recordingStartFilenameFailed
    case recordPermissionNotGranted
    case audioInputNotAvailable
    case otherAudioPlaying
    case activeCallDetected
    case unknown(Error)
    
    var errorDescription: String? {
        switch self {
        case .audioSessionSetupFailed(let error):
            return "Audio session setup failed: \(error.localizedDescription)"
        case .recorderInitializationFailed:
            return "Recorder initialization failed"
        case .recordingStartFailed:
            return "Failed to start recording"
        case .recordingStartDateFailed:
            return "Failed to create start date for recording"
        case .recordingStartFilenameFailed:
            return "Failed to create filename for recording"
        case .recordPermissionNotGranted:
            return "Record permission not granted"
        case .audioInputNotAvailable:
            return "Audio input is not available"
        case .otherAudioPlaying:
            return "Other audio is playing"
        case .activeCallDetected:
            return "Active call detected"
        case .unknown(let error):
            return "Unknown error: \(error.localizedDescription)"
        }
    }
}
