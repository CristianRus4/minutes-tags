//
//  LiveActivityManager.swift
//  minutes
//
//  Created by Brian Schachter on 5/21/25.
//

import ActivityKit
import SwiftUI
import WidgetKit

@available(iOS 17.0, *)
final class LiveActivityManager {
    static let shared = LiveActivityManager()
    var activity: Activity<RecordingActivityAttributes>?
    
    private init() {
        
    }
    
    func startRecordingLiveActivity() async {
        
        guard isiOSAppOnMac == false else { return } // we don't support live activity when running on Mac as iOS app, because the app crashes
        
        let attributes = RecordingActivityAttributes(title: "Recording…")
        let initialContentState = RecordingActivityAttributes.ContentState(elapsedTime: 0, recordingState: .recording)

        do {
            let content = ActivityContent(state: initialContentState, staleDate: nil)
            let activity = try Activity<RecordingActivityAttributes>.request(
                attributes: attributes,
                content: content,
                pushType: nil // the Live Activity only receives updates from the app, NOT from push notifications (from a server)
            )
            
            self.activity = activity
        } catch {
            print("Error starting Live Activity: \(error)")
        }
    }
    
    func updateRecordingActivity(elapsedTime: TimeInterval, recordingState: RecordingLiveActivityState) async {
        
        guard isiOSAppOnMac == false else { return } // we don't support live activity when running on Mac as iOS app, because the app crashes
        
        guard let activity = self.activity else { return }

        let newState = RecordingActivityAttributes.ContentState(elapsedTime: elapsedTime, recordingState: recordingState)

        let content = ActivityContent(state: newState, staleDate: nil)
        await activity.update(content)
    }
    
    func endRecordingActivity() async {
        
        guard isiOSAppOnMac == false else { return } // we don't support live activity when running on Mac as iOS app, because the app crashes
        
        guard let activity = self.activity else { return }

        let content = ActivityContent(state: activity.content.state, staleDate: nil)
        await activity.end(content, dismissalPolicy: .immediate)

        self.activity = nil
    }
    
    func endAllRecordingActivities() async {
        for activity in Activity<RecordingActivityAttributes>.activities {
            await activity.end(dismissalPolicy: .immediate)
        }
    }
}
