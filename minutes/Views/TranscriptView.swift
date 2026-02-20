//
//  TranscriptView.swift
//  minutes
//
//  Created by Derrick Cai on 11/15/24.
//

import SwiftUI
import FirebaseAuth
import PostHog

struct TranscriptView: View {
    let minutesDisplayData: MinutesDisplayData
    let searchQuery: String?
    @State private var speakerToEdit: String?
    
    // private var shouldShowSpeakers: Bool {
    //     let uniqueSpeakers = Set(transcriptEntries.compactMap { $0.speakerLabel }).count
    //     return uniqueSpeakers > 1 && uniqueSpeakers <= 10
    // }
    
    // Add a function to generate consistent colors based on speaker labels
    private func colorForSpeaker(_ label: String) -> Color {
        let colors: [Color] = [
            Color(red: 0.3, green: 0.6, blue: 0.8),      // Medium gray
            Color(red: 0.4, green: 0.7, blue: 0.4),      // Muted green
            Color(red: 0.8, green: 0.5, blue: 0.3),      // Muted orange
            Color(red: 0.6, green: 0.4, blue: 0.6),      // Muted purple
            Color(red: 0.7, green: 0.4, blue: 0.5),      // Muted pink
            Color(red: 0.4, green: 0.6, blue: 0.6),      // Muted teal
            Color(red: 0.8, green: 0.3, blue: 0.3),      // Muted red
            Color(red: 0.4, green: 0.4, blue: 0.7),      // Muted indigo
            Color(red: 0.4, green: 0.7, blue: 0.6),      // Muted mint
            Color(red: 0.6, green: 0.5, blue: 0.4)       // Muted brown
        ]
        
        let index = label.map { Int($0.asciiValue ?? 0) }.reduce(0, +) % colors.count
        return colors[index]
    }
    
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let transcriptData = minutesDisplayData.transcriptData {
                    ForEach(transcriptData.groupedTranscriptEntries, id: \.id) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .center) {
                                if let speakerLabel = group.speakerLabel {
                                    Button {
                                        HapticManager.feedback(.selection)
                                        speakerToEdit = speakerLabel
                                    } label: {
                                        HStack {
                                            SpeakerBadge(speakerLabel: speakerLabel, color: colorForSpeaker(speakerLabel))
                                            
                                            Text(speakerLabel)
                                                .fontWeight(.medium)
                                                .foregroundStyle(.black)
                                        }
                                    }
                                }
                                Text(group.startTime.millisecondsToFormattedString())
                                    .font(.caption)
                                    .foregroundStyle(.gray)
                                    .padding(.top, 1)
                            }
                            .sheet(item: $speakerToEdit) { speaker in
                                ChangeSpeakerLabelSheet(
                                    oldLabel: speaker,
                                    onConfirm: { newName in
                                        guard let userId = Auth.auth().currentUser?.uid else { return }
                                        StorageManager.updateSpeakerLabel(
                                            userID: userId,
                                            minutesID: minutesDisplayData.id,
                                            oldLabel: speaker,
                                            newLabel: newName
                                        ) { success in
                                            if success {
                                                PostHogSDK.shared.capture("speaker_label_changed")
                                            }
                                        }
                                    }
                                )
                            }
                            
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(group.transcriptEntries, id: \.start) { entry in
                                    if let searchQuery = searchQuery {
                                        let highlightedStrings = StorageManager.splitIntoHighlightedStrings(entry.text, query: searchQuery)
                                        highlightedText(highlightedStrings: highlightedStrings)
                                            .padding(.bottom, 4)
                                            .textSelection(.enabled)
                                            .contextMenu {
                                                Button(action: {
                                                    HapticManager.feedback(.action)
                                                    UIPasteboard.general.string = entry.text
                                                }) {
                                                    Label("Copy", systemImage: "doc.on.doc")
                                                }
                                            }
                                    } else {
                                        Text(entry.text)
                                            .padding(.bottom, 4)
                                            .textSelection(.enabled)
                                            .contextMenu {
                                                Button(action: {
                                                    HapticManager.feedback(.action)
                                                    UIPasteboard.general.string = entry.text
                                                }) {
                                                    Label("Copy", systemImage: "doc.on.doc")
                                                }
                                            }
                                    }
                                }
                            }
                        }
                        .padding(.bottom, 8)
                    }
                }
            }
            .padding(.vertical, 8)
            .padding(.bottom, 100)
        }
    }
    
    func highlightedText(highlightedStrings: [HighlightedString]) -> Text {
        var attributed = AttributedString()

        for part in highlightedStrings {
            var substring = AttributedString(part.string)
            if part.isHighlighted {
                substring.backgroundColor = .appHighlightBackground
            }
            attributed.append(substring)
        }
        
        return Text(attributed)
    }

}

struct SpeakerBadge: View {
    let speakerLabel: String
    let color: Color
    
    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 20, height: 20)
            .overlay {
                if speakerLabel.starts(with: "Speaker") {
                    Text(speakerLabel.filter { $0.isNumber })
                        .font(.callout)
                        .fontWeight(.medium)
                        .foregroundStyle(.white)
                } else {
                    Text(String(speakerLabel.prefix(1)))
                        .font(.callout)
                        .fontWeight(.medium)
                        .foregroundStyle(.white)
                }
            }
    }
}


#Preview {
//    let sampleTranscript = [
//        TranscriptEntry(speakerLabel: "Derrick", start: 0, end: 10, text: "Hi everyone, thanks for joining today's marketing meeting."),
//        TranscriptEntry(speakerLabel: "Sarah", start: 11, end: 20, text: "I wanted to discuss our Q2 campaign performance and plan for Q3."),
//        TranscriptEntry(speakerLabel: "Mike", start: 21, end: 30, text: "The social media engagement has been really strong this quarter."),
//        TranscriptEntry(speakerLabel: "Speaker 1", start: 31, end: 40, text: "Agreed, especially on Instagram. Our pet photos are getting great traction."),
//        TranscriptEntry(speakerLabel: "Speaker 2", start: 41, end: 50, text: "Let's double down on that strategy for Q3 and maybe explore TikTok as well.")
//    ]
//    
//    let singleSpeakerTranscript = [
//        TranscriptEntry(speakerLabel: "Sarah", start: 0, end: 10, text: "Hi everyone, thanks for joining today's marketing meeting."),
//        TranscriptEntry(speakerLabel: "Sarah", start: 11, end: 20, text: "I wanted to discuss our Q2 campaign performance and plan for Q3."),
//        TranscriptEntry(speakerLabel: "Sarah", start: 21, end: 30, text: "The social media engagement has been really strong this quarter."),
//        TranscriptEntry(speakerLabel: "Sarah", start: 31, end: 40, text: "Agreed, especially on Instagram. Our pet photos are getting great traction."),
//        TranscriptEntry(speakerLabel: "Sarah", start: 41, end: 50, text: "Let's double down on that strategy for Q3 and maybe explore TikTok as well.")
//    ]
//    
//    let noSpeakerTranscript = [
//        TranscriptEntry(speakerLabel: nil, start: 0, end: 10, text: "Hi everyone, thanks for joining today's marketing meeting."),
//        TranscriptEntry(speakerLabel: nil, start: 11, end: 20, text: "I wanted to discuss our Q2 campaign performance and plan for Q3."),
//        TranscriptEntry(speakerLabel: nil, start: 21, end: 30, text: "The social media engagement has been really strong this quarter."),
//        TranscriptEntry(speakerLabel: nil, start: 31, end: 40, text: "Agreed, especially on Instagram. Our pet photos are getting great traction."),
//        TranscriptEntry(speakerLabel: nil, start: 41, end: 50, text: "Let's double down on that strategy for Q3 and maybe explore TikTok as well.")
//    ]
    
    TranscriptView(minutesDisplayData: MinutesDisplayData(
        id: "12345",
        name: "Pets Marketing Meeting",
        emoji: "🫡",
        dateCreated: Date(),
        durationInSeconds: 60,
        minuteType: .audioRecording,
        additionalInstructions: "",
        youtubeLink: nil,
        isLinkEnabled: false
    ),
                   searchQuery: nil
    )
    .padding()
}
