//
//  MinutesObject.swift
//  minutes
//
//  Created by Declan Gessel2 on 6/11/24.
//

import Foundation

enum MinuteType: String, Codable {
    case audioRecording = "audioRecording"
    case uploadedFile = "uploadedFile"
    case youtubeVideo = "youtubeVideo"
}

enum ChatRole: String, Codable {
    case user = "user"
    case assistant = "assistant"
    case system = "system"
}

struct ChatMessage: Codable, Identifiable  {
    let id = UUID()
    let role: ChatRole
    let content: String
    
    enum CodingKeys: CodingKey {
        case role
        case content
    }

}

struct MinutesObject: Identifiable {
    let id: String
    let name: String
    let emoji: String
    let dateCreated: Date
    let durationInSeconds: Int
    let transcriptData: TranscriptData
    let notes: String
    let chatMessages: [ChatMessage]
    let minuteType: MinuteType
    let additionalInstructions: String?
    let youtubeLink: String?
    let triggerRunId: String?
    let isLinkEnabled: Bool
}

struct MinutesDisplayData: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let emoji: String
    let dateCreated: Date
    let durationInSeconds: Int
    var transcriptData: TranscriptData?
    var notes: String?
    let minuteType: MinuteType
    let additionalInstructions: String?
    let youtubeLink: String?
    let isLinkEnabled: Bool
    
    var summary: MinutesSummaryData {
        MinutesSummaryData(
            id: id,
            name: name,
            emoji: emoji,
            dateCreated: dateCreated,
            durationInSeconds: durationInSeconds,
            minuteType: minuteType,
            additionalInstructions: additionalInstructions,
            youtubeLink: youtubeLink,
            isLinkEnabled: isLinkEnabled
        )
    }
    
    enum CodingKeys: String, CodingKey {
        case id, name, emoji, dateCreated, durationInSeconds,
             transcriptData, notes, minuteType, additionalInstructions,
             youtubeLink, isLinkEnabled
    }
    
    init(id: String,
         name: String,
         emoji: String,
         dateCreated: Date,
         durationInSeconds: Int,
         transcriptData: TranscriptData? = nil,
         notes: String? = nil,
         minuteType: MinuteType,
         additionalInstructions: String? = nil,
         youtubeLink: String? = nil,
         isLinkEnabled: Bool) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.dateCreated = dateCreated
        self.durationInSeconds = durationInSeconds
        self.transcriptData = transcriptData
        self.notes = notes
        self.minuteType = minuteType
        self.additionalInstructions = additionalInstructions
        self.youtubeLink = youtubeLink
        self.isLinkEnabled = isLinkEnabled
    }
    
    init(from summary: MinutesSummaryData) {
        self.id = summary.id
        self.name = summary.name
        self.emoji = summary.emoji
        self.dateCreated = summary.dateCreated
        self.durationInSeconds = summary.durationInSeconds
        self.minuteType = summary.minuteType
        self.additionalInstructions = summary.additionalInstructions
        self.youtubeLink = summary.youtubeLink
        self.isLinkEnabled = summary.isLinkEnabled
        self.transcriptData = nil
        self.notes = nil
    }
    
    // MARK: - Codable
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        emoji = try container.decode(String.self, forKey: .emoji)
        
        // decode as timestamp
        let timestamp = try container.decode(Double.self, forKey: .dateCreated)
        dateCreated = Date(timeIntervalSince1970: timestamp)
        
        durationInSeconds = try container.decode(Int.self, forKey: .durationInSeconds)
        transcriptData = try container.decodeIfPresent(TranscriptData.self, forKey: .transcriptData)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
        minuteType = try container.decode(MinuteType.self, forKey: .minuteType)
        additionalInstructions = try container.decodeIfPresent(String.self, forKey: .additionalInstructions)
        youtubeLink = try container.decodeIfPresent(String.self, forKey: .youtubeLink)
        isLinkEnabled = try container.decode(Bool.self, forKey: .isLinkEnabled)
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(emoji, forKey: .emoji)
        
        // encode as timestamp
        try container.encode(dateCreated.timeIntervalSince1970, forKey: .dateCreated)
        
        try container.encode(durationInSeconds, forKey: .durationInSeconds)
        try container.encodeIfPresent(transcriptData, forKey: .transcriptData)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encode(minuteType, forKey: .minuteType)
        try container.encodeIfPresent(additionalInstructions, forKey: .additionalInstructions)
        try container.encodeIfPresent(youtubeLink, forKey: .youtubeLink)
        try container.encode(isLinkEnabled, forKey: .isLinkEnabled)
    }
}

struct MinutesSummaryData: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let emoji: String
    let dateCreated: Date
    let durationInSeconds: Int
    let minuteType: MinuteType
    let additionalInstructions: String?
    let youtubeLink: String?
    let isLinkEnabled: Bool
}

struct TranscriptEntry: Codable, Equatable, Hashable {
    var speakerLabel: String?
    var start: Double // in milliseconds
    var end: Double // in milliseconds
    var text: String
}

struct TranscriptData: Codable, Equatable, Hashable {
    
    var title: String
    
    var transcriptObj: [TranscriptEntry] {
        didSet {
            self.groupedTranscriptEntries = TranscriptData.groupTranscriptEntries(transcriptObj)
        }
    }
    var durationSeconds: Float
    
    private(set) var groupedTranscriptEntries: [GroupedTranscriptEntry] = []
    
    init(title: String, transcriptObj: [TranscriptEntry], durationSeconds: Float) {
        self.title = title
        self.transcriptObj = transcriptObj
        self.durationSeconds = durationSeconds
        self.groupedTranscriptEntries = TranscriptData.groupTranscriptEntries(transcriptObj)
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.title = try container.decode(String.self, forKey: .title)
        self.transcriptObj = try container.decode([TranscriptEntry].self, forKey: .transcriptObj)
        self.durationSeconds = try container.decode(Float.self, forKey: .durationSeconds)
        // Recompute groupedEntries after decoding
        self.groupedTranscriptEntries = TranscriptData.groupTranscriptEntries(transcriptObj)
    }
    
    // MARK: - Codable
    
    private enum CodingKeys: String, CodingKey {
        case title, transcriptObj, durationSeconds
        // groupedTranscriptEntries is excluded because it's created from the transcriptObj
    }
    
    // MARK: - Group transcript entries
    
    private static func groupTranscriptEntries(_ entries: [TranscriptEntry]) -> [GroupedTranscriptEntry] {
        var groups: [GroupedTranscriptEntry] = []
        var currentGroup: [TranscriptEntry] = []
        var currentSpeaker: String?
        
        for entry in entries {
            let shouldStartNewGroup = currentGroup.isEmpty || entry.speakerLabel != currentSpeaker
            
            if shouldStartNewGroup {
                if !currentGroup.isEmpty {
                    let group = GroupedTranscriptEntry(
                        speakerLabel: currentSpeaker,
                        startTime: currentGroup[0].start,
                        transcriptEntries: currentGroup
                    )
                    groups.append(group)
                }
                currentGroup = [entry]
                currentSpeaker = entry.speakerLabel
            } else {
                currentGroup.append(entry)
            }
        }
        
        if !currentGroup.isEmpty {
            let group = GroupedTranscriptEntry(
                speakerLabel: currentSpeaker,
                startTime: currentGroup[0].start,
                transcriptEntries: currentGroup
            )
            groups.append(group)
        }
        
        return groups
    }
}

struct GroupedTranscriptEntry: Identifiable, Hashable {
    let id = UUID()
    var speakerLabel: String?
    var startTime: Double
    var transcriptEntries: [TranscriptEntry]
    
    // Conformance to Hashable, using the `id` as the unique identifier
    static func == (lhs: GroupedTranscriptEntry, rhs: GroupedTranscriptEntry) -> Bool {
        return lhs.id == rhs.id
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct ResponseFromAPIGivingTranscript: Codable {
    let transcriptObj: [TranscriptEntry]
    let durationSeconds: Float
}

struct Tag: Identifiable, Hashable {
    let id: UUID
    let name: String
    let dateCreated: Date
    let idsOfMinutesObjects: [String]
    let order: Int
    
    static let maxNameLengthForStorage = 150
    static let maxDisplayLength = 30
    
    static func processTagName(_ name: String, existingTags: [Tag], currentTag: Tag? = nil) -> String? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Check if empty after trimming
        guard !trimmedName.isEmpty else { return nil }
        
        // Check length and truncate if needed
        let truncatedName = String(trimmedName.prefix(maxNameLengthForStorage))
        
        // Check for duplicates (case insensitive), excluding current tag if provided
        let isDuplicate = existingTags.contains { tag in
            tag.name.lowercased() == truncatedName.lowercased() &&
            (currentTag == nil || tag.id != currentTag?.id)
        }
        
        return isDuplicate ? nil : truncatedName
    }
    
    static func truncateForDisplay(_ name: String) -> String {
        if name.count <= maxDisplayLength {
            return name
        }
        return String(name.prefix(maxDisplayLength)) + "..."
    }
}


enum ProcessingStatus: String, Codable {
    case waitingForiOSApp = "Syncing to iPhone"
    case processing = "Processing Audio"
    case transcribing = "Transcribing"
    case identifyingSpeakers = "Identifying Speakers"
    case takingNotes = "Taking Notes"
    case finishingTouches = "Finishing Touches"
    
}
