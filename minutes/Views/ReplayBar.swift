//
//  ReplayBar.swift
//  minutes
//
//  Created by Derrick Cai on 8/17/24.
//

import SwiftUI
import AVFAudio
import FirebaseAuth
import UniformTypeIdentifiers
import PostHog

struct ReplayBar: View {
    
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    
    @State var minutesDisplayData: MinutesDisplayData
    @Binding var isExporting: Bool
    @Binding var externalPlayTrigger: Bool
    
    @State var audioURL: URL?
    @State var audioPlayer: AVAudioPlayer?
    @StateObject private var displayLinkCoordinator: DisplayLinkCoordinator = DisplayLinkCoordinator(player: nil)
    @State var isAudioPlayerReady = false
    @State var playbackRate: Float = 1.0
    
    @State var showErrorAlert = false
    @State private var errorMessage = ""
    
    @State var isLoadingAudioPlayer = false
    
    @State private var documentPickerPresented = false
    @State private var temporaryFileURL: URL?
    
    var body: some View {
        GeometryReader { geometry in
            if isAudioPlayerReady {
                VStack {
                    HStack (spacing: 20) {
                        Menu {
                            Button("0.5x") { setPlaybackRate(0.5) }
                            Button("1x") { setPlaybackRate(1.0) }
                            Button("1.5x") { setPlaybackRate(1.5) }
                            Button("2x") { setPlaybackRate(2.0) }
                        } label: {
                            VStack (alignment: .leading){
                                Text("\(playbackRate, specifier: "%.1f")x")
                                    .foregroundColor(.blue)
                            }
                            .frame(width: 35, alignment: .leading)
                        }
                        
                        Spacer()
                        
                        Button(action: {
                            seek(by: -15)
                        }) {
                            Image(systemName: "gobackward.15")
                                .foregroundColor(.blue)
                        }
                        
                        Button(action: {
                            if isAudioPlayerReady {
                                togglePlayPause()
                            } else {
                                loadAudioPlayer {
                                    audioPlayer?.play()
                                }
                            }
                        }) {
                            Image(systemName: displayLinkCoordinator.isPlaying ? "pause.fill" : "play.fill")
                                .foregroundColor(.white)
                                .frame(width: 24, height: 24)
                                .padding(8)
                                .background(Color.blue)
                                .clipShape(Circle())
                        }
                        
                        Button(action: {
                            seek(by: 15)
                        }) {
                            Image(systemName: "goforward.15")
                                .foregroundColor(.blue)
                        }
                        Spacer()
                        
                        Button {
                            if let audioURL = audioURL {
                                isExporting = true
                                Task {
                                    await shareAudioRecording()
                                }
                                print("Downloading audio from: \(audioURL)")
                            } else {
                                print("audioURL is nil")
                            }
                            PostHogSDK.shared.capture("download_audio_button_tapped")
                            
                        } label: {
                            VStack (alignment: .trailing){
                                Image(systemName: "square.and.arrow.down")
                            }
                            .frame(width: 35, alignment: .trailing)
                        }
                        .sheet(isPresented: $documentPickerPresented) {
                            if let url = temporaryFileURL {
                                DocumentPicker(fileURL: url)
                            }
                        }
                    }
                    
                    if let player = audioPlayer {
                        HStack {
                            
                            Text(formatTime(displayLinkCoordinator.currentTime))
                                .foregroundColor(.secondary)
                                .font(.caption)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(minWidth: calculateMaxWidthOfTime(playerDuration: player.duration), alignment: .leading) // NOTE: we do this so that the slider does doesn't change based on the varying width of numbers
                            
                            Slider(value: Binding(
                                get: { displayLinkCoordinator.currentTime },
                                set: {
                                    displayLinkCoordinator.currentTime = $0
                                    player.currentTime = $0
                                }
                            ), in: 0...player.duration)
                            .accentColor(.blue)
                            
                            Text(formatTime(player.duration))
                                .foregroundColor(.secondary)
                                .font(.caption)
                        }
                    } else {
                        HStack {
                            Text("00:00")
                                .foregroundColor(.secondary)
                                .font(.caption)
                            
                            Slider(value: .constant(0), in: 0...1)
                                .accentColor(.blue)
                                .disabled(true)
                            
                            Text("00:00")
                                .foregroundColor(.secondary)
                                .font(.caption)
                        }
                    }
                }
                .padding(.top, 10)
                .padding(.horizontal)
                .padding(.bottom, 5)
                .background {
                    RoundedRectangle(cornerRadius: 15)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
                    
                }
                .frame(width: self.optimalWidth(for: geometry.size.width))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom) // Align to bottom
                .onDisappear {
                    displayLinkCoordinator.stop()
                    audioPlayer?.stop()
                    try? deactivateAudioSession()
                }
                .onChange(of: externalPlayTrigger) { newValue in
                    if newValue {
                        handlePlayTapped()
                        externalPlayTrigger = false
                    }
                }
            } else {
                // HStack {
                //     Spacer()
                //     Button {
                //         handlePlayTapped()
                //     } label: {
                //         if !isLoadingAudioPlayer {
                //             Image(systemName: "play.circle.fill")
                //                 .resizable()
                //                 .frame(width: 55, height: 55)
                //                 .background {
                //                     Circle()
                //                         .frame(width:55, height:55)
                //                         .foregroundStyle(.white)
                //                         .shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
                //                     
                //                 }
                //             
                //         } else {
                //             ZStack {
                //                 Circle()
                //                     .frame(width: 55, height: 55)
                //                     .foregroundStyle(.blue)
                //                     .shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
                //                 
                //                 ProgressView()
                //             }
                //         }
                //     }
                // }
                // .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing) // Align to bottom
            }
        }
        .alert(isPresented: $showErrorAlert) {
            Alert(title: Text("Error"), message: Text(errorMessage), dismissButton: .default(Text("Dismiss")))
        }
    }
    
    // the width of the time text naturally varies because "1" doesn't take up the same width as "8" — so we calculate the "max width" to avoid strange UI positioning
    private func calculateMaxWidthOfTime(playerDuration: TimeInterval) -> CGFloat {
        let minutes = Int(playerDuration) / 60
        let formattedTime: String
        
        if minutes >= 100 {
            formattedTime = "888:88" // if the duration is 100 minutes or more, use "888:88" as the widest expected text
        } else {
            formattedTime = "88:88" // use "88:88" as the widest expected text
        }
        
        let sampleText = formattedTime // widest expected time
        let font = UIFont.preferredFont(forTextStyle: .caption1) // NOTE: this needs to match the font used for the timecode
        let attributes = [NSAttributedString.Key.font: font]
        let size = sampleText.size(withAttributes: attributes)
        return ceil(size.width)
    }
    
    private func optimalWidth(for screenWidth: CGFloat) -> CGFloat {
        let isIPad = UIDevice.current.userInterfaceIdiom == .pad
        let isLandscape = UIDevice.current.orientation.isLandscape
        
        if isIPad {
            // For iPad, use 70% of screen width in portrait, 50% in landscape
            return isLandscape ? screenWidth * 0.5 : screenWidth * 0.7
        } else {
            // For iPhone, use full width
            return screenWidth
        }
    }
    
    func setupAudioPlayer(with url: URL, completion: @escaping (Bool) -> Void) {
        print("Setting up audio player with URL: \(url)")
        
        URLSession.shared.dataTask(with: url) { (data, response, error) in
            if let error = error {
                print("Error downloading audio file: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    errorMessage = "Failed to load audio. Try again or contact support@myminutes.ai"
                    showErrorAlert = true
                    completion(false)
                }
                return
            }
            
            guard let data = data else {
                print("No data received")
                DispatchQueue.main.async {
                    errorMessage = "No audio data received"
                    showErrorAlert = true
                    completion(false)
                }
                return
            }
            
            do {
                let player = try AVAudioPlayer(data: data)
                player.prepareToPlay()
                DispatchQueue.main.async {
                    audioPlayer = player
                    displayLinkCoordinator.audioPlayer = audioPlayer
                    isAudioPlayerReady = true
                    audioPlayer?.enableRate = true
                    audioPlayer?.rate = playbackRate
                    audioPlayer?.volume = 1.0
                    print("Audio player ready")
                    completion(true)
                }
            } catch {
                print("Error initializing audio player: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    errorMessage = "Failed to initialize audio player: \(error.localizedDescription)"
                    showErrorAlert = true
                    completion(false)
                }
            }
        }.resume()
    }
    
    private func handlePlayTapped() {
        guard !isLoadingAudioPlayer else { return }
        
        if minutesDisplayData.minuteType == .youtubeVideo {
            if let youtubeLink = minutesDisplayData.youtubeLink, let youtubeURL = URL(string: youtubeLink) {
                UIApplication.shared.open(youtubeURL)
                PostHogSDK.shared.capture("play_button_youtube_link_opened")
            } else {
                print("Invalid YouTube link")
                errorMessage = "YouTube link is invalid."
                showErrorAlert = true
            }
        } else {
            isLoadingAudioPlayer = true
            print("loading audio player")
            loadAudioPlayer {
                audioPlayer?.play()
                isLoadingAudioPlayer = false
                PostHogSDK.shared.capture("play_audio_button_tapped")
            }
        }
    }
    
    func togglePlayPause() {
        if displayLinkCoordinator.isPlaying {
            audioPlayer?.pause()
            print("Audio paused")
        } else {
            audioPlayer?.play()
            audioPlayer?.rate = playbackRate // Ensure correct playback rate when resuming
            print("Audio playing")
        }
    }
    
    func loadAudioPlayer(completion: @escaping () -> Void) {
        Task {
            do {
                try setupAudioSession()
                print("Loading audio player")
                if audioURL == nil {
                    print("audioURL is nil.")
                    audioURL = await StorageManager.fetchAudioURL(userID: Auth.auth().currentUser?.uid ?? "error", minutesID: minutesDisplayData.id)
                }
                
                guard let url = audioURL else {
                    throw NSError(domain: "AudioPlayerError", code: 0, userInfo: [NSLocalizedDescriptionKey: "Failed to fetch audio URL"])
                }
                
                setupAudioPlayer(with: url) { success in
                    if success {
                        completion()
                    } else {
                        print("Failed to setup audio player")
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.errorMessage = "Failed to load audio. Try again or contact support@myminutes.ai"
                    self.showErrorAlert = true
                    PostHogSDK.shared.capture("load_audio_player_error", properties: ["error": error.localizedDescription])
                }
            }
        }
    }
    
    func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
    
    func seek(by seconds: TimeInterval) {
        guard let player = audioPlayer else { return }
        let newTime = max(0, min(player.duration, player.currentTime + seconds))
        player.currentTime = newTime
    }
    
    func setPlaybackRate(_ rate: Float) {
        audioPlayer?.rate = rate
        playbackRate = rate
    }
    
    func shareAudioRecording() async {
        if audioURL == nil {
            print("audioURL is nil.")
            audioURL = await StorageManager.fetchAudioURL(userID: Auth.auth().currentUser?.uid ?? "error", minutesID: minutesDisplayData.id)
        }
        
        guard let url = audioURL else {
            DispatchQueue.main.async {
                errorMessage = "Unable to retrieve audio URL"
                showErrorAlert = true
                isExporting = false
            }
            return
        }
        
        // Download the audio file from Firebase
        URLSession.shared.dataTask(with: url) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    errorMessage = "Error downloading audio: \(error.localizedDescription)"
                    showErrorAlert = true
                    isExporting = false
                    return
                }
                
                guard let data = data else {
                    errorMessage = "No audio data received"
                    showErrorAlert = true
                    isExporting = false
                    return
                }
                
                // Save the audio data to a temporary file
                let tempDir = FileManager.default.temporaryDirectory
                let tempFileURL = tempDir.appendingPathComponent("recording.m4a")
                
                do {
                    try data.write(to: tempFileURL)
                    
                    // Share the temporary file
                    let activityViewController = UIActivityViewController(activityItems: [tempFileURL], applicationActivities: nil)
                    
                    if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                       let window = windowScene.windows.first {
                        // Set the sourceView and sourceRect for all devices
                        activityViewController.popoverPresentationController?.sourceView = window
                        activityViewController.popoverPresentationController?.sourceRect = CGRect(x: window.frame.width / 2, y: window.frame.height / 2, width: 0, height: 0)
                        activityViewController.popoverPresentationController?.permittedArrowDirections = []
                        
                        window.rootViewController?.present(activityViewController, animated: true) {
                            isExporting = false
                        }
                    }
                } catch {
                    errorMessage = "Error saving audio file: \(error.localizedDescription)"
                    showErrorAlert = true
                    isExporting = false
                }
            }
        }.resume()
    }
    
    func setupAudioSession() throws {
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.playback, mode: .default, options: [])
            try audioSession.setActive(true)
        } catch {
            print("Failed to set audio session category: \(error)")
            PostHogSDK.shared.capture("audio_replay_bar_audio_session_setup_error", properties: ["error": error.localizedDescription])
        }
    }
    
    func deactivateAudioSession() throws {
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setActive(false)
    }
}

struct DocumentPicker: UIViewControllerRepresentable {
    let fileURL: URL?
    
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        print("DocumentPicker received fileURL: \(String(describing: fileURL))")
        guard let fileURL = fileURL else {
            print("fileURL is nil in DocumentPicker")
            return UIDocumentPickerViewController(forOpeningContentTypes: [.audio])
        }
        let picker = UIDocumentPickerViewController(forExporting: [fileURL], asCopy: true)
        picker.allowsMultipleSelection = false
        return picker
    }
    
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
}

class DisplayLinkCoordinator: ObservableObject {
    @Published var currentTime: TimeInterval = 0
    @Published var isPlaying = false
    private var displayLink: CADisplayLink?
    weak var audioPlayer: AVAudioPlayer? {
        didSet {
            if audioPlayer != nil {
                start()
            } else {
                stop()
            }
        }
    }
    
    init(player: AVAudioPlayer?) {
        self.audioPlayer = player
    }
    
    deinit{
        stop()
    }
    
    func start() {
        guard displayLink == nil else { return }
        displayLink = CADisplayLink(target: self, selector: #selector(update))
        displayLink?.add(to: .main, forMode: .common)
    }
    
    func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }
    
    @objc private func update() {
        guard let player = audioPlayer else { return }
        
        if isPlaying != player.isPlaying {
            isPlaying = player.isPlaying
        }
        
        guard player.isPlaying else { return }
        DispatchQueue.main.async { [weak self] in
            self?.currentTime = player.currentTime
        }
    }
}

#Preview {
    VStack {
        Spacer()
        ReplayBar(
            minutesDisplayData: MinutesDisplayData(
                id: "12345",
                name: "Pets Marketing Meeting",
                emoji: "🫡",
                dateCreated: Date(),
                durationInSeconds: 60,
                minuteType: .audioRecording,
                additionalInstructions: "",
                youtubeLink: nil,
                isLinkEnabled: false
            ),
            isExporting: .constant(false),
            externalPlayTrigger: .constant(false),
            isAudioPlayerReady: true
        )
            .padding()
    }
    .frame(maxHeight: .infinity)
}
