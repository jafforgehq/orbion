//
//  ArrayChunked.swift
//  Orbion
//

import Foundation

extension Array {
    /// Splits the array into consecutive subarrays of at most `size` elements.
    /// Used by sync sweeps to batch Search Ads / iTunes calls.
    public func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}
