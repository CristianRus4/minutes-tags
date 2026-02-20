//
//  RecoverLostMinutesSheet.swift
//  minutes
//
//  Created by Minutes AI on 12/17/24.
//

import SwiftUI
import AVFoundation
import PostHog

struct OrphanedAudioFile: Identifiable {
    let id = UUID()
    let filename: String
    let fileURL: URL
    let fileSize: Int64
    let creationDate: Date?
    let duration: TimeInterval?
}

struct RecoverLostMinutesSheet: View {
    @Binding var isPresented: Bool
    
    @ObservedObject private var storageManager = StorageManager.shared
    
    @State private var orphanedFiles: [OrphanedAudioFile] = []
    @State private var isLoading = true
    @State private var showDeleteConfirmation = false
    @State private var fileToDelete: OrphanedAudioFile?
    @State private var fileToShare: OrphanedAudioFile?
    
    var body: some View {
        NavigationView {
            Group {
                if isLoading {
                    VStack(spacing: 16) {
                        ProgressView()
                        Text("Scanning for lost recordings...")
                            .foregroundStyle(.gray)
                    }
                } else if orphanedFiles.isEmpty {
                    VStack(spacing: 16) {
                        ZStack {
                            Circle()
                                .fill(Color.green.opacity(0.1))
                                .frame(width: 80, height: 80)
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 40))
                                .foregroundStyle(.green)
                        }
                        Text("No Lost Recordings Found")
                            .font(.headline)
                        Text("All your recordings are accounted for.")
                            .foregroundStyle(.gray)
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                } else {
                    List {
                        Section {
                            ForEach(orphanedFiles) { file in
                                OrphanedFileRow(file: file)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        PostHogSDK.shared.capture("recover_lost_minutes_export_tapped")
                                        fileToShare = file
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            fileToDelete = file
                                            showDeleteConfirmation = true
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                            }
                        } header: {
                            Text("Found \(orphanedFiles.count) lost recording\(orphanedFiles.count == 1 ? "" : "s")")
                        } footer: {
                            Text("Tap a recording to save it to your device. Once saved, you can upload it to Minutes AI to be transcribed and summarized. Swipe left to delete.")
                                .font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("Recover Recordings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") {
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !orphanedFiles.isEmpty {
                        Button {
                            Task {
                                await scanForOrphanedFiles()
                            }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
        }
        .task {
            await scanForOrphanedFiles()
        }
        .sheet(item: $fileToShare) { file in
            ShareSheet(activityItems: [file.fileURL])
        }
        .alert("Delete Recording?", isPresented: $showDeleteConfirmation) {
            Button("Cancel", role: .cancel) {
                fileToDelete = nil
            }
            Button("Delete", role: .destructive) {
                if let file = fileToDelete {
                    deleteFile(file)
                }
                fileToDelete = nil
            }
        } message: {
            Text("This recording will be permanently deleted and cannot be recovered.")
        }
    }
    
    private func scanForOrphanedFiles() async {
        await MainActor.run {
            isLoading = true
        }
        
        guard let documentsDirectory = FileManager.documentsDirectory else {
            await MainActor.run {
                isLoading = false
            }
            return
        }
        
        do {
            let fileURLs = try FileManager.default.contentsOfDirectory(
                at: documentsDirectory,
                includingPropertiesForKeys: [.fileSizeKey, .creationDateKey],
                options: .skipsHiddenFiles
            )
            
            // Get all .m4a files
            let m4aFiles = fileURLs.filter { $0.pathExtension.lowercased() == "m4a" }
            
            // Get filenames that are being tracked (pending upload)
            let pendingFilenames = Set(storageManager.pendingUploadRecordedAudioFiles.map { $0.fileName })
            
            // Also exclude files from any active recording session
            var activeRecordingFilenames: Set<String> = []
            if let currentFilename = AudioRecorder.shared.audioFilename {
                activeRecordingFilenames.insert(currentFilename)
            }
            for audioFile in AudioRecorder.shared.audioFilesBeforeLatestInterruption {
                activeRecordingFilenames.insert(audioFile.audioFilename)
            }
            
            let trackedFilenames = pendingFilenames.union(activeRecordingFilenames)
            
            // Filter to only orphaned files (not being tracked)
            var orphaned: [OrphanedAudioFile] = []
            
            for fileURL in m4aFiles {
                let filename = fileURL.lastPathComponent
                
                // Skip if this file is being tracked
                if trackedFilenames.contains(filename) {
                    continue
                }
                
                // Get file attributes
                let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
                let fileSize = (attributes?[.size] as? Int64) ?? 0
                let creationDate = attributes?[.creationDate] as? Date
                
                // Get audio duration
                let duration = await getAudioDuration(url: fileURL)
                
                // Only include files that have some content (> 1KB)
                if fileSize > 1024 {
                    let orphanedFile = OrphanedAudioFile(
                        filename: filename,
                        fileURL: fileURL,
                        fileSize: fileSize,
                        creationDate: creationDate,
                        duration: duration
                    )
                    orphaned.append(orphanedFile)
                }
            }
            
            // Sort by creation date (newest first)
            orphaned.sort { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
            
            await MainActor.run {
                self.orphanedFiles = orphaned
                self.isLoading = false
            }
            
        } catch {
            print("Error scanning for orphaned files: \(error)")
            await MainActor.run {
                self.orphanedFiles = []
                self.isLoading = false
            }
        }
    }
    
    private func getAudioDuration(url: URL) async -> TimeInterval? {
        let asset = AVURLAsset(url: url)
        do {
            let duration = try await asset.load(.duration)
            return CMTimeGetSeconds(duration)
        } catch {
            return nil
        }
    }
    
    private func deleteFile(_ file: OrphanedAudioFile) {
        do {
            try FileManager.default.removeItem(at: file.fileURL)
            orphanedFiles.removeAll { $0.filename == file.filename }
            PostHogSDK.shared.capture("recover_lost_minutes_file_deleted")
        } catch {
            print("Failed to delete file: \(error.localizedDescription)")
        }
    }
}

struct OrphanedFileRow: View {
    let file: OrphanedAudioFile
    
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.orange.opacity(0.1))
                    .frame(width: 44, height: 44)
                Image(systemName: "waveform")
                    .font(.system(size: 18))
                    .foregroundStyle(.orange)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(formattedDate)
                    .font(.body)
                    .fontWeight(.medium)
                
                HStack(spacing: 8) {
                    if let duration = file.duration, duration > 0 {
                        Text(formatDuration(duration))
                            .font(.caption)
                            .foregroundStyle(.gray)
                    }
                    
                    Text(formatFileSize(file.fileSize))
                        .font(.caption)
                        .foregroundStyle(.gray)
                }
            }
            
            Spacer()
            
            Image(systemName: "square.and.arrow.up")
                .font(.body)
                .foregroundStyle(.blue)
        }
        .padding(.vertical, 4)
    }
    
    private var formattedDate: String {
        // Try to parse date from filename (format: dd-MM-YY_at_HH-mm-ss.m4a)
        // Note: Must use YY (week-based year) to match AudioRecorder.swift which creates these filenames
        let filenameWithoutExtension = file.filename.replacingOccurrences(of: ".m4a", with: "")
        let formatter = DateFormatter()
        formatter.dateFormat = "dd-MM-YY'_at_'HH-mm-ss"
        
        if let date = formatter.date(from: filenameWithoutExtension) {
            let displayFormatter = DateFormatter()
            displayFormatter.dateStyle = .medium
            displayFormatter.timeStyle = .short
            return displayFormatter.string(from: date)
        } else if let creationDate = file.creationDate {
            let displayFormatter = DateFormatter()
            displayFormatter.dateStyle = .medium
            displayFormatter.timeStyle = .short
            return displayFormatter.string(from: creationDate)
        }
        
        return file.filename
    }
    
    private func formatDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = Int(duration)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%d:%02d", minutes, seconds)
        }
    }
    
    private func formatFileSize(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

#Preview {
    RecoverLostMinutesSheet(isPresented: .constant(true))
}
