//
//  ChangeSpeakerLabelSheet.swift
//  minutes
//
//  Created by Declan Gessel on 11/14/24.
//

import SwiftUI

struct ChangeSpeakerLabelSheet: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var colorScheme
    @FocusState private var isTextFieldFocused: Bool
    @State private var newName: String = ""
    
    let oldLabel: String
    let onConfirm: (String) -> Void
    
    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 24) {                
                // New name input
                VStack(alignment: .leading, spacing: 4) {
                    Text("New Name")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    
                    TextField("Enter new name", text: $newName)
                        .textFieldStyle(.plain)
                        .focused($isTextFieldFocused)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(colorScheme == .dark ? Color(.systemGray6) : Color(.systemGray6))
                        )
                }
                
                Spacer()
            }
            .padding()
            .navigationTitle("Rename Speaker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if !newName.isEmpty {
                            onConfirm(newName)
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(newName.isEmpty)
                }
            }
        }
        .presentationDetents([.height(280)])
        .onAppear {
            isTextFieldFocused = true
        }
    }
}

#Preview {
    ChangeSpeakerLabelSheet(oldLabel: "Old Name", onConfirm: { newName in
        // Handle the update
    })
}
