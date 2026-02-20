//
//  FeatureRow.swift
//  minutes
//
//  Created by Declan Gessel2 on 6/10/24.
//

import SwiftUI

struct FeatureRow: View {
    let imageName: String
    let text: String

    var body: some View {
        HStack {
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.9))
                    .frame(width: 35, height: 35)
                Image(systemName: imageName)
                    .font(.system(size: 14))
                    .foregroundColor(.white)
            }
            formattedText(text)
                .font(.callout)
//                .fontWeight(.bold)
                .foregroundColor(.black)
            Spacer()
        }
        .padding(.vertical, 5)
    }
    
    private func formattedText(_ text: String) -> Text {
        let parts = text.components(separatedBy: "**")
        var bold = false
        var result = Text("")

        for part in parts {
            if bold {
                result = result + Text(part).bold()
            } else {
                result = result + Text(part)
            }
            bold.toggle()
        }
        return result
    }
}

#Preview {
    FeatureRow(imageName: "star.fill", text: "Sample Text")
}
