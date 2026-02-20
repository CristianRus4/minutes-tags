//
//  TrialStepView.swift
//  minutes
//
//  Created by Ryan Du on 7/14/25.
//

import Foundation
import SwiftUI

struct TrialStepView: View {
    let iconName: String
    let title: String
    let description: String
    var showDots: Bool = false
    
    var body: some View {
        HStack(alignment: .top, spacing: 15) {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    if !showDots {
                        Rectangle()
                            .fill(Color.blue.opacity(0.2))
                            .frame(width: 10, height: 90)
                            .padding(.top, 10)
                    }
                    
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.9))
                            .frame(width: 40, height: 40)
                        Image(systemName: iconName)
                            .font(.system(size: 18))
                            .foregroundColor(.white)
                    }
                    
                    if showDots {
                        VStack(spacing: 8) {
                            ForEach(0..<3) { _ in
                                Circle()
                                    .fill(Color.blue.opacity(0.5))
                                    .frame(width: 8, height: 8)
                            }
                        }
                        .padding(.top, 50)
                    }
                }
            }
            
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(title)
                        .font(.headline)
                    Spacer()
                }
                Text(description)
                    .font(.callout)
            }
        }
    }
}
