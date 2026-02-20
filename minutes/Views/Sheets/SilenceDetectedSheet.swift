//
//  SilenceDetectedSheet.swift
//  minutes
//
//  Created by Derrick Cai on 9/5/24.
//

import SwiftUI

struct SilenceDetectedSheet: View {
    @Binding var isPresented: Bool
    @State var isRecording: Bool
    
    var body: some View {
        VStack {
            Spacer()
            VStack (spacing: 5) {
                ZStack {
                    Circle()
                        .fill(Color.gray.opacity(0.1))
                        .frame(width: 60, height: 60)
                    Image(systemName: "mic.slash.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(.orange)
                        .padding(.bottom, 3)
                        
                }
                
                Text(isRecording ? "Silence detected" : "Recording is paused. End it?")
                    .fontWeight(.medium)
                    .padding(.top, 7)
                Text(isRecording ? "Minutes AI detected a period of silence. If this isn't expected, make sure nothing is interfering with your device's microphone." : "Your recording is paused but hasn't been saved yet. Tap 'Transcribe & Summarize' when you're finished to create notes." )
                    .font(.callout)
                    .foregroundStyle(.gray)
//                    Text(recordingErrorAlertMessage)
//                        .font(.caption)
//                        .foregroundStyle(.gray)
//                        .padding(.top)
                Button {
                    isPresented = false
                } label: {
                    HStack {
                        Image(systemName: "chevron.down")
                        Text("Dismiss")
                    }
                    .padding(.top)
                }
            }
            .padding(.vertical)
            .padding(.horizontal)
            .multilineTextAlignment(.center)
            Spacer()
        }
    }
}

struct SheetPreviewView: View {
    @State var isSheetPresented = true
    
    var body: some View {
        Text("Hello World")
            .sheet(isPresented: $isSheetPresented) {
                SilenceDetectedSheet(isPresented: $isSheetPresented, isRecording: false)
                    .presentationDetents([.fraction(0.35)])
            }
    }
}

#Preview {
    SheetPreviewView()
}
