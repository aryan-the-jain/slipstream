# Slipstream

**Local dictation that does its thinking while you are still talking.**

Hold a key, talk, let go, and clean text appears in whatever app you're typing in. Nothing leaves the Mac: the speech model, the cleanup model and the app make no network calls.

Cloud dictation tools like Wispr Flow are fast because every sentence goes to a large model on a GPU farm. A laptop has one small model that writes about 21 tokens a second. Slipstream doesn't try to make that model faster. It **schedules** around it, with two ideas taken from how processors are built:

1. **Routing.** Decide per dictation how much work is needed. Most short dictations never touch the language model.
2. **Pipelining.** For long dictations, clean the text in chunks *while you are still speaking*, so only the last chunk is left when you let go.

| Wait after letting go of the key | Before | Slipstream | |
|---|---|---|---|
| Short and already clean (14 words or fewer) | 4.0 s | **0.17 s** | routing |
| 15 to 60 words | 5.3 s | **2.5 s** | routing |
| 30 seconds of speech, 79 words | 4.4 s | **2.1 s** | pipelining |
| 3.5 minutes of speech, 315 words | 14.2 s | **3.7 s** | pipelining |

Measured on an M2 MacBook with 16 GB of memory. Where each number comes from, and how small the samples are, is under [Numbers](#numbers).

Slipstream is a fork of [VoiceInk](https://github.com/Beingpax/VoiceInk). The app, its speech engine and its settings are VoiceInk's; the scheduling is what this repo adds.

## The whole path

```
hold Right ⌥ ── speaking ──────────────────────────────────────► release
                  │                                                 │
                  │ every 2.5 s the speech model re-reads           │
                  │ the audio so far; text that three               ▼
                  │ passes agree on is settled               final transcript
                  ▼                                          (Parakeet Ultra, ~0.3 s)
        chunk 1 ─► clean    chunk 2 ─► clean                        │
        (the cleanup model works while you talk)                    ▼
                  │                                      ┌─ Router ─────────────┐
                  │                                      │ short and clean?     │─ yes ─► paste (0 s)
                  │                                      └──────────────────────┘
                  │                                                 │ no
                  └──────────────► only what is left is cleaned ◄───┘
                                                 │
                                                 ▼
                              Guards: did the model answer, cut text
                              or change a number?  ── yes ─► the words as spoken
                                                 │ no
                                                 ▼
                                               paste
```

## Pipelining

The cleanup model used to sit idle the whole time you were speaking, then do everything after you let go. So the wait grew with how much you said, and past about 110 words the model hit its 30-second limit and the raw words were pasted with no cleanup at all.

The fix came out of the pipelining lectures in Advanced Computer Architecture. A processor without a pipeline finishes one instruction before it starts the next. A pipelined one starts the next while the last is still in progress. No instruction gets faster. The work **overlaps**, and that is where the speed comes from. A dictation has the same shape:

| Processor | Slipstream |
|---|---|
| Instruction | A chunk of about 45 words, cut at a sentence end |
| Pipeline stages | Speech to text, cleanup, join, paste |
| Overlapping instructions in time | Cleaning chunk 1 while chunk 2 is being spoken |
| Hazard: an instruction depends on the one before | A sentence, list or correction that crosses a chunk boundary |
| Hazard detection, stall only when needed | A rule check on every join; only flagged joins are redone |
| Misprediction: squash and redo | A guard rejects a chunk; that chunk falls back to its raw words |
| An idle stage is wasted time | If the model is free and 18 words are waiting, they go out early |
| Latency against throughput | Each chunk takes as long as before; the wait after release drops |

How it works in the app:

- **Settled text.** While you speak, the normal speech model re-reads everything said so far every 2.5 seconds (0.2 s for 30 seconds of audio). Words that three passes in a row agree on are settled. The last sentence never is, because it may still be growing.
- **Chunks.** Settled text is cut at sentence ends and sent to the cleanup model one chunk at a time, in order.
- **Release.** The final transcript comes from one pass over the whole recording, exactly as before, so accuracy doesn't change. Only the part not yet cleaned goes to the model.
- **Joins.** The final transcript decides each join: a paragraph break where it has one, a space where it has a sentence end, and a mended sentence where a chunk was cut mid-thought.
- **Fallback.** If the chunks can't be lined up with the final transcript, the whole text is cleaned in one request, as before.

Things that were tried and thrown away:

- **Running chunks in parallel** (the superscalar version). Three at once on one GPU was no faster than one at a time and used 0.7 GB more memory.
- **Giving each chunk the previous one as context.** The model repeated the context back into its output and lost 60 words.
- **The app's own streaming transcription.** It confirmed 25 words in 33 seconds and made the transcript worse.

The full write-up, with the simulation, the failures and the numbers, is in [`docs/pipelined-cleanup.md`](docs/pipelined-cleanup.md). The code is [`CleanupChunker.swift`](VoiceInk/Features/Enhancement/Routing/CleanupChunker.swift), [`PipelinedCleanupSession.swift`](VoiceInk/Features/Enhancement/Workflows/PipelinedCleanupSession.swift) and [`LiveTranscriptFeeder.swift`](VoiceInk/Features/Enhancement/Workflows/LiveTranscriptFeeder.swift).

## Routing

The cheapest request is the one never sent. Each dictation is checked before and after the model.

**Fast path: skip the model**
- A dictation goes straight to paste when it is **14 words or fewer**, already starts with a capital and ends with punctuation, and contains nothing that needs formatting.
- Anything that hints at formatting sends it to the model instead: fillers ("um", "you know"), self-corrections ("no wait", "actually"), spoken punctuation ("new paragraph"), maths words ("squared", "epsilon"), list cues, code cues, greetings and sign-offs, repeated words, or two or more commas.
- 32 of 54 short dictations took this path. The slowest took 0.4 s.
- Rules: [`EnhancementFastPath.swift`](VoiceInk/Features/Enhancement/Routing/EnhancementFastPath.swift).

**Drift guard: never paste something you didn't say**
- A small model sometimes treats a dictated question as a question for itself and answers it, or drops half of a long dictation.
- After cleanup, the output is compared with the transcript. If too many words are new, or too many are missing, the raw transcript is pasted instead.
- Small edits pass: fillers removed, a list made from the same words, maths turned into symbols, one sound-alike word fixed.
- Rules: [`EnhancementDriftGuard.swift`](VoiceInk/Features/Enhancement/Routing/EnhancementDriftGuard.swift).

**Number guard: a figure you said stays the figure you said**
- The model sometimes rewrites a number it was only asked to tidy. "Over 30 seconds" came back as "over 3.5 minutes". That is one changed word, far too small for the drift guard to notice.
- Every number in the cleaned text is checked against the transcript. It passes if you said it, as digits or as words: "twenty five" can become 25.
- A sentence with a number that fails is swapped back to the sentence as you spoke it. The rest of the cleanup is kept.
- Run over 116 past dictations, it flagged 3, and all 3 were real errors.
- Rules: [`EnhancementNumberGuard.swift`](VoiceInk/Features/Enhancement/Routing/EnhancementNumberGuard.swift).

**Sentence routing: only rewrite what needs it**
- The model's time is the time it takes to write the text back out, about 20 tokens a second. So in a longer dictation, sentences that are already clean are kept as spoken and only the others go to the model.
- A sentence with a filler, a repeat, spelled-out letters or a formatting cue goes to the model. If anything hints at a list or a message, the whole dictation goes in one piece.
- In 181 past dictations over 14 words, 27% of the words sat in sentences that needed nothing.

**A warm model**
- Ollama keeps the cleanup model in memory, so a dictation after a long pause doesn't pay a 3-second reload.

## Knowing what you are talking about

The speech model hears the sounds right and the spelling wrong. Reading a CPU paper aloud gave "N V link C to C", "P C I E six point four", "so cam" and "C Excel", for NVLink-C2C, PCIe 6.4, SOCAMM and CXL. Every one of those was on screen at the time.

- **Terms on screen.** While you speak, the app reads the text on every display with Apple's on-device text recognition and keeps a short list of the technical-looking words: mixed capitals, acronyms, letters with digits, repeated names. Only that list goes to the cleanup model, as a spelling reference. The screen text itself is never sent: a small model repeats long context back into its answer. Rules: [`ScreenTermExtractor.swift`](VoiceInk/Features/Enhancement/Routing/ScreenTermExtractor.swift).
- **Terms from the last ten minutes** are remembered, because a two-second question ends before the screen has been read.
- **Your own terms.** `local/vocabulary-terms.txt` holds one term per line, most important first. Mine was built from four courses' lecture slides and notes (319 terms such as Tomasulo, SIMT, ELBO). They fix sound-alike spellings straight after transcription ("Tom Sulo" becomes Tomasulo), with no model involved.
- **Tried and rejected:** giving the term list to the speech model itself. It fixed NVLink and SOCAMM, and also turned "multi-threaded" into "single-threaded" twice in one dictation.

This needs the Screen Recording permission. Without it the app works as before, with your own terms only.

## Numbers

**Routing**, from the app's own history. Medians, with the number of dictations in brackets.

| Dictation | Before routing | Now | Faster by |
|---|---|---|---|
| 14 words or fewer, model skipped | 4.0 s (8) | **0.17 s** (32) | about 24× |
| 14 words or fewer, sent to the model | 4.0 s (8) | 1.1 s (22) | about 4× |
| 15 to 60 words | 5.3 s (6) | 2.5 s (59) | about 2× |

"Before routing" used Whisper Large v3 Turbo, which costs about 2 s on every dictation, and sent everything to the cleanup model. That sample is small (15 dictations), so the ratios are rough.

**Pipelining**, from recorded dictations played back through the app's own code at the speed they were spoken ([`local/experiments/replay.sh`](local/experiments/replay.sh)).

| Recording | One request after release | Pipelined | Chunks |
|---|---|---|---|
| 29 s, 79 words | 4.4 s | **2.1 s** | 3 |
| 44 s, 105 words | 5.0 s | **2.7 s** | 3 |
| 89 s, 197 words | 6.6 s | **3.2 s** | 6 |
| 3.5 min, 315 words | 14.2 s | **3.7 s** | 9 |

Four recordings from one speaker, through a replay tool. In the app itself, three long dictations so far waited 2.2 s, 2.5 s and 4.7 s, the last one 192 seconds and 304 words.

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

All of these came from testing on my own recordings, not from benchmarks.

- **Speech: Parakeet Ultra.** On 35 recordings it differed from a Whisper reference by 6.5% of words, against 9.7% for Parakeet V2 and 7.0% for Parakeet Unified. It is also the quickest: 0.26 s for 34 seconds of speech. It is the one that wrote "Vera Rubin", "176 lanes" and "PCIe" where V2 wrote "Verar Rubin", "one seventy six" and "P C I E". Whisper Large v3 Turbo spells terms best of all but takes 3 to 5 s and sometimes adds a "Thank you." nobody said.
- **Cleanup, plain prose: VoiceInk Refine V1.** A 2B model fine-tuned by the VoiceInk project for exactly this job. It writes 35 to 50 tokens a second, about twice the general model, and on 40 dictations it kept the content as well. It takes no custom prompt, so it is only given prose.
- **Cleanup, maths, code, lists and messages: Qwen3 4B Instruct**, which follows the formatting rules in the prompt. It also takes over when Refine fails or a guard rejects its output.
- **Tried and dropped:** Qwen3.5 4B was sharper but ran at half the speed on this laptop and invented a word. Qwen3.5 2B reordered sentences. Gemma 3 4B wrote the poem instead of the request.

## Install

You need a Mac with Apple silicon, Xcode, and [Homebrew](https://brew.sh).

```bash
brew install ollama
brew services start ollama
ollama pull qwen3:4b-instruct-2507-q4_K_M
```

In the app's AI Models screen, download **Parakeet Ultra** and **VoiceInk Refine V1**.

Build, sign and install the app:

```bash
local/rebuild.sh
```

Open VoiceInk once, finish its setup screen and pick any speech model when it asks for one. Then apply the settings:

```bash
local/apply-settings.py
```

Finally, in **System Settings → Privacy & Security**:

1. **Microphone:** allow VoiceInk.
1. **Screen Recording** (optional): allow VoiceInk, so it can read technical terms off the screen.
2. **Input Monitoring:** add `/Applications/VoiceInk.app`. This lets it see the shortcut key.
3. **System & App Protection Override** (macOS 27): add VoiceInk and pick the apps you dictate into.
4. **Automation:** allow VoiceInk to control System Events when it asks. This is how it pastes.

Hold **Right ⌥**, speak, and let go.

To keep the cleanup model loaded, set `OLLAMA_KEEP_ALIVE=-1` in the Ollama service's environment.

## Everything else this fork changes

- **No network calls.** The announcements fetch is removed, update checks are off, and the local build has no licence check. The only connection the app makes is to Ollama on `127.0.0.1`.
- **Shortcut works on macOS 27.** The keyboard listener only observes keys instead of intercepting them, which is all the new permission model allows without full control of other apps.
- **Paste works on macOS 27.** Pasting goes through System Events, because the system drops keypresses the app posts itself.
- **Permissions survive rebuilds.** `local/rebuild.sh` signs every build with the same self-signed certificate. An ad-hoc signature changes on every build and macOS then forgets the app's permissions.
- **Text lands where you started.** The app remembers the window that had the cursor when you began speaking and pastes there.
- **A new look for the whole app.** Every screen is redrawn in the recorder's three colours: a brown sidebar with a mint marker on the current page, cream or brown pages for light and dark mode, serif titles, and a hairline that starts at a dot and ends at a diamond. The colours live in one file, [`AppTheme.swift`](VoiceInk/DesignSystem/Theme/AppTheme.swift). `local/snapshot-ui.sh` writes a picture of every screen in both modes, for checking a change by eye.

<img src="local/design/app-dark.png" width="400" alt="The model catalog in dark mode"> <img src="local/design/app-light.png" width="400" alt="The model catalog in light mode">

- **A small recorder.** The 184×40 bar is replaced by a 76×22 pill with no text and no buttons: beads on a line that move with your voice, and a node that travels along it while the text is worked on.

<img src="local/design/recorder-pill.png" width="640" alt="The recorder pill in five states: waiting, speaking, loud, transcribing and cleaning up">

The look is borrowed from [Callosum](https://www.callosum.com), who build infrastructure for heterogeneous compute: their brown, cream and mint, and the thin line ending in a dot and a diamond. It seemed right for a tool whose main trick is sending each job to the cheapest thing that can do it. The drawing is one file, [`CompactRecorderPill.swift`](VoiceInk/Features/Recording/Components/CompactRecorderPill.swift).

## Tests

```bash
local/test.sh
```

This compiles the routing, guard and chunking rules on their own and checks them against real dictations: which ones skip the model, which cleanup outputs are rejected, where a transcript may be cut, and what counts as settled. It takes a few seconds and doesn't need Xcode's test runner. `local/rebuild.sh` runs it before every build.

## Privacy

- Audio, transcripts and the cleanup prompt never leave the Mac. Ollama listens on `127.0.0.1` only.
- The screen is read on the Mac, by Apple's text recognition, to pick out technical terms. The picture is not saved, and only a list of up to 60 terms reaches the cleanup model on `127.0.0.1`.
- Clipboard and selected-text context are switched off.
- Downloading the models is the one step that uses the internet.

## Credit and licence

The app is the work of the [VoiceInk](https://github.com/Beingpax/VoiceInk) project by Prakash Joshi Pax, and it still installs and runs as VoiceInk. Slipstream is the name of this fork and of the scheduling it adds. Licensed under the GPL v3, like the original.
