//
//  AudioRecordingWaveform.swift
//  minutes
//
//  Created by Brian Schachter on 8/29/25.
//

import SwiftUI

struct AudioRecordingWaveform: View {
    var level: Float   // 0.0 ... 1.0
    var minHeight: CGFloat = 4
    var maxHeight: CGFloat = 40
    
    private func lineHeight(for index: Int, phase: CGFloat) -> CGFloat {
        
        // Apply a curve to level before using it - so that values closer to zero affect the heigh less
        let sensitivity: CGFloat = 3 // adjust higher for more quiet sensitivity
        let curvedLevel = CGFloat(pow(Double(level), sensitivity))
        
        let target = minHeight + CGFloat(curvedLevel) * (maxHeight - minHeight)
        
        // Phase offset: 120° apart
        let offset = CGFloat(index) * (2 * .pi / 3)
        let oscillation = sin(phase + offset) // -1...1
        
        // Subtle wiggle: ±20% of target
        let wiggle = target * 0.1 * oscillation
        let animated = target + wiggle
        
        // Middle bar slightly taller (very subtle)
        let emphasis: CGFloat = (index == 1 && level > 0) ? 1.05 : 1.0
        
        return max(minHeight, animated * emphasis)
    }
    
    var body: some View {
        TimelineView(.animation) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let speed: CGFloat = 0.7   // 0.7 cycles/sec = smooth & slow
            let phase = CGFloat(now * speed * .pi * 2)
            
            HStack(spacing: 6) {
                ForEach(0..<3) { i in
                    Capsule()
                        .fill(.blue)
                        .frame(width: 4, height: lineHeight(for: i, phase: phase))
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: level) // smooth response to new audio levels
    }
}
