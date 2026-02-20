//
//  RecordingActivityAttributes.swift
//  minutes
//
//  Created by Brian Schachter on 5/21/25.
//

import Foundation
import ActivityKit

enum RecordingLiveActivityState: Int, Codable {
    case recording
    case paused
    case interrupted
    
    var displayText: String {
        switch self {
        case .recording:
            return "Recording…"
        case .paused:
            return "Paused"
        case .interrupted:
            return "Interrupted"
        }
    }
}

struct RecordingActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var elapsedTime: TimeInterval
        var recordingState: RecordingLiveActivityState
    }

    var title: String
}
