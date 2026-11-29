# VoiceInk Local

Hold a key, talk, let go, and clean text appears in whatever app you're typing in. Everything runs on your Mac: the speech model, the cleanup model and the app itself make no network calls.

This is a fork of [VoiceInk](https://github.com/Beingpax/VoiceInk) set up as a local replacement for cloud dictation tools like Wispr Flow. It adds **speed routing**, so most dictations never wait for a language model, a recorder small enough to forget about, and a few fixes that make the app work on macOS 27.

<img src="local/design/recorder-pill.png" width="760" alt="The recorder pill in five states: waiting, speaking, loud, transcribing and cleaning up">

That pill is the whole interface. It is 76×22 points on screen.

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

**Number guard: a figure you said stays the figure you said**
- The cleanup model sometimes rewrites a number it was only asked to tidy. "Over 30 seconds" came back as "over 3.5 minutes", and "60 into 80" as "60 into 8 0". That is one changed word, far too small for the drift guard to notice.
- Every number in the cleaned text is checked against the transcript. It passes if you said it, as digits or as words: "twenty five" can become 25 and "three point five" can become 3.5.
- A sentence with a number that fails is swapped back to the sentence as you spoke it. The rest of the cleanup is kept.
- Run over 116 past dictations, it flagged 3, and all 3 were real errors.
- The rules live in [`EnhancementNumberGuard.swift`](VoiceInk/Features/Enhancement/Routing/EnhancementNumberGuard.swift).

**A warm model**
- Ollama is told to keep the cleanup model in memory, so a dictation after a long pause doesn't pay a 3-second reload.

### What it buys

The wait between letting go of the key and the text appearing, taken from the app's own history on an M2 MacBook with 16 GB of memory.

| Dictation | Before routing | Now | Faster by |
|---|---|---|---|
| 14 words or fewer, model skipped | 4.0 s (8) | **0.17 s** (32) | about 24× |
| 14 words or fewer, sent to the model | 4.0 s (8) | 1.1 s (22) | about 4× |
| 15 to 60 words | 5.3 s (6) | 2.5 s (59) | about 2× |
| Over 60 words | 8.5 s (1) | 7.2 s (14) | barely |

Medians, with the number of dictations in brackets.

- "Before routing" used Whisper Large v3 Turbo, which costs about 2 s on every dictation however short, and sent everything to the cleanup model. That sample is small (15 dictations), so the ratios are rough.
- 32 of the 54 short dictations skipped the model. The slowest of those took 0.4 s.
- **Long dictations were the open problem.** Speed there is set by how fast the model can write the text back out, and 6 of the 20 over 60 words got no cleanup at all, including every one over 110 words. The pipeline below is the answer to that.

## A pipeline for long dictations

The cleanup model used to sit idle the whole time you were speaking, then do everything after you let go. The fix is the one a processor uses: **overlap the work**. The idea came straight out of the pipelining lectures in Advanced Computer Architecture, and the analogy carries a long way: sentences that cross a chunk boundary are the hazards, a rule check on each join is hazard detection, and the drift guard is the squash on a misprediction.

```
speaking ──────────────────────────────────────────► release
  speech model re-reads the audio so far, every 2.5 s
        │ text that three passes agree on is settled
        ▼
  chunk 1 ─► clean      chunk 2 ─► clean      chunk 3 ─► clean ─► join ─► paste
             (while you are still talking)               (the only wait)
```

Recorded dictations played back through the app's own code, at the speed they were spoken:

| Recording | One request after release | Pipelined |
|---|---|---|
| 29 s, 79 words | 4.4 s | **2.1 s** |
| 44 s, 105 words | 5.0 s | **2.7 s** |
| 89 s, 197 words | 6.6 s | **3.2 s** |
| 3.5 min, 315 words | 14.2 s | **3.7 s** |

Four recordings is a small sample, and these come from a replay tool, not from timing the app itself. The full story, including two approaches that failed and a test of true parallel chunks that bought nothing, is in [`docs/pipelined-cleanup.md`](docs/pipelined-cleanup.md).

## Design

The recorder upstream is a 184×40 black bar with a record button, a level meter, a mode button and status text. For hold-to-talk none of that is needed, so it is replaced by a pill a quarter of the area with no text and no buttons.

- **Mint, with the drawing in ink.** The first version was a dark pill with pale marks, which was easy to miss. Now the pill is Callosum's mint and everything on it is drawn in their brown.
- **A line with beads on it.** Speaking pushes the beads out on thin stems, alternating up and down. Between words a small ripple keeps the line moving.
- **A cream ring** pulses out of the left dot for as long as the microphone is on.
- **A travelling node** while the text is being worked on: solid while transcribing, with a cream centre while the cleanup model runs. A band of cream light moves with it and the beads rise in its wake.
- **Three colours.** No blur and no shadow.

The look is borrowed from [Callosum](https://www.callosum.com), who build infrastructure for heterogeneous compute: their warm brown, cream and mint, and the thin line ending in a dot and a diamond that runs through their site. It seemed right for a tool whose main trick is sending each job to the cheapest thing that can do it. The drawing is one file, [`CompactRecorderPill.swift`](VoiceInk/Features/Recording/Components/CompactRecorderPill.swift).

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
- **Text lands where you started.** The app remembers the window that had the cursor when you began speaking and pastes there, even if you are looking at another window when you let go.
- **Pipelined cleanup** for long dictations, behind the `PipelinedCleanup` setting that `local/apply-settings.py` turns on.
- **A small recorder**, described above.
- **Speed routing, the drift guard and the number guard**, described above.

## Tests

```bash
local/test.sh
```

This compiles the routing and chunking rules on their own and checks them against real dictations: which ones skip the model, which cleanup outputs are rejected, where a transcript may be cut, and what counts as settled. It takes a few seconds and doesn't need Xcode's test runner. `local/rebuild.sh` runs it before every build.

## Privacy

- Audio, transcripts and the cleanup prompt never leave the Mac. Ollama listens on `127.0.0.1` only.
- Screen capture, clipboard and selected-text context are switched off, so the cleanup model only sees what you said.
- Downloading the models is the one step that uses the internet.

## Credit and licence

All of the app is the work of the [VoiceInk](https://github.com/Beingpax/VoiceInk) project by Prakash Joshi Pax. This fork only adds the changes listed above. Licensed under the GPL v3, like the original.
