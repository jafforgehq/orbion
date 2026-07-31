#!/usr/bin/env bash
#
# Build orbion-mcp in release mode and install it to a stable path.
#
# The binary is put somewhere that does not move between builds, because an MCP
# client config stores an absolute path -- pointing a client at .build/ would
# break the moment the build directory is cleaned.
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGE_DIR="$REPO_ROOT/Packages/OrbionMCP"
INSTALL_DIR="${ORBION_MCP_PREFIX:-$HOME/.local/bin}"
TARGET="$INSTALL_DIR/orbion-mcp"

echo "Building orbion-mcp (release)…"
swift build --package-path "$PACKAGE_DIR" -c release --product orbion-mcp

BUILT="$(swift build --package-path "$PACKAGE_DIR" -c release --show-bin-path)/orbion-mcp"
mkdir -p "$INSTALL_DIR"
install -m 0755 "$BUILT" "$TARGET"

echo
echo "Installed: $TARGET"
echo
echo "Register it with Claude Code:"
echo
echo "    claude mcp add orbion -- \"$TARGET\""
echo
echo "Or add to an MCP client config by hand:"
cat <<JSON

    {
      "mcpServers": {
        "orbion": { "command": "$TARGET" }
      }
    }

JSON
echo "Verify without a client:"
echo
echo "    \"$TARGET\" --selftest \"habit tracker\""
echo
