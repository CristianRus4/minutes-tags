//
//  MinutesErrorType.swift
//  minutes
//
//  Created by Andrew Schmitz on 12/3/24.
//


import Foundation

enum MinutesErrorType: String {
    // Transcription errors
    case transcriptionFailed = "TRANSCRIPTION_FAILED"
    case transcriptEmpty = "TRANSCRIPT_EMPTY"
    case languageNotSupported = "LANGUAGE_NOT_SUPPORTED"
    case noAudioDetected = "NO_AUDIO_DETECTED"
    case transcodingFailed = "TRANSCODING_FAILED"
    case transcriptChunkingFailed = "TRANSCRIPT_CHUNKING_FAILED"
    
    // Youtube errors
    case noYoutubeId = "NO_YOUTUBE_ID"
    case noYoutubeTranscript = "NO_YOUTUBE_TRANSCRIPT"
    case youtubeTranscriptEmpty = "YOUTUBE_TRANSCRIPT_EMPTY"
    
    // Processing errors
    case processingFailed = "PROCESSING_FAILED"
    case failedToGenerateNotes = "FAILED_TO_GENERATE_NOTES"
    
    // System errors
    case systemError = "SYSTEM_ERROR"
    case internalServerError = "INTERNAL_SERVER_ERROR"
    case unknownError = "UNKNOWN_ERROR"
    
    var userMessage: String {
        switch self {
        case .transcriptionFailed:
            return "We couldn't transcribe your audio. Please try again with a different file."
        case .transcriptEmpty:
            return "No speech was detected in the audio. Please check your file and try again."
        case .languageNotSupported:
            return "The selected language is not supported. Please choose a different language."
        case .noAudioDetected:
            return "No audio was detected in your file. Please check that your file contains audio and try again."
        case .transcodingFailed:
            return "We couldn't process your audio file. Please try a different file format."
        case .transcriptChunkingFailed:
            return "There was an error processing your transcript. Please try again."
        case .noYoutubeId, .noYoutubeTranscript, .youtubeTranscriptEmpty:
            return "There was an error with the YouTube video. Please try a different video or upload a file directly."
        case .processingFailed:
            return "There was an error processing your file. Please try again."
        case .failedToGenerateNotes:
            return "We couldn't generate notes from your transcript. Please try again."
        case .systemError, .internalServerError:
            return "There was a system error. Please try again later."
        case .unknownError:
            return "An unexpected error occurred. Please try again."
        }
    }
    
    var errorTitle: String {
        switch self {
        case .transcriptionFailed, .transcriptEmpty, .languageNotSupported,
             .noAudioDetected, .transcodingFailed, .transcriptChunkingFailed:
            return "Transcription Failed"
        case .processingFailed, .failedToGenerateNotes:
            return "Note Generation Failed"
        case .systemError, .internalServerError, .unknownError:
            return "System Error"
        case .noYoutubeId, .noYoutubeTranscript, .youtubeTranscriptEmpty:
            return "YouTube Processing Failed"
        }
    }
    
    var actionItems: [String] {
        switch self {
        case .transcriptionFailed, .transcriptEmpty, .languageNotSupported,
             .noAudioDetected, .transcodingFailed, .transcriptChunkingFailed:
            return [
                "You can still access your audio recording with the button on the bottom right",
                "If the issue persists, contact support@myminutes.ai"
            ]
        case .processingFailed, .failedToGenerateNotes:
            return [
                "You can still access your audio transcript",
                "You can still replay/download your audio with the button on the bottom right",
                "If the issue persists, please contact support@myminutes.ai"
            ]
        case .systemError, .internalServerError, .unknownError:
            return [
                "Please try again later",
                "If the issue persists, contact support@myminutes.ai"
            ]
        case .noYoutubeId, .noYoutubeTranscript, .youtubeTranscriptEmpty:
            return [
                "Try a different YouTube video",
                "Try uploading an audio file directly",
                "If the issue persists, contact support@myminutes.ai"
            ]
        }
    }
    
    var formattedErrorMessage: String {
        """
        ### Warning: \(errorTitle)
        
        **What Happened:** \(userMessage)
        
        **What You Can Do:**
        \(actionItems.enumerated().map { index, item in
            "\(index + 1). \(item)"
        }.joined(separator: "\n"))
        
        **We apologize for the inconvenience.**
        """
    }
}
