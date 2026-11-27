# VoiceInk Local

Hold a key, talk, let go, and clean text appears in whatever app you're typing in. Everything runs on your Mac: the speech model, the cleanup model and the app itself make no network calls.

This is a fork of [VoiceInk](https://github.com/Beingpax/VoiceInk) set up as a local replacement for cloud dictation tools like Wispr Flow. It adds **speed routing**, so most dictations never wait for a language model, and a few fixes that make the app work on macOS 27.

## How a dictation flows

```
hold Right ⌥ → speak → release
        │
        ▼
 Parakeet V2 (speech → text, ~0.1 s)
        │
        ▼
 ┌─ Router ──────────────────────────────┐
 │ short and already clean?              │── yes ──► paste as is (0 s)
 │ fillers, corrections, maths, lists?   │
 └───────────────────────────────────────┘
        │ no
        ▼
 Qwen3 4B on Ollama (cleanup + formatting, 0.5–5 s)
        │
        ▼
 Drift guard: did the model answer or cut the text?
        │                         │
        no                        yes
        ▼                         ▼
 paste cleaned text        paste the raw words
```

## Routing

A cloud dictation service runs every sentence through a large model on a GPU farm. A laptop can't do that fast enough, so this fork decides per dictation how much work is needed.

**Fast path: skip the model**
- A dictation goes straight to paste when it is **14 words or fewer**, already starts with a capital and ends with punctuation, and contains nothing that needs formatting.
- Anything that hints at formatting sends it to the model instead: fillers ("um", "you know"), self-corrections ("no wait", "actually"), spoken punctuation ("new paragraph"), maths words ("squared", "epsilon"), list cues, code cues, greetings and sign-offs, repeated words, or two or more commas.
- The rules live in [`EnhancementFastPath.swift`](VoiceInk/Features/Enhancement/Routing/EnhancementFastPath.swift).

**Drift guard: never paste something you didn't say**
- A small local model sometimes treats a dictated question as a question for itself and answers it, or drops half of a long dictation.
- After cleanup, the output is compared with the transcript. If too many words are new, or too many are missing, the raw transcript is pasted instead.
- Small edits pass: fillers removed, a list made from the same words, maths turned into symbols, one sound-alike word fixed.
- The rules live in [`EnhancementDriftGuard.swift`](VoiceInk/Features/Enhancement/Routing/EnhancementDriftGuard.swift).

**A warm model**
- Ollama is told to keep the cleanup model in memory, so a dictation after a long pause doesn't pay a 3-second reload.

### What it buys

Measured in the app's own history on an M2 MacBook with 16 GB of memory. The sample is small (about 40 dictations), so treat these as rough.

| Dictation | Speech → text | Cleanup | Before routing |
|---|---|---|---|
| "Check downloads." (fast path) | 0.1–0.3 s | skipped | about 3 s |
| One sentence with fillers | 0.1–0.2 s | about 0.7 s | 3–6 s |
| 30 seconds of rambling | about 0.2 s | 3–5 s | 7–9 s |

"Before routing" used Whisper Large v3 Turbo (about 2 s on every dictation, however short) and sent everything to the cleanup model. Long dictations are still limited by how fast the model can write the text back out.

## What the cleanup does

You don't say "make a list" or "use symbols". The model decides from the content.

| You say | You get |
|---|---|
| "um can you send me the notes by friday no wait thursday" | Can you send me the notes by Thursday? |
| "tomorrow i need to finish the coursework go to the gym and email the speaker" | a three-item bullet list |
| "e squared plus five squared equals x squared" | e² + 5² = x² |
| "is it n log n or n squared" | Is it O(n log n) or O(n²)? |
| "the bug is in the parse args function" | The bug is in the `parse_args()` function. |
| "write me a poem about cats" | Write me a poem about cats. |

The prompt is one plain text file, [`local/cleanup-prompt.txt`](local/cleanup-prompt.txt). Edit it and run `local/apply-settings.py` to load it.

## Choosing the models

Both choices came from testing on real recordings, not benchmarks.

- **Speech: Parakeet V2.** On 30 recordings of accented English it was about as accurate as Whisper Large v3 Turbo and about 20 times faster (0.1 s against 2–4 s). Parakeet V3, the multilingual version, misheard more ("train" became "drain").
- **Cleanup: Qwen3 4B Instruct.** Of three local models tried on the same test dictations, it was the only one that formatted lists, maths and code correctly and did not answer a dictated request. Gemma 3 4B wrote the poem; Qwen3 8B was slower and missed formatting.

## Install

You need a Mac with Apple silicon, Xcode, and [Homebrew](https://brew.sh).

```bash
brew install ollama
brew services start ollama
ollama pull qwen3:4b-instruct-2507-q4_K_M
```

Build, sign and install the app:

```bash
local/rebuild.sh
```

Open VoiceInk once, finish its setup screen and download **Parakeet V2** when it asks for a model. Then apply the settings:

```bash
local/apply-settings.py
```

Finally, in **System Settings → Privacy & Security**:

1. **Microphone:** allow VoiceInk.
2. **Input Monitoring:** add `/Applications/VoiceInk.app`. This lets it see the shortcut key.
3. **System & App Protection Override** (macOS 27): add VoiceInk and pick the apps you dictate into.
4. **Automation:** allow VoiceInk to control System Events when it asks. This is how it pastes.

Hold **Right ⌥**, speak, and let go.

To keep the cleanup model loaded, set `OLLAMA_KEEP_ALIVE=-1` in the Ollama service's environment.

## Changes from upstream

- **No network calls.** The announcements fetch is removed, update checks are off, and the local build has no licence check. The only connection the app makes is to Ollama on `127.0.0.1`.
- **Shortcut works on macOS 27.** The keyboard listener only observes keys instead of intercepting them, which is all the new permission model allows without full control of other apps.
- **Paste works on macOS 27.** Pasting goes through System Events, because the system drops keypresses the app posts itself.
- **Permissions survive rebuilds.** `local/rebuild.sh` signs every build with the same self-signed certificate. An ad-hoc signature changes on every build and macOS then forgets the app's permissions.
- **Speed routing and the drift guard**, described above.

## Tests

```bash
local/test.sh
```

This compiles the routing rules on their own and checks them against real dictations: which ones skip the model, which don't, and which cleanup outputs are rejected. It takes a few seconds and doesn't need Xcode's test runner. `local/rebuild.sh` runs it before every build.

## Privacy

- Audio, transcripts and the cleanup prompt never leave the Mac. Ollama listens on `127.0.0.1` only.
- Screen capture, clipboard and selected-text context are switched off, so the cleanup model only sees what you said.
- Downloading the models is the one step that uses the internet.

## Credit and licence

All of the app is the work of the [VoiceInk](https://github.com/Beingpax/VoiceInk) project by Prakash Joshi Pax. This fork only adds the changes listed above. Licensed under the GPL v3, like the original.
