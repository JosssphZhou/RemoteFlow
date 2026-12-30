#!/bin/bash
# Run as the desktop user after installing the RemoteFlow microphone add-on.
set -euo pipefail
cd "$(dirname "$0")"

seconds=${1:-15}
if [[ $# -gt 1 || "$seconds" != "--wait-for-voice" && ! "$seconds" =~ ^([1-9]|[1-5][0-9]|60)$ ]]; then
    echo "Usage: ./live_device_test.sh [1-60 seconds | --wait-for-voice]" >&2
    exit 64
fi
if (( EUID == 0 )); then
    echo "Run this microphone check as the logged-in user, without sudo." >&2
    exit 1
fi

driver=/Library/Audio/Plug-Ins/HAL/SiriRemoteMic.driver
probe=SiriRemoteMicCaptureTest.app/Contents/MacOS/SiriRemoteMicCaptureTest
[[ -x $probe ]] || { echo 'Build the probe with ./build.sh first.' >&2; exit 1; }
if [[ ! -f "$driver/Contents/MacOS/SiriRemoteMic" ]] ||
   ! LC_ALL=C grep -aqF '/RFRemoteMicAudio' "$driver/Contents/MacOS/SiriRemoteMic"; then
    echo 'Install the RemoteFlow microphone add-on first.' >&2
    exit 1
fi
codesign --verify --deep --strict "$driver"
exec "./$probe" "$seconds"
