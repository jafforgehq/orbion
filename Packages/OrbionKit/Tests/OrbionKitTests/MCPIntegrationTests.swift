import Foundation
import SwiftData
import Testing
@testable import OrbionKit

struct MCPIntegrationTests {

    @Test func bundledHelperIsPreferredOverUserInstalls() {
        let paths = MCPIntegration.candidateBinaryPaths.map(\.path)
        #expect(!paths.isEmpty)
        #expect(paths.allSatisfy { $0.hasSuffix("orbion-mcp") })
        if let bundled = paths.first(where: { $0.contains("Contents/Helpers") }) {
            // A helper shipped inside the app tracks the app's version, so it must
            // win over a stale copy someone left in ~/.local/bin.
            #expect(paths.firstIndex(of: bundled) == 0)
        }
    }

    @Test func commandsQuotePathsWithSpaces() {
        let binary = URL(fileURLWithPath: "/Applications/My Apps/Orbion.app/Contents/Helpers/orbion-mcp")
        let command = MCPIntegration.claudeCodeCommand(binary: binary)
        #expect(command.contains("\"\(binary.path)\""),
                "an unquoted path breaks the moment the app lives in a folder with a space")
    }

    @Test func jsonSnippetIsValidJSON() throws {
        let binary = URL(fileURLWithPath: "/Users/x/.local/bin/orbion-mcp")
        let snippet = MCPIntegration.jsonSnippet(binary: binary)
        let parsed = try JSONSerialization.jsonObject(
            with: Data(snippet.utf8)) as? [String: Any]
        let servers = try #require(parsed?["mcpServers"] as? [String: Any])
        let orbion = try #require(servers["orbion"] as? [String: Any])
        #expect(orbion["command"] as? String == binary.path)
    }

    @MainActor
    @Test func dataAccessIsOffUntilExplicitlyGranted() throws {
        // Connecting an MCP client is not consent to share tracked-app data, so
        // the default must be closed.
        let schema = Schema(OrbionSchema.allModels)
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let context = ModelContext(container)
        let settings = UserSettings()
        context.insert(settings)
        try context.save()

        let stored = try #require(
            try context.fetch(FetchDescriptor<UserSettings>()).first)
        #expect(stored.allowMCPDataAccess == false)

        stored.allowMCPDataAccess = true
        try context.save()
        #expect(try context.fetch(FetchDescriptor<UserSettings>()).first?.allowMCPDataAccess == true)
    }
}
