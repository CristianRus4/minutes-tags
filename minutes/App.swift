@main
struct MinutesApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var tagModalManager = TagModalManager()
    @StateObject private var authStore = AuthStore()
    @StateObject private var navManager = NavigationManager()
    @StateObject private var storageManager = StorageManager()
    
    var body: some Scene {
        WindowGroup {
            ZStack {
                NavigationStack(path: $navManager.path) {
                    if authStore.isAuthenticated {
                        HomePageView(isShowingFeedbackAlert: .constant(false))
                    } else {
                        LoginView()
                    }
                }
                .environmentObject(authStore)
                .environmentObject(navManager)
                .environmentObject(storageManager)
                .environmentObject(tagModalManager)
                
                CreateTagModal(
                    isPresented: $tagModalManager.isShowingCreateTagModal,
                    newTagName: $tagModalManager.newTagName
                )
            }
        }
    }
} 