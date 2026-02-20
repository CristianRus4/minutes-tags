//
//  FileManager+Extensions.swift
//  minutes
//
//  Created by Brian Schachter on 12/6/24.
//

import Foundation

extension FileManager {
    static var documentsDirectory: URL? {
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }
    
    static var applicationSupportDirectory: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
