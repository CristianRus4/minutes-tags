import SwiftUI
import Firebase
import FirebaseAuth
import PostHog

// Smart tag: computed from note metadata (date, type, language).
struct SmartTagItem: Identifiable {
    let id: String
    let name: String
    let count: Int
    let category: SmartTagCategory
}

enum SmartTagCategory {
    case date
    case type
    case language
}

struct ManageTagsSheet: View {
    @ObservedObject private var storageManager = StorageManager.shared
    
    @Environment(\.presentationMode) var presentationMode
    @Binding var selectedTag: Tag?
    @Binding var isArranging: Bool
    let onCreateTagTapped: () -> Void
    
    @State private var showDeleteTagAlert = false
    @State private var showRenameTagAlert = false
    @State private var tagToDelete: Tag?
    @State private var tagToRename: Tag?
    @State private var newTagName = ""
    @State private var isReordering = false
    @State private var tagToEdit: Tag?
    @State private var isShowingEditTagSheet = false
    
    private var smartTags: [SmartTagItem] {
        let notes = storageManager.minutesDisplayDataList
        let calendar = Calendar.current
        let now = Date()
        var items: [SmartTagItem] = []
        
        // By date: Yesterday, This week, Last week
        let yesterdayStart = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -1, to: now)!)
        let yesterdayEnd = calendar.date(byAdding: .day, value: 1, to: yesterdayStart)!
        let yesterdayCount = notes.filter { $0.dateCreated >= yesterdayStart && $0.dateCreated < yesterdayEnd }.count
        if yesterdayCount > 0 {
            items.append(SmartTagItem(id: "date_yesterday", name: "Yesterday", count: yesterdayCount, category: .date))
        }
        
        let thisWeekStart = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now))!
        let thisWeekEnd = calendar.date(byAdding: .weekOfYear, value: 1, to: thisWeekStart)!
        let thisWeekCount = notes.filter { $0.dateCreated >= thisWeekStart && $0.dateCreated < thisWeekEnd }.count
        if thisWeekCount > 0 {
            items.append(SmartTagItem(id: "date_this_week", name: "This week", count: thisWeekCount, category: .date))
        }
        
        let lastWeekStart = calendar.date(byAdding: .weekOfYear, value: -1, to: thisWeekStart)!
        let lastWeekCount = notes.filter { $0.dateCreated >= lastWeekStart && $0.dateCreated < thisWeekStart }.count
        if lastWeekCount > 0 {
            items.append(SmartTagItem(id: "date_last_week", name: "Last week", count: lastWeekCount, category: .date))
        }
        // Previous 5 days from yesterday (2–6 days ago), labeled by weekday name
        let weekdayFormatter = DateFormatter()
        weekdayFormatter.dateFormat = "EEEE"
        for daysAgo in 2...6 {
            guard let dayStart = calendar.date(byAdding: .day, value: -daysAgo, to: now).map({ calendar.startOfDay(for: $0) }),
                  let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { continue }
            let count = notes.filter { $0.dateCreated >= dayStart && $0.dateCreated < dayEnd }.count
            if count > 0 {
                let dayName = weekdayFormatter.string(from: dayStart)
                items.append(SmartTagItem(id: "date_\(daysAgo)_days_ago", name: dayName, count: count, category: .date))
            }
        }
        
        // By type: Recording, File, YouTube
        let recordingCount = notes.filter { $0.minuteType == .audioRecording }.count
        if recordingCount > 0 {
            items.append(SmartTagItem(id: "type_recording", name: "Recording", count: recordingCount, category: .type))
        }
        let fileCount = notes.filter { $0.minuteType == .uploadedFile }.count
        if fileCount > 0 {
            items.append(SmartTagItem(id: "type_file", name: "File", count: fileCount, category: .type))
        }
        let youtubeCount = notes.filter { $0.minuteType == .youtubeVideo }.count
        if youtubeCount > 0 {
            items.append(SmartTagItem(id: "type_youtube", name: "YouTube", count: youtubeCount, category: .type))
        }
        
        // By language (inferred from note id for samples: sample-es-*, sample-fr-*, sample-* -> en)
        let languageCodeToName: [String: String] = ["en": "English", "es": "Spanish", "fr": "French"]
        for (code, name) in languageCodeToName.sorted(by: { $0.key < $1.key }) {
            let count = notes.filter { Self.inferredLanguageCode(forMinuteId: $0.id) == code }.count
            if count > 0 {
                items.append(SmartTagItem(id: "language_\(code)", name: name, count: count, category: .language))
            }
        }
        
        return items
    }
    
    private static func inferredLanguageCode(forMinuteId minuteId: String) -> String? {
        if minuteId.hasPrefix("sample-es-") { return "es" }
        if minuteId.hasPrefix("sample-fr-") { return "fr" }
        if minuteId.hasPrefix("sample-") { return "en" }
        return nil
    }
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                List {
                    // Smart tags section (hidden for now; used elsewhere for filtering)
                    if false, !smartTags.isEmpty {
                        Section {
                            ForEach(smartTags) { smartTag in
                                smartTagRow(smartTag)
                            }
                        } header: {
                            Text("Smart tags")
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundColor(.secondary)
                        }
                        .listRowBackground(Color(.secondarySystemGroupedBackground))
                    }
                    
                    // User tags section (no header)
                    Section {
                        if storageManager.tags.isEmpty {
                            VStack(spacing: 8) {
                                Text("No tags yet")
                                    .font(.subheadline)
                                    .foregroundColor(.gray)
                                Text("Create your first tag to organize your minutes")
                                    .font(.caption)
                                    .foregroundColor(.gray)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                            .listRowBackground(Color.clear)
                        } else {
                            ForEach(storageManager.tags) { tag in
                                userTagRow(tag: tag)
                                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                        Button {
                                            HapticManager.feedback(.action)
                                            tagToRename = tag
                                            newTagName = tag.name
                                            showRenameTagAlert = true
                                        } label: {
                                            Label("Rename", systemImage: "pencil")
                                        }
                                        .tint(.accentColor)
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            HapticManager.feedback(.warning)
                                            tagToDelete = tag
                                            showDeleteTagAlert = true
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                            }
                            .onMove(perform: { from, to in
                                let userID = Auth.auth().currentUser?.uid ?? ""
                                guard !isReordering, let fromIndex = from.first else { return }
                                isReordering = true
                                let tag = storageManager.tags[fromIndex]
                                let safeToIndex = min(to, storageManager.tags.count - 1)
                                
                                PostHogSDK.shared.capture("tags_reordered", properties: [
                                    "tag_name": tag.name,
                                    "from_index": fromIndex,
                                    "to_index": safeToIndex
                                ])
                                
                                storageManager.updateTagOrder(
                                    userID: userID,
                                    tagID: tag.id,
                                    newOrder: safeToIndex
                                ) { _ in
                                    isReordering = false
                                    HapticManager.feedback(.action)
                                }
                            })
                            .moveDisabled(!isArranging)
                        }
                    }
                }
                .environment(\.editMode, .constant(isArranging ? .active : .inactive))
            }
            .navigationTitle(isArranging ? "Arrange Tags" : "Manage Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        HapticManager.feedback(.action)
                        if isArranging {
                            isArranging = false
                        } else {
                            presentationMode.wrappedValue.dismiss()
                        }
                    } label: {
                        Image(systemName: "checkmark")
                    }
                }
                
                ToolbarItemGroup(placement: .bottomBar) {
                    if !storageManager.tags.isEmpty {
                        Button(isArranging ? "Finish" : "Arrange") {
                            HapticManager.feedback(.action)
                            isArranging.toggle()
                        }
                    }
                    Spacer()
                    Button("New Tag") {
                        HapticManager.feedback(.action)
                        onCreateTagTapped()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .alert("Delete Tag?", isPresented: $showDeleteTagAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                if let tag = tagToDelete {
                    let userID = Auth.auth().currentUser?.uid ?? ""
                    storageManager.deleteTag(
                        userID: userID,
                        tagID: tag.id,
                        newIDsOfMinutesObjects: []
                    ) { success in
                        if success {
                            if selectedTag?.id == tag.id {
                                selectedTag = nil
                            }
                            HapticManager.notification(.success)
                        } else {
                            HapticManager.notification(.error)
                        }
                    }
                }
            }
        } message: {
            Text("Are you sure you want to delete this tag? This action cannot be undone, but does not delete the notes associated with the tag.")
        }
        .alert("Rename Tag", isPresented: $showRenameTagAlert) {
            TextField("Tag name", text: $newTagName)
            Button("Cancel", role: .cancel) { }
            Button("Save") {
                if let tag = tagToRename,
                   let processedName = Tag.processTagName(newTagName, existingTags: storageManager.tags, currentTag: tag) {
                    let uid = Auth.auth().currentUser?.uid ?? ""
                    storageManager.updateTagName(
                        userID: uid,
                        tagID: tag.id,
                        newName: processedName
                    ) { _ in
                        tagToRename = nil
                        newTagName = ""
                        HapticManager.notification(.success)
                    }
                } else {
                    HapticManager.notification(.error)
                }
            }
            .tint(.accentColor)
        } message: {
            Text("Enter a new name for this tag")
        }
        .sheet(isPresented: $isShowingEditTagSheet) {
            CreateTagAndTagNotesSheet(
                storageManager: storageManager,
                isPresented: $isShowingEditTagSheet,
                existingTag: tagToEdit
            )
        }
    }
    
    private func smartTagRow(_ smartTag: SmartTagItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: smartTagIcon(smartTag.category))
                .font(.system(size: 14))
                .foregroundColor(.secondary)
                .frame(width: 22, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(smartTag.name)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)
                Text("\(smartTag.count) note\(smartTag.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundColor(Color(.tertiaryLabel))
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }
    
    private func smartTagIcon(_ category: SmartTagCategory) -> String {
        switch category {
        case .date: return "calendar"
        case .type: return "document"
        case .language: return "globe"
        }
    }
    
    private func userTagRow(tag: Tag) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tag.name)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .opacity(isReordering ? 0.75 : 1)
                Text("\(tag.idsOfMinutesObjects.count) note\(tag.idsOfMinutesObjects.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            if !isArranging {
                Menu {
                    Button {
                        HapticManager.feedback(.action)
                        tagToRename = tag
                        newTagName = tag.name
                        showRenameTagAlert = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        HapticManager.feedback(.warning)
                        tagToDelete = tag
                        showDeleteTagAlert = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isArranging else { return }
            HapticManager.feedback(.action)
            tagToEdit = tag
            isShowingEditTagSheet = true
        }
        .contextMenu {
            Button {
                HapticManager.feedback(.action)
                tagToRename = tag
                newTagName = tag.name
                showRenameTagAlert = true
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button(role: .destructive) {
                HapticManager.feedback(.warning)
                tagToDelete = tag
                showDeleteTagAlert = true
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

#Preview {
    Text("hello world")
        .sheet(isPresented: .constant(true)) {
            ManageTagsSheet(selectedTag: .constant(nil), isArranging: .constant(false)) {
                // Placeholder for onCreateTagTapped
            }

        }
} 
