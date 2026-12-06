#!/bin/bash
# Install the osu! overlay plugin and helper scripts for Omarchy.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
dest="$HOME/.config/omarchy/plugins/kr3mil.osu-overlay"
mkdir -p "$dest" "$HOME/.local/bin"
cp -r "$here/plugin/." "$dest/"
install -m 755 "$here/bin/osu-with-tosu" "$here/bin/osu-overlay-play" "$HOME/.local/bin/"
echo "Installed to $dest"
echo "Next: omarchy plugin enable kr3mil.osu-overlay && omarchy-restart-shell"
