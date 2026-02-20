//
//  ChatView.swift
//  minutes
//
//  Created by Derrick Cai on 6/13/24.
//

import SwiftUI
import FirebaseAuth
import MarkdownUI
import UIKit
import PostHog

struct ChatView: View {
    let minutesDisplayData: MinutesDisplayData
    @Binding var chatMessages: [ChatMessage]
    @State var messageText: String = ""
    @State var isResponding = false
    @State private var scrollProxy: ScrollViewProxy?
    @State private var lastMessageId: String?
    @State private var scrollToBottom = false
    
    @State private var showingClearConfirmation = false
    
    private let suggestions = [
        ChatSuggestion(text: "List action items"),
        ChatSuggestion(text: "Draft follow-up email"),
        ChatSuggestion(text: "Summarize key points"),
    ]
    
    var body: some View {
        VStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(chatMessages, id: \.id) { message in
                            if message.role == .assistant {
                                AssistantMessageView(content: message.content, minutesName: minutesDisplayData.name)
                                    .id(message.id)
                            } else if message.role == .user {
                                UserMessageView(content: message.content)
                                    .id(message.id)
                            }
                        }
                        if isResponding {
                            TypingIndicator()
                        }
                        // Invisible spacer to scroll to
                        Color.clear.frame(height: 1).id("bottomID")
                    }
                    .padding(.bottom)
                }
                .onChange(of: scrollToBottom) { _ in
                    withAnimation {
                        proxy.scrollTo("bottomID", anchor: .bottom)
                    }
                }
            }
            
            // Add suggestions above the text input
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestions) { suggestion in
                        Button {
                            HapticManager.feedback(.selection)
                            messageText = suggestion.text

                            PostHogSDK.shared.capture("chat_suggestion_used", properties: ["suggestion_text": suggestion.text])

                            // Automatically send the message
                            sendMessage()
                        } label: {
                            Text(suggestion.text)
                                .font(.callout)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.gray.opacity(0.1))
                                )
                                .foregroundColor(Color.black.opacity(0.6)) // Using darker gray
                        }
                    }
                }
                .padding(.bottom, 8)
            }
            
            HStack {
                TextField("Message...", text: $messageText)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 20)
                    .background(Color.white)
                
                Button {
                    if chatMessages.count <= 1, messageText.isEmpty {
                        print("empty")
                    } else if !messageText.isEmpty {
                        sendMessage()
                    } else {
                        HapticManager.feedback(.warning)
                        showingClearConfirmation = true
                    }
                } label: {
                    if chatMessages.count <= 1, messageText.isEmpty {
                        Image(systemName: "arrow.up.circle")
                            .resizable()
                            .frame(width: 30, height: 30)
                            .padding(5)
                    } else if !messageText.isEmpty {
                        Image(systemName: "arrow.up.circle.fill")
                            .resizable()
                            .frame(width: 30, height: 30)
                            .padding(5)
                    } else {
                        HStack (spacing: 5) {
                            Image(systemName: "arrow.clockwise")
                            Text("Clear")
                                .font(.callout)
                        }
                        .frame(height: 30)
                        .padding(.horizontal, 10)
                        .background {
                            RoundedRectangle(cornerRadius: 25)
                                .stroke(style: StrokeStyle())
                                .foregroundStyle(.blue.opacity(0.8))
                            
                        }
                        .padding(5)
                        
                        
                    }
                    
                }
                .confirmationDialog(
                    "Clear chat history?",
                    isPresented: $showingClearConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Clear", role: .destructive) {
                        HapticManager.feedback(.warning)
                        chatMessages = [
                            ChatMessage(role: .assistant, content: "Hi! I'm here to assist you with your note: " + minutesDisplayData.name + ". How can I help?"),
                        ]
                        StorageManager.saveChatMessages(userID: Auth.auth().currentUser?.uid ?? "", minutesID: minutesDisplayData.id, chatMessages: chatMessages) { success in
                            if success {
                                print("Chat messages saved successfully")
                            } else {
                                print("Failed to save chat messages")
                            }
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Clearing your chat may improve response quality, especially when chat history is long. Make sure you save helpful answers elsewhere before clearing. Chat history is not saved after clearing.")
                }
                
            }
            .overlay(
                RoundedRectangle(cornerRadius: 25)
                    .stroke(Color.gray.opacity(0.3), lineWidth: 1)
            )
            .padding(.bottom, 10)
        }
        .scrollDismissesKeyboard(.immediately)
        .onAppear {
            if chatMessages.isEmpty {
                StorageManager.fetchMinutesChatMessages(userID: Auth.auth().currentUser?.uid ?? "error", minutesID: minutesDisplayData.id) { messages in
                    if messages == nil || messages?.isEmpty ?? true {
                        chatMessages = [
                            ChatMessage(role: .assistant, content: "Hi! I'm here to assist you with your note: " + minutesDisplayData.name + ". How can I help?"),
                        ]
                    } else {
                        chatMessages = messages ?? []
                    }
                    
                    scrollToBottom.toggle()
                    
                }
            } else {
                print("chatMessages not empty, not fetching from Firebase")
                scrollToBottom.toggle()
            }
        }
    }
    
    private func sendMessage() {
        guard let transcriptData = minutesDisplayData.transcriptData else {
            // TODO: log error for no transcript data
            return
        }
        HapticManager.feedback(.action, prepare: true)
        isResponding = true
        let newMessage = ChatMessage(role: .user, content: messageText)
        chatMessages.append(newMessage)
        scrollToBottom.toggle() // Trigger scroll
        
        let transcriptString = StorageManager.formatTranscript(transcriptObj: transcriptData.transcriptObj)
        APIManager.getChatResponseRoute(chatMessages: chatMessages, newMessage: messageText, transcriptString: transcriptString) { response in
            chatMessages.append(ChatMessage(role:.assistant, content: response))
            isResponding = false
            scrollToBottom.toggle() // Trigger scroll again after AI response
            
            // Save the updated chat messages to Firebase
            StorageManager.saveChatMessages(userID: Auth.auth().currentUser?.uid ?? "", minutesID: minutesDisplayData.id, chatMessages: chatMessages) { success in
                if success {
                    print("Chat messages saved successfully")
                } else {
                    print("Failed to save chat messages")
                }
            }
        }
        messageText = ""
    }
    
    struct AssistantMessageView: View {
        let content: String
        let minutesName: String
        @State private var showingMenu = false
        
        var body: some View {
            HStack(alignment: .top) {
                Circle()
                    .frame(width: 12, height: 12)
                    .foregroundStyle(.blue)
                    .padding(.top, 5)
                Markdown(content)
                    .textSelection(.enabled)
                
                Spacer()
            }
            .padding(.vertical, 10)
            .background {
                if showingMenu {
                    RoundedRectangle(cornerRadius: 10)
                        .foregroundStyle(.blue.opacity(0.1))
                        .shadow(radius: 4)
                }
            }
            .contextMenu {
                Button(action: {
                    HapticManager.feedback(.action)
                    UIPasteboard.general.string = content
                }) {
                    Label("Copy response", systemImage: "doc.on.doc")
                }
                
                Button(action: {
                    HapticManager.feedback(.action)
                    let activityVC = UIActivityViewController(
                        activityItems: [ChatActivityItemSource(content: content, minutesName: minutesName)],
                        applicationActivities: nil
                    )
                    if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                       let window = windowScene.windows.first,
                       let rootVC = window.rootViewController {
                        
                        // Set the sourceView and sourceRect for all devices
                        activityVC.popoverPresentationController?.sourceView = window
                        activityVC.popoverPresentationController?.sourceRect = CGRect(x: window.frame.width / 2, y: window.frame.height / 2, width: 0, height: 0)
                        activityVC.popoverPresentationController?.permittedArrowDirections = []
                        
                        rootVC.present(activityVC, animated: true)
                    }
                }) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
            .onTapGesture {
                withAnimation {
                    showingMenu = true
                }
            }
            .confirmationDialog("Message Options", isPresented: $showingMenu) {
                Button("Copy response") {
                    HapticManager.feedback(.action)
                    UIPasteboard.general.string = content
                }
                Button("Share") {
                    HapticManager.feedback(.action)
                    let activityVC = UIActivityViewController(
                        activityItems: [ChatActivityItemSource(content: content, minutesName: minutesName)],
                        applicationActivities: nil
                    )
                    if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                       let window = windowScene.windows.first,
                       let rootVC = window.rootViewController {
                        
                        // Set the sourceView and sourceRect for all devices
                        activityVC.popoverPresentationController?.sourceView = window
                        activityVC.popoverPresentationController?.sourceRect = CGRect(x: window.frame.width / 2, y: window.frame.height / 2, width: 0, height: 0)
                        activityVC.popoverPresentationController?.permittedArrowDirections = []
                        
                        rootVC.present(activityVC, animated: true)
                    }
                }
            }
        }
    }
    
    class ChatActivityItemSource: NSObject, UIActivityItemSource {
        let content: String
        let minutesName: String
        
        init(content: String, minutesName: String) {
            self.content = content
            self.minutesName = minutesName
            super.init()
        }
        
        func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
            return content
        }
        
        func activityViewController(_ activityViewController: UIActivityViewController, itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
            let source = ShareView.SubjectAndBodyActivityItemSource(
                subject: "Minutes AI Chat",
                content: content,
                title: minutesName,
                date: Date().formatted(),
                isMarkdown: true
            )
            
            return source.activityViewController(activityViewController, itemForActivityType: activityType)
        }
    }
    
    struct UserMessageView: View {
        let content: String
        @State private var showingMenu = false
        
        var body: some View {
            HStack {
                Spacer()
                Text(content)
                    .multilineTextAlignment(.leading)
                    .padding()
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(showingMenu ? Color.blue.opacity(0.1) : Color.gray.opacity(0.1))
                    )
                    .contextMenu {
                        Button(action: {
                            HapticManager.feedback(.action)
                            UIPasteboard.general.string = content
                        }) {
                            Label("Copy message", systemImage: "doc.on.doc")
                        }
                    }
                    .onTapGesture {
                        showingMenu = true
                    }
                    .confirmationDialog("Message Options", isPresented: $showingMenu) {
                        Button("Copy message") {
                            HapticManager.feedback(.action)
                            UIPasteboard.general.string = content
                        }
                    }
            }
            
        }
    }
    
    struct TypingIndicator: View {
        @State private var isAnimating = false
        
        var body: some View {
            HStack(alignment: .center) {
                Circle()
                    .frame(width: 12, height: 12)
                    .foregroundStyle(.blue)
                    .scaleEffect(isAnimating ? 1.0 : 0.7)
                    .animation(
                        Animation
                            .easeInOut(duration: 0.5)
                            .repeatForever(autoreverses: true),
                        value: isAnimating
                    )
                Text("Minutes AI is typing...")
                    .foregroundStyle(.blue)
                Spacer()
            }
            .onAppear {
                isAnimating = true
            }
        }
    }
    
}

struct ChatSuggestion: Identifiable {
    let id = UUID()
    let text: String
}

#Preview {
    ChatView(minutesDisplayData: MinutesDisplayData(id: "12345", name: "Pets Marketing Meeting", emoji: "🫡", dateCreated: Date(), durationInSeconds: 60, minuteType: .audioRecording, additionalInstructions: "", youtubeLink: nil, isLinkEnabled: false), chatMessages: .constant([
        ChatMessage(role: .assistant, content: "Hello! I'm here to help with your Pets Marketing Meeting. What would you like to discuss?"),
//        ChatMessage(role: .user, content: "Can you summarize the main points from our meeting?"),
//        ChatMessage(role: .assistant, content: "Certainly! Here's a summary of the main points from your Pets Marketing Meeting:\n\n1. New product launch: 'Pawsome Treats' line\n2. Social media campaign ideas for National Pet Day\n3. Budget allocation for Q3 advertising\n4. Partnership opportunities with local pet shelters\n5. Customer feedback on recent 'Fetch & Play' toy series"),
//        ChatMessage(role: .user, content: "Great summary! What were the key decisions made about the 'Pawsome Treats' launch?"),
//        ChatMessage(role: .assistant, content: "Regarding the 'Pawsome Treats' launch, the following key decisions were made:\n\n1. Launch date set for September 1st\n2. Initial flavors: Chicken, Beef, and Vegan option\n3. Eco-friendly packaging to be used\n4. Influencer partnerships to be finalized by end of month\n5. In-store sampling events planned for major pet store chains")
    ]))
    .padding()
}
