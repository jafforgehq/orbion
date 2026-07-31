//
//  UserSettingsRepository.swift
//  Orbion
//
//  Convenience to read/update the singleton UserSettings row.
//

import Foundation
import SwiftData

public enum UserSettingsRepository {
    /// Returns the singleton settings row, creating it on first access.
    @MainActor
    public static func current(in context: ModelContext) -> UserSettings {
        let id = UserSettings.singletonID
        var fetch = FetchDescriptor<UserSettings>(
            predicate: #Predicate { $0.id == id }
        )
        fetch.fetchLimit = 1
        if let existing = (try? context.fetch(fetch))?.first {
            return existing
        }
        let new = UserSettings()
        context.insert(new)
        try? context.save()
        return new
    }

    @MainActor
    @discardableResult
    public static func update(in context: ModelContext, _ mutation: (UserSettings) -> Void) throws -> UserSettings {
        let settings = current(in: context)
        mutation(settings)
        try context.save()
        return settings
    }
}
