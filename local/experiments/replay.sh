#!/bin/zsh
# Replay a recorded dictation through the pipelined cleanup code.
#   FLUIDAUDIO_CLI=/path/to/fluidaudiocli local/experiments/replay.sh recording.wav
set -e
cd "$(dirname "$0")/../.."
: ${FLUIDAUDIO_CLI:?set FLUIDAUDIO_CLI to a built fluidaudiocli (github.com/FluidInference/FluidAudio)}
out=$(mktemp -d)
swiftc -O -o "$out/replay" \
  VoiceInk/Features/Enhancement/Routing/EnhancementFastPath.swift \
  VoiceInk/Features/Enhancement/Routing/EnhancementDriftGuard.swift \
  VoiceInk/Features/Enhancement/Routing/EnhancementNumberGuard.swift \
  VoiceInk/Features/Enhancement/Routing/CleanupChunker.swift \
  VoiceInk/Features/Enhancement/Workflows/PipelinedCleanupSession.swift \
  VoiceInk/Features/Enhancement/Workflows/LiveTranscriptFeeder.swift \
  VoiceInk/Infrastructure/TextProcessing/ParagraphFormatter.swift \
  local/experiments/replay/main.swift 2>&1 | grep -E "error" || true
for recording in "$@"; do
  echo "=== $recording"
  "$out/replay" "$recording" local/cleanup-prompt.txt "$FLUIDAUDIO_CLI"
done
