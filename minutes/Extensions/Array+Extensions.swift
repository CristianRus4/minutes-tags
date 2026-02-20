//
//  Array+Extensions.swift
//  minutes
//
//  Created by Brian Schachter on 3/29/25.
//

import Foundation

extension Array {
    func asyncMap<T>(_ transform: @escaping (Element) async -> T) async -> [T] {
        await withTaskGroup(of: T.self) { group in
            for element in self {
                group.addTask {
                    await transform(element)
                }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
    }
}
