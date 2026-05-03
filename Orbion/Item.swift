//
//  Item.swift
//  Orbion
//
//  Created by Jaff on 3. 5. 2026..
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
