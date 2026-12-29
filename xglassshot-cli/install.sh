#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
install_dir="${1:-$HOME/.local/bin}"
swift build -c release
mkdir -p "$install_dir"
install -m 755 .build/release/xglassshot "$install_dir/xglassshot"
ln -sf xglassshot "$install_dir/lumicat"
printf 'Installed: %s/xglassshot (alias: %s/lumicat)\n' "$install_dir" "$install_dir"
printf 'Add this directory to PATH if needed. Run xglassshot capabilities to discover the JSON interface.\n'
printf 'Grant screen recording permission to your terminal in System Settings > Privacy & Security > Screen Recording.\n'
