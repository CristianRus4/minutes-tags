//
//  FeedbackBanner.swift
//  Minutes ai
//
//  Created by Derrick Cai on 8/13/24.
//

import SwiftUI

struct FeedbackBanner: View {
    @State var isShowingFeedbackSheet = false
    @State var showThumbs = true
    @State var minutesDisplayData: MinutesDisplayData?
    @State var minutesText: String?
    
    var body: some View {
        HStack {
            Text("How did we do?")
                .font(.headline)
            Spacer()
            if showThumbs {
                HStack (spacing: 25) {
                    Button {
                        HapticManager.feedback(.warning)
                        //request feedback
                        isShowingFeedbackSheet = true
                        showThumbs = false
                    } label: {
                        Text("👎")
                            .font(.title)
                            .padding(3)
                            .background {
                                ZStack {
                                    Ellipse()
                                        .fill(.red.opacity(0.15))
                                        .frame(width: 50, height: 50)
                                    Ellipse()
                                        .stroke(style: StrokeStyle(lineWidth: 2))
                                        .fill(.red)
                                        .frame(width: 50, height: 50)
                                }
                                
                            }
                    }
                    
                    Button {
                        HapticManager.feedback(.success)
                        //request feedback
                        requestReview()
                        showThumbs = false
                    } label: {
                        Text("👍")
                            .font(.title)
                            .padding(3)
                            .background {
                                ZStack {
                                    Ellipse()
                                        .fill(.green.opacity(0.15))
                                        .frame(width: 50, height: 50)
                                    Ellipse()
                                        .stroke(style: StrokeStyle(lineWidth: 2))
                                        .fill(.green)
                                        .frame(width: 50, height: 50)
                                }
                            }
                    }
                }
            } else {
                Button {
                    HapticManager.feedback(.action)
                    isShowingFeedbackSheet = true
                } label: {
                    Text("Give Feedback")
                        .padding(.horizontal)
                        .padding(.vertical, 5)
                        .foregroundStyle(.blue)
                        .background {
                            ZStack {
                                RoundedRectangle(cornerRadius: 25)
                                    .stroke(style: StrokeStyle())
                                    .fill(.blue)
                                RoundedRectangle(cornerRadius: 25)
                                    .fill(.white)
                            }
                        }
                }

            }
        }
        .padding()
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 10)
                .fill(.blue.opacity(0.05))
        }
        .sheet(isPresented: $isShowingFeedbackSheet) {
            GiveFeedbackSheet(minutesDisplayData: minutesDisplayData, minutesText: minutesText)
        }
    }
}

#Preview {
    FeedbackBanner()
        .padding()
}
