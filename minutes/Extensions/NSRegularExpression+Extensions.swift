//
//  NSRegularExpression+Extensions.swift
//  minutes
//
//  Created by Brian Schachter on 3/25/25.
//

import Foundation

extension NSRegularExpression {
    func split(text: String) -> [NSRange] {
        let matches = self.matches(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count))
        var ranges: [NSRange] = []
        var lastEnd = 0

        for match in matches {
            let range = NSRange(location: lastEnd, length: match.range.location - lastEnd)
            if range.length > 0 {
                ranges.append(range)
            }
            lastEnd = match.range.upperBound
        }

        let finalRange = NSRange(location: lastEnd, length: text.utf16.count - lastEnd)
        if finalRange.length > 0 {
            ranges.append(finalRange)
        }

        return ranges
    }
}
