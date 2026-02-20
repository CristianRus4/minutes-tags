import SwiftUI

struct CreateTagSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var storageManager: StorageManager
    @FocusState private var isTextFieldFocused: Bool
    
    @State private var tagName = ""
    @State private var showError = false
    
    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                TextField("Tag name", text: $tagName)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .focused($isTextFieldFocused)
                    .padding(.horizontal)
                
                HStack {
                    Spacer()
                    Text("\(tagName.count)/\(Tag.maxNameLength)")
                        .font(.caption)
                        .foregroundColor(tagName.count > Tag.maxNameLength ? .red : .gray)
                        .padding(.trailing)
                }
                
                if showError {
                    Text("Tag name must be between 1 and \(Tag.maxNameLength) characters")
                        .font(.caption)
                        .foregroundColor(.red)
                        .padding(.horizontal)
                }
                
                Spacer()
            }
            .padding(.top)
            .navigationTitle("New Tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        let trimmedName = tagName.trimmingCharacters(in: .whitespacesAndNewlines)
                        if Tag.isValidName(trimmedName) {
                            storageManager.saveNewTagObjectToFirebase(
                                userID: Auth.auth().currentUser?.uid ?? "error",
                                uuidToSave: UUID().uuidString,
                                name: trimmedName,
                                dateCreated: Date(),
                                idsOfMinutesObjects: []
                            ) { _ in
                                PostHogSDK.shared.capture("tag_created", properties: ["tag_name": trimmedName])
                                dismiss()
                            }
                        } else {
                            HapticManager.notification(.error)
                            showError = true
                        }
                    }
                    .disabled(tagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || tagName.count > Tag.maxNameLength)
                }
            }
        }
        .onAppear {
            isTextFieldFocused = true
        }
    }
} 