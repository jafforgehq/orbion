//
//  MCPSettingsTab.swift
//  Orbion
//
//  Setup and permission for the orbion-mcp helper.
//
//  This pane deliberately does not offer a "run MCP server" switch. An MCP stdio
//  server is launched by the AI client on demand and exits when the call ends —
//  there is no long-running process for Orbion to toggle, and pretending
//  otherwise would put a control here that does nothing.
//
//  The one switch that is real is data access: whether the helper may read your
//  tracked apps. Orbion owns that because it owns the database.
//

import SwiftUI
import SwiftData
import OrbionKit

struct MCPSettingsTab: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsRows: [UserSettings]

    @State private var copied: String?

    private var settings: UserSettings? { settingsRows.first }
    private var binary: URL? { MCPIntegration.installedBinary() }

    var body: some View {
        Form {
            Section("AI tools") {
                Text("Orbion can expose its keyword research and the autonomous Scout to AI tools that speak the Model Context Protocol, such as Claude Code, Claude Desktop, and Cursor.")
                    .font(.callout)
                Text("The helper runs only while a tool is calling it. There is nothing to leave running.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Helper") {
                if let binary {
                    LabeledContent("Status") {
                        Label("Installed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                    Text(binary.path)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } else {
                    LabeledContent("Status") {
                        Label("Not installed", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    Text("Build and install it from the Orbion repository:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("./scripts/install-mcp.sh")
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
            }

            if let binary {
                Section("Connect a tool") {
                    copyRow(
                        title: "Claude Code",
                        subtitle: "Run this in a terminal",
                        value: MCPIntegration.claudeCodeCommand(binary: binary))
                    copyRow(
                        title: "Claude Desktop / Cursor",
                        subtitle: "Add to the client's MCP config file",
                        value: MCPIntegration.jsonSnippet(binary: binary))
                }
            }

            Section("Data access") {
                Toggle("Allow AI tools to read my tracked apps", isOn: Binding(
                    get: { settings?.allowMCPDataAccess ?? false },
                    set: { newValue in
                        settings?.allowMCPDataAccess = newValue
                        try? context.save()
                    }))
                .disabled(settings == nil)

                Text("Off by default. Keyword research, market comparison, and the Scout work regardless — they fetch public App Store data and read nothing from this Mac. This switch only controls whether a tool can list the apps you track here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if settings?.allowMCPDataAccess == true && !MCPIntegration.storeIsShared {
                    Label(
                        "Orbion's database is not in a shared location on this Mac, so tools cannot read it even with this enabled. Everything else still works.",
                        systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func copyRow(title: String, subtitle: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.callout)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(copied == title ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(value, forType: .string)
                    copied = title
                }
                .disabled(copied == title)
            }
            Text(value)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .lineLimit(6)
        }
        .padding(.vertical, 2)
    }
}
