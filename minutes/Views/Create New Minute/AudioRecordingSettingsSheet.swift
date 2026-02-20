//
//  audioRecordingSettingsSheet.swift
//  minutes
//
//  Created by Derrick Cai on 8/18/24.
//

import SwiftUI
import PostHog

struct AudioRecordingSettingsSheet: View {
    @Binding var isPresented: Bool
    @Binding var recordingDescription: String
    @Binding var recordingKeywordString: String
    @Binding var selectedTranscriptLanguageOption: LanguageOption
    @Binding var selectedOutputLanguageOption: LanguageOption
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("What are you recording?")
                        .font(.subheadline)
                        .bold()
                    
                    Text("This will improve the accuracy and quality of the transcription and notes.")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                    
                    TextField("A marketing strategy meeting...", text: $recordingDescription,  axis: .vertical)
                        .padding()
                        .background(Color(UIColor.systemGray6))
                        .cornerRadius(8)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                    
                    Text("Keywords")
                        .font(.subheadline)
                        .foregroundColor(.black)
                        .bold()
                        .padding(.top, 10)
                    Text("Specify uncommon acronyms, names, or terms to listen for. Separate with commas.")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                    
                    TextField("KPI, Cache, JSON", text: $recordingKeywordString,  axis: .vertical)
                    //                        .frame(height: 100, alignment: .top)
                        .padding()
                        .background(Color(UIColor.systemGray6))
                        .cornerRadius(8)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                    
                    Divider()
                        .padding(.top)
                    
                    Text("Audio Language")
                        .font(.subheadline)
                        .foregroundColor(.black)
                        .bold()
                        .padding(.top, 10)
                    
                    Picker("Select Audio Language", selection: $selectedTranscriptLanguageOption) {
                        ForEach(languageOptions) { option in
                            Text(option.languageName).tag(option)
                        }
                    }
                    .pickerStyle(MenuPickerStyle())
                    .onChange(of: selectedTranscriptLanguageOption) { newValue in
                        HapticManager.feedback(.selection)
                        if let encoded = try? JSONEncoder().encode(newValue) {
                            UserDefaults.standard.set(encoded, forKey: "selectedTranscriptLanguageOption")
                            PostHogSDK.shared.capture("audio_language_changed")
                        }
                    }
                    
                    Text("Summary Language")
                        .font(.subheadline)
                        .foregroundColor(.black)
                        .bold()
                        .padding(.top, 10)
                    
                    Picker("Select Summary Language", selection: $selectedOutputLanguageOption) {
                        ForEach(languageOptions) { option in
                            Text(option.languageName).tag(option)
                        }
                    }
                    .pickerStyle(MenuPickerStyle())
                    .onChange(of: selectedOutputLanguageOption) { newValue in
                        HapticManager.feedback(.selection)
                        if let encoded = try? JSONEncoder().encode(newValue) {
                            UserDefaults.standard.set(encoded, forKey: "selectedOutputLanguageOption")
                            PostHogSDK.shared.capture("summary_language_changed")
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Prompt & Language")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        HapticManager.feedback(.action)
                        isPresented = false // Dismiss the sheet
                    } label: {
                        Text("Done")
                    }
                }
            }
        }
    }
}

#Preview {
    NavigationStack { Text("hello") }
        .sheet(isPresented: .constant(true)) {
            NavigationView {
                AudioRecordingSettingsSheet(isPresented: .constant(true), recordingDescription: .constant(""), recordingKeywordString: .constant(""), selectedTranscriptLanguageOption: .constant(LanguageOption(languageCode: "en", languageName: "English")), selectedOutputLanguageOption: .constant(LanguageOption(languageCode: "en", languageName: "English")))
            }
        }
}
