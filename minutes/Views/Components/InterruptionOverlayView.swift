//
//  InterruptionOverlayView.swift
//  minutes
//
//  Created by Derrick Cai on 9/12/24.
//

import SwiftUI

struct InterruptionOverlayView: View {
    @ObservedObject private var audioRecorder = AudioRecorder.shared
    
    @Binding var showInterruptionOverlay: Bool
    
    @State var showFeedbackSheet = false
    @State private var interruptionEndTimestamp: Date?
    
    let recordingErrorAlertMessage = "Details: Audio recording session interrupted."
    
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        formatter.timeZone = TimeZone.current
        return formatter
    }()
    
    var body: some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    showInterruptionOverlay = false
                } label: {
                    Image(systemName: "xmark")
                        .padding()
                        .foregroundStyle(.gray)
                }
            }
            Spacer()
            HStack {
                Spacer()
                VStack (spacing: 5) {
                    ZStack {
                        Circle()
                            .fill(Color.gray.opacity(0.1))
                            .frame(width: 60, height: 60)
                        Image(systemName: "mic.badge.xmark")
                            .font(.system(size: 30))
                            .foregroundStyle(audioRecorder.currentRecordingInterruption ? .red : .teal)
                        
                    }
                    Text(interruptionTitle)
                        .fontWeight(.medium)
                        .padding(.top, 7)
                    Text(audioRecorder.currentRecordingInterruption ? "Another app is using your microphone. Recording is unavailable until interruption ends." : audioRecorder.isPaused ? "Another app previously interrupted your microphone. The interruption ended and you can now resume recording." : "The interruption has ended and your recording automatically resumed at \(dateFormatter.string(from: interruptionEndTimestamp ?? Date()))")
                        .font(.callout)
                        .foregroundStyle(.gray)

                    Button {
                        showFeedbackSheet = true
                    } label: {
                        HStack {
                            Image(systemName: "envelope")
                            Text("Contact us")
                        }
                        .padding()
                    }
                }
                Spacer()
                
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, 20)
            .padding()
            
            Spacer()
            
            RoundWidePrimaryButton(title: "Dismiss", backgroundColor: .black) {
                showInterruptionOverlay = false
            }
            .padding(.horizontal)
            .padding(.bottom)
        }
        .background(.white)
        .sheet(isPresented: $showFeedbackSheet, content: {
            GiveFeedbackSheet(feedbackText: recordingErrorAlertMessage + "\n\n")
        })
        .onChange(of: audioRecorder.currentRecordingInterruption) { newValue in
            if !newValue {
                interruptionEnded()
            }
        }
    }
    
    private func interruptionEnded() {
        interruptionEndTimestamp = Date()
        print("Interruption ended at: \(interruptionEndTimestamp?.description ?? "Unknown")")
        if let start = audioRecorder.interruptionStartTime, let end = interruptionEndTimestamp {
            let duration = end.timeIntervalSince(start)
            print("Interruption duration: \(duration) seconds")
        }
    }
    
    private var interruptionTitle: String {
        if let start = audioRecorder.interruptionStartTime {
            let startTime = dateFormatter.string(from: start)
            if audioRecorder.currentRecordingInterruption {
                return "Interruption started at \(startTime)"
            } else if let end = interruptionEndTimestamp {
                let endTime = dateFormatter.string(from: end)
                return "Interruption from \(startTime) to \(endTime)"
            }
        }
        return audioRecorder.currentRecordingInterruption ? "Recording Interrupted" : "Temporary Interruption"
    }
}

#Preview {
    InterruptionOverlayView(showInterruptionOverlay: .constant(false))
}
