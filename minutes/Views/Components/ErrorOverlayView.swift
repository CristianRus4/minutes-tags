//
//  ErrorOverlayView.swift
//  minutes
//
//  Created by Derrick Cai on 9/4/24.
//

import SwiftUI

struct ErrorOverlayView: View {
    
    @ObservedObject private var navManager = NavigationManager.shared
    
    @State var recordingErrorAlertMessage: String = "Unknown error"
    @State var showFeedbackSheet = false
    
    var body: some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    //confirm leave
                    navManager.path.removeLast()
                } label: {
                    Image(systemName: "xmark")
                        .padding()
                        .foregroundStyle(.gray)
                    
                }
            }
            Spacer()
            HStack {
                Spacer()
                VStack (spacing: 5) {
                    ZStack {
                        Circle()
                            .fill(Color.gray.opacity(0.1))
                            .frame(width: 60, height: 60)
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(.orange)
                            .padding(.bottom, 3)
                            
                    }
                    Text("Recording Error")
                        .fontWeight(.medium)
                        .padding(.top, 7)
                    Text("Please try again. Contact us if the issue persists.")
                        .font(.callout)
                        .foregroundStyle(.gray)
//                    Text(recordingErrorAlertMessage)
//                        .font(.caption)
//                        .foregroundStyle(.gray)
//                        .padding(.top)
                    Button {
                        HapticManager.feedback(.action)
                        showFeedbackSheet = true
                    } label: {
                        HStack {
                            Image(systemName: "envelope")
                            Text("Contact us")
                        }
                        .padding()
                    }
                }
                Spacer()
                
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, 20)
            .padding()
            
            Spacer()
            
            RoundWidePrimaryButton(title: "Dismiss", backgroundColor: .black) {
                HapticManager.feedback(.action)
                navManager.path.removeLast()
            }
            .padding(.horizontal)
            .padding(.bottom)
        }
        .background(.white)
        .sheet(isPresented: $showFeedbackSheet, content: {
            GiveFeedbackSheet(feedbackText: recordingErrorAlertMessage + "\n\n")
        })
    }
}

#Preview {
    ErrorOverlayView()
}
