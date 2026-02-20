//
//  String+Extensions.swift
//  minutes
//
//  Created by Brian Schachter on 12/18/24.
//

import Foundation

extension String: @retroactive Identifiable {
    public var id: String { self }
}

extension String {
    func sanitizedFileName() -> String {
        let invalidCharacters = CharacterSet(charactersIn: "/\\?%*|\"<>:") // NOTE: only the forward slash is really a problem for filenames on iOS, but this approach is safer for other operating systems
        var sanitizedFileName = self.components(separatedBy: invalidCharacters).joined(separator: "_")
        
        // remove leading dots, because those end up as hidden files on macOS
        while sanitizedFileName.hasPrefix(".") {
            sanitizedFileName.removeFirst()
        }
        
        if sanitizedFileName.isEmpty {
            sanitizedFileName = "Untitled"
        }
        
        return sanitizedFileName
    }
    
    func convertMarkdownToPlainText() -> String {
        return self
            .replacingOccurrences(of: "* ", with: "") // Remove bullet points
            .replacingOccurrences(of: "### ", with: "") // Remove large headers
            .replacingOccurrences(of: "## ", with: "")  // Remove medium headers
            .replacingOccurrences(of: "# ", with: "")   // Remove single headers
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    func isValidEmail() -> Bool {
        let emailRegEx =
        #"^[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$"#

        let emailPredicate = NSPredicate(format: "SELF MATCHES %@", emailRegEx)
        return emailPredicate.evaluate(with: self)
    }
}
