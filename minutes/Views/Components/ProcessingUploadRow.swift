//
//  ProcessingUploadRow.swift
//  minutes
//
//  Created by Brian Schachter on 12/4/24.
//

import SwiftUI

struct ProcessingUploadRow: View {
    let date: Date
    let duration: String
    let processingText: String
    let action: () -> Void

    var body: some View {
        ZStack {
            HStack {
                VStack (alignment: .leading) {
                    HStack {
                        ZStack {
                            Circle()
                                .fill(Color.blue.opacity(0.1))
                                .frame(width: 45, height: 45)
                            ProgressView()
                        }
                        
                        VStack(alignment: .leading) {
                            Text("\(processingText)...")
                                .lineLimit(1)
                                .font(.headline)
                            Text("\(dateOrTime) • \(formattedDuration)")
                                .font(.subheadline)
                                .foregroundColor(.gray)
                        }
                        Spacer()
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.trailing, 20)
            .padding()
            .background(Color.white)
            .onTapGesture {
                action()
            }
            .cornerRadius(10)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.gray.opacity(0.1), lineWidth: 1)
            )
            .shadow(color: Color.gray.opacity(0.1), radius: 2, x: 0, y: 2)
        }
    }
    
    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        return formatter.string(from: date)
    }

    private var formattedTime: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
    
    private var formattedDuration: String {
        let components = duration.split(separator: ":")
        guard components.count == 3 else { return duration }
        return "\(components[0]) min, \(components[1]) sec"
    }

    private var dateOrTime: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return formattedTime
        } else {
            return formattedDate
        }
    }
}

//#Preview {
//    ProcessingUploadRow()
//}
