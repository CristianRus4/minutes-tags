import Foundation
import FirebaseAuth
import PostHog
import RevenueCat

struct MinutesTaskProgress {
    let step: ProcessingStatus
}

enum APIError: Error {
    case networkError(Error)
    case serverError(Int)
    case decodingError(Error)
    case unexpectedResponse
    case customError(String)
}

enum AudioProcessingError: Error {
    case startTranscriptionAndSummaryTaskError(String)
    case pollMinutesTaskStatusError(String)
    case notesGenerationError(String)
    case savingError(String)
    case unknownError(String)
}

@MainActor
class APIManager {
    // Production:
    private static let serverURL = "https://server.myminutes.ai"
    
    // Branch specfic:
    //private static let serverURL = "https://minutes-server-pr-5.onrender.com"
    
    private static let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    private static let platform = "ios"
    
    private static func getAuthHeaders() async throws -> [String: String] {
        var headers = [
            "Content-Type": "application/json",
            "X-Platform": platform,
            "X-App-Version": appVersion
        ]
        
        if let user = Auth.auth().currentUser {
            do {
                let token = try await user.getIDToken()
                headers["Authorization"] = "Bearer \(token)"
            } catch {
                print("Error getting auth token:", error)
                PostHogSDK.shared.capture("unauthenticated_api_request", properties: [
                    "error": error.localizedDescription,
                    "errorType": "token_fetch_error"
                ])
            }
        } else {
            PostHogSDK.shared.capture("unauthenticated_api_request", properties: [
                "errorType": "no_user"
            ])
        }
        
        return headers
    }
    
    static func getChatResponseRoute(chatMessages: [ChatMessage], newMessage: String, transcriptString: String, completion: @escaping (String) -> Void) {
        Task {
            do {
                let url = URL(string: "\(serverURL)/api/chat")!
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                
                // Get auth headers
                let headers = try await getAuthHeaders()
                headers.forEach { request.addValue($0.value, forHTTPHeaderField: $0.key) }
                
                // Convert ChatMessage objects to dictionaries
                let chatMessagesDicts = chatMessages.map { ["role": $0.role.rawValue, "content": $0.content] }
                
                let body: [String: Any] = [
                    "chatMessages": chatMessagesDicts,
                    "newMessage": newMessage,
                    "transcriptString": transcriptString
                ]
                
                request.httpBody = try? JSONSerialization.data(withJSONObject: body)
                
                let (data, response) = try await URLSession.shared.data(for: request)
                
                guard let httpResponse = response as? HTTPURLResponse else {
                    completion("Error: Please try again.")
                    return
                }
                
                // Handle unauthorized response
                if httpResponse.statusCode == 401 {
                    PostHogSDK.shared.capture("unauthenticated_api_request", properties: [
                        "errorType": "server_rejected",
                        "endpoint": "chat",
                        "statusText": HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
                    ])
                    completion("Error: Please update your app to the latest version.")
                    return
                }
                
                // Parse response data
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    // Handle success case
                    if let text = json["text"] as? String {
                        PostHogSDK.shared.capture("chat_response_completed")
                        completion(text)
                        return
                    }
                    
                    // Handle error case
                    let errorMessage = json["error"] as? String ?? "Unknown error"
                    let errorCode = json["errorCode"] as? String
                    let details = json["details"] as? String
                    
                    // Create user-friendly error message based on error code
                    let userMessage: String
                    switch errorCode {
                    case "VALIDATION_ERROR":
                        userMessage = "Invalid request. Please contact support."
                    case "TRANSCRIPT_TOO_LONG":
                        userMessage = "Your meeting transcript is too long for us to process. Please try chatting with a shorter meeting."
                    case "PAYLOAD_TOO_LARGE":
                        userMessage = "The chat request is too large. Please try with a shorter conversation or transcript."
                    case "SERVER_ERROR":
                        userMessage = "An internal server error occurred. Please try again later or contact support."
                    default:
                        userMessage = "Error: \(errorMessage)"
                    }
                    
                    print("Server error: \(errorCode ?? "unknown"), Message: \(errorMessage), Details: \(details ?? "none")")
                    completion(userMessage)
                    return
                }
                
                // Fallback error if JSON parsing fails
                completion("Error: Please try again.")
                
            } catch {
                print("Error in getChatResponseRoute:", error)
                completion("Error: Please try again.")
            }
        }
    }
    
    static func createContactInLoops(email: String, userId: String, completion: @escaping (Result<Bool, Error>) -> Void) {
        Task {
            do {
                let url = URL(string: "\(serverURL)/api/logToLoops/createAccount")!
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                
                // Get auth headers
                let headers = try await getAuthHeaders()
                headers.forEach { request.addValue($0.value, forHTTPHeaderField: $0.key) }
                
                let body: [String: Any] = [
                    "email": email,
                    "fireBaseUserId": userId
                ]
                request.httpBody = try? JSONSerialization.data(withJSONObject: body)
                
                let (data, response) = try await URLSession.shared.data(for: request)
                
                guard let httpResponse = response as? HTTPURLResponse else {
                    completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])))
                    return
                }
                
                // Handle unauthorized response
                if httpResponse.statusCode == 401 {
                    PostHogSDK.shared.capture("unauthenticated_api_request", properties: [
                        "errorType": "server_rejected",
                        "endpoint": "logToLoops/createAccount",
                        "statusText": HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
                    ])
                    completion(.failure(NSError(domain: "", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "Please update your app to the latest version"])))
                    return
                }
                
                if httpResponse.statusCode == 409 {
                    print("Contact already exists")
                    completion(.success(false))
                    return
                }
                
                guard httpResponse.statusCode == 200 else {
                    completion(.failure(NSError(domain: "", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP error! status: \(httpResponse.statusCode)"])))
                    return
                }
                
                if let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                   let success = json["success"] as? Bool {
                    print("response", json)
                    completion(.success(success))
                } else {
                    completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid JSON structure"])))
                }
            } catch {
                print("Error in createContactInLoops:", error)
                completion(.failure(error))
            }
        }
    }
    
    static func updateAccountSubscribedInLoops(email: String, isUnlimited: Bool, completion: @escaping (Result<Bool, Error>) -> Void) {
        Task {
            do {
                let url = URL(string: "\(serverURL)/api/logToLoops/updateAccountSubscribed")!
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                
                // Get auth headers
                let headers = try await getAuthHeaders()
                headers.forEach { request.addValue($0.value, forHTTPHeaderField: $0.key) }
                
                let body: [String: Any] = [
                    "email": email,
                    "isUnlimited": isUnlimited
                ]
                request.httpBody = try? JSONSerialization.data(withJSONObject: body)
                
                let (data, response) = try await URLSession.shared.data(for: request)
                
                guard let httpResponse = response as? HTTPURLResponse else {
                    completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])))
                    return
                }
                
                // Handle unauthorized response
                if httpResponse.statusCode == 401 {
                    PostHogSDK.shared.capture("unauthenticated_api_request", properties: [
                        "errorType": "server_rejected",
                        "endpoint": "logToLoops/updateAccountSubscribed",
                        "statusText": HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
                    ])
                    completion(.failure(NSError(domain: "", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "Please update your app to the latest version"])))
                    return
                }
                
                guard httpResponse.statusCode == 200 else {
                    completion(.failure(NSError(domain: "", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP error! status: \(httpResponse.statusCode)"])))
                    return
                }
                
                if let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                   let success = json["success"] as? Bool {
                    completion(.success(success))
                } else {
                    completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid JSON structure"])))
                }
            } catch {
                print("Error in updateAccountSubscribedInLoops:", error)
                completion(.failure(error))
            }
        }
    }
    
    static func startTranscriptionAndSummaryTask(
        userId: String,
        audioURL: String,
        recordingDescription: String,
        recordingAdditionalDescription: String,
        transcriptLanguageCode: String,
        outputLanguageCode: String,
        audioDurationSeconds: Float,
        paidStatus: String,
        completion: @escaping (Result<String, APIError>) -> Void
    ) {
        Task {
            do {
                let url = URL(string: "\(serverURL)/api/start-minutes-task")!
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                
                // Get auth headers
                let headers = try await getAuthHeaders()
                headers.forEach { request.addValue($0.value, forHTTPHeaderField: $0.key) }
                
                let body: [String: Any] = [
                    "userId": userId,
                    "audioURL": audioURL,
                    "recordingDescription": recordingDescription,
                    "recordingAdditionalDescription": recordingAdditionalDescription,
                    "transcriptLanguageCode": transcriptLanguageCode,
                    "outputLanguageCode": outputLanguageCode,
                    "audioDurationSeconds": audioDurationSeconds,
                    "paidStatus": paidStatus
                ]
                
                request.httpBody = try? JSONSerialization.data(withJSONObject: body)
                
                let (data, response) = try await URLSession.shared.data(for: request)
                
                guard let httpResponse = response as? HTTPURLResponse else {
                    completion(.failure(.unexpectedResponse))
                    return
                }
                
                // Handle unauthorized response
                if httpResponse.statusCode == 401 {
                    PostHogSDK.shared.capture("unauthenticated_api_request", properties: [
                        "errorType": "server_rejected",
                        "endpoint": "start-minutes-task",
                        "statusText": HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
                    ])
                    completion(.failure(.serverError(httpResponse.statusCode)))
                    return
                }
                
                guard httpResponse.statusCode == 200 else {
                    completion(.failure(.serverError(httpResponse.statusCode)))
                    return
                }
                
                do {
                    if let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                       let handle = json["handle"] as? [String: Any],
                       let id = handle["id"] as? String {
                        completion(.success(id))
                    } else {
                        completion(.failure(.unexpectedResponse))
                    }
                } catch {
                    completion(.failure(.decodingError(error)))
                }
            } catch {
                completion(.failure(.networkError(error)))
            }
        }
    }
    
    // this is new, for old versions of the app:
    // - we don't pass a version ID in the header
    // - we don't recieve a run ID
    // - we don't have a sucess or failure result
    struct MinutesTaskResponse {
        let notesText: String
        let labeledTranscript: [TranscriptEntry]
        let title: String
        let emoji: String
        let durationSeconds: Float
        let numberOfSpeakers: Int
    }
    
    enum ErrorType: String {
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
    }
    
    enum TaskStatus: String {
        case PENDING = "PENDING"
        case COMPLETED = "COMPLETED"
        case FAILED = "FAILED"
    }
    
    struct MinutesTaskResponseV2 {
        struct ErrorDetails {
            let type: ErrorType
            let message: String
            let details: [String: Any]?
        }
        
        struct DataDetails {
            let notesText: String
            let labeledTranscript: [TranscriptEntry]
            let title: String
            let emoji: String
            let durationSeconds: Float
            let numberOfSpeakers: Int
            let confidenceScore: Float?
        }
        
        let success: Bool?
        let runId: String?
        let step: String?
        let timestamp: TimeInterval?
        let taskStatus: TaskStatus
        let error: ErrorDetails?
        let data: DataDetails?
    }
    
    static func pollMinutesTaskStatus(
        taskId: String,
        audioURL: String,
        onProgress: @escaping (MinutesTaskProgress) -> Void,
        completion: @escaping (Result<MinutesTaskResponseV2, APIError>) -> Void
    ) {
        let maxAttempts = 200 // 10 minutes with 3-second intervals (200 * 3 = 600 seconds)
        var attempts = 0
        
        func poll() {
            guard attempts < maxAttempts else {
                completion(.failure(.customError("Timeout: Task processing took too long")))
                return
            }
            
            Task {
                do {
                    let url = URL(string: "\(serverURL)/api/get-minutes-task-status/\(taskId)")!
                    var request = URLRequest(url: url)
                    request.httpMethod = "GET"
                    
                    // Get auth headers
                    var headers = try await getAuthHeaders()
                    headers["X-API-Version"] = "2.0"  // Add API version to existing headers
                    headers.forEach { request.addValue($0.value, forHTTPHeaderField: $0.key) }
                    
                    let (data, response) = try await URLSession.shared.data(for: request)
                    
                    guard let httpResponse = response as? HTTPURLResponse else {
                        completion(.failure(.unexpectedResponse))
                        return
                    }
                    
                    // Handle unauthorized response
                    if httpResponse.statusCode == 401 {
                        PostHogSDK.shared.capture("unauthenticated_api_request", properties: [
                            "errorType": "server_rejected",
                            "endpoint": "get-minutes-task-status",
                            "statusText": HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
                        ])
                        completion(.failure(.serverError(httpResponse.statusCode)))
                        return
                    }
                    
                    // Log raw response body
                    if let rawResponse = String(data: data, encoding: .utf8) {
                        print("Raw response body for task \(taskId):", rawResponse)
                    } else {
                        print("Could not decode raw response body for task \(taskId)")
                    }
                    
                    // FIX: Handle case where JSON doesn't parse as expected dictionary
                    guard let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
                        print("Failed to parse response as JSON dictionary for task \(taskId)")
                        // Continue polling instead of getting stuck - the server might be temporarily returning unexpected data
                        attempts += 1
                        if attempts < maxAttempts {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                                poll()
                            }
                        } else {
                            completion(.failure(.unexpectedResponse))
                        }
                        return
                    }
                    
                    // Get the task status
                    let taskStatusString = json["taskStatus"] as? String ?? ""
                    let taskStatus = TaskStatus(rawValue: taskStatusString) ?? .FAILED
                    
                    // Extract common fields
                    let success = json["success"] as? Bool
                    let runId = json["runId"] as? String
                    let step = json["step"] as? String
                    let timestamp = json["timestamp"] as? TimeInterval
                    
                    var errorTypeString: String? = nil
                    var errorType: ErrorType? = nil
                    var errorMessage: String? = nil
                    var details: [String: Any]? = nil
                    
                    var errorDetails: MinutesTaskResponseV2.ErrorDetails? = nil
                    
                    if let errorJson = json["error"] as? [String: Any] {
                        errorTypeString = errorJson["type"] as? String ?? "UNKNOWN_ERROR"
                        errorType = ErrorType(rawValue: errorTypeString ?? "UNKNOWN_ERROR") ?? .unknownError
                        errorMessage = errorJson["message"] as? String ?? "Unknown error occurred"
                        details = errorJson["details"] as? [String: Any]
                        if let errorType = errorType, let errorMessage = errorMessage {
                            errorDetails = MinutesTaskResponseV2.ErrorDetails(
                                type: errorType,
                                message: errorMessage,
                                details: details
                            )
                        }
                    }
                    
                    switch taskStatus {
                    case .PENDING:
                        // FIX: Always report progress, even if step is unknown - use the last known step or a default
                        if let step = step, let processingStep = ProcessingStatus(rawValue: step) {
                            onProgress(MinutesTaskProgress(step: processingStep))
                            
                            attempts += 1
                            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                                poll()
                            }
                        } else {
                            completion(.failure(.unexpectedResponse))
                            
                            //this code isn't helpful... it would just leave the user spinning on this screen until timeout after receiving an "unknown step"... better to fail immediately. instead we call the completion failure immediately
//                            // Unknown step from server - log it but continue with last known progress
//                            print("Unknown processing step received from server: \(step)")
//                            // Still notify progress with a fallback step to prevent UI from appearing stuck
//                            onProgress(MinutesTaskProgress(step: .processing))
                        }
                        
                    case .COMPLETED:
                        
                        var errorTypeString = "(none)"
                        if let errorJson = json["error"] as? [String: Any] {
                            errorTypeString = errorJson["type"] as? String ?? "(none)"
                        }
                        
                        var dataExists = false // used for PostHog logs
                        
                        // Handle successful completion with data
                        if let dataJson = json["data"] as? [String: Any] {
                            
                            dataExists = true
                            
                            let dataDetails = MinutesTaskResponseV2.DataDetails(
                                notesText: dataJson["notesText"] as? String ?? "",
                                labeledTranscript: (dataJson["labeledTranscript"] as? [[String: Any]])?.map { dict in
                                    TranscriptEntry(
                                        speakerLabel: dict["speakerLabel"] as? String,
                                        start: (dict["start"] as? NSNumber)?.doubleValue ?? 0.0,
                                        end: (dict["end"] as? NSNumber)?.doubleValue ?? 0.0,
                                        text: dict["text"] as? String ?? ""
                                    )
                                } ?? [],
                                title: dataJson["title"] as? String ?? "",
                                emoji: dataJson["emoji"] as? String ?? "",
                                durationSeconds: (dataJson["durationSeconds"] as? NSNumber)?.floatValue ?? 0.0,
                                numberOfSpeakers: dataJson["numberOfSpeakers"] as? Int ?? 0,
                                confidenceScore: dataJson["confidenceScore"] as? Float
                            )
                            
                            let response = MinutesTaskResponseV2(
                                success: success,
                                runId: runId,
                                step: step,
                                timestamp: timestamp,
                                taskStatus: taskStatus,
                                error: errorDetails,
                                data: dataDetails
                            )
                            
                            completion(.success(response))
                        } else {
                            // Completed but no data - treat as error
                            print("Task completed but no data found for task \(taskId)")
                            completion(.failure(.unexpectedResponse))
                        }
                        
                        if success == false {
                            PostHogSDK.shared.capture("poll_status_completed_but_success_false", properties: ["run_id": runId ?? "(none)", "user_id": Auth.auth().currentUser?.uid ?? "(none)", "audio_url": audioURL, "error": errorTypeString, "data_exists": dataExists])
                        }
                        
                    case .FAILED:
                        // FIX: Properly handle FAILED status - parse error details if available
                        
                        print("Task failed with error: \(errorTypeString ?? "unknown error type") - \(errorMessage ?? "unknownmessage")")
                        
                        // Try to get any partial data if available
                        var dataDetails: MinutesTaskResponseV2.DataDetails? = nil
                        if let dataJson = json["data"] as? [String: Any] {
                            dataDetails = MinutesTaskResponseV2.DataDetails(
                                notesText: dataJson["notesText"] as? String ?? "",
                                labeledTranscript: (dataJson["labeledTranscript"] as? [[String: Any]])?.map { dict in
                                    TranscriptEntry(
                                        speakerLabel: dict["speakerLabel"] as? String,
                                        start: (dict["start"] as? NSNumber)?.doubleValue ?? 0.0,
                                        end: (dict["end"] as? NSNumber)?.doubleValue ?? 0.0,
                                        text: dict["text"] as? String ?? ""
                                    )
                                } ?? [],
                                title: dataJson["title"] as? String ?? "",
                                emoji: dataJson["emoji"] as? String ?? "",
                                durationSeconds: (dataJson["durationSeconds"] as? NSNumber)?.floatValue ?? 0.0,
                                numberOfSpeakers: dataJson["numberOfSpeakers"] as? Int ?? 0,
                                confidenceScore: dataJson["confidenceScore"] as? Float
                            )
                        }
                        
                        let response = MinutesTaskResponseV2(
                            success: false,
                            runId: runId,
                            step: step,
                            timestamp: timestamp,
                            taskStatus: taskStatus,
                            error: errorDetails,
                            data: dataDetails
                        )
                        
                        // Return success with the response containing failure info
                        // The caller will handle this based on taskStatus being FAILED
                        completion(.success(response))
                    }
                } catch {
                    completion(.failure(.networkError(error)))
                }
            }
        }
        
        // Start polling
        poll()
    }
    
    static func processAudioAndGenerateNotes(
        userId: String,
        audioUrl: String,
        youtubeLink: String? = nil,
        dateCreated: Date,
        audioDurationSeconds: Float,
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
        onError: @escaping (AudioProcessingError) -> Void,
        onCompletion: @escaping (MinutesDisplayData, Bool) -> Void
    ) {        
        print("Starting processAudioAndGenerateNotes")
        print("Audio URL: \(audioUrl)")
        print("User ID: \(userId)")
        print("Transcript language \(transcriptLanguageCode)")
        print("Output language \(outputLanguageCode)")
        print("Audio duration \(audioDurationSeconds)")
        // Start the task
        startTranscriptionAndSummaryTask(
            userId: userId,
            audioURL: audioUrl,
            recordingDescription: recordingDescription,
            recordingAdditionalDescription: additionalInstructions,
            transcriptLanguageCode: transcriptLanguageCode,
            outputLanguageCode: outputLanguageCode,
            audioDurationSeconds: audioDurationSeconds,
            paidStatus: "free"
        ) { result in
            print("Received result from startTranscriptionAndSummaryTask")
            
            switch result {
            case .success(let taskId):
                print("Successfully started task with ID: \(taskId)")
                
                // Start polling for results
                pollMinutesTaskStatus(
                    taskId: taskId,
                    audioURL: audioUrl,
                    onProgress: onProgress
                ) { pollResult in
                    print("Received poll result for task ID: \(taskId)")
                    
                    switch pollResult {
                    case .success(let response):
                        // Check if this is actually a FAILED response
                        if response.taskStatus == .FAILED || response.success != true {
                            print("Task failed on server")
                            
                            // Build error description from error details if available
                            var errorDescription = "Task failed"
                            if let errorDetails = response.error {
                                errorDescription = "Task failed with \(errorDetails.type.rawValue): \(errorDetails.message)"
                            }
                            
                            onError(.pollMinutesTaskStatusError(errorDescription))
                            
                            print("Attempting to save failed transcript")
                            StorageManager.saveUnknownErrorMinutesObject(
                                userId: userId,
                                uuidToSave: uuidToSave,
                                dateCreated: dateCreated,
                                durationInSeconds: Int(audioDurationSeconds.rounded()),
                                triggerRunId: response.runId ?? "noIdFound"
                            ) { displayData in
                                if let displayData = displayData {
                                    print("Successfully saved failed transcript")
                                    onCompletion(displayData, false)
                                } else {
                                    print("Failed to save error transcript")
                                    onError(.unknownError("Failed to handle error transcript"))
                                }
                            }
                            return
                        }
                        
                        // Continue with existing success case handling
                        print("Received successful response from polling")
                        print("Notes text length: \(response.data?.notesText.count ?? 0)")
                        print("Labeled transcript count: \(response.data?.labeledTranscript.count ?? 0)")
                        
                        // Convert labeledTranscript to TranscriptData
                        let transcriptData = TranscriptData(
                            title: response.data?.title ?? "",
                            transcriptObj: response.data?.labeledTranscript ?? [],
                            durationSeconds: audioDurationSeconds
                        )
                        
                        print("Created TranscriptData object")
                        onTranscriptionComplete(transcriptData)
                        print("Called onTranscriptionComplete")
                        onNotesGenerated(response.data?.notesText ?? "", response.data?.emoji ?? "", response.data?.title ?? "")
                        print("Called onNotesGenerated")
                        
                        // Save to Firebase
                        print("Starting Firebase save")
                        StorageManager.saveNewMinutesObjectToFirebase(
                            userID: userId,
                            uuidToSave: uuidToSave,
                            name: response.data?.title ?? "",
                            emoji: response.data?.emoji ?? "",
                            dateCreated: dateCreated,
                            durationInSeconds: Int(audioDurationSeconds.rounded()),
                            transcriptData: transcriptData,
                            notes: response.data?.notesText ?? "",
                            chatMessages: [],
                            minuteType: minuteType,
                            additionalInstructions: additionalInstructions,
                            youtubeLink: youtubeLink,
                            triggerRunId: response.runId ?? ""
                        ) { displayData in
                            print("Received response from Firebase save")
                            if let displayData = displayData {
                                print("Successfully saved to Firebase")
                                if response.data?.durationSeconds ?? 0.0 >= 5 * 60 {
                                    print("above 5 min")
                                    PostHogSDK.shared.capture("5_min_audio_completed")
                                    StorageManager.incrementNotesCreated(userID: Auth.auth().currentUser?.uid ?? "error") { success in
                                        print("incremented notes created? ", success)
                                    }
                                } else {
                                    PostHogSDK.shared.capture("under_5_min_audio_completed")
                                    print("under 5 min, no increment")
                                }
                                onCompletion(displayData, true)
                            } else {
                                print("Failed to save to Firebase")
                                onError(.savingError("Failed to save the transcription"))
                            }
                        }
                        
                    case .failure(let error):
                        print("Polling failed with error: \(error.localizedDescription)")
                        
                        var errorDescription = error.localizedDescription
                        
                        switch error {
                        case APIError.networkError(let networkError):
                            errorDescription = "APIError.networkError: \(networkError.localizedDescription)"
                        case APIError.serverError(let serverErrorCode):
                            errorDescription = "APIError.serverError: \(serverErrorCode)"
                        case APIError.decodingError(let decodingError):
                            errorDescription = "APIError.decodingError: \(decodingError.localizedDescription)"
                        case APIError.unexpectedResponse:
                            errorDescription = "APIError.unexpectedResponse"
                        case APIError.customError(let message):
                            errorDescription = "APIError.customError: \(message)"
                        }
                        
                        onError(.pollMinutesTaskStatusError(errorDescription))
                        
                        print("Attempting to save failed transcript")
                        StorageManager.saveUnknownErrorMinutesObject(
                            userId: userId,
                            uuidToSave: uuidToSave,
                            dateCreated: dateCreated,
                            durationInSeconds: Int(audioDurationSeconds.rounded()),
                            triggerRunId: "noIdFound"
                        ) { displayData in
                            if let displayData = displayData {
                                print("Successfully saved failed transcript")
                                onCompletion(displayData, false)
                            } else {
                                print("Failed to save error transcript")
                                onError(.unknownError("Failed to handle error transcript"))
                            }
                        }
                    }
                }
                
            case .failure(let error):
                print("Task start failed with error: \(error.localizedDescription)")
                var errorDescription = error.localizedDescription
                
                switch error {
                case APIError.networkError(let networkError):
                    errorDescription = "APIError.networkError: \(networkError.localizedDescription)"
                case APIError.serverError(let serverErrorCode):
                    errorDescription = "APIError.serverError: \(serverErrorCode)"
                case APIError.decodingError(let decodingError):
                    errorDescription = "APIError.decodingError: \(decodingError.localizedDescription)"
                case APIError.unexpectedResponse:
                    errorDescription = "APIError.unexpectedResponse"
                case APIError.customError(let message):
                    errorDescription = "APIError.customError: \(message)"
                }
                
                onError(.startTranscriptionAndSummaryTaskError(errorDescription))
                
                print("Attempting to save failed transcript after task start failure")
                StorageManager.saveUnknownErrorMinutesObject(
                    userId: userId,
                    uuidToSave: uuidToSave,
                    dateCreated: dateCreated,
                    durationInSeconds: Int(audioDurationSeconds.rounded()),
                    triggerRunId: "noId"
                ) { displayData in
                    if let displayData = displayData {
                        print("Successfully saved failed transcript")
                        onCompletion(displayData, false)
                    } else {
                        print("Failed to save error transcript")
                        onError(.unknownError("Failed to handle error transcript"))
                    }
                }
            }
        }
    }
    
    // Helper function to get error details
    static func getErrorDetails(for error: Error) -> String {
        if let apiError = error as? APIError {
            switch apiError {
            case .networkError(let underlyingError):
                return "Network Error: \(underlyingError.localizedDescription)"
            case .serverError(let statusCode):
                return "Server Error: Status code \(statusCode)"
            case .decodingError(let decodingError):
                return "Decoding Error: \(decodingError.localizedDescription)"
            case .unexpectedResponse:
                return "Unexpected Response from server"
            case .customError(let message):
                return "Custom Error: \(message)"
            }
        } else {
            return error.localizedDescription
        }
    }
}

