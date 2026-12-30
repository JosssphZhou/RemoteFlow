#!/bin/bash
if [[ -e '/Library/Application Support/SiriRemoteMic/io.github.josssphzhou.RemoteFlow.Mic' ]]; then
    echo "Manage this driver with RemoteFlow Mic.app. See mic/setup/README.md." >&2
    exit 1
fi
# Remove the "Siri Remote Mic" HAL plug-in and restart coreaudiod.
set -e
DEST="/Library/Audio/Plug-Ins/HAL/SiriRemoteMic.driver"
sudo rm -rf "$DEST"
sudo killall coreaudiod 2>/dev/null || true
echo "✓ removed $DEST ; coreaudiod restarted"
