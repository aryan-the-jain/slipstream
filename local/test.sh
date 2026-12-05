#!/bin/zsh
# Compile the routing logic on its own and run its checks.
set -e
cd "$(dirname "$0")/.."
out=$(mktemp -d)
cat local/tests/routing_tests.swift > "$out/main.swift"
swiftc -O -o "$out/routing_tests" \
  VoiceInk/Features/Enhancement/Routing/EnhancementFastPath.swift \
  VoiceInk/Features/Enhancement/Routing/EnhancementDriftGuard.swift \
  VoiceInk/Features/Enhancement/Routing/EnhancementNumberGuard.swift \
  VoiceInk/Features/Enhancement/Routing/CleanupChunker.swift \
  VoiceInk/Features/Enhancement/Routing/ScreenTermExtractor.swift \
  VoiceInk/Features/Enhancement/Routing/PersonalReplacements.swift \
  VoiceInk/Features/Enhancement/Routing/ShortClipSpeech.swift \
  VoiceInk/Features/Enhancement/Routing/PieceCutter.swift \
  VoiceInk/Features/Enhancement/Workflows/PipelinedCleanupSession.swift \
  "$out/main.swift"
"$out/routing_tests"
