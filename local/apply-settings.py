#!/usr/bin/env python3
"""Write the local-only dictation settings into VoiceInk's preferences.

Run after the first launch of VoiceInk (so its defaults exist) and again
whenever local/cleanup-prompt.txt or local/vocabulary.txt changes.
VoiceInk is quit first and reopened afterwards.
"""
import json
import plistlib
import subprocess
import time
from pathlib import Path

DOMAIN = "com.prakashjoshipax.VoiceInk"
HERE = Path(__file__).resolve().parent

SPEECH_MODEL = "parakeet-tdt-0.6b-v2"        # fewest wrong words on his own recordings (4 Dec: Ultra ~18, V2 ~13 over 60 clips)
CLEANUP_MODEL = "qwen3:4b-instruct-2507-q4_K_M"  # served by Ollama on 127.0.0.1
PROMPT_ID = "6F1E2C3A-9B7D-4E21-A1C4-5D3B2E8F9A10"
RIGHT_OPTION = {"kind": "modifierOnly", "keyCode": 61, "modifierFlagsRawValue": 524288}


def read_prefs() -> dict:
    out = subprocess.run(["defaults", "export", DOMAIN, "-"], capture_output=True, check=True).stdout
    return plistlib.loads(out)


def write_prefs(prefs: dict) -> None:
    subprocess.run(["defaults", "import", DOMAIN, "-"], input=plistlib.dumps(prefs), check=True)


def main() -> None:
    subprocess.run(["osascript", "-e", 'quit app "VoiceInk"'], check=False)
    time.sleep(2)
    prefs = read_prefs()
    if "modeConfigurationsV2" not in prefs:
        raise SystemExit("Open VoiceInk once and finish its setup screen, then run this again.")

    # Cleanup prompt, sent as the whole system prompt (no built-in template around it).
    prompt = (HERE / "cleanup-prompt.txt").read_text()
    prompts = [p for p in json.loads(prefs.get("customPrompts", b"[]")) if p.get("id") != PROMPT_ID]
    prompts.append({"id": PROMPT_ID, "title": "Clean up", "promptText": prompt, "useSystemInstructions": False})
    prefs["customPrompts"] = json.dumps(prompts).encode()

    # Every mode: local speech model, local cleanup model, nothing read from the screen or clipboard.
    modes = json.loads(prefs["modeConfigurationsV2"])
    for mode in modes:
        mode.update(
            selectedTranscriptionModelName=SPEECH_MODEL,
            selectedLanguage="en",
            isRealtimeTranscriptionEnabled=False,
            isAIEnhancementEnabled=True,
            selectedAIProvider="Ollama",
            selectedAIModel=CLEANUP_MODEL,
            selectedPrompt=PROMPT_ID,
            useScreenCapture=False,
            useClipboardContext=False,
            useSelectedTextContext=False,
        )
    prefs["modeConfigurationsV2"] = json.dumps(modes).encode()

    prefs.update(
        CurrentTranscriptionModel=SPEECH_MODEL,
        SelectedLanguage="en",
        selectedAIProvider="Ollama",
        ollamaSelectedModel=CLEANUP_MODEL,
        Shortcut_primaryRecording=json.dumps(RIGHT_OPTION).encode(),
        pasteMethod="appleScript",       # macOS 27 drops keypresses the app posts itself
        useAppleScriptPaste=True,
        ShowLiveTranscript=False,
        RefineForProse=True,     # plain prose goes to VoiceInk Refine V1 when it is downloaded
        ShortClipWhisperModel="ggml-large-v3-turbo-q5_0",  # second listen for dictations up to 30 s
        WhisperAudioWindowFloor=800,  # Whisper encodes a window fitted to the clip, at least 16 s
        IsVADEnabled=False,      # voice detection cut words out of quiet recordings before the speech model
        PipelinedCleanup=True,  # clean long dictations in chunks while speaking
        selectedStartSoundSelection="none",
        selectedStopSoundSelection="none",
        SUEnableAutomaticChecks=False,   # no update checks
        SUAutomaticallyUpdate=False,
    )

    # Optional: your own words, used as the Whisper prompt if you switch to a Whisper model.
    vocabulary = HERE / "vocabulary.txt"
    if vocabulary.exists():
        text = " ".join(vocabulary.read_text().split())
        prefs["TranscriptionPrompt"] = text
        prefs["CustomLanguagePrompts"] = {"en": text}

    # Optional: your own terms, one per line, most important first (see local/vocabulary-terms.example.txt).
    # They fix spellings after transcription and the first few are shown to the cleanup model.
    terms = HERE / "vocabulary-terms.txt"
    if terms.exists():
        prefs["LocalVocabularyTerms"] = [line.strip() for line in terms.read_text().splitlines() if line.strip()]

    # Optional: your own mishearings, one per line as "heard => meant" (see local/replacements.example.txt).
    replacements = HERE / "replacements.txt"
    if replacements.exists():
        rules = {}
        for line in replacements.read_text().splitlines():
            if "=>" in line and not line.lstrip().startswith("#"):
                heard, meant = (part.strip() for part in line.split("=>", 1))
                if heard and meant:
                    rules[heard.lower()] = meant
        prefs["LocalReplacements"] = rules

    write_prefs(prefs)
    subprocess.run(["open", "-a", "VoiceInk"], check=False)
    print(f"Settings applied: speech={SPEECH_MODEL}, cleanup={CLEANUP_MODEL}, shortcut=Right Option.")


if __name__ == "__main__":
    main()
