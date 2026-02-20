//
//  RecordingLiveActivity.swift
//  Recording
//
//  Created by Brian Schachter on 5/21/25.
//

import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

@available(iOS 17.0, *)
struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
            // Lock screen / Dynamic Island Expanded UI
            
            VStack(alignment: .leading) {
                HStack(spacing: 12) {
                    Image("widget-recording-icon")
                        .resizable()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    
                    VStack(alignment: .leading) {
                        Text(context.state.recordingState.displayText)
                            .foregroundColor(Color.primary)
                            .bold()
                        
                        Text(formattedTime(context.state.elapsedTime))
                            .font(.callout)
                            .foregroundColor(Color.primary.opacity(0.5))
                            .bold()
                            .contentTransition(.identity)
                    }
                    
                    Spacer()
                    
                    Link(destination: URL(string: "minutesai://done-recording")!) {
                        Text("Done")
                            .foregroundColor(Color.primary)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 10)
                            .background(Color(uiColor: .systemBackground).opacity(0.5))
                            .cornerRadius(10)
                            .frame(minHeight: 40)
                    }
                }
            }
            .padding()
            .activityBackgroundTint(Color(uiColor: .systemBackground).opacity(0.5)) // full background color
            .activitySystemActionForegroundColor(.primary)
            
        } dynamicIsland: { context in
            DynamicIsland {
                // Expanded view
                DynamicIslandExpandedRegion(.leading) {
                    // show nothing — everything gets shown in the "bottom" portion
                }
                
                DynamicIslandExpandedRegion(.trailing) {
                    // show nothing — everything gets shown in the "bottom" portion
                }
                
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 12) {
                        
                        Circle()
                            .fill(Color("logo-color"))
                            .frame(width: 40, height: 40)
                        
                        Spacer()
                        
                        VStack {
                            Text(context.state.recordingState.displayText)
                                .bold()
                                .foregroundColor(.white)
                            Text(formattedTime(context.state.elapsedTime))
                                .font(.callout)
                                .foregroundColor(Color.white.opacity(0.5))
                                .bold()
                                .contentTransition(.identity)
                                .monospacedDigit()
                        }
                        
                        Spacer()
                        
                        Link(destination: URL(string: "minutesai://done-recording")!) {
                            Text("Done")
                                .foregroundColor(Color.white)
                                .padding(.horizontal, 15)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.2))
                                .cornerRadius(10)
                                .frame(minHeight: 40)
                        }
                    }
                    .padding(.bottom, 20)
                }
            } compactLeading: {
                Circle()
                    .fill(Color("logo-color"))
                    .frame(width: 24, height: 24)
            } compactTrailing: {
                let text = compactTrailingText(recordingState: context.state.recordingState, elapsedTime: context.state.elapsedTime)
                Text(text)
                    .contentTransition(.identity)
                    .padding(.trailing, 6)
                    .monospacedDigit()
            } minimal: {
                Circle()
                    .fill(Color("logo-color"))
                    .frame(width: 24, height: 24)
            }
        }
    }
    
    private func compactTrailingText(recordingState: RecordingLiveActivityState, elapsedTime: TimeInterval) -> String {
        let text: String
        switch recordingState {
        case .recording:
            text = formattedTime(elapsedTime)
        case .paused:
            text = recordingState.displayText
        case .interrupted:
            text = recordingState.displayText
        }
        
        return text
    }

    func formattedTime(_ seconds: TimeInterval) -> String {
        let totalSeconds = Int(seconds)
        let hrs = totalSeconds / 3600
        let mins = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60

        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        } else {
            return String(format: "%02d:%02d", mins, secs)
        }
    }
}
