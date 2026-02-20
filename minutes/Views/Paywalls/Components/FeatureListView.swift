//
//  FeatureListView.swift
//  minutes
//
//  Created by Dynamic Paywall System
//

import SwiftUI

struct FeatureListView: View {
    let features: [(String, String)]
    
    var body: some View {
        VStack(spacing: 10) {
            ForEach(features, id: \.1) { feature in
                FeatureRow(imageName: feature.0, text: feature.1)
            }
        }
        .padding(.horizontal, 5)
    }
}

#Preview {
    FeatureListView(features: [
        ("infinity", "**Unlimited** AI note-taking minutes"),
        ("video.fill", "**File Uploads** to AI notes"),
        ("play.rectangle.fill", "**Youtube Videos** to AI notes"),
        ("message.fill", "**Chat** with notes, audio, and videos"),
        ("bolt.fill", "**Priority access** to top-tier AI models")
    ])
}