import SwiftUI

struct TruncatedTagName: View {
    let tag: Tag
    
    var body: some View {
        Text(Tag.truncateForDisplay(tag.name))
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

#Preview {
    TruncatedTagName(tag: Tag(
        id: UUID(),
        name: "This is a very long tag name that should be truncated for display purposes",
        dateCreated: Date(),
        idsOfMinutesObjects: [],
        order: 0
    ))
} 