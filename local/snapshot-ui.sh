#!/bin/bash
# Writes a picture of every main screen of the running local build to a folder,
# in dark and light mode, without bringing the window forward.
#   local/snapshot-ui.sh /path/to/folder
set -euo pipefail
OUT="${1:?usage: local/snapshot-ui.sh <folder>}"
mkdir -p "$OUT"
rm -f "$OUT/done.txt" "$OUT/error.txt"
/usr/bin/swift - "$OUT" <<'SWIFT'
import Foundation
DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("com.prakashjoshipax.VoiceInk.local.snapshotUI"),
    object: CommandLine.arguments[1], userInfo: nil, deliverImmediately: true)
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
SWIFT
for _ in $(seq 1 60); do
  [ -f "$OUT/done.txt" ] && { echo "Snapshots in $OUT"; exit 0; }
  [ -f "$OUT/error.txt" ] && { cat "$OUT/error.txt"; exit 1; }
  sleep 0.5
done
echo "No answer from VoiceInk. Is the local build running with its main window created?"; exit 1
