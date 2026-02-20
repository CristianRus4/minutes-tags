//
//  LoadingView.swift
//  minutes
//
//  Created by Derrick Cai on 11/15/24.
//

import SwiftUI

let orderedLoadingRows: [ProcessingStatus] = [
    .processing,
    .transcribing,
    .identifyingSpeakers,
    .takingNotes,
    .finishingTouches
]

extension ProcessingStatus {
    enum ProgressCurve {
        case linear
        case slow  // starts slow, gets faster
        case fast  // starts fast, slows down
        
        func progress(elapsed: Double, duration: Double) -> Double {
            let x = min(max(elapsed / duration, 0), 1)
            switch self {
            case .linear:
                return x
            case .slow:
                return x * x  // quadratic growth
            case .fast:
                return sqrt(x)  // square root growth
            }
        }
    }
    
    func calculateProgress(elapsedSeconds: Double, estimatedSeconds: Double) -> Double {
        
        // Static durations
        let processingDuration = 5.0
        let finishingTouchesDuration = 10.0
        
        // Dynamic durations based on estimated time
        let transcribingDuration = estimatedSeconds * 0.4
        let speakersDuration = estimatedSeconds * 0.2
        let notesDuration = estimatedSeconds * 0.4
        
        // Use deterministic curves based on the status
        let curve: ProgressCurve = switch self {
        case .waitingForiOSApp: .fast
        case .processing: .fast
        case .transcribing: .linear
        case .identifyingSpeakers: .linear
        case .takingNotes: .linear
        case .finishingTouches: .slow
        }
        
        switch self {
        case .waitingForiOSApp:
            return curve.progress(elapsed: elapsedSeconds, duration: processingDuration)
        case .processing:
            return curve.progress(elapsed: elapsedSeconds, duration: processingDuration)
        case .transcribing:
            return curve.progress(elapsed: elapsedSeconds, duration: transcribingDuration)
        case .identifyingSpeakers:
            return curve.progress(elapsed: elapsedSeconds, duration: speakersDuration)
        case .takingNotes:
            return curve.progress(elapsed: elapsedSeconds, duration: notesDuration)
        case .finishingTouches:
            return curve.progress(elapsed: elapsedSeconds, duration: finishingTouchesDuration)
        }
    }
}

extension AnyTransition {
    static var bouncy: AnyTransition {
        .modifier(
            active: ScaleBouncyModifier(scale: 0.5),
            identity: ScaleBouncyModifier(scale: 1)
        )
    }
}

struct ScaleBouncyModifier: ViewModifier {
    let scale: CGFloat
    
    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .animation(.spring(response: 0.4, dampingFraction: 0.6), value: scale)
    }
}

struct LoadingView: View {
    let processingStatus: ProcessingStatus
    let audioSeconds: Float?
    var uploadProgress: Double? = nil

    @State private var rotationAngle: Double = 0
    
    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 20) {
                ForEach(orderedLoadingRows, id: \.self) { row in
                    StatusRow(
                        status: row,
                        title: row.rawValue,
                        currentStatus: processingStatus,
                        audioSeconds: audioSeconds,
                        uploadProgress: row == .processing ? uploadProgress : nil
                    )
                }
            }
            .padding(25)
            .background {
                RoundedRectangle(cornerRadius: 20)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.15), radius: 4, x:2, y:2)
                    
            }
            
            Text("For longer recordings, this might take a minute or two. Don't leave the page.")
                .font(.callout)
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)
//                .padding(.horizontal)
            
//            //Testing button to show animation
//            Button("Next status") {
//                //wrap if last row
//                if orderedLoadingRows.firstIndex(of: processingStatus)! == orderedLoadingRows.count - 1 {
//                    processingStatus = .processing
//                    return
//                }
//                processingStatus = orderedLoadingRows[orderedLoadingRows.firstIndex(of: processingStatus)! + 1]
//                
//            }
        }
    }
}

struct StatusRow: View {
    let status: ProcessingStatus
    let title: String
    let currentStatus: ProcessingStatus
    let audioSeconds: Float?
    var uploadProgress: Double? = nil
    
    @State private var progress: Double = 0
    @State private var timer: Timer?
    @State private var elapsedSeconds: Double = 0
    
    var rowStatus: LoadingRowStatus {
        // Safely get indices - handle case where status isn't in the ordered list
        guard let statusIndex = orderedLoadingRows.firstIndex(of: status),
              let currentIndex = orderedLoadingRows.firstIndex(of: currentStatus) else {
            // If either status isn't in the list, use fallback behavior
            // If it's the current status, show as in progress; otherwise show as pending
            return status == currentStatus ? .inProgress : .pending
        }
        
        if statusIndex < currentIndex {
            return .complete
        } else if status == currentStatus {
            return .inProgress
        } else {
            return .pending
        }
    }
    
    var body: some View {
        HStack(spacing: 10) {
            HStack {
                switch rowStatus {
                case .complete:
                    Image(systemName: "checkmark.circle.fill")
                        .resizable()
                        .frame(width: 22, height: 22)
                        .foregroundStyle(.blue)
                        .transition(
                            .bouncy
                            .combined(with: .opacity)
                        )
                case .inProgress:
                    LoadingCircle()
                        .frame(width: 22, height: 22)
                        .transition(.asymmetric(
                            insertion: .bouncy
                                .combined(with: .opacity),
                            removal: .scale(scale: 1.1)
                                .combined(with: .opacity)
                        ))
                case .pending:
                    Circle()
                        .stroke(style: StrokeStyle(lineWidth: 3))
                        .frame(width: 22, height: 22)
                        .foregroundStyle(.black.opacity(0.1))
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .animation(.default, value: rowStatus) // Add this to ensure smooth state transitions


            
            Text(title)
                .foregroundStyle(rowStatus == .pending ? .black.opacity(0.15) : .black)
                .animation(.spring(duration: 0.6), value: rowStatus)
            
            if rowStatus == .inProgress && (audioSeconds != nil || uploadProgress != nil) {
                let displayProgress = uploadProgress ?? progress
                Text(String(format: "%3d%%", Int(displayProgress * 100)))
                    .foregroundStyle(.blue)
                    .monospaced()
                    .animation(.none, value: displayProgress)
            }
            
            Spacer()
        }
        .onChange(of: rowStatus) { newStatus in
            if newStatus != .inProgress {
                timer?.invalidate()
                timer = nil
            } else {
                startTimer()
            }
        }
        .onAppear {
            if rowStatus == .inProgress {
                startTimer()
            }
        }
        .onDisappear {
            timer?.invalidate()
            timer = nil
        }
    }
    
    private func startTimer() {
        timer?.invalidate()
        elapsedSeconds = 0
        
        // Reduce update frequency and remove animation
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            elapsedSeconds += 0.2
            if let audioSeconds = audioSeconds {
                let minimumEstimatedSeconds = 12.0
                let estimatedSeconds = max(Double(audioSeconds/60), minimumEstimatedSeconds)
                progress = status.calculateProgress(
                    elapsedSeconds: elapsedSeconds,
                    estimatedSeconds: estimatedSeconds
                )
            }
        }
    }
}

enum LoadingRowStatus {
    case complete
    case inProgress
    case pending
}

struct LoadingCircle: View {
    @State private var rotationAngle: Double = 0
    var lineWidth: CGFloat = 3
    
    var body: some View {
        VStack(spacing: 40) {
            ZStack {
                Circle()
                    .stroke(Color.blue.opacity(0.3), lineWidth: lineWidth)

                Circle()
                    .trim(from: 0, to: 0.3)
                    .stroke(Color.blue, style: StrokeStyle(
                        lineWidth: lineWidth,
                        lineCap: .round,
                        lineJoin: .round
                    ))
                    .rotationEffect(Angle(degrees: rotationAngle))
                    .onAppear {
                        withAnimation(
                            .linear(duration: 1)
                            .repeatForever(autoreverses: false)
                        ) {
                            rotationAngle = 360
                        }
                    }
            }
        }
    }
}

#Preview {
    LoadingView(processingStatus: .identifyingSpeakers, audioSeconds: 20)
        .padding(.horizontal)
}
