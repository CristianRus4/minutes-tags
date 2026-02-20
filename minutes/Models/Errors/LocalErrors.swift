//
//  LocalErrors.swift
//  minutes
//
//  Created by Brian Schachter on 12/6/24.
//

import Foundation
import FirebaseStorage

enum SaveAudioError: LocalizedError {
    case failedToGetDataFromAudioRecorderURL(Error)
    case dataFromAudioRecorderURLIsEmpty
    case uploadingAudioFailed(Error)
    case fetchingDownloadURLFailed(Error)
    case downloadURLNil
    case localFileNotReachable(Error)
    case localFileNotReachableNoError
    
    var errorDescription: String? {
        switch self {
        case .failedToGetDataFromAudioRecorderURL(let error):
            return "Failed to get data from audio recorder URL: \(error.localizedDescription)"
        case .dataFromAudioRecorderURLIsEmpty:
            return "Data from audio recorder URL is empty"
        case .uploadingAudioFailed(let error):
            var errorDescription = error.localizedDescription
            if let storageError = error as? FirebaseStorage.StorageError {
                switch storageError {
                case .unknown(let message, let serverError):
                    errorDescription = "FirebaseStorage.StorageError .unknown: \(message), serverError: \(serverError)"
                case .objectNotFound(let object, let serverError):
                    errorDescription = "FirebaseStorage.StorageError .objectNotFound: \(object), serverError: \(serverError)"
                case .bucketNotFound(let string):
                    errorDescription = "FirebaseStorage.StorageError .bucketNotFound: \(string)"
                case .projectNotFound(let string):
                    errorDescription = "FirebaseStorage.StorageError .projectNotFound: \(string)"
                case .quotaExceeded(let bucket, let serverError):
                    errorDescription = "FirebaseStorage.StorageError .quotaExceeded: \(bucket), serverError: \(serverError)"
                case .unauthenticated:
                    errorDescription = "FirebaseStorage.StorageError .unauthenticated"
                case .unauthorized(let bucket, let object, let serverError):
                    errorDescription = "FirebaseStorage.StorageError .unauthorized: bucket: \(bucket), object: \(object), serverError: \(serverError)"
                case .retryLimitExceeded:
                    errorDescription = "FirebaseStorage.StorageError .retryLimitExceeded"
                case .nonMatchingChecksum:
                    errorDescription = "FirebaseStorage.StorageError .nonMatchingChecksum"
                case .downloadSizeExceeded(let int64, let int642):
                    errorDescription = "FirebaseStorage.StorageError .downloadSizeExceeded: \(int64), \(int642)"
                case .cancelled:
                    errorDescription = "FirebaseStorage.StorageError .cancelled"
                case .invalidArgument(let string):
                    errorDescription = "FirebaseStorage.StorageError .invalidArgument: \(string)"
                case .internalError(let string):
                    errorDescription = "FirebaseStorage.StorageError .internalError: \(string)"
                case .bucketMismatch(let string):
                    errorDescription = "FirebaseStorage.StorageError .bucketMismatch: \(string)"
                case .pathError(let string):
                    errorDescription = "FirebaseStorage.StorageError .pathError: \(string)"
                }
            }
            return "Uploading audio failed: \(errorDescription)"
        case .fetchingDownloadURLFailed(let error):
            return "Fetching download URL failed: \(error.localizedDescription)"
        case .downloadURLNil:
           return "Download URL is nil"
        case .localFileNotReachable(let error):
            return "Local file not reachable: \(error.localizedDescription)"
        case .localFileNotReachableNoError:
            return "Local file not reachable: No error"
        }
    }
    
    var userMessage: String {
        switch self {
        case .failedToGetDataFromAudioRecorderURL(_):
            return "An error occured while processing audio, please try again. Contact support if the issue persists."
        case .dataFromAudioRecorderURLIsEmpty:
            return "An error occured while processing audio, please try again. Contact support if the issue persists."
        case .uploadingAudioFailed(_):
            return "An error occured while saving audio, please try again. Make sure you're connected to the internet. Contact support if the issue persists."
        case .fetchingDownloadURLFailed(_):
            return "An error occured while saving audio, please try again. Make sure you're connected to the internet. Contact support if the issue persists."
        case .downloadURLNil:
            return "An error occured while saving audio, please try again. Make sure you're connected to the internet. Contact support if the issue persists."
        case .localFileNotReachable(_):
            return "An error occured while saving audio, please try again. Contact support if the issue persists."
        case .localFileNotReachableNoError:
            return "An error occured while saving audio, please try again. Contact support if the issue persists."
        }
    }
}

enum MinutesListenerError: LocalizedError {
    case selfNotAvailable
}

enum AuthError: LocalizedError {
    case noCredential
    case noIdentityToken
    case idTokenStringFailed
    case noAuthorizationCode
    case authCodeStringFailed
    case revokeSIWATokenFailed
    case notLoggedIn
}
