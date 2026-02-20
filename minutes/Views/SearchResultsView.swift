//
//  SearchResultsView.swift
//  minutes
//
//  Created by Brian Schachter on 4/4/25.
//

import SwiftUI
import PostHog

struct SearchResultsView: View {
    
    @ObservedObject private var authStore = AuthStore.shared
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var storageManager = StorageManager.shared
    
    let searchResults: [SearchResult]
    let searchQuery: String
    
    var body: some View {
        LazyVStack(spacing: 12) {
            ForEach(searchResults, id: \.id) { result in
                Button(action: {
                    //print("Tapped on \(result.name)")
                    HapticManager.feedback(.selection)
                    let navigateToMinutesInfo = NavigateToMinutesInfo(minutesID: result.minutesID, searchQuery: searchQuery)
                    self.navManager.path.append(navigateToMinutesInfo)
                    
                    PostHogSDK.shared.capture("search_result_tapped", properties: ["search_query": searchQuery])
                }) {
                    SearchResultRow(searchResult: result, searchQuery: searchQuery)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle()) // makes the entire area tappable
                }
                .buttonStyle(PressableCardStyle())
            }
        }
        .padding(.vertical)
    }
}

struct SearchResultRow: View {
    let searchResult: SearchResult
    let searchQuery: String
    
    @ObservedObject private var storageManager = StorageManager.shared

    var body: some View {
        VStack(alignment: .leading) {
                
                // Header – looks like the content of rows on home screen
                HStack {
                    VStack (alignment: .leading) {
                        HStack {
                            ZStack {
                                Circle()
                                    .fill(Color.blue.opacity(0.1))
                                    .frame(width: 45, height: 45)
                                Text(String(searchResult.emoji.prefix(1)))
                                    .font(.system(size: 18))
                            }
                            
                            VStack(alignment: .leading) {
                                if !searchResult.name.fullString.isEmpty {
                                    highlightedText(highlightedStrings: searchResult.name.highlightedStrings, imageString: nil)
                                        .font(.headline)
                                        .lineLimit(1)
                                } else {
                                    Text("Untitled")
                                        .font(.headline)
                                        .lineLimit(1)
                                }
                                HStack(spacing: 4) {
                                    HStack(spacing: 3) {
                                        Text(dateOrTime)
                                        
                                        // NOTE: only show duration if it's NOT a YouTube video with zero duration
                                        if (searchResult.minuteType == .youtubeVideo && searchResult.durationInSeconds == 0) == false {
                                            Text("•")
                                            
                                            Text(formattedDuration)
                                        }
                                    }
                                    .layoutPriority(1)
                                    
                                    if let tag = storageManager.tags.first(where: { $0.idsOfMinutesObjects.contains(searchResult.minutesID) }) {
                                        Text("•")
                                        Text(tag.name)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                    }
                                }
                                .foregroundStyle(.gray)
                                .font(.subheadline)
                                .lineLimit(1)
                            }
                            Spacer()
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                
                // Minutes Section
                if !searchResult.noteSnippets.isEmpty {
                    Divider()
                        .padding(.bottom, 5)
                    VStack(alignment: .leading, spacing: 8) {
                        // NOTE: this was the original approach, and it showed the full "sentence" or the first "line"... the problem is that some transcripts end up having one "sentence" that's like a billion characters long... which makes the search result insanely long.
                        highlightedText(highlightedStrings: searchResult.noteSnippets[0].highlightedStrings, imageString: "list.bullet")
                            .lineLimit(3) // note that we *might* be cutting off the actual highlighted part with this approach
                        
                        // non-ideal approach for roughly capping the snippet at 3 lines of text
//                        highlightedText(
//                            highlightedStrings: truncateToThreeLinesAroundFirstHighlight(from: searchResult.noteSnippets[0].highlightedStrings),
//                            imageString: "list.bullet"
//                        )
//                        .lineLimit(3)
                        
                        // NOTE: this code shows ALL the matches in full
                        //ForEach(highlightedMinutesSnippets.indices, id: \.self) { index in
                        //    highlightedMinutesSnippets[index]
                        //}
                        if searchResult.noteSnippets.count > 1 {
                            let numberOfMoreSummarySnippets = searchResult.noteSnippets.count - 1
                            Text("+ \(numberOfMoreSummarySnippets) more \(numberOfMoreSummarySnippets == 1 ? "match" : "matches")")
                                .foregroundStyle(.gray)
                                .font(.subheadline)
                        }
                    }
                }
                
                // Transcript Section
                if !searchResult.transcriptSnippets.isEmpty {
                    Divider()
                        .padding(.bottom, 5)
                    VStack(alignment: .leading, spacing: 8) {
                        // NOTE: this was the original approach, and it showed the full "sentence" or the first "line"... the problem is that some transcripts end up having one "sentence" that's like a billion characters long... which makes the search result insanely long.
                        highlightedText(highlightedStrings: searchResult.transcriptSnippets[0].highlightedStrings, imageString: "text.bubble")
                            .lineLimit(3) // note that we *might* be cutting off the actual highlighted part with this approach
                        
                        // non-ideal approach for roughly capping the snippet at 3 lines of text
//                        highlightedText(
//                            highlightedStrings: truncateToThreeLinesAroundFirstHighlight(from: searchResult.transcriptSnippets[0].highlightedStrings),
//                            imageString: "text.bubble"
//                        )
//                        .lineLimit(3)
                        
                        // NOTE: this code shows ALL the matches in full
                        //ForEach(highlightedTranscriptSnippets.indices, id: \.self) { index in
                        //     highlightedTranscriptSnippets[index]
                        //}
                        if searchResult.transcriptSnippets.count > 1 {
                            let numberOfMoreTranscriptSnippets = searchResult.transcriptSnippets.count - 1
                            Text("+ \(numberOfMoreTranscriptSnippets) more \(numberOfMoreTranscriptSnippets == 1 ? "match" : "matches")")
                                .foregroundStyle(.gray)
                                .font(.subheadline)
                        }
                    }
                }
        }
        .padding()
    }
    
    func highlightedText(highlightedStrings: [HighlightedString], imageString: String?) -> Text {
        var attributed = AttributedString()

        for part in highlightedStrings {
            var substring = AttributedString(part.string)
            if part.isHighlighted {
                substring.backgroundColor = .appHighlightBackground
            }
            attributed.append(substring)
        }
        
        if let imageString = imageString {
            return Text("\(Image(systemName: imageString)) ") + Text(attributed)
        } else {
            return Text(attributed)
        }
    }
    
    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        return formatter.string(from: searchResult.dateCreated)
    }

    private var formattedTime: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: searchResult.dateCreated)
    }

    private var formattedDuration: String {
        let duration = formatDuration(seconds: searchResult.durationInSeconds)
        let components = duration.split(separator: ":")
        guard components.count == 3 else { return duration }
        return "\(components[0]) min, \(components[1]) sec"
    }
    
    private var dateOrTime: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(searchResult.dateCreated) {
            return formattedTime
        } else {
            return formattedDate
        }
    }
    
    // NOTE: this is AI-generated code which roughly solves the issue of truncating to 3 lines and showing the first highlight in the middle... a proper solution would take lots of calculation of the screen and text size in order to actually display 3 lines of text while keeping the highlight in the middle
//    func truncateToThreeLinesAroundFirstHighlight(
//        from strings: [HighlightedString],
//        targetVisibleLength: Int = 240,  // Roughly 3 lines on most screens
//        contextPadding: Int = 60         // How much context around highlight
//    ) -> [HighlightedString] {
//        var fullText = ""
//        var parts: [(range: Range<String.Index>, isHighlighted: Bool)] = []
//
//        for part in strings {
//            let start = fullText.endIndex
//            fullText += part.string
//            let end = fullText.endIndex
//            parts.append((start..<end, part.isHighlighted))
//        }
//
//        guard let highlight = parts.first(where: { $0.isHighlighted }) else {
//            return strings
//        }
//
//        let highlightStart = highlight.range.lowerBound
//        let highlightOffset = fullText.distance(from: fullText.startIndex, to: highlightStart)
//
//        let sliceStartOffset = max(0, highlightOffset - contextPadding)
//        let sliceEndOffset = min(fullText.count, sliceStartOffset + targetVisibleLength)
//
//        let sliceStart = fullText.index(fullText.startIndex, offsetBy: sliceStartOffset)
//        let sliceEnd = fullText.index(fullText.startIndex, offsetBy: sliceEndOffset)
//        let visibleSlice = fullText[sliceStart..<sliceEnd]
//
//        // Now rebuild
//        var result: [HighlightedString] = []
//
//        for (range, isHighlighted) in parts {
//            if range.upperBound <= sliceStart || range.lowerBound >= sliceEnd {
//                continue
//            }
//
//            let start = max(range.lowerBound, sliceStart)
//            let end = min(range.upperBound, sliceEnd)
//
//            if start < end {
//                let text = String(fullText[start..<end])
//                result.append(HighlightedString(string: text, isHighlighted: isHighlighted))
//            }
//        }
//
//        // Add ellipsis if we trimmed
//        if sliceStartOffset > 0 {
//            result.insert(HighlightedString(string: "...", isHighlighted: false), at: 0)
//        }
//        if sliceEndOffset < fullText.count {
//            result.append(HighlightedString(string: "...", isHighlighted: false))
//        }
//
//        return result
//    }
}

struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color(UIColor.systemGray5) : Color.white)
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.gray.opacity(0.1), lineWidth: 1)
            )
            .shadow(color: Color.gray.opacity(0.1), radius: 2, x: 0, y: 2)
            .animation(.easeInOut(duration: 0.15), value: configuration.isPressed)
    }
}
