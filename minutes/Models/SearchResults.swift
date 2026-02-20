//
//  SearchResults.swift
//  minutes
//
//  Created by Brian Schachter on 4/4/25.
//

import Foundation

struct HighlightedString {
    let string: String
    let isHighlighted: Bool
}

struct SearchResultName {
    let fullString: String
    let highlightedStrings: [HighlightedString]
}

struct NoteSnippet {
    let fullString: String
    let highlightedStrings: [HighlightedString]
}

struct TranscriptSnippet {
    let fullString: String
    let speakerLabel: String?
    let highlightedStrings: [HighlightedString]
}

struct SearchResult: Identifiable {
    let id = UUID()
    let minutesID: String // Corresponds to the MinutesDisplayData object's id

    let name: SearchResultName
    let emoji: String
    let dateCreated: Date
    let durationInSeconds: Int
    let minuteType: MinuteType
    let isLinkEnabled: Bool

    let nameMatches: Bool // True if the search query matches the name
    
    let emojiMatches: Bool // True if the search query contains the emoji of this Minutes object
    
    let noteSnippets: [NoteSnippet] // Relevant excerpts from notes that match the query
    let transcriptSnippets: [TranscriptSnippet] // Matched transcript excerpts with speaker labels
    
    // NOTE: for now we are not supporting search for speakers
    let matchingSpeakers: [GroupedTranscriptEntry] // Speakers that match the search query
}
