//
//  GiveFeedbackSheet.swift
//  Minutes ai
//
//  Created by Derrick Cai on 8/12/24.
//
import SwiftUI
import FirebaseAuth
import FirebaseFirestore
import RevenueCat

struct GiveFeedbackSheet: View {
    @ObservedObject private var purchasesManager = PurchasesManager.shared
    
    @Environment(\.presentationMode) var presentationMode
    
    @State var feedbackText: String = ""
    @State var emailText: String = ""
    @State private var showAlert = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var dismissAfterAlert = false
    @State private var showSendAsTextAlert = false
    @State var minutesDisplayData: MinutesDisplayData?
    @State var minutesText: String?
    @FocusState private var isTextEditorFocused: Bool
    
    var userEmail: String? {
        Auth.auth().currentUser?.email
    }

    var body: some View {
        NavigationView {
            VStack(alignment: .leading) {
                TextEditor(text: $feedbackText)
                    .frame(height: 100)
                    .padding()
                    .background {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(.gray.opacity(0.3), style: StrokeStyle())
                    }
                    .padding(.top)
                    .focused($isTextEditorFocused)
                
                if let email = userEmail {
                    Text("Be as detailed as possible. We'll get back to you within 1 business day to: \(email)")
                        .font(.callout)
                        .foregroundStyle(.black)
                        .padding(.top, 5)
                } else {
                    Text("Be as detailed as possible. We'll get back to you within 1 business day to:")
                        .font(.callout)
                        .foregroundStyle(.black)
                        .padding(.top, 5)
                        .padding(.bottom, 10)
                    
                    ZStack(alignment: .leading) {
                        if emailText.isEmpty {
                            Text(verbatim: "you@example.com")
                                .foregroundColor(.gray)
                                .padding()
                        }
                        TextField("", text: $emailText)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .autocapitalization(.none)
                            .padding()
                    }
                    .background(RoundedRectangle(cornerRadius: 10).stroke(.gray.opacity(0.3)))
                }
                
                Spacer()
            }
            .padding(.horizontal)
            .navigationBarTitle("Feedback & Support", displayMode: .inline)
            .navigationBarItems(
                leading: Button("Cancel") {
                    HapticManager.feedback(.action)
                    presentationMode.wrappedValue.dismiss()
                },
                trailing: Button("Submit") {
                    if feedbackText.isEmpty {
                        HapticManager.feedback(.warning)
                        alertTitle = "Incomplete"
                        alertMessage = "Please enter a feedback message."
                        dismissAfterAlert = false
                        showAlert = true
                    } else if userEmail == nil && emailText.isValidEmail() == false {
                        HapticManager.feedback(.warning)
                        alertTitle = "Incomplete"
                        alertMessage = "Please enter a valid email address."
                        dismissAfterAlert = false
                        showAlert = true
                    } else {
                        HapticManager.feedback(.action, prepare: true)
                        submitFeedback()
                    }
                }
            )
            .onAppear {
                isTextEditorFocused = true
            }
            .alert(isPresented: $showAlert) {
                Alert(title: Text(alertTitle), message: Text(alertMessage), dismissButton: .default(Text("OK")) {
                    if dismissAfterAlert == true {
                        presentationMode.wrappedValue.dismiss()
                    }
                })
            }
        }
    }

    private func submitFeedback() {
        guard let user = Auth.auth().currentUser else {
            print("User not authenticated")
            return
        }
        
        let isUnlimited = purchasesManager.isUnlimited
        
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        
        let feedbackReport: [String: Any] = [
            "userEmail": userEmail ?? emailText,
            "userId": user.uid,
            "minutesId": minutesDisplayData?.id ?? "unknown_id",
            "timestamp": Timestamp(date: Date()),
            "isUnlimited": isUnlimited ?? false,
            "feedbackText": feedbackText,
            "minutesText": minutesText ?? "",
            "version" : version
        ]
        
        let db = Firestore.firestore()
        db.collection("feedback").addDocument(data: feedbackReport) { error in
            if let error = error {
                print("Error submitting feedback: \(error.localizedDescription)")
                alertTitle = "Error"
                alertMessage = "Failed to submit feedback. Please try again."
                dismissAfterAlert = false
                showAlert = true
                HapticManager.notification(.error)
            } else {
                print("Feedback submitted successfully")
                alertTitle = "Submitted!"
                alertMessage = "We'll get back to you within 1 business day to: " + (userEmail ?? emailText)
                dismissAfterAlert = true
                showAlert = true
                HapticManager.notification(.success)
            }
        }
    }
}

#Preview {
    GiveFeedbackSheet()
}
