//
//  ShareView.swift
//  minutes
//
//  Created by Brian Schachter on 7/11/25.
//

import SwiftUI
import PostHog
import FirebaseAuth
import PDFKit

struct ShareView: View {
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var storageManager = StorageManager.shared
    
    let minutesID: String
    private var minutesDisplayData: MinutesDisplayData? {
        return storageManager.minutesDisplayDataList.first(where: { $0.id == minutesID })
    }
    
    @Binding var isPresented: Bool
    
    @Binding var isExporting: Bool
    @Binding var audioURL: URL?
    
    @State var errorMessage = ""
    @State var showErrorAlert = false
    
    @State private var linkSharingEnabled = false
    @State private var showCopiedAlert = false
    
    @State private var showCopiedToast = false
    
    var link: URL? {
        if let userID = Auth.auth().currentUser?.uid {
            return URL(string: "https://web.myminutes.ai/users/\(userID)/minutes/\(minutesID)")
        } else {
            return nil
        }
    }
    
    struct LinkBottomAnchorPreferenceKey: PreferenceKey {
        static var defaultValue: Anchor<CGRect>? = nil
        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
            value = nextValue() ?? value
        }
    }
    
    @State private var showExportSheet = false
    @State private var exportItems: [Any] = []
    
    var body: some View {
        
        if let minutesDisplayData = minutesDisplayData {
            
            NavigationView {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        
                        VStack(alignment: .leading, spacing: 16) {
                            //Text("Choose your sharing preferences below")
                            
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Link Sharing")
                                        .font(.headline)
                                    Text("Enable or disable link sharing")
                                        .font(.subheadline)
                                        .foregroundColor(.appDarkGrayText)
                                }
                                Spacer()
                                
                                Toggle("", isOn: $linkSharingEnabled)
                                    .labelsHidden()
                                    .tint(.blue)
                                    .onChange(of: linkSharingEnabled) { newValue in
                                        StorageManager.changeLinkSharingEnabled(userID: Auth.auth().currentUser?.uid ?? "", minutesID: minutesDisplayData.id, linkSharingEnabled: newValue) { success in
                                            if success {
                                                HapticManager.notification(.success)
                                            } else {
                                                errorMessage = "An error occurred. If the problem persists, please contact support@myminutes.ai"
                                                showErrorAlert = true
                                                HapticManager.notification(.error)
                                                
                                                linkSharingEnabled = minutesDisplayData.isLinkEnabled // reset the value if it failed to update
                                            }
                                        }
                                    }
                            }
                            
                            GeometryReader { geometry in
                                
                                HStack(spacing: 8) {
                                    let linkString = link?.absoluteString ?? "Link unavailale"
                                    Text(minutesDisplayData.isLinkEnabled ? linkString : "Link sharing is currently disabled")
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .foregroundColor(minutesDisplayData.isLinkEnabled ? .black : .appDarkGrayText)
                                        .frame(height: 44)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal)
                                        .background(Color(.systemGray6))
                                        .cornerRadius(10)
                                        .background(
                                            GeometryReader { proxy in
                                                Color.clear
                                                    .anchorPreference(key: LinkBottomAnchorPreferenceKey.self, value: .bounds) { anchor in
                                                        anchor
                                                    }
                                            }
                                        )
                                    
                                    if minutesDisplayData.isLinkEnabled {
                                        Button {
                                            if let linkString = link?.absoluteString {
                                                UIPasteboard.general.string = linkString
                                                withAnimation(.easeInOut) {
                                                    showCopiedToast = true
                                                }
                                                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                                    withAnimation(.easeInOut) {
                                                        showCopiedToast = false
                                                    }
                                                }
                                            }
                                        } label: {
                                            Image(systemName: "square.on.square")
                                                .foregroundColor(.white)
                                                .frame(width: 44, height: 44)
                                                .background(Color.accentColor)
                                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                        }
                                        .accessibilityLabel("Copy link to clipboard")
                                    }
                                }
                            }
                            .frame(height: 44)
                        }
                        
                        Divider()
                        
                        Text("Export / Download")
                            .font(.headline)
                        
                        VStack(spacing: 16) {
                            HStack(spacing: 0) {
                                ShareButton("Share Notes as PDF", systemImage: "doc.badge.arrow.up") {
                                    isExporting = true
                                    await saveNotesAsPDF()
                                }
                                
                                Spacer()
                            }
                            
                            HStack(spacing: 0) {
                                ShareButton("Share Notes as Text", systemImage: "list.bullet") {
                                    isExporting = true
                                    shareMinutes()
                                }
                                
                                Spacer()
                            }
                            
                            HStack(spacing: 0) {
                                ShareButton("Share Transcript as PDF", systemImage: "doc.badge.arrow.up") {
                                    isExporting = true
                                    await saveTranscriptAsPDF()
                                }
                                
                                Spacer()
                            }
                            
                            HStack(spacing: 0) {
                                ShareButton("Share Transcript as Text", systemImage: "text.bubble") {
                                    isExporting = true
                                    shareTranscript()
                                }
                                
                                Spacer()
                            }
                            
                            if minutesDisplayData.minuteType != .youtubeVideo {
                                HStack(spacing: 0) {
                                    ShareButton("Share Audio File", systemImage: "waveform") {
                                        isExporting = true
                                        await shareAudioRecording()
                                    }
                                    
                                    Spacer()
                                }
                            }
                        }
                    }
                    .padding()
                }
                .overlayPreferenceValue(LinkBottomAnchorPreferenceKey.self) { anchor in
                    GeometryReader { proxy in
                        if let anchor {
                            let frame = proxy[anchor]
                            
                            if showCopiedToast {
                                Text("Link copied to clipboard")
                                    .font(.subheadline)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color(.black))
                                    .cornerRadius(8)
                                    .transition(.opacity)
                                    .zIndex(1)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                    .padding(.trailing, 16)
                                    .offset(y: frame.maxY + 8)
                            }
                        }
                    }
                }
                .navigationTitle("Share Minutes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            isPresented = false
                        } label: {
                            Image(systemName: "xmark")
                                .foregroundStyle(.gray)
                        }
                    }
                }
                .onAppear {
                    linkSharingEnabled = minutesDisplayData.isLinkEnabled
                }
            }
            .sheet(isPresented: $showExportSheet) {
                ExportSheet(activityItems: exportItems)
            }
        } else {
            Text("Error loading Minutes")
                .font(.headline)
        }
    }
    
    @ViewBuilder
    private func ShareButton(_ title: String, systemImage: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task {
                await action()
            }
        } label: {
            HStack {
                Image(systemName: systemImage)
                Text(title)
            }
            .foregroundColor(.black)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(height: 44)
            .background(Color(.systemGray6))
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color(.systemGray4), lineWidth: 1)
            )
        }
    }
    
    func shareMinutes() {
        
        guard let minutesDisplayData = minutesDisplayData else {
            return
        }
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "MMMM d, yyyy 'at' h:mm a"
        let formattedDate = dateFormatter.string(from: minutesDisplayData.dateCreated)
        let subject = "Notes: \(minutesDisplayData.name)"
        
        if let notes = minutesDisplayData.notes {
            shareContent(subject: subject, content: notes, title: minutesDisplayData.name, date: formattedDate, isMarkdown: true)
        } else {
            // TODO: log share error
        }
    }
    
    func shareTranscript() {
        
        guard let minutesDisplayData = minutesDisplayData else {
            return
        }
        
        guard let transcriptData = minutesDisplayData.transcriptData else {
            // TODO: log error for transcript data not available
            return
        }
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "MMMM d, yyyy 'at' h:mm a"
        let formattedDate = dateFormatter.string(from: minutesDisplayData.dateCreated)
        let subject = "Transcript: \(minutesDisplayData.name)"
        
        var transcriptString = ""
        for groupedEntry in transcriptData.groupedTranscriptEntries {
            let speakerLabel = groupedEntry.speakerLabel ?? "Speaker 1"
            transcriptString += speakerLabel + " (\(groupedEntry.startTime.millisecondsToFormattedString()))\n"
            
            for entry in groupedEntry.transcriptEntries {
                transcriptString += "\(entry.text)\n"
            }
            
            transcriptString += "\n" // add a blank line in between speakers
        }
        transcriptString = transcriptString.trimmingCharacters(in: .whitespacesAndNewlines)
        
        shareContent(subject: subject, content: transcriptString, title: minutesDisplayData.name, date: formattedDate, isMarkdown: false)
    }
    
    func shareAudioRecording() async {
        
        guard let minutesDisplayData = minutesDisplayData else {
            return
        }
        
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
                
                DispatchQueue.main.async {
                    do {
                        try data.write(to: tempFileURL)
                        exportItems = [tempFileURL]
                        showExportSheet = true
                    } catch {
                        errorMessage = "Error saving audio file: \(error.localizedDescription)"
                        showErrorAlert = true
                    }
                    
                    isExporting = false
                }
            }
        }.resume()
    }
    
    func shareContent(subject: String, content: String, title: String, date: String, isMarkdown: Bool) {
        exportItems = [SubjectAndBodyActivityItemSource(subject: subject, content: content, title: title, date: date, isMarkdown: isMarkdown)]
        showExportSheet = true
        
        isExporting = false
    }
    
    private func saveNotesAsPDF() async {
        
        guard let minutesDisplayData = minutesDisplayData else {
            return
        }
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "MMMM d, yyyy 'at' h:mm a"
        let formattedDate = dateFormatter.string(from: minutesDisplayData.dateCreated)
        
        let notesHeader = "Notes created on \(formattedDate) by Minutes AI"
        
        guard let notes = minutesDisplayData.notes else {
            return
        }
        
        let pdfData = createPDF(title: minutesDisplayData.name, header: notesHeader, content: notes)
        
        DispatchQueue.main.async {
            let tempDir = FileManager.default.temporaryDirectory
            let tempFileURL = tempDir.appendingPathComponent("\(minutesDisplayData.name.sanitizedFileName()).pdf")
            
            do {
                try pdfData.write(to: tempFileURL)
                exportItems = [tempFileURL]
                showExportSheet = true
            } catch {
                errorMessage = "Error saving PDF file: \(error.localizedDescription)"
                showErrorAlert = true
            }
            
            isExporting = false
        }
    }
    
    private func saveTranscriptAsPDF() async {
        
        guard let minutesDisplayData = minutesDisplayData else {
            return
        }
        
        guard let transcriptData = minutesDisplayData.transcriptData else {
            // TODO: log error for transcript data not available
            return
        }
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "MMMM d, yyyy 'at' h:mm a"
        let formattedDate = dateFormatter.string(from: minutesDisplayData.dateCreated)
        
        var transcriptString = ""
        for groupedEntry in transcriptData.groupedTranscriptEntries {
            let speakerLabel = groupedEntry.speakerLabel ?? "Speaker 1"
            transcriptString += speakerLabel + " (\(groupedEntry.startTime.millisecondsToFormattedString()))\n"
            
            for entry in groupedEntry.transcriptEntries {
                transcriptString += "\(entry.text)\n"
            }
            
            transcriptString += "\n\n\n" // add three blank lines in between speakers
        }
        transcriptString = transcriptString.trimmingCharacters(in: .whitespacesAndNewlines)
        
        let transcriptHeader = "Transcribed on \(formattedDate) by Minutes AI"
        
        let pdfData = createPDF(title: minutesDisplayData.name, header: transcriptHeader, content: transcriptString)
        
        DispatchQueue.main.async {
            let tempDir = FileManager.default.temporaryDirectory
            let tempFileURL = tempDir.appendingPathComponent("\(minutesDisplayData.name.sanitizedFileName()).pdf")
            
            do {
                try pdfData.write(to: tempFileURL)
                exportItems = [tempFileURL]
                showExportSheet = true
            } catch {
                errorMessage = "Error saving PDF file: \(error.localizedDescription)"
                showErrorAlert = true
            }
            
            isExporting = false
        }
    }
    
    private func createPDF(title: String, header: String, content: String) -> Data {
        let pdfMetaData = [
            kCGPDFContextCreator: "Minutes AI",
            kCGPDFContextAuthor: "Minutes AI User",
            kCGPDFContextTitle: title
        ]
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = pdfMetaData as [String: Any]
        
        let pageWidth = 8.5 * 72.0
        let pageHeight = 11 * 72.0
        let pageRect = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        
        let pageTopMargin: CGFloat = 50
        let pageBottomMargin: CGFloat = 80
        let pageHorizontalMargin: CGFloat = 50 // the margin on each side of the page
        let defaultXPosition = pageHorizontalMargin
        let pageContentWidth: CGFloat = pageWidth - (pageHorizontalMargin * 2) // the maximum width of content on the page
        let lineSpacing: CGFloat = 5
        
        var yPosition = pageTopMargin
        
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)
        
        let data = renderer.pdfData { (context) in
            context.beginPage()
            let titleFont = UIFont.boldSystemFont(ofSize: 24)
            let headerFont = UIFont.boldSystemFont(ofSize: 18)
            let bodyFont = UIFont.systemFont(ofSize: 12)
            let footerFont = UIFont.systemFont(ofSize: 10)
            
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.lineBreakMode = .byWordWrapping
            paragraphStyle.paragraphSpacing = 10
            
            let titleAttributes = [
                NSAttributedString.Key.font: titleFont,
                NSAttributedString.Key.paragraphStyle: paragraphStyle
            ]
            
            // Draw title
            let attributedTitle = NSAttributedString(string: title, attributes: titleAttributes)
            let titleRect = CGRect(x: defaultXPosition, y: yPosition, width: pageContentWidth, height: 1000)
            let actualTitleRect = attributedTitle.boundingRect(with: titleRect.size, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            attributedTitle.draw(in: titleRect)
            yPosition += actualTitleRect.height + 10
            
            // Prep for drawing and parse content
            let lines = content.components(separatedBy: .newlines)
            var inList = false
            var currentIndent = 0
            
            // Draw header
            let headerAttributes: [NSAttributedString.Key: Any] = [
                .font: bodyFont,
                .paragraphStyle: paragraphStyle
            ]
            let attributedHeader = NSAttributedString(string: header, attributes: headerAttributes)
            let headerRect = CGRect(x: defaultXPosition, y: yPosition, width: pageContentWidth, height: 1000)
            let actualHeaderRect = attributedHeader.boundingRect(with: headerRect.size, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            attributedHeader.draw(in: headerRect)
            yPosition += actualHeaderRect.height + lineSpacing
            
            // Draw horizontal rule below header
            context.cgContext.setStrokeColor(UIColor.gray.cgColor)
            context.cgContext.setLineWidth(0.5)
            context.cgContext.move(to: CGPoint(x: pageHorizontalMargin, y: yPosition))
            context.cgContext.addLine(to: CGPoint(x: pageWidth - pageHorizontalMargin, y: yPosition))
            context.cgContext.strokePath()
            yPosition += 20
            
            // Function to draw footer on each page
            func drawFooter() {
                let footerText = "These notes were taken with "
                let appName = "Minutes AI"
                let appLink = "https://myminutes.ai"
                
                let regularAttributes: [NSAttributedString.Key: Any] = [
                    .font: footerFont,
                    .foregroundColor: UIColor.black
                ]
                let appNameAttributes: [NSAttributedString.Key: Any] = [
                    .font: footerFont,
                    .foregroundColor: UIColor.black
                ]
                let linkAttributes: [NSAttributedString.Key: Any] = [
                    .font: footerFont,
                    .foregroundColor: UIColor.blue,
                    .underlineStyle: NSUnderlineStyle.single.rawValue
                ]
                
                let attributedFooter = NSMutableAttributedString(string: footerText, attributes: regularAttributes)
                attributedFooter.append(NSAttributedString(string: appName, attributes: appNameAttributes))
                attributedFooter.append(NSAttributedString(string: " (", attributes: regularAttributes))
                attributedFooter.append(NSAttributedString(string: appLink, attributes: linkAttributes))
                attributedFooter.append(NSAttributedString(string: ")", attributes: regularAttributes))
                
                let footerSize = attributedFooter.size()
                let footerRect = CGRect(x: pageWidth - footerSize.width - pageHorizontalMargin,
                                        y: pageHeight - footerSize.height - 20,
                                        width: footerSize.width,
                                        height: footerSize.height)
                attributedFooter.draw(in: footerRect)
                
            }
            
            for (index, line) in lines.enumerated() {
                let trimmedLine = line.trimmingCharacters(in: .whitespaces)
                let indent = line.prefix(while: { $0 == " " }).count
                
                let headerAttributes: [NSAttributedString.Key: Any] = [
                    .font: headerFont,
                    .paragraphStyle: paragraphStyle
                ]
                
                // NOTE: we create a separate style for body text so that line height is bigger
                let bodyParagraphStyle = NSMutableParagraphStyle()
                bodyParagraphStyle.lineBreakMode = .byWordWrapping
                bodyParagraphStyle.paragraphSpacing = 10
                bodyParagraphStyle.lineHeightMultiple = 1.25
                let bodyAttributes: [NSAttributedString.Key: Any] = [
                    .font: bodyFont,
                    .paragraphStyle: bodyParagraphStyle
                ]
                
                // TODO: this logic is incomplete... we only check to see y position AFTER drawing the text... so there's a possibiliy that we have already drawn multi-line text that exceeds the bottom margin. We can leave this as-is, but should also check before actually drawing text
                if yPosition > pageHeight - pageBottomMargin {
                    drawFooter()
                    context.beginPage()
                    yPosition = pageTopMargin
                }
                
                if trimmedLine.isEmpty {
                    // Add consistent spacing for empty lines
                    yPosition += lineSpacing
                    continue
                }
                
                if trimmedLine == "---" {
                    // Draw horizontal rule
                    context.cgContext.setStrokeColor(UIColor.gray.cgColor)
                    context.cgContext.setLineWidth(0.5)
                    context.cgContext.move(to: CGPoint(x: defaultXPosition, y: yPosition))
                    context.cgContext.addLine(to: CGPoint(x: pageWidth - pageHorizontalMargin, y: yPosition))
                    context.cgContext.strokePath()
                    yPosition += 20
                    inList = false
                } else if trimmedLine.starts(with: "### ") {
                    // Add extra space before headers if not at the top of the page
                    if yPosition > 60 { // TODO: this logic is flawed... we should revisit this
                        yPosition += 15
                    }
                    let headerText = String(trimmedLine.dropFirst(4))
                    let attributedHeader = NSAttributedString(string: headerText, attributes: headerAttributes)
                    let rect = CGRect(x: defaultXPosition, y: yPosition, width: pageContentWidth, height: 1000)
                    let actualRect = attributedHeader.boundingRect(with: rect.size, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                    attributedHeader.draw(in: rect)
                    yPosition += actualRect.height + 10 // add some spacing after this line
                    inList = false
                } else if trimmedLine.starts(with: "* ") {
                    if !inList || indent != currentIndent {
                        inList = true
                        currentIndent = indent
                    }
                    let bulletText = "• " + String(trimmedLine.dropFirst(2))
                    let attributedBullet = NSAttributedString(string: bulletText, attributes: bodyAttributes)
                    let xOffset = defaultXPosition + CGFloat(indent * 20) // Adjust indentation
                    let rect = CGRect(x: xOffset, y: yPosition, width: pageWidth - xOffset - pageHorizontalMargin, height: 1000)
                    let actualRect = attributedBullet.boundingRect(with: rect.size, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                    attributedBullet.draw(in: rect)
                    yPosition += actualRect.height + 7 // add some spacing after this line
                } else {
                    if inList {
                        yPosition += 5 // Add a small gap after lists
                    }
                    inList = false
                    let attributedParagraph = NSAttributedString(string: trimmedLine, attributes: bodyAttributes)
                    let rect = CGRect(x: defaultXPosition, y: yPosition, width: pageContentWidth, height: 1000)
                    let actualRect = attributedParagraph.boundingRect(with: rect.size, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                    attributedParagraph.draw(in: rect)
                    yPosition += actualRect.height + 7 // add some spacing after this line
                }
                
                // Check if the next line is a header and add extra space if needed
                if index < lines.count - 1 && lines[index + 1].trimmingCharacters(in: .whitespaces).starts(with: "### ") {
                    yPosition += 15
                }
            }
            
            // Draw footer on the last page
            drawFooter()
        }
        
        return data
    }
    
    class SubjectAndBodyActivityItemSource: NSObject, UIActivityItemSource {
        let subject: String
        let content: String
        let title: String
        let date: String
        let isMarkdown: Bool
        
        init(subject: String, content: String, title: String, date: String, isMarkdown: Bool) {
            self.subject = subject
            self.content = content
            self.title = title
            self.date = date
            self.isMarkdown = isMarkdown
            super.init()
        }
        
        func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
            return content
        }
        
        func activityViewController(_ activityViewController: UIActivityViewController, itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
            if activityType == .mail {
                // For email, return HTML content
                let bodyContent = isMarkdown ? convertMarkdownToHTML(content) : content
                let fullHTMLContent = """
                <html>
                <body>
                <h2 style="font-family: Arial, sans-serif;">\(isMarkdown ? "Notes on" : "Transcript for") \(title)</h2>
                <p style="font-family: Arial, sans-serif;"><i>\(isMarkdown ? "Created" : "Transcribed") on \(date) by <a href="https://myminutes.ai">Minutes AI</a></i></p>
                <hr>
                <p style="font-family: Arial, sans-serif; white-space: pre-wrap;">\(bodyContent)</p>
                </body>
                </html>
                """
                return fullHTMLContent
            }
            
            let plainTextHeader = """
            \(isMarkdown ? "Notes on" : "Transcript for") \(title)
            
            \(isMarkdown ? "Created" : "Transcribed") on \(date) by Minutes AI
            
            ---
            
            
            """
            
            // For other sharing options, return plain text
            return isMarkdown ? plainTextHeader + convertMarkdownToPlainText(content) : plainTextHeader + content
        }
        
        func activityViewController(_ activityViewController: UIActivityViewController, subjectForActivityType activityType: UIActivity.ActivityType?) -> String {
            return subject
        }
        
        func convertMarkdownToHTML(_ markdown: String) -> String {
            var html = ""
            let lines = markdown.components(separatedBy: .newlines)
            var listStack: [Int] = []
            
            for line in lines {
                let trimmedLine = line.trimmingCharacters(in: .whitespaces)
                let indent = line.prefix(while: { $0 == " " }).count
                
                if trimmedLine.starts(with: "### ") {
                    while !listStack.isEmpty {
                        html += "</ul>"
                        listStack.removeLast()
                    }
                    html += "<h3>\(trimmedLine.dropFirst(4))</h3>"
                } else if trimmedLine.starts(with: "* ") {
                    let content = trimmedLine.dropFirst(2).trimmingCharacters(in: .whitespaces)
                    let processedContent = processBoldText(content)
                    
                    while !listStack.isEmpty && listStack.last! > indent {
                        html += "</ul>"
                        listStack.removeLast()
                    }
                    
                    if listStack.isEmpty || listStack.last! < indent {
                        html += "<ul>"
                        listStack.append(indent)
                    }
                    
                    html += "<li>\(processedContent)</li>"
                } else if !trimmedLine.isEmpty {
                    while !listStack.isEmpty {
                        html += "</ul>"
                        listStack.removeLast()
                    }
                    let processedContent = processBoldText(trimmedLine)
                    html += processedContent + "<br>"
                }
            }
            
            while !listStack.isEmpty {
                html += "</ul>"
                listStack.removeLast()
            }
            
            return html
        }
        
        private func processBoldText(_ text: String) -> String {
            return processTextWithPattern(text, pattern: "(\\*\\*.*?\\*\\*)") { boldText in
                "<strong>" + boldText.dropFirst(2).dropLast(2) + "</strong>"
            }
        }
        
        private func processTextWithPattern(_ text: String, pattern: String, transform: (String) -> String) -> String {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return text }
            
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            var result = text
            let matches = regex.matches(in: text, options: [], range: nsRange).reversed()
            
            for match in matches {
                if let range = Range(match.range, in: text),
                   let resultRange = Range(match.range, in: result) {
                    let matchedText = String(text[range])
                    result = result.replacingCharacters(in: resultRange, with: transform(matchedText))
                }
            }
            
            return result
        }
        
        private func convertMarkdownToPlainText(_ markdown: String) -> String {
            var lines = markdown.components(separatedBy: .newlines)
            
            for (index, line) in lines.enumerated() {
                var processedLine = line
                
                // Handle bold text first - remove ** markers
                processedLine = processTextWithPattern(processedLine, pattern: "(\\*\\*.*?\\*\\*)") { boldText in
                    String(boldText.dropFirst(2).dropLast(2))
                }
                
                // Handle lists and headers
                if processedLine.trimmingCharacters(in: .whitespaces).starts(with: "*") {
                    let trimmedLine = processedLine.trimmingCharacters(in: .whitespaces)
                    let indent = String(repeating: " ", count: processedLine.prefix(while: { $0 == " " }).count)
                    let content = trimmedLine.dropFirst(2).trimmingCharacters(in: .whitespaces)
                    lines[index] = "\(indent)- \(content)"
                } else if processedLine.starts(with: "###") {
                    lines[index] = "\n" + processedLine.dropFirst(3).trimmingCharacters(in: .whitespaces)
                } else {
                    lines[index] = processedLine
                }
            }
            
            return lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
        }
    }
}

struct ExportSheet: UIViewControllerRepresentable {
    let activityItems: [Any]
    
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }
    
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        // no update needed
    }
}
