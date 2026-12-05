#!/bin/zsh
# Replay recordings through the long-dictation path (pieces heard by both speech models).
#   FLUIDAUDIO_CLI=/path/to/fluidaudiocli WHISPER_MODEL=/path/to/ggml-model.bin local/experiments/pieces.sh a.wav b.wav
set -e
cd "$(dirname "$0")/../.."
: ${FLUIDAUDIO_CLI:?set FLUIDAUDIO_CLI to a built fluidaudiocli}
: ${WHISPER_MODEL:?set WHISPER_MODEL to a ggml Whisper model file}
out=$(mktemp -d)
swiftc -O -o "$out/pieces" \
  VoiceInk/Features/Enhancement/Routing/PieceCutter.swift \
  VoiceInk/Features/Enhancement/Routing/ShortClipSpeech.swift \
  local/experiments/pieces/main.swift
for recording in "$@"; do
  echo "=== $recording"
  "$out/pieces" "$recording" "$FLUIDAUDIO_CLI" "$WHISPER_MODEL"
done
