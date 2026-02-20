//
//  RoundWidePrimaryButton.swift
//  slateapp
//
//  Created by Derrick Cai on 6/5/24.
//

import SwiftUI

struct RoundWidePrimaryButton: View {
    var title: String
    var backgroundColor: Color = Color.blue
    var isFullyRounded: Bool = true
    var isLoading: Bool = false

    var action: () -> Void

    var body: some View {
        Button {
            if !isLoading {
                action()
            }
        } label: {
            if isLoading {
                ProgressView()
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(backgroundColor)
                    .cornerRadius(isFullyRounded ? .infinity : 10)
            } else {
                Text(title)
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(backgroundColor)
                    .cornerRadius(isFullyRounded ? .infinity : 10)
            }
        }
    }
}

#Preview {
    VStack {
        Spacer()
        RoundWidePrimaryButton(title: "Get Started") {
            
        }
        .padding(.horizontal)
//        RoundWidePrimaryButton(title: "Get Started", action: {})
//            .padding(.horizontal, 30)
    }
}
