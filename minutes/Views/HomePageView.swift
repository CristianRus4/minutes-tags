import SwiftUI
import Firebase
import FirebaseRemoteConfig
import FirebaseAuth
import StoreKit
import RevenueCat
import PostHog

enum TagFilterCombineMode {
    case any   // OR: note has any of the selected tags
    case all   // AND: note has all selected tags
}

struct HomePageView: View {
    
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @FocusState private var isTagNameFieldFocused: Bool
    
    @ObservedObject private var authStore = AuthStore.shared
    @ObservedObject private var navManager = NavigationManager.shared
    @ObservedObject private var storageManager = StorageManager.shared
    @ObservedObject private var audioRecorder = AudioRecorder.shared
    @ObservedObject private var remoteConfigManager = RemoteConfigManager.shared
    @ObservedObject private var purchasesManager = PurchasesManager.shared
    
    @State private var isNewMinutesSheetPresented = false
    @State private var newMinutesSheetHeight: CGFloat = 300 // default value
    @State private var selectedTagIds: Set<UUID> = []
    @State private var selectedSmartTagId: String? = nil
    @State private var showOnlyUntagged = false
    @State private var tagFilterCombineMode: TagFilterCombineMode = .any
    
    /// Used by ManageTagsSheet for highlight; derived from selectedTagIds.
    private var selectedTagForSheet: Tag? {
        storageManager.tags.first { selectedTagIds.contains($0.id) }
    }
    
    @State private var userEmail: String = ""
    @State private var showAlert = false
    @State private var showUpdateAlert = false
    @State private var showMacAppIsBetterAlert = false
    @State private var alertMessage = ""
    //@State private var hasLoadedCustomerInfo = false
    //@State private var isUnlimited = true
    
    @Binding var isShowingFeedbackAlert: Bool
    @State var isShowingFeedbackSheet = false
    
    @State var errorLoadingMinutes = false
    @State var hasLoadedMinutes = false
    @State private var isScrolling = false
    
    @State private var searchQuery = ""
    @State private var searchBarIsFocused = false
    @State private var searchBarOffset: CGFloat = 0
    @State private var scrollOffset: CGFloat = 0
    @State private var searchResults: [SearchResult] = []
    private var inSearchMode: Bool {
        return searchBarIsFocused || !searchQuery.isEmpty
    }
    @State private var isLoadingSearchResults = false
    @State private var isCancellingOutOfSearch = false // necessary for animations and accurately determining whether we should display "no results"
    
    @State private var showDeleteTagAlert = false
    @State private var tagToDelete: Tag?
    
    @State private var editingTag: Tag?
    @State private var editingTagName = ""
    @State private var isEditingTag = false
    
    @State private var isShowingCreateTagModal = false
    @State private var isShowingCreateTagSheet = false
    @State private var isShowingCreateTagAlert = false
    
    @State var isArranging = false
    @State private var showTagsRow = true
    
    @State private var isSelectMode = false
    @State private var selectedMinuteIds: Set<String> = []
    @State private var showDeleteSelectedAlert = false
    @State private var showTagSelectedSheet = false
    
    @AppStorage(TagsDebugKeys.hideEnglishNotes) private var debugHideEnglishNotes = false
    @AppStorage(TagsDebugKeys.hideFrenchNotes) private var debugHideFrenchNotes = false
    @AppStorage(TagsDebugKeys.hideSpanishNotes) private var debugHideSpanishNotes = false
    @AppStorage(TagsDebugKeys.hidePillCount) private var debugHidePillCount = false
    @AppStorage(TagsDebugKeys.hiddenTagIds) private var debugHiddenTagIdsString = ""
    @AppStorage(TagsDebugKeys.startTaggingBannerEnabled) private var debugStartTaggingBannerEnabled = true
    
    /// Tag ids hidden by Tags Debug "Hide existing tags" (comma-separated UUIDs).
    private var debugHiddenTagIdSet: Set<String> {
        let trimmed = debugHiddenTagIdsString.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }
        return Set(trimmed.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) })
    }
    
    /// Tags to display in the pill row (excludes tags hidden by debug).
    private var displayedTags: [Tag] {
        storageManager.tags.filter { !debugHiddenTagIdSet.contains($0.id.uuidString) }
    }
    
    struct PendingUploadBackgroundTask {
        let uuidForRecordedAudioFile: String
        var backgroundTaskIdentifier: UIBackgroundTaskIdentifier
    }
    @State private var backgroundTasksForPendingUploads: [PendingUploadBackgroundTask] = []
    
    let notes = [
        ("Marketing meeting", Date(), "8 min, 35 sec", NoteType.youtubeVideo),
        ("Marketing meeting", Date(), "8 min, 35 sec", NoteType.liveAudio),
        ("Marketing meeting", Date(), "8 min, 35 sec", NoteType.uploadedAudio)
    ]
    
    /// Sample notes hidden by Tags Debug toggles (English / French / Spanish).
    private var debugHiddenMinuteIds: Set<String> {
        var hidden = Set<String>()
        for note in storageManager.minutesDisplayDataList {
            if note.id.hasPrefix("sample-es-") && debugHideSpanishNotes { hidden.insert(note.id); continue }
            if note.id.hasPrefix("sample-fr-") && debugHideFrenchNotes { hidden.insert(note.id); continue }
            if note.id.hasPrefix("sample-") && !note.id.hasPrefix("sample-es-") && !note.id.hasPrefix("sample-fr-") && debugHideEnglishNotes { hidden.insert(note.id) }
        }
        return hidden
    }
    
    /// Minutes list with Tags Debug language filters applied (for sample notes).
    private var displayedMinutesList: [MinutesDisplayData] {
        storageManager.minutesDisplayDataList.filter { !debugHiddenMinuteIds.contains($0.id) }
    }
    
    private var filteredMinutesDisplayDataList: [MinutesDisplayData] {
        if showOnlyUntagged {
            let allTaggedMinuteIds = Set(storageManager.tags.flatMap { $0.idsOfMinutesObjects })
            return displayedMinutesList.filter { !allTaggedMinuteIds.contains($0.id) }
        }
        if let smartTagId = selectedSmartTagId {
            let ids = minuteIds(forSmartTagId: smartTagId)
            return displayedMinutesList.filter { ids.contains($0.id) }
        }
        guard !selectedTagIds.isEmpty else {
            return displayedMinutesList
        }
        let selectedTags = displayedTags.filter { selectedTagIds.contains($0.id) }
        guard !selectedTags.isEmpty else {
            return displayedMinutesList
        }
        switch tagFilterCombineMode {
        case .any:
            let idsWithAnyTag = Set(selectedTags.flatMap { $0.idsOfMinutesObjects })
            return displayedMinutesList.filter { idsWithAnyTag.contains($0.id) }
        case .all:
            return displayedMinutesList.filter { minutesDisplayData in
                selectedTags.allSatisfy { $0.idsOfMinutesObjects.contains(minutesDisplayData.id) }
            }
        }
    }

    /// Infer language code from note id (e.g. sample-es-* -> "es", sample-fr-* -> "fr", sample-* -> "en").
    private static func inferredLanguageCode(forMinuteId minuteId: String) -> String? {
        if minuteId.hasPrefix("sample-es-") { return "es" }
        if minuteId.hasPrefix("sample-fr-") { return "fr" }
        if minuteId.hasPrefix("sample-") { return "en" }
        return nil
    }
    
    private static let languageCodeToName: [String: String] = ["en": "English", "es": "Spanish", "fr": "French"]
    
    /// Smart tags computed from note metadata (date, type, language); same logic as ManageTagsSheet.
    private var smartTags: [SmartTagItem] {
        let notes = displayedMinutesList
        let calendar = Calendar.current
        let now = Date()
        var items: [SmartTagItem] = []
        let yesterdayStart = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -1, to: now)!)
        let yesterdayEnd = calendar.date(byAdding: .day, value: 1, to: yesterdayStart)!
        let yesterdayCount = notes.filter { $0.dateCreated >= yesterdayStart && $0.dateCreated < yesterdayEnd }.count
        if yesterdayCount > 0 {
            items.append(SmartTagItem(id: "date_yesterday", name: "Yesterday", count: yesterdayCount, category: .date))
        }
        let thisWeekStart = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now))!
        let thisWeekEnd = calendar.date(byAdding: .weekOfYear, value: 1, to: thisWeekStart)!
        let thisWeekCount = notes.filter { $0.dateCreated >= thisWeekStart && $0.dateCreated < thisWeekEnd }.count
        if thisWeekCount > 0 {
            items.append(SmartTagItem(id: "date_this_week", name: "This week", count: thisWeekCount, category: .date))
        }
        let lastWeekStart = calendar.date(byAdding: .weekOfYear, value: -1, to: thisWeekStart)!
        let lastWeekCount = notes.filter { $0.dateCreated >= lastWeekStart && $0.dateCreated < thisWeekStart }.count
        if lastWeekCount > 0 {
            items.append(SmartTagItem(id: "date_last_week", name: "Last week", count: lastWeekCount, category: .date))
        }
        // Previous 5 days from yesterday (2–6 days ago), labeled by weekday name (e.g. "Tuesday")
        let weekdayFormatter = DateFormatter()
        weekdayFormatter.dateFormat = "EEEE"
        for daysAgo in 2...6 {
            guard let dayStart = calendar.date(byAdding: .day, value: -daysAgo, to: now).map({ calendar.startOfDay(for: $0) }),
                  let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { continue }
            let count = notes.filter { $0.dateCreated >= dayStart && $0.dateCreated < dayEnd }.count
            if count > 0 {
                let dayName = weekdayFormatter.string(from: dayStart)
                items.append(SmartTagItem(id: "date_\(daysAgo)_days_ago", name: dayName, count: count, category: .date))
            }
        }
        let recordingCount = notes.filter { $0.minuteType == .audioRecording }.count
        if recordingCount > 0 {
            items.append(SmartTagItem(id: "type_recording", name: "Recording", count: recordingCount, category: .type))
        }
        let fileCount = notes.filter { $0.minuteType == .uploadedFile }.count
        if fileCount > 0 {
            items.append(SmartTagItem(id: "type_file", name: "File", count: fileCount, category: .type))
        }
        let youtubeCount = notes.filter { $0.minuteType == .youtubeVideo }.count
        if youtubeCount > 0 {
            items.append(SmartTagItem(id: "type_youtube", name: "YouTube", count: youtubeCount, category: .type))
        }
        for (code, name) in Self.languageCodeToName.sorted(by: { $0.key < $1.key }) {
            let count = notes.filter { Self.inferredLanguageCode(forMinuteId: $0.id) == code }.count
            if count > 0 {
                items.append(SmartTagItem(id: "language_\(code)", name: name, count: count, category: .language))
            }
        }
        return items
    }
    
    /// Minute ids that belong to the given smart tag.
    private func minuteIds(forSmartTagId smartTagId: String) -> Set<String> {
        let notes = displayedMinutesList
        let calendar = Calendar.current
        let now = Date()
        switch smartTagId {
        case "date_yesterday":
            let yesterdayStart = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -1, to: now)!)
            let yesterdayEnd = calendar.date(byAdding: .day, value: 1, to: yesterdayStart)!
            return Set(notes.filter { $0.dateCreated >= yesterdayStart && $0.dateCreated < yesterdayEnd }.map(\.id))
        case "date_this_week":
            let thisWeekStart = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now))!
            let thisWeekEnd = calendar.date(byAdding: .weekOfYear, value: 1, to: thisWeekStart)!
            return Set(notes.filter { $0.dateCreated >= thisWeekStart && $0.dateCreated < thisWeekEnd }.map(\.id))
        case "date_last_week":
            let thisWeekStart = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now))!
            let lastWeekStart = calendar.date(byAdding: .weekOfYear, value: -1, to: thisWeekStart)!
            return Set(notes.filter { $0.dateCreated >= lastWeekStart && $0.dateCreated < thisWeekStart }.map(\.id))
        case "date_2_days_ago", "date_3_days_ago", "date_4_days_ago", "date_5_days_ago", "date_6_days_ago":
            guard let daysAgo = Int(smartTagId.replacingOccurrences(of: "date_", with: "").replacingOccurrences(of: "_days_ago", with: "")),
                  let dayStart = calendar.date(byAdding: .day, value: -daysAgo, to: now).map({ calendar.startOfDay(for: $0) }),
                  let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
            return Set(notes.filter { $0.dateCreated >= dayStart && $0.dateCreated < dayEnd }.map(\.id))
        case "type_recording":
            return Set(notes.filter { $0.minuteType == .audioRecording }.map(\.id))
        case "type_file":
            return Set(notes.filter { $0.minuteType == .uploadedFile }.map(\.id))
        case "type_youtube":
            return Set(notes.filter { $0.minuteType == .youtubeVideo }.map(\.id))
        default:
            if smartTagId.hasPrefix("language_") {
                let code = String(smartTagId.dropFirst("language_".count))
                return Set(notes.filter { Self.inferredLanguageCode(forMinuteId: $0.id) == code }.map(\.id))
            }
            return []
        }
    }
    
    private let tagColors: [Color] = [
        Color(red: 0.3, green: 0.6, blue: 0.8).opacity(0.15),  // Medium gray
        Color(red: 0.4, green: 0.7, blue: 0.4).opacity(0.15),  // Muted green
        Color(red: 0.8, green: 0.5, blue: 0.3).opacity(0.15),  // Muted orange
        Color(red: 0.6, green: 0.4, blue: 0.6).opacity(0.15),  // Muted purple
        Color(red: 0.7, green: 0.4, blue: 0.5).opacity(0.15),  // Muted pink
        Color(red: 0.4, green: 0.6, blue: 0.6).opacity(0.15),  // Muted teal
        Color(red: 0.8, green: 0.3, blue: 0.3).opacity(0.15),  // Muted red
        Color(red: 0.4, green: 0.4, blue: 0.7).opacity(0.15),  // Muted indigo
        Color(red: 0.4, green: 0.7, blue: 0.6).opacity(0.15),  // Muted mint
        Color(red: 0.6, green: 0.5, blue: 0.4).opacity(0.15)   // Muted brown
    ]


    private func isValidTagName(_ name: String) -> Bool {
        return Tag.processTagName(name, existingTags: storageManager.tags) != nil
    }

    var body: some View {
        ZStack {
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    if !inSearchMode { // only show top nav if the user is NOT searching
                        topNav
                    } else {
                        // user is searching — display a line of white so that the "safe area" is white instead of clear
                        Color.white
                            .frame(height: 1)
                            .frame(maxWidth: .infinity)
                    }
                    
                    ZStack {
                        if inSearchMode {
                            // this is a hack to cover the clear space (of about 6px) just above the search bar
                            // so that the scroll view content isn't visible in that little space above the search bar
                            VStack(spacing: 0) {
                                Color.white
                                    .frame(height: 8)
                                    .frame(maxWidth: .infinity)
                                    .transition(.opacity)
                                Spacer()
                            }
                            .zIndex(2) // above search bar
                        }
                        
                        ScrollViewReader { notesScrollProxy in
                            ScrollView {
                                GeometryReader { geometry in
                                    Color.clear.preference(key: ScrollOffsetPreferenceKey.self, value: geometry.frame(in: .named("scroll")).origin.y)
                                }
                                .frame(height: 0)
                                .id("top") // used for auto-scrolling to top after search is cancelled
                                
                                if !inSearchMode { // only show header text if user NOT is searching
                                    headerText
                                }
                                
                                // show search bar if we have at least one minutes object and we're NOT loading
                                if !displayedMinutesList.isEmpty && hasLoadedMinutes {
                                    searchBar
                                        .padding(.top, 0)
                                        .background(Color(.white))
                                        .zIndex(1)
                                        .offset(y: (searchBarIsFocused || !searchQuery.isEmpty) ? max(-scrollOffset, 0) : 0)
                                }
                                
                                if inSearchMode {
                                    if searchQuery.isEmpty {
                                        // Empty state: show "Suggested" (smart tags)
                                        searchSuggestedView
                                    } else {
                                        // Query entered: tags + smart tags, divider, then note results
                                        LazyVStack(alignment: .leading, spacing: 12) {
                                            if !matchingTagsForSearch.isEmpty || !matchingSmartTagsForSearch.isEmpty {
                                                if !matchingTagsForSearch.isEmpty {
                                                    searchFilterTagsRow(tags: matchingTagsForSearch, smartTags: [])
                                                }
                                                if !matchingSmartTagsForSearch.isEmpty {
                                                    searchFilterTagsRow(tags: [], smartTags: matchingSmartTagsForSearch)
                                                }
                                                Divider()
                                                    .padding(.vertical, 4)
                                            }
                                            SearchResultsView(searchResults: searchResults, searchQuery: searchQuery)
                                        }
                                        .padding(.horizontal)
                                    }
                                } else if hasLoadedMinutes {
                                    // NOT in search mode
                                    
                                    if !displayedMinutesList.isEmpty {
                                        // we have at least one minutes object in "All minutes"
                                        
                                        if debugStartTaggingBannerEnabled {
                                            tagsOnboardingBanner
                                        } else if showTagsRow && (!displayedTags.isEmpty || selectedSmartTagId != nil) {
                                            tagsHeader
                                        }
                                        
                                        if !filteredMinutesDisplayDataList.isEmpty {
                                            // we have minutes to show
                                            filteredMinutesView
                                        }
                                    }
                                }
                            }
                            .coordinateSpace(name: "scroll")
                            .onPreferenceChange(ScrollOffsetPreferenceKey.self) { value in
                                scrollOffset = value
                                withAnimation {
                                    isScrolling = value != 0
                                }
                            }
                            .scrollDismissesKeyboard(.interactively)
                            .onChange(of: !searchQuery.isEmpty || searchBarIsFocused) { isSearching in
                                if !isSearching {
                                    withAnimation(.none) {
                                        notesScrollProxy.scrollTo("top", anchor: .top)
                                    }
                                }
                            }
                        }
                        
                        if !inSearchMode { // only show "+ New Minutes" button if the user is NOT searching
                            newMinutesButton
                        }
                    }
                }
            }
            
            // Loading view and empty state views
            
            if !hasLoadedMinutes {
                // we're still loading the initial minutes
                
                if errorLoadingMinutes {
                    // we haven't loaded the initial minutes AND we received an error (probably due to lack of internet connection)
                    // the app will automatically retry, but we'll show the user an error message
                    // so that users don't think the app is frozen
                    errorLoadingMinutesView
                } else {
                    // no error — simply display loading indicator
                    loadingMinutesView
                }
            } else {
                // loaded initial minutes already
                if !inSearchMode  {
                    // NOT in search mode
                    
                    if !displayedMinutesList.isEmpty {
                        // we have at least one minutes object in "All minutes"
                        
                        if filteredMinutesDisplayDataList.isEmpty {
                            // no minutes in the selected tag, but minutes exist in "All minutes"
                            noFilteredMinutesView
                        }
                    } else {
                        // we have no minutes objects, and we're NOT loading
                        noMinutesView
                    }
                    
                } else {
                    // search mode
                    
                    if searchResults.isEmpty {
                        if searchQuery.isEmpty {
                            // user hasn't typed text... we might want to show info about how to search (or what to search)
                            
                            //Text("Search for something")
                        } else if !isLoadingSearchResults && !isCancellingOutOfSearch
                            && matchingTagsForSearch.isEmpty && matchingSmartTagsForSearch.isEmpty {
                            // user typed text, but no results (notes, tags, or smart tags) were found
                            noSearchResultsView
                        }
                    }
                }
            }
            
        }
        .onAppear {
            setupViaOnAppear()
        }
        .onChange(of: navManager.path.count) { newCount in
            if Auth.auth().currentUser != nil {
                fetchMinutesList() // this is needed to fix the bug on iPad where it says "Loading minutes" forever after dismissing the paywall view
            }
        }
        .alert(isPresented: $showAlert) {
            Alert(title: Text("Notification"), message: Text(alertMessage), dismissButton: .default(Text("OK")))
        }
        .alert("Enjoying Minutes?", isPresented: $isShowingFeedbackAlert) {
            Button("Yes", role: .none) {
                requestReview()
                UserDefaults.standard.set(true, forKey: "hasGivenFeedback")
            }
            
            Button("No", role: .destructive) {
                isShowingFeedbackSheet = true
                UserDefaults.standard.set(true, forKey: "hasGivenFeedback")
            }
            Button("Skip", role:.cancel) {
                
            }
        } message: {
            Text("We'd love to hear your thoughts!")
        }
        .alert(isPresented: $showUpdateAlert) {
            Alert(title: Text("An important update is available"),
                  message: Text("You're not on the most recent version. You might encounter bugs or crashes. Update your app for the best experience."),
                  primaryButton: .default(Text("Update"), action: {
                      if let url = URL(string: "https://apps.apple.com/us/app/minutes-ai-notes-transcript/id6504206467") {
                          UIApplication.shared.open(url)
                      }
                  }),
                  secondaryButton: .cancel(Text("Back")))
        }
        .alert(isPresented: $showMacAppIsBetterAlert) {
            Alert(title: Text("Mac App Now Available"),
                  message: Text("You're currently running the Minutes AI iPad app on Mac.\n\nFor a better experience, try the Minutes AI app built for Mac."),
                  primaryButton: .default(Text("More Info"), action: {
                      if let url = URL(string: "https://myminutes.ai/#download") {
                          UIApplication.shared.open(url)
                      }
                  }),
                  secondaryButton: .cancel(Text("Back")))
        }
        .sheet(isPresented: $isShowingCreateTagAlert) {
            CreateTagAndTagNotesSheet(
                storageManager: storageManager,
                isPresented: $isShowingCreateTagAlert,
                existingTag: nil
            )
        }
        .alert("Delete Tag?", isPresented: $showDeleteTagAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                if let tag = tagToDelete {
                    let deleteTagUserID = Auth.auth().currentUser?.uid ?? ""
                    storageManager.deleteTag(
                        userID: deleteTagUserID,
                        tagID: tag.id,
                        newIDsOfMinutesObjects: []
                    ) { success in
                        if success {
                            selectedTagIds.remove(tag.id)
                        }
                    }
                }
            }
        } message: {
            Text("Are you sure you want to delete this tag? This action cannot be undone, but does not delete the notes associated with the tag.")
        }
        .alert("Rename Tag", isPresented: $isEditingTag) {
            TextField("Tag name", text: $editingTagName)
            Button("Cancel", role: .cancel) { }
            Button("Save") {
                let trimmedName = editingTagName.trimmingCharacters(in: .whitespacesAndNewlines)
                if let tag = editingTag,
                   !trimmedName.isEmpty &&
                    trimmedName.count <= Tag.maxNameLengthForStorage &&
                    (trimmedName.lowercased() == tag.name.lowercased() ||
                    !storageManager.tags.contains(where: { $0.name.lowercased() == trimmedName.lowercased() })) {
                    let renameTagUserID = Auth.auth().currentUser?.uid ?? ""
                    storageManager.updateTagName(
                        userID: renameTagUserID,
                        tagID: tag.id,
                        newName: trimmedName
                    ) { _ in
                        editingTag = nil
                        editingTagName = ""
                    }
                }
            }
        } message: {
            Text("Enter a new name for this tag")
        }
        .sheet(isPresented: $isShowingFeedbackSheet) {
            GiveFeedbackSheet()
        }
        .sheet(isPresented: $isShowingCreateTagSheet, onDismiss: {
            isArranging = false  // Reset the flag when sheet is dismissed
        }) {
            ManageTagsSheet(
                selectedTag: Binding(
                    get: { selectedTagForSheet },
                    set: { newValue in
                        if let tag = newValue {
                            selectedTagIds = Set([tag.id])
                            showOnlyUntagged = false
                        } else {
                            selectedTagIds = []
                        }
                    }
                ),
                isArranging: $isArranging,  // Pass the flag as a binding
                onCreateTagTapped: {
                    isShowingCreateTagSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        isShowingCreateTagAlert = true
                    }
                }
            )
        }
        .alert("Delete notes?", isPresented: $showDeleteSelectedAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                deleteSelectedMinutes()
            }
        } message: {
            Text("Are you sure you want to delete \(selectedMinuteIds.count) note\(selectedMinuteIds.count == 1 ? "" : "s")? This cannot be undone.")
        }
        .sheet(isPresented: $showTagSelectedSheet) {
            NavigationView {
                List(displayedTags) { tag in
                    Button(tag.name) {
                        HapticManager.feedback(.selection)
                        addSelectedMinutesToTag(tag)
                        showTagSelectedSheet = false
                    }
                }
                .listStyle(.insetGrouped)
                .navigationTitle("Tags")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            showTagSelectedSheet = false
                        }
                    }
                }
            }
        }
    }
    
    // MARK: - UI Elements
    
    private var topNav: some View {
        HStack {
            if purchasesManager.isUnlimited ?? true { // default to unlimited
                Text("Unlimited")
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .foregroundColor(.blue)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .background (
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(.blue.opacity(0.5), lineWidth: 1)
                            .foregroundStyle(.white)
                    )
                    .opacity(purchasesManager.hasLoadedCustomerInfo ? 1.0 : 0.0) // only show if we've finished loading customer info
                
            } else {
                Button(action: {
                    // Upgrade action
                    HapticManager.feedback(.action)
                    
                    // request info before showing paywall — we do this always now because an old paywall might be displayed soon after subscription expires
                    purchasesManager.getOfferingsAndConfigurePaywall {
                        navManager.path.append(ViewType.PaywallView)
                    }
                }) {
                    HStack {
                        Image(systemName: "bolt.fill")
                        Text("Upgrade")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.6))
                    .foregroundColor(.white)
                    .cornerRadius(5)
                    .font(.caption)
                    .fontWeight(.semibold)
                }
                .opacity(purchasesManager.hasLoadedCustomerInfo ? 1.0 : 0.0) // only show if we've finished loading customer info
            }
            
            if !isSelectMode {
                Button(action: {
                    HapticManager.feedback(.action)
                    isShowingFeedbackSheet = true
                }) {
                    Image(systemName: "questionmark.bubble")
                        .font(.title3)
                        .foregroundColor(.black)
                }
                .padding(.leading, 8)
            }
            
            Spacer()
            HStack(spacing: 12) {
                if isSelectMode {
                    Menu {
                        ForEach(displayedTags.prefix(4)) { tag in
                            Button(tag.name) {
                                HapticManager.feedback(.selection)
                                addSelectedMinutesToTag(tag)
                            }
                        }
                        Button("More tags") {
                            HapticManager.feedback(.action)
                            showTagSelectedSheet = true
                        }
                    } label: {
                        Image(systemName: "tag")
                            .font(.title3)
                            .foregroundColor(.black)
                    }
                    
                    Button(role: .destructive) {
                        HapticManager.feedback(.action)
                        showDeleteSelectedAlert = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.title3)
                    }
                    
                    Button {
                        HapticManager.feedback(.action)
                        isSelectMode = false
                        selectedMinuteIds = []
                    } label: {
                        Image(systemName: "checkmark.circle")
                            .font(.title3)
                            .foregroundColor(.black)
                    }
                } else {
                    if !selectedMinuteIds.isEmpty {
                        Menu {
                            ForEach(displayedTags.prefix(4)) { tag in
                                Button(tag.name) {
                                    HapticManager.feedback(.selection)
                                    addSelectedMinutesToTag(tag)
                                }
                            }
                            Button("More tags") {
                                HapticManager.feedback(.action)
                                showTagSelectedSheet = true
                            }
                        } label: {
                            Image(systemName: "tag")
                                .font(.title3)
                                .foregroundColor(.black)
                        }
                        
                        Button(role: .destructive) {
                            HapticManager.feedback(.action)
                            showDeleteSelectedAlert = true
                        } label: {
                            Image(systemName: "trash")
                                .font(.title3)
                        }
                    }
                    
                    Menu {
                        Button {
                            HapticManager.feedback(.action)
                            isSelectMode = true
                        } label: {
                            Label("Select", systemImage: "checkmark.circle")
                        }
                        
                        Divider()
                        
                        if smartTagsByDateForFilter.count >= 2 {
                        Menu {
                            ForEach(smartTagsByDateForFilter) { smartTag in
                                Button(smartTag.name) {
                                    HapticManager.feedback(.selection)
                                    applySmartTagFromMenu(smartTag)
                                }
                            }
                        } label: {
                            Label("Filter by date", systemImage: "calendar")
                        }
                    }
                    if smartTagsByLanguage.count >= 2 {
                        Menu {
                            ForEach(smartTagsByLanguage) { smartTag in
                                Button(smartTag.name) {
                                    HapticManager.feedback(.selection)
                                    applySmartTagFromMenu(smartTag)
                                }
                            }
                        } label: {
                            Label("Filter by language", systemImage: "globe")
                        }
                    }
                    if smartTagsByType.count >= 2 {
                        Menu {
                            ForEach(smartTagsByType) { smartTag in
                                Button(smartTag.name) {
                                    HapticManager.feedback(.selection)
                                    applySmartTagFromMenu(smartTag)
                                }
                            }
                        } label: {
                            Label("Filter by type", systemImage: "document")
                        }
                    }
                    
                    Divider()
                    
                    Button {
                        HapticManager.feedback(.action)
                        showTagsRow.toggle()
                    } label: {
                        Label(showTagsRow ? "Hide tags" : "Use tags", systemImage: showTagsRow ? "tag.slash" : "tag")
                    }
                    
                    if showTagsRow {
                        Button {
                            HapticManager.feedback(.action)
                            isShowingCreateTagSheet = true
                            PostHogSDK.shared.capture("manage_tags_button_tapped")
                        } label: {
                            Label("Manage tags", systemImage: "tag")
                        }
                    }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.title3)
                            .foregroundColor(.black)
                    }
                    
                    Button {
                        HapticManager.feedback(.action)
                        navManager.path.append(ViewType.SettingsView)
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.title3)
                            .foregroundColor(.black)
                    }
                }
            }
        }
        .frame(minHeight: 40) // setting a minumum height because the "Upgrade" and "Unlimited" buttons are slightly different heights — which causes the views to jump on first load
        .padding()
        .overlay(
            VStack {
                Spacer()
                Divider()
                    .opacity(isScrolling ? 1 : 0)
            }
        )
    }
    
    private var headerText: some View {
        HStack {
            Text("My minutes")
                .font(.title)
                .bold()
                .padding(.horizontal)
            Spacer()
        }
    }
    
    /// Suggested section when search is focused but query is empty: smart tags.
    @ViewBuilder
    private var searchSuggestedView: some View {
        if suggestedSmartTags.isEmpty {
            Color.clear.frame(height: 20)
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("Suggested")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestedSmartTags) { smartTag in
                            Button(action: {
                                HapticManager.feedback(.selection)
                                applySmartTagFilterAndExitSearch(smartTag: smartTag)
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: smartTagIcon(smartTag.category))
                                        .font(.system(size: 12))
                                    Text(smartTag.name)
                                    Text("\(smartTag.count)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .padding(.vertical, 8)
                                .padding(.horizontal, 12)
                                .background(Color(.secondarySystemBackground))
                                .foregroundColor(.primary)
                                .cornerRadius(20)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
            .padding()
        }
    }
    
    private func smartTagIcon(_ category: SmartTagCategory) -> String {
        switch category {
        case .date: return "calendar"
        case .type: return "document"
        case .language: return "globe"
        }
    }
    
    /// One row of tappable tag or smart tag pills for search results header.
    private func searchFilterTagsRow(tags: [Tag], smartTags: [SmartTagItem] = []) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(tags) { tag in
                    Button(action: {
                        HapticManager.feedback(.selection)
                        applyTagFilterAndExitSearch(tag: tag)
                    }) {
                        Text(tag.name)
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 12)
                            .background(Color(.secondarySystemBackground))
                            .foregroundColor(.primary)
                            .cornerRadius(20)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                ForEach(smartTags) { smartTag in
                    Button(action: {
                        HapticManager.feedback(.selection)
                        applySmartTagFilterAndExitSearch(smartTag: smartTag)
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: smartTagIcon(smartTag.category))
                                .font(.system(size: 11))
                            Text(smartTag.name)
                            Text("\(smartTag.count)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .padding(.vertical, 6)
                        .padding(.horizontal, 12)
                        .background(Color(.secondarySystemBackground))
                        .foregroundColor(.primary)
                        .cornerRadius(20)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 4)
        }
    }
    
    private func applyTagFilterAndExitSearch(tag: Tag) {
        searchQuery = ""
        searchResults = []
        searchBarIsFocused = false
        selectedSmartTagId = nil
        showOnlyUntagged = false
        selectedTagIds = Set([tag.id])
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
    
    private func applySmartTagFilterAndExitSearch(smartTag: SmartTagItem) {
        searchQuery = ""
        searchResults = []
        searchBarIsFocused = false
        selectedTagIds = []
        showOnlyUntagged = false
        selectedSmartTagId = smartTag.id
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
    
    /// Apply smart tag filter from the top filter menu; shows the pill in the HStack.
    private func applySmartTagFromMenu(_ smartTag: SmartTagItem) {
        selectedTagIds = []
        showOnlyUntagged = false
        selectedSmartTagId = smartTag.id
        if inSearchMode {
            searchQuery = ""
            searchResults = []
            searchBarIsFocused = false
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }
    
    private var searchBar: some View {
        VStack {
            HStack {
                SearchBar(
                    text: $searchQuery,
                    isFocused: $searchBarIsFocused,
                    placeholder: "Search notes and transcripts",
                    onSearchTextChanged: {
                        if searchQuery.isEmpty {
                            searchResults = [] // clear results if the search query is empty
                        } else {
                            performSearch()
                        }
                    }, onSearchBarSearchButtonClicked: {
                        performSearch()
                        
                        PostHogSDK.shared.capture("keyboard_search_button_tapped", properties: ["search_query": searchQuery])
                    }
                )
                .padding(.leading, 0)
                .padding(.trailing, 0)
                
                if !searchQuery.isEmpty || searchBarIsFocused {
                    Button("Cancel") {
                        isCancellingOutOfSearch = true
                        
                        searchResults = [] // first remove all search results
                        scrollOffset = 0

                        withAnimation {
                            searchQuery = ""
                            searchBarIsFocused = false
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            isCancellingOutOfSearch = false
                        }
                    }
                    .foregroundColor(.accentColor)
                    .padding(.trailing, 8)
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 8)
            .animation(.default, value: searchQuery)
        }
        .overlay(
            VStack {
                Spacer()
                Divider()
                    .opacity(isScrolling && inSearchMode ? 1 : 0)
            }
        )
    }
    
    private var isAllSelected: Bool {
        selectedTagIds.isEmpty && selectedSmartTagId == nil && !showOnlyUntagged
    }
    
    /// Tags whose name contains the current search query (for search results header).
    private var matchingTagsForSearch: [Tag] {
        guard !searchQuery.isEmpty else { return [] }
        let q = searchQuery.lowercased()
        return storageManager.tags.filter { $0.name.lowercased().contains(q) }
    }
    
    /// Smart tags whose name contains the current search query (for search results header).
    private var matchingSmartTagsForSearch: [SmartTagItem] {
        guard !searchQuery.isEmpty else { return [] }
        let q = searchQuery.lowercased()
        return smartTags.filter { $0.name.lowercased().contains(q) }
    }
    
    private var smartTagsByDate: [SmartTagItem] { smartTags.filter { $0.category == .date } }
    private var smartTagsByLanguage: [SmartTagItem] { smartTags.filter { $0.category == .language } }
    private var smartTagsByType: [SmartTagItem] { smartTags.filter { $0.category == .type } }
    
    /// Suggested pills when search is empty: date (This week, Last week), plus language and type smart tags.
    private var suggestedSmartTags: [SmartTagItem] {
        let dateSuggested = smartTags.filter { ["date_this_week", "date_last_week"].contains($0.id) }
        return dateSuggested + smartTagsByLanguage + smartTagsByType
    }
    
    /// Date smart tags for the filter menu only: This week, Last week (no Yesterday nor weekday pills in submenu).
    private var smartTagsByDateForFilter: [SmartTagItem] {
        smartTagsByDate.filter { ["date_this_week", "date_last_week"].contains($0.id) }
    }
    
    private var tagsHeader: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                ScrollViewReader { scrollProxy in
                    HStack(spacing: 4) {
                        // "All" pill: tap deselects any tag filter
                        Button(action: {
                            HapticManager.feedback(.selection)
                            selectedTagIds = []
                            selectedSmartTagId = nil
                            showOnlyUntagged = false
                        }) {
                            Text("All")
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .padding(.vertical, 6)
                                .padding(.horizontal, 14)
                                .background(isAllSelected ? Color(.secondarySystemBackground) : Color.clear)
                                .foregroundColor(isAllSelected ? Color.primary.opacity(0.7) : .black)
                                .cornerRadius(50)
                        }
                        .buttonStyle(PlainButtonStyle())
                        
                        // Smart tag pill (shown when user selected a smart tag from search); dotted border to differentiate from manual tags
                        if let smartTagId = selectedSmartTagId, let smartTag = smartTags.first(where: { $0.id == smartTagId }) {
                            smartTagPillButton(smartTag: smartTag)
                                .padding(.trailing, 4)
                        }
                        
                        ForEach(displayedTags) { tag in
                            tagButton(tag: tag)
                                .padding(.trailing, 4)
                        }
                        
                        // Ellipsis: "Minutes not tagged", "Manage tags", and AND/OR when multiple tags
                        Menu {
                            Button {
                                HapticManager.feedback(.action)
                                showOnlyUntagged = true
                                selectedTagIds = []
                                selectedSmartTagId = nil
                            } label: {
                                Label("Minutes not tagged", systemImage: "tag.slash")
                            }
                            if selectedTagIds.count >= 2 {
                                Button {
                                    HapticManager.feedback(.action)
                                    tagFilterCombineMode = .any
                                } label: {
                                    Label("Match any tag", systemImage: tagFilterCombineMode == .any ? "checkmark.circle.fill" : "circle")
                                }
                                Button {
                                    HapticManager.feedback(.action)
                                    tagFilterCombineMode = .all
                                } label: {
                                    Label("Match all tags", systemImage: tagFilterCombineMode == .all ? "checkmark.circle.fill" : "circle")
                                }
                            }
                            Button {
                                HapticManager.feedback(.action)
                                isShowingCreateTagSheet = true
                                PostHogSDK.shared.capture("manage_tags_button_tapped")
                            } label: {
                                Label("Manage tags", systemImage: "tag")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .padding(.vertical, 6)
                                .padding(.horizontal, 14)
                                .foregroundColor(.black)
                                .cornerRadius(50)
                        }
                        
                        Spacer()
                    }
                    .padding(.horizontal)
                }
            }
            .overlay(
                GeometryReader { geometry in
                    if geometry.size.width < geometry.frame(in: .global).maxX {
                        Rectangle()
                            .fill(Color.gray.opacity(0.2))
                            .frame(height: 2)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal)
                            .overlay(
                                Rectangle()
                                    .fill(Color.gray.opacity(0.5))
                                    .frame(width: max(40, geometry.size.width * (geometry.size.width / geometry.frame(in: .global).maxX)), height: 2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal)
                            )
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
            )
            .padding(.bottom, 8)
        }
        .opacity(storageManager.hasLoadedTags ? 1.0 : 0.0) // keep this view hidden until tags are loaded
    }
    
    private var tagsOnboardingBanner: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Organise your minutes with tags")
                        .font(.headline)
                        .foregroundColor(.primary)
                    Text("Group your notes by project or topic to find them easier")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Button {
                        HapticManager.feedback(.action)
                        handleTagsOnboardingBannerCreateTag()
                    } label: {
                        Text("Create your first tag")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.white)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 10)
                            .background(Color.blue)
                            .cornerRadius(20)
                    }
                    .padding(.top, 8)
                }
                Spacer()
                Button {
                    HapticManager.feedback(.action)
                    handleTagsOnboardingBannerDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                        .padding(6)
                        .contentShape(Rectangle())
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.blue.opacity(0.05))
        )
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
    
    private var loadingMinutesView: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                VStack (spacing: 5) {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.1))
                            .frame(width: 60, height: 60)
                        ProgressView()
                    }
                    Text("Loading your minutes")
                        .padding(.top, 10)
                        .font(.callout)
                        .foregroundStyle(.gray)
                    
                }
                Spacer()
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, 20)
            .cornerRadius(12)
            .padding()
            Spacer()
        }
    }
    
    private var errorLoadingMinutesView: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                VStack (spacing: 5) {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.1))
                            .frame(width: 60, height: 60)
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(.blue)
                    }
                    Text("Error loading minutes")
                        .fontWeight(.medium)
                        .padding(.top, 7)
                    Text("Make sure you're connected to the internet")
                        .font(.callout)
                        .foregroundStyle(.gray)
                        .padding(.horizontal)
                }
                Spacer()
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, 40)
            .padding(.top, 40) // to offset for header text
            .cornerRadius(12)
            .padding()
            Spacer()
        }
    }
    
    private var noMinutesView: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                VStack (spacing: 5) {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.1))
                            .frame(width: 60, height: 60)
                        Image(systemName: "clock")
                            .font(.system(size: 30))
                            .foregroundStyle(.blue)
                    }
                    Text("No minutes yet")
                        .fontWeight(.medium)
                        .padding(.top, 7)
                    Text("Tap the button below to start")
                        .font(.callout)
                        .foregroundStyle(.gray)
                        .padding(.horizontal)
                }
                Spacer()
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, 40)
            .padding(.top, 40) // to offset for header text
            .cornerRadius(12)
            .padding()
            Spacer()
        }
    }
    
    private var noFilteredMinutesView: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                VStack (spacing: 5) {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.1))
                            .frame(width: 60, height: 60)
                        Image(systemName: "clock")
                            .font(.system(size: 30))
                            .foregroundStyle(.blue)
                    }
                    Text(showOnlyUntagged ? "No minutes without tags" : "No minutes for this filter")
                        .fontWeight(.medium)
                        .padding(.top, 7)
                    Text(showOnlyUntagged ? "Assign tags from the note's menu to see it here." : "Tap \"All\" or change the selected tags to see more minutes.")
                        .font(.callout)
                        .foregroundStyle(.gray)
                        .padding(.horizontal)
                }
                Spacer()
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, 40)
            .padding(.top, 80) // to offset for header text, search bar, and tags
            .cornerRadius(12)
            .padding()
            Spacer()
        }
    }
    
    private var noSearchResultsView: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                VStack (spacing: 5) {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.1))
                            .frame(width: 60, height: 60)
                        Image(systemName:"magnifyingglass")
                            .font(.system(size: 30))
                            .foregroundStyle(.blue)
                    }
                    Text("No Results for \"\(searchQuery)\"")
                        .fontWeight(.medium)
                        .padding(.top, 7)
                    Text("Check the spelling or try a new search.")
                        .font(.callout)
                        .foregroundStyle(.gray)
                        .padding(.horizontal)
                }
                Spacer()
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, 40)
            .padding(.top, 30) // to offset for search bar
            .cornerRadius(12)
            .padding()
            Spacer()
        }
        
//        VStack(spacing: 20) {
//            Image(systemName: "magnifyingglass")
//                .resizable()
//                .aspectRatio(contentMode: .fit)
//                .frame(width: 60, height: 60)
//                .foregroundColor(.black)
//            
//            Text("No Results for \"\(searchQuery)\"")
//                .font(.title3)
//                .foregroundColor(.black)
//                .multilineTextAlignment(.center)
//                //.lineLimit(1)
//                .truncationMode(.tail)
//                .padding(.horizontal, 15)
//            
//            Text("Check the spelling or try a new search.")
//                .font(.system(size: 16))
//                .foregroundColor(.gray)
//                .multilineTextAlignment(.center)
//                .padding(.horizontal, 15)
//        }
//        .frame(maxWidth: .infinity)
//        .padding()
    }
    
    private var filteredMinutesView: some View {
        LazyVStack(spacing: 10) {
            if isAllSelected {
                // Only show pending uploads on "All minutes"
                ForEach(storageManager.pendingUploadRecordedAudioFiles.sorted(by: { $0.createdAt > $1.createdAt }), id: \.uuid) { pendingUpload in
                    ProcessingUploadRow(
                        date: pendingUpload.createdAt,
                        duration: formatDuration(seconds: Int(pendingUpload.recordingDuration)),
                        processingText: pendingUpload.processingStatus?.rawValue ?? "Processing") {
                            print("retry row tapped")
                        }
                        .id("pendingUpload-\(pendingUpload.uuid)") // unique ID so that UI refreshes when an item with the same ID is removed from pending array and added to main array
                }
                
            }
            
            ForEach(filteredMinutesDisplayDataList.sorted(by: { $0.dateCreated > $1.dateCreated }), id: \.id) { note in
                NoteRow(
                    id: note.id,
                    title: note.name,
                    emoji: note.emoji,
                    date: note.dateCreated,
                    durationInSeconds: note.durationInSeconds,
                    minuteType: note.minuteType,
                    action: {
                        HapticManager.feedback(.selection)
                        let navigateToMinutesInfo = NavigateToMinutesInfo(minutesID: note.id, searchQuery: nil)
                        navManager.path.append(navigateToMinutesInfo)
                    },
                    isSelectMode: isSelectMode,
                    isSelected: selectedMinuteIds.contains(note.id),
                    onSelectToggle: {
                        if selectedMinuteIds.contains(note.id) {
                            selectedMinuteIds.remove(note.id)
                        } else {
                            selectedMinuteIds.insert(note.id)
                        }
                    }
                )
                .id("minute-\(note.id)") // unique ID so that UI refreshes when an item with the same ID is removed from pending array and added to main array
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }
            .animation(.easeOut(duration: 0.2), value: "\(selectedTagIds.count)-\(showOnlyUntagged)-\(selectedSmartTagId ?? "")")
            
            
        }
        .id(storageManager.refreshHack) // We toggle this every time a data change is made in order to fix a bug on App Store builds where the home screen was not refreshing automatically
        .padding(.horizontal)
        .padding(.top, 5)
        .padding(.bottom, 80)
    }
    
    private var newMinutesButton: some View {
        GeometryReader { geometry in
            VStack {
                Spacer()
                Button(action: {
                    if Auth.auth().currentUser != nil {
                        // New Minutes action
                        HapticManager.feedback(.action)
                        isNewMinutesSheetPresented = true
                    } else {
                        // user is nil, force log out
                        autoLogoutUser()
                    }
                }) {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .fontWeight(.medium)
                        Text("New Minutes")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(50)
                    .fontWeight(.bold)
                    .shadow(radius: 4, x: 0, y:4)
                }
                .padding(.bottom)
                .padding(.horizontal)
                .sheet(isPresented: $isNewMinutesSheetPresented) {
                    NewMinutesSheet(sheetHeight: $newMinutesSheetHeight)
                        .presentationDetents([.height(newMinutesSheetHeight)])
                }
                .frame(maxWidth: horizontalSizeClass == .regular ? min(geometry.size.width, 600) : geometry.size.width)
                
                
            }
            .frame(maxWidth: .infinity)
            .ignoresSafeArea(.keyboard, edges: .bottom) // Prevent the button from adjusting for the keyboard
        }
    }
    
    // MARK: - Functions
    
    private func setupViaOnAppear() {
        if Auth.auth().currentUser != nil {
            fetchMinutesList()
            for pendingUploadRecordedAudioFile in storageManager.pendingUploadRecordedAudioFiles {
                if pendingUploadRecordedAudioFile.currentlyUploadingOrProcessing == false {
                    processPendingUpload(pendingUploadRecordedAudioFile)
                }
            }
            
            Task {
                let _ = try? await purchasesManager.syncPurchasesIfNeeded()
                
                purchasesManager.checkIfUnlimited { isUnlimited in
                    //
                }
            }
            
            // Critical update available
            if !UserDefaults.standard.bool(forKey: Constants.hasShownCriticalUpdateAlertKey) && remoteConfigManager.showCriticalUpdateAlert == true {
                showUpdateAlert = true
                UserDefaults.standard.set(true, forKey: Constants.hasShownCriticalUpdateAlertKey)
            }
            
            // If user is running iOS app on Mac, tell them that the Mac app is better
            if isiOSAppOnMac && !UserDefaults.standard.bool(forKey: Constants.hasShownMacAppIsBetterAlertKey) {
                showMacAppIsBetterAlert = true
                UserDefaults.standard.set(true, forKey: Constants.hasShownMacAppIsBetterAlertKey)
            }
            
        } else {
            // Allow staying on home without login; load sample notes so recipients can try the app
            storageManager.loadSampleDataForDebug()
            hasLoadedMinutes = true
        }
        loadUserEmail()
        
        // NOTE: we only checked for revoked token during user migration of SIWA users (when the app was transferred to a different App Store Connect team)
        //checkForRevokedTokenIfNeeded()
    }
    
    private func smartTagPillButton(smartTag: SmartTagItem) -> some View {
        Button(action: {
            HapticManager.feedback(.selection)
            selectedSmartTagId = nil
        }) {
            HStack(spacing: 4) {
                Image(systemName: smartTagIcon(smartTag.category))
                    .font(.system(size: 11))
                Text(smartTag.name)
                if !debugHidePillCount {
                    Text("|")
                        .font(.system(size: 12))
                        .fontWeight(.medium)
                    Text("\(smartTag.count)")
                        .font(.system(size: 12))
                        .fontWeight(.medium)
                }
            }
            .font(.subheadline)
            .fontWeight(.medium)
            .padding(.vertical, 6)
            .padding(.horizontal, 14)
            .background(Color.black.opacity(0.7))
            .foregroundColor(.white)
            .cornerRadius(50)
        }
        .buttonStyle(PlainButtonStyle())
    }
    
    private func handleTagsOnboardingBannerDismiss() {
        debugStartTaggingBannerEnabled = false
        showTagsRow = false
    }
    
    private func handleTagsOnboardingBannerCreateTag() {
        debugStartTaggingBannerEnabled = false
        showTagsRow = true
        isShowingCreateTagAlert = true
    }
    
    private func tagButton(tag: Tag) -> some View {
        let isSelected = selectedTagIds.contains(tag.id)
        let count = tag.idsOfMinutesObjects.count
        return Button(action: {
            HapticManager.feedback(.selection)
            if isSelected {
                selectedTagIds.remove(tag.id)
            } else {
                showOnlyUntagged = false
                selectedSmartTagId = nil
                selectedTagIds = Set([tag.id])
            }
        }) {
            HStack(spacing: 4) {
                Text(tag.name)
                if isSelected && !debugHidePillCount {
                    Text("|")
                        .font(.system(size: 12))
                        .fontWeight(.medium)
                    Text("\(count)")
                        .font(.system(size: 12))
                        .fontWeight(.medium)
                }
            }
            .font(.subheadline)
            .fontWeight(.medium)
            .padding(.vertical, 6)
            .padding(.horizontal, 14)
            .background(isSelected ? Color.black.opacity(0.7) : Color.clear)
            .foregroundColor(isSelected ? .white : .black)
            .cornerRadius(50)
        }
        .buttonStyle(PlainButtonStyle())
        .opacity(isSelected ? 1 : 0.9)
        .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.7, blendDuration: 0.2), value: isSelected)
        .contextMenu {
            Button {
                HapticManager.feedback(.action)
                editingTag = tag
                editingTagName = tag.name
                isEditingTag = true
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            
            Button {
                HapticManager.feedback(.action)
                isArranging = true
                isShowingCreateTagSheet = true
            } label: {
                Label("Arrange", systemImage: "arrow.left.arrow.right")
            }
            
            Button(role: .destructive) {
                HapticManager.feedback(.warning)
                tagToDelete = tag
                showDeleteTagAlert = true
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
    
    private func loadUserEmail() {
        userEmail = Auth.auth().currentUser?.email ?? "no email"
    }
    
    func requestReview() {
        if #available(iOS 14.0, *) {
            if let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene {
                SKStoreReviewController.requestReview(in: scene)
            }
        } else {
            // Fallback on earlier versions
            SKStoreReviewController.requestReview()
        }
    }
    
    private func fetchRemoteConfig() async throws -> String {
        let remoteConfig = RemoteConfig.remoteConfig()
        
        do {
            let status = try await remoteConfig.fetchAndActivate()
            
            switch status {
            case .successFetchedFromRemote:
                print("✅ New config fetched and activated from Remote Config")
            case .successUsingPreFetchedData:
                print("ℹ️ Pre-existing config activated")
            case .error:
                print("⚠️ Error activating config")
                throw NSError(domain: "RemoteConfigError", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to activate remote config"])
            @unknown default:
                print("Unknown status")
            }
            
            let lastCriticalUpdate = remoteConfig["lastCriticalUpdate"].stringValue
            print("📱 Fetched lastCriticalUpdate: \(lastCriticalUpdate)")
            return lastCriticalUpdate
        } catch {
            print("❌ Error fetching remote config: \(error.localizedDescription)")
            throw error
        }
    }
    
    private func fetchMinutesList() {
        if hasLoadedMinutes == false {
            // if we haven't loaded minutes, force-recreate the real-time listeners
            // needed if user is auto-logged out and then logs back in (which can happen if token is revoked)
            // this will ensure that real-time listeners are correctly setup afer logging in
            // this is also needed on old iPads... because `hasLoadedMinutes` is still set to `false` for some bizarre reason
            storageManager.stopRealTimeListeners()
        }
        
        guard storageManager.needsToStartRealTimeListeners(userID: Auth.auth().currentUser?.uid ?? "Error") == true else {
            hasLoadedMinutes = true // just to be safe
            return
        }
        
        storageManager.startRealTimeListenerForMinutes(userID: Auth.auth().currentUser?.uid ?? "Error") { error in
            
            if let error = error {
                // show error state IF we haven't yet loaded any minutes successfully
                withAnimation {
                    errorLoadingMinutes = true
                }
                
                if !hasLoadedMinutes {
                    // we haven't successfully loaded any minutes yet, and we're receiving errors
                    PostHogSDK.shared.capture("loading_minutes_initially_error", properties: ["error": error.localizedDescription])
                }
            } else {
                // no error — all is good
                //withAnimation {
                    errorLoadingMinutes = false
                    hasLoadedMinutes = true
                //}
            }
        }
    }
    
    private func deleteSelectedMinutes() {
        let userID = Auth.auth().currentUser?.uid ?? "error"
        for minuteId in selectedMinuteIds {
            guard let note = displayedMinutesList.first(where: { $0.id == minuteId }) else { continue }
            StorageManager.deleteMinutesObjectFromFirebase(userID: userID, minutesID: minuteId, minuteType: note.minuteType) { _ in }
        }
        selectedMinuteIds = []
        isSelectMode = false
    }
    
    private func addSelectedMinutesToTag(_ tag: Tag) {
        let userID = Auth.auth().currentUser?.uid ?? ""
        var updatedIds = tag.idsOfMinutesObjects
        for id in selectedMinuteIds where !updatedIds.contains(id) {
            updatedIds.append(id)
        }
        storageManager.updateTagMinutesObjects(userID: userID, tagID: tag.id, newIDsOfMinutesObjects: updatedIds) { _ in }
    }
    
    private func performSearch() {
        isLoadingSearchResults = true
        
        Task {
            let results = await storageManager.searchMinutes(query: searchQuery)
            
            // Update the UI on the main thread (filter out notes hidden by Tags Debug)
            DispatchQueue.main.async {
                let hidden = self.debugHiddenMinuteIds
                self.searchResults = results.filter { !hidden.contains($0.minutesID) }
                self.isLoadingSearchResults = false

                // Print results (if necessary for debugging)
//                for result in self.searchResults {
//                    print("🔹 Found Match in '\(result.name)' (\(result.emoji))")
//                    print("   - Name Matches: \(result.nameMatches ? "✅ Yes" : "❌ No")")
//
//                    if !result.noteSnippets.isEmpty {
//                        print("   - Note Snippets:")
//                        for snippet in result.noteSnippets {
//                            print("     ➝ \(snippet.fullString)")
//                        }
//                    }
//
//                    if !result.matchingSpeakers.isEmpty {
//                        print("   - Matching Speakers:")
//                        for speaker in result.matchingSpeakers {
//                            print("     🎙️ \(speaker.speakerLabel ?? "Unknown Speaker")")
//                        }
//                    }
//
//                    if !result.transcriptSnippets.isEmpty {
//                        print("   - Transcript Snippets:")
//                        for snippet in result.transcriptSnippets {
//                            print("     🗣️ \(snippet.speakerLabel ?? "Unknown Speaker"): \(snippet.fullString)")
//                        }
//                    }
//                    print("-------------------------------------------------")
//                }
            }
        }
    }
    
    private func processPendingUpload(_ pendingUpload: PendingUploadRecordedAudioFile) {
        Task {
            
            // NOTE: this should essentially never happen... the user should be forced back to the login screen if they're not logged in
            guard let userId = Auth.auth().currentUser?.uid else {
                print("Error: User ID is nil")
                PostHogSDK.shared.capture("process_pending_upload_user_id_error")
                return
            }
            
            beginBackgroundTaskForPendingUpload(uuid: pendingUpload.uuid)
            
            storageManager.processAudioRecordingAndGenerateNotes(
                userId: userId,
                audioFilename: pendingUpload.fileName,
                audioDownloadURL: pendingUpload.downloadURL,
                dateCreated: pendingUpload.createdAt,
                audioDurationSeconds: pendingUpload.recordingDuration,
                transcriptLanguageCode: pendingUpload.transcriptLanguageCode,
                outputLanguageCode: pendingUpload.outputLanguageCode,
                recordingDescription: pendingUpload.recordingDescription,
                additionalInstructions: pendingUpload.additionalInstructions,
                keywordString: pendingUpload.keywordString,
                minuteType: .audioRecording,
                uuidToSave: pendingUpload.uuid) { progress in
                    // Handle progress updates here if needed
                    print("processing \(progress)")
                } onTranscriptionComplete: { transcriptData in
                    print("Transcription successful: \(transcriptData.transcriptObj)")
                } onNotesGenerated: { notes, emoji, title in
                    print("Notes:", notes)
                    print("Emoji:", emoji)
                    print("Title:", title)
                } onError: { error in
                    print("Error: \(error.localizedDescription)")
                    
                    endBackgroundTaskForPendingUpload(uuid: pendingUpload.uuid)
                } onCompletion: { displayData, success in
                    endBackgroundTaskForPendingUpload(uuid: pendingUpload.uuid)
                    
                    // update the number of notes that a user has created
                    purchasesManager.checkIfUserExceededFreeLimit(userID: userId) { hasExceededFreeLimit in
                        //
                    }
                }
        }
    }
    
    private func beginBackgroundTaskForPendingUpload(uuid: String) {
        // begin background task — so that our app can continue processing for up to 30 seconds after the app is backgrounded
        
        let backgroundTaskIdentifier = UIApplication.shared.beginBackgroundTask {
            self.endBackgroundTaskForPendingUpload(uuid: uuid)
            print("background task for \(uuid) time expired")
        }
        
        backgroundTasksForPendingUploads.append(PendingUploadBackgroundTask(uuidForRecordedAudioFile: uuid, backgroundTaskIdentifier: backgroundTaskIdentifier))
    }
    
    private func endBackgroundTaskForPendingUpload(uuid: String) {
        if let index = backgroundTasksForPendingUploads.firstIndex(where: { $0.uuidForRecordedAudioFile == uuid }) {
            let backgroundTaskIdentifier = backgroundTasksForPendingUploads[index].backgroundTaskIdentifier
            if backgroundTaskIdentifier != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundTaskIdentifier)
                print("background task for \(uuid) ended")
            }
            
            backgroundTasksForPendingUploads.remove(at: index)
        }
    }
    
    // NOTE: we check validity of token so that we can force-log-out users if necessary — specifically needed for user migration of SIWA users
    func checkForRevokedTokenIfNeeded() {
        let key = "lastTokenCheckDate"
        let now = Date()
        let lastCheck = UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast

        // Only check if more than 15 minutes have passed
        if now.timeIntervalSince(lastCheck) < 15 * 60 {
            return
        }

        UserDefaults.standard.set(now, forKey: key)
        
        Auth.auth().currentUser?.getIDTokenResult(forcingRefresh: true) { result, error in
            if let error = error as NSError? {
                let authErrorCode = AuthErrorCode(rawValue: error.code)
                switch authErrorCode {
                case .userTokenExpired, .invalidUserToken: // These errors indicate a revoked or invalidated token
                    autoLogoutUser()
                default:
                    print("Token refresh failed: \(error.localizedDescription)")
                }
            }
        }
    }
    
    private func showSignInRequiredAlert() {
        // NOTE: we show the alert this way because standard SwiftUI alerts disappear when this view disappears
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { // Add a short delay
            if let rootVC = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows })
                .first(where: { $0.isKeyWindow })?.rootViewController {
                
                let alert = UIAlertController(title: "Sign in required", message: "Please sign in again to continue using the app", preferredStyle: .alert)
                let okAction = UIAlertAction(title: "OK", style: .default, handler: nil)
                alert.addAction(okAction)
                
                rootVC.present(alert, animated: true)
            }
        }
    }
    
    private func autoLogoutUser() {
        // User isn't logged in, force log out
        showSignInRequiredAlert()
        authStore.logout()
        storageManager.stopRealTimeListeners()
        navManager.returnToRoot()
        hasLoadedMinutes = false
    }
    
}

// Add this helper function at the end of the struct
func compareVersions(_ version1: String, _ version2: String) -> ComparisonResult {
    print("comparing versions", version1, version2)
    let v1Components = version1.components(separatedBy: ".")
    let v2Components = version2.components(separatedBy: ".")
    
    for i in 0..<max(v1Components.count, v2Components.count) {
        let v1 = i < v1Components.count ? Int(v1Components[i]) ?? 0 : 0
        let v2 = i < v2Components.count ? Int(v2Components[i]) ?? 0 : 0
        
        if v1 < v2 {
            print("v1<v2")
            return .orderedAscending
        } else if v1 > v2 {
            print("v1>v2")

            return .orderedDescending
        }
    }
    
    return .orderedSame
}

struct HomePageView_Previews: PreviewProvider {

    static var previews: some View {
        HomePageView(isShowingFeedbackAlert: .constant(false))
    }
}

// MARK: - Create Tag and Tag Notes Sheet
/// Sheet: create a new tag by name, then optionally apply it to recent notes via multi-select.
/// Can also edit an existing tag when `existingTag` is provided.
struct CreateTagAndTagNotesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var storageManager: StorageManager
    @Binding var isPresented: Bool
    
    let existingTag: Tag?
    
    @State private var tagName = ""
    @State private var selectedMinuteIds: Set<String> = []
    @State private var isSaving = false
    @FocusState private var isTagNameFocused: Bool
    
    init(storageManager: StorageManager, isPresented: Binding<Bool>, existingTag: Tag? = nil) {
        self.storageManager = storageManager
        self._isPresented = isPresented
        self.existingTag = existingTag
    }
    
    private var recentNotes: [MinutesDisplayData] {
        storageManager.minutesDisplayDataList.sorted { $0.dateCreated > $1.dateCreated }
    }
    
    private var tagUserID: String {
        Auth.auth().currentUser?.uid ?? ""
    }
    
    private var notesHeaderText: String {
        if tagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Tag your recent notes"
        } else {
            return "Tag \"\(tagName)\" your recent notes"
        }
    }
    
    var body: some View {
        NavigationView {
            List {
                // Tag name section
                Section {
                    TextField("Tag name", text: $tagName)
                        .focused($isTagNameFocused)
                } header: {
                    Text("Tag name")
                }
                
                // Tag your recent notes section
                Section {
                    ForEach(recentNotes) { note in
                        HStack(spacing: 12) {
                            // Emoji circle
                            ZStack {
                                Circle()
                                    .fill(Color.blue.opacity(0.1))
                                    .frame(width: 45, height: 45)
                                Text(String(note.emoji.prefix(1)))
                                    .font(.system(size: 18))
                            }
                            
                            // Title and date/duration
                            VStack(alignment: .leading, spacing: 0) {
                                Text(note.name.isEmpty ? "Untitled" : note.name)
                                    .lineLimit(1)
                                    .font(.headline)
                                
                                HStack(spacing: 3) {
                                    Text(dateOrTime(for: note.dateCreated))
                                    
                                    // Only show duration if it's NOT a YouTube video with zero duration
                                    if (note.minuteType == .youtubeVideo && note.durationInSeconds == 0) == false {
                                        Text("•")
                                        Text(formatDuration(seconds: note.durationInSeconds))
                                    }
                                }
                                .foregroundStyle(.gray)
                                .font(.subheadline)
                                .lineLimit(1)
                            }
                            
                            Spacer()
                            
                            // Selection icon
                            Image(systemName: selectedMinuteIds.contains(note.id) ? "checkmark.circle" : "plus.circle")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(selectedMinuteIds.contains(note.id) ? Color.accentColor : .secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if selectedMinuteIds.contains(note.id) {
                                selectedMinuteIds.remove(note.id)
                            } else {
                                selectedMinuteIds.insert(note.id)
                            }
                        }
                    }
                } header: {
                    Text(notesHeaderText)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(existingTag == nil ? "New Tag" : "Edit Tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveTag()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(.blue)
                    .disabled(tagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                }
            }
        }
        .onAppear {
            if let tag = existingTag {
                tagName = tag.name
                selectedMinuteIds = Set(tag.idsOfMinutesObjects)
            }
            isTagNameFocused = true
        }
    }
    
    private func dateOrTime(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            let formatter = DateFormatter()
            formatter.timeStyle = .short
            return formatter.string(from: date)
        } else {
            let formatter = DateFormatter()
            formatter.dateStyle = .short
            return formatter.string(from: date)
        }
    }
    
    private func saveTag() {
        let trimmedName = tagName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        
        isSaving = true
        
        if let tag = existingTag {
            // Update existing tag
            let processedName = Tag.processTagName(trimmedName, existingTags: storageManager.tags, currentTag: tag)
            guard let finalName = processedName else {
                HapticManager.notification(.error)
                isSaving = false
                return
            }
            
            // Update name if changed
            if finalName != tag.name {
                storageManager.updateTagName(
                    userID: tagUserID,
                    tagID: tag.id,
                    newName: finalName
                ) { _ in }
            }
            
            // Update notes
            let ids = Array(selectedMinuteIds)
            storageManager.updateTagMinutesObjects(
                userID: tagUserID,
                tagID: tag.id,
                newIDsOfMinutesObjects: ids
            ) { _ in
                isSaving = false
                isPresented = false
            }
        } else {
            // Create new tag
            guard let processedName = Tag.processTagName(trimmedName, existingTags: storageManager.tags) else {
                HapticManager.notification(.error)
                isSaving = false
                return
            }
            
            storageManager.saveNewTagObjectToFirebase(
                userID: tagUserID,
                uuidToSave: UUID().uuidString,
                name: processedName,
                dateCreated: Date(),
                idsOfMinutesObjects: Array(selectedMinuteIds)
            ) { tag in
                isSaving = false
                if tag != nil {
                    PostHogSDK.shared.capture("tag_created", properties: ["tag_name": processedName])
                    isPresented = false
                }
            }
        }
    }
}

// Add this outside the HomePageView struct
struct ScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value += nextValue()
    }
}
