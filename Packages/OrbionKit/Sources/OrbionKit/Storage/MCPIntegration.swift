//
//  MCPIntegration.swift
//  OrbionKit
//
//  Shared knowledge about the orbion-mcp helper.
//
//  Lives in the package so the app's settings pane and the helper itself agree
//  on where the binary lives and what the data-access permission means, instead
//  of each hardcoding its own answer and drifting.
//
//  WHY THERE IS NO "START SERVER" HERE
//  An MCP stdio server is not a daemon. The AI client launches the binary when
//  it needs it and closes it afterwards, so there is no process for Orbion to
//  start, stop, or supervise. What Orbion can honestly own is (a) telling you
//  whether the pieces are in place and (b) the permission below.
//

import Foundation

public enum MCPIntegration {

    /// Places the helper is normally installed, in the order they're checked.
    public static var candidateBinaryPaths: [URL] {
        var paths: [URL] = []
        // Preferred: shipped inside the app bundle, so it tracks the app version.
        if let helpers = Bundle.main.url(forResource: nil, withExtension: nil)?
            .appending(path: "Contents/Helpers/orbion-mcp") {
            paths.append(helpers)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        paths.append(home.appending(path: ".local/bin/orbion-mcp"))
        paths.append(URL(fileURLWithPath: "/usr/local/bin/orbion-mcp"))
        paths.append(URL(fileURLWithPath: "/opt/homebrew/bin/orbion-mcp"))
        return paths
    }

    /// The installed helper, if one can be found.
    public static func installedBinary() -> URL? {
        candidateBinaryPaths.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Command that registers the helper with Claude Code.
    public static func claudeCodeCommand(binary: URL) -> String {
        "claude mcp add orbion -- \"\(binary.path)\""
    }

    /// Config block for clients that are configured by file (Claude Desktop, Cursor…).
    public static func jsonSnippet(binary: URL) -> String {
        """
        {
          "mcpServers": {
            "orbion": {
              "command": "\(binary.path)"
            }
          }
        }
        """
    }

    /// Whether the store is in a location a second process can reach.
    ///
    /// When this is false the research and Scout tools still work — they need no
    /// local data — but the helper cannot read tracked apps.
    public static var storeIsShared: Bool {
        OrbionStore.activeLocation?.isShared ?? false
    }
}
