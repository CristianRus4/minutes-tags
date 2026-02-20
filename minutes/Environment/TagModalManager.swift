import SwiftUI

class TagModalManager: ObservableObject {
    @Published var isShowingCreateTagModal = false
    @Published var newTagName = ""
}

struct TagModalKey: EnvironmentKey {
    static let defaultValue = TagModalManager()
}

extension EnvironmentValues {
    var tagModalManager: TagModalManager {
        get { self[TagModalKey.self] }
        set { self[TagModalKey.self] = newValue }
    }
} 