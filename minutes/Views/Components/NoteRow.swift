import SwiftUI
import FirebaseAuth
import FirebaseFirestore

enum NoteType {
    case youtubeVideo
    case liveAudio
    case uploadedAudio
}

struct NoteRow: View {
    let id: String
    let title: String
    let emoji: String
    let date: Date
    let durationInSeconds: Int
    let minuteType: MinuteType
    let action: () -> Void
    var isSelectMode: Bool = false
    var isSelected: Bool = false
    var onSelectToggle: (() -> Void)? = nil
    
    @ObservedObject private var storageManager = StorageManager.shared
    
    @State private var isEditingName = false
    @State private var editedName = ""
    @State private var showDeleteConfirmation = false
    
    @State private var isEditingEmoji = false
    @State private var editedEmoji = ""
    @State private var isShowingTagSheet = false
    @State private var isShowingManageTagsSheet = false
    @State private var isShowingNewTagAlert = false
    @State private var newTagName = ""

    private var tagsForThisNote: [Tag] {
        storageManager.tags.filter { $0.idsOfMinutesObjects.contains(id) }
    }

    var body: some View {
        ZStack {
            HStack {
                VStack (alignment: .leading) {
                    HStack {
                        ZStack {
                            Circle()
                                .fill(Color.blue.opacity(0.1))
                                .frame(width: 45, height: 45)
                            Text(String(emoji.prefix(1)))
                                .font(.system(size: 18))
                        }
                        
                        VStack(alignment: .leading) {
                            Text(title.isEmpty ? "Untitled" : title)
                                .lineLimit(1)
                                .font(.headline)
                            HStack(spacing: 4) {
                                HStack(spacing: 3) {
                                    Text(dateOrTime)
                                    
                                    // NOTE: only show duration if it's NOT a YouTube video with zero duration
                                    if (minuteType == .youtubeVideo && durationInSeconds == 0) == false {
                                        Text("•")
                                        
                                        Text(formatDuration(seconds: durationInSeconds))
                                    }
                                }
                                .layoutPriority(1)
                                
                                if !tagsForThisNote.isEmpty {
                                    Text("•")
                                    if let first = tagsForThisNote.first {
                                        TruncatedTagName(tag: first)
                                        if tagsForThisNote.count > 1 {
                                            Text(", +\(tagsForThisNote.count - 1)")
                                        }
                                    }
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
            .padding(.trailing, 20)
            .padding()
            .background(Color.white)
            .onTapGesture {
                HapticManager.feedback(.selection)
                if isSelectMode, let onSelectToggle = onSelectToggle {
                    onSelectToggle()
                } else {
                    action()
                }
            }
            .cornerRadius(10)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.gray.opacity(0.1), lineWidth: 1)
            )
            .shadow(color: Color.gray.opacity(0.1), radius: 2, x: 0, y: 2)
            
            HStack {
                Spacer()
                VStack {
                    if isSelectMode {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22))
                            .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                            .frame(width: 20, height: 20)
                            .padding()
                    } else {
                        Menu {
                            Button {
                                HapticManager.feedback(.action)
                                editedName = title
                                isEditingName = true
                            } label: {
                                Text("Edit Name")
                                Image(systemName: "pencil")
                            }
                            
                            Button {
                                HapticManager.feedback(.action)
                                editedEmoji = emoji
                                isEditingEmoji = true
                            } label: {
                                Text("Edit Icon")
                                Image(systemName: "face.smiling")
                            }
                            
                            Button {
                                HapticManager.feedback(.action)
                                isShowingTagSheet = true
                            } label: {
                                Text(tagsForThisNote.isEmpty ? "Add Tag" : "Edit Tags")
                                Image(systemName: "tag")
                            }
                            
                            Button(role: .destructive) {
                                HapticManager.feedback(.warning)
                                showDeleteConfirmation = true
                            } label: {
                                Text("Delete")
                                Image(systemName: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .foregroundColor(.gray)
                                .frame(width: 20, height: 20)
                                .padding()
                        }
                        .allowsHitTesting(true)
                    }
                    
                    Spacer()
                }
            }
        }
        .contextMenu {
            Button {
                HapticManager.feedback(.action)
                editedName = title
                isEditingName = true
            } label: {
                Label("Edit Name", systemImage: "pencil")
            }
            
            Button {
                HapticManager.feedback(.action)
                editedEmoji = emoji
                isEditingEmoji = true
            } label: {
                Label("Edit Icon", systemImage: "face.smiling")
            }
            
            Button {
                HapticManager.feedback(.action)
                isShowingTagSheet = true
            } label: {
                Label(tagsForThisNote.isEmpty ? "Add Tag" : "Edit Tags", systemImage: "tag")
            }
            
            Button(role: .destructive) {
                HapticManager.feedback(.warning)
                showDeleteConfirmation = true
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .alert("Edit Name", isPresented: $isEditingName) {
            TextField("Name", text: $editedName)
            Button("Cancel", role: .cancel) {
                HapticManager.feedback(.action)
            }
            Button("Save") {
                HapticManager.feedback(.action)
                updateName(editedName)
            }
        } message: {
            Text("Enter a new name")
        }
        .alert("Edit Icon", isPresented: $isEditingEmoji) {
            TextField("Icon", text: $editedEmoji)
                .onChange(of: editedEmoji) { newValue in
                    if newValue.count > 1 {
                        editedEmoji = String(newValue.suffix(1))
                    }
                }
            Button("Cancel", role: .cancel) { }
            Button("Save") {
                updateEmoji(editedEmoji)
            }
        } message: {
            Text("Enter a new icon")
        }
        .alert("Confirm Deletion", isPresented: $showDeleteConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                deleteMinutesObject()
            }
        } message: {
            Text("Are you sure you want to delete this minute? This cannot be undone.")
        }
        
        .sheet(isPresented: $isShowingTagSheet) {
            NavigationView {
                List {
                    Section {
                        ForEach(storageManager.tags.sorted(by: { $0.name.lowercased() < $1.name.lowercased() })) { tag in
                            HStack {
                                Text(tag.name)
                                    .foregroundColor(.primary)
                                Spacer()
                                if tag.idsOfMinutesObjects.contains(id) {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.primary)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                HapticManager.feedback(.selection)
                                toggleTag(tag)
                            }
                        }
                        
                        if storageManager.tags.isEmpty {
                            Text("No tags created yet")
                                .foregroundColor(.gray)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .navigationTitle("Tags")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Manage Tags") {
                            HapticManager.feedback(.action)
                            isShowingManageTagsSheet = true
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Done") {
                            HapticManager.feedback(.action)
                            isShowingTagSheet = false
                        }
                    }
                    ToolbarItemGroup(placement: .bottomBar) {
                        Spacer()
                        Button("New Tag") {
                            HapticManager.feedback(.action)
                            isShowingNewTagAlert = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .id(id)
        }
        .sheet(isPresented: $isShowingManageTagsSheet) {
            ManageTagsSheet(
                selectedTag: .constant(nil),
                isArranging: .constant(false),
                onCreateTagTapped: {
                    isShowingManageTagsSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        isShowingNewTagAlert = true
                    }
                }
            )
        }
        .alert("Create New Tag", isPresented: $isShowingNewTagAlert) {
            TextField("Tag name", text: $newTagName)
            Button("Cancel", role: .cancel) {
                newTagName = ""
            }
            Button("Create", role: .none) {
                if let processedName = Tag.processTagName(newTagName, existingTags: storageManager.tags) {
                    let tagUserID = Auth.auth().currentUser?.uid ?? ""
                    storageManager.saveNewTagObjectToFirebase(
                        userID: tagUserID,
                        uuidToSave: UUID().uuidString,
                        name: processedName,
                        dateCreated: Date(),
                        idsOfMinutesObjects: []
                    ) { _ in
                        newTagName = ""
                    }
                }
            }
            .disabled(newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Enter a name for your new tag")
        }
    }

    private func updateName(_ newName: String) {
        if Auth.auth().currentUser == nil {
            storageManager.applyLocalMinutesName(minutesID: id, newName: newName)
            return
        }
        guard let userID = Auth.auth().currentUser?.uid else { return }
        
        let db = Firestore.firestore()
        let minutesRef = db.collection("users").document(userID).collection("minutes").document(id)
        
        minutesRef.updateData(["name": newName]) { error in
            if let error = error {
                print("Error updating document: \(error)")
            } else {
                print("Document successfully updated")
            }
        }
    }

    private func updateEmoji(_ newEmoji: String) {
        guard !newEmoji.isEmpty else { return }
        if Auth.auth().currentUser == nil {
            storageManager.applyLocalMinutesEmoji(minutesID: id, newEmoji: newEmoji)
            return
        }
        guard let userID = Auth.auth().currentUser?.uid else { return }
        
        let singleCharEmoji = String(newEmoji.prefix(1))
        
        let db = Firestore.firestore()
        let minutesRef = db.collection("users").document(userID).collection("minutes").document(id)
        
        minutesRef.updateData(["emoji": singleCharEmoji]) { error in
            if let error = error {
                print("Error updating document: \(error)")
            } else {
                print("Document successfully updated")
            }
        }
    }

    private func deleteMinutesObject() {
        StorageManager.deleteMinutesObjectFromFirebase(userID: Auth.auth().currentUser?.uid ?? "error", minutesID: id, minuteType: minuteType) { success in
            print("Successfully deleted")
        }
    }

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        return formatter.string(from: date)
    }

    private var formattedTime: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private var dateOrTime: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return formattedTime
        } else {
            return formattedDate
        }
    }

    private func toggleTag(_ tag: Tag) {
        var updatedIdsOfMinutesObjects = tag.idsOfMinutesObjects
        
        if updatedIdsOfMinutesObjects.contains(id) {
            // Remove minute from tag
            updatedIdsOfMinutesObjects.removeAll { $0 == id }
        } else {
            // Add minute to tag
            updatedIdsOfMinutesObjects.append(id)
        }
        
        let userID = Auth.auth().currentUser?.uid ?? ""
        storageManager.updateTagMinutesObjects(
            userID: userID,
            tagID: tag.id,
            newIDsOfMinutesObjects: updatedIdsOfMinutesObjects
        ) { _ in
            // Update completed
        }
    }
}

struct NoteRow_Previews: PreviewProvider {
    static var previews: some View {
        ScrollView {
            NoteRow(
                id: "12345",
                title: "Marketing meet",
                emoji: "❤️",
                date: Date(),
                durationInSeconds: 671,
                minuteType: .uploadedFile,
                action: { print("Note tapped") }
            )
        }
    }
}
