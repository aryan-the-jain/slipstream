# Pipelined cleanup (Slipstream)

How long dictations were made to feel closer to short ones: the idea, the experiment, what broke when it met the real app, and the numbers after. It is in the app behind the `PipelinedCleanup` setting.

## The problem

Routing fixed short dictations: most of them never touch the cleanup model. Long ones are still slow, and the reason is simple. The model writes about 21 tokens a second on this laptop, and the app only starts it **after** you let go of the key. So the wait grows with how much you said.

From the app's own history (Parakeet V2, 133 dictations):

| Dictation | Count | Median wait after release |
|---|---|---|
| 14 words or fewer, model skipped | 32 | 0.17 s |
| 15 to 60 words | 59 | 2.5 s |
| Over 60 words, cleaned | 14 | 7.2 s (worst 13.6 s) |
| Over 60 words, **no cleanup at all** | 6 | raw text pasted |

The last row is the real failure. Every dictation over 110 words is in it (5 of 5). The one traced in the logs, 310 words, hit the app's 30-second limit on the model, so the raw words were pasted.

## The idea, borrowed from a processor

This came out of the Advanced Computer Architecture course. A processor without a pipeline finishes one instruction completely before it starts the next, so the clock has to be as slow as the whole instruction. A pipelined one starts the next instruction while the previous one is still being worked on. No single instruction gets faster. The work just **overlaps**, and that is where the speed comes from.

A dictation has the same shape. While you speak a 30-second thought, the cleanup model sits idle for 30 seconds and then has to do everything at once. If the transcript is cut into chunks as you talk, each chunk can be cleaned while you are still saying the next one. When you let go, only the last chunk is left.

The analogy holds further than expected:

| Processor | Dictation |
|---|---|
| Instruction | A chunk of about 45 words, cut at a sentence end |
| Pipeline stages | Speech to text, cleanup, join, paste |
| Overlapping instructions in time | Cleaning chunk 1 while chunk 2 is being spoken |
| Hazard: an instruction depends on the one before | A sentence, list or self-correction that crosses a chunk boundary |
| Hazard detection, stall only when needed | A rule check on every join; only flagged joins get repaired |
| Misprediction: squash and redo | The drift guard rejects a chunk; that chunk falls back to its raw words |
| Latency against throughput | Each chunk takes as long as before; the wait after release drops |

It also says what this is **not**. Ollama handles one request at a time here, so this is a pipeline, not a wider processor. Running chunks truly in parallel would be the superscalar version, and it was tried: see "Parallel chunks" below. It didn't help.

## The cheap pass at the end

Cleaning chunks separately risks seams: a sentence cut in half, a list split across two chunks, "no wait" correcting something in the chunk before. A second full pass over the whole text would catch them, but it brings the long wait straight back.

The cheaper plan: chunks that came out clean are trusted. A rule check, with no model, looks at each join for three things:

- the next chunk starts with a correction ("actually", "no wait", "scratch that")
- a list ends one chunk and continues in the next
- the previous chunk doesn't end in sentence punctuation

Only a flagged join goes back to the model, and only the two sentences around it.

## Experiment (simulated)

[`local/experiments/chunked_cleanup.py`](../local/experiments/chunked_cleanup.py) takes real dictations from the history, cuts them, cleans each chunk on its own and simulates the timing, assuming an even speaking pace and one request at a time.

Run over all 20 dictations longer than 60 words in the history (70 chunks, 50 joins):

| | One call after release (today) | Cleaned while speaking (simulated) |
|---|---|---|
| Median wait, the 14 that were cleaned today | 6.7 s | **1.7 s** |
| Worst wait, same 14 | 13.0 s | 3.2 s |
| Speed-up per dictation, same 14 | | median 3.8×, lowest 2.2× |
| The 6 with no cleanup today (82 to 310 words) | raw text pasted | 0.7 to 3.2 s, all cleaned |
| Median share of words kept | 99% | 97% |

- **The wait no longer grows with length.** It is the time to clean the last chunk: 2.4 s for a 310-word, 3.5-minute dictation and 2.8 s for an 88-word one.
- **Chunks are cheaper even without the overlap.** Cleaning the chunks one after another took a median 4.3 s against 6.7 s for the single call, and was faster in 12 of the 14. The single-call times come from the app's history, recorded at other moments, so some of that gap may be machine load.
- **The drift guard rejected 1 chunk of 70**, which fell back to its raw words.
- **None of the 50 joins was flagged** by the rule check.
- Chunked output kept slightly fewer words (97% against 99%). The worst case kept 76%, close to the single call's worst of 78%.

## Parallel chunks: tried, not worth it

Ollama was restarted with three parallel slots (`OLLAMA_NUM_PARALLEL=3`) and the chunks of three dictations were sent all at once. Total time to clean every chunk:

| Dictation | One at a time, normal server | One at a time, 3-slot server | Three at once, 3-slot server |
|---|---|---|---|
| 95 words, 3 chunks | 4.7 s, 4.9 s | 5.5 s, 6.0 s | 3.6 s, 6.0 s |
| 192 words, 6 chunks | 9.7 s, 10.9 s | 10.9 s, 18.3 s | 9.5 s, 11.9 s |
| 310 words, 9 chunks | 15.2 s, 23.8 s | 29.6 s, 27.9 s | 20.4 s, 19.0 s |

Two runs each, on a laptop that was in use, so the numbers are noisy.

- Three at once never clearly beat the normal server doing one at a time.
- The model's memory grew from 2.9 GB to 3.6 GB and free memory dropped from about 40% to 27%.
- There is one GPU. Three requests share it, so each one runs slower.

The server is back on one request at a time. Parallelism buys nothing here; the overlap with speaking is where the time is.

## What went wrong on the way

The first version gave each chunk the previous cleaned chunk as context, so the model could keep the thread. It did the opposite: the model **repeated the context back** into its output and lost about 60 words of the real chunk. Small models treat everything in the prompt as material. Cleaning each chunk with no knowledge of its neighbours fixed it, and the join check covers what the context was for.

## Building it into the app

The simulation assumed one thing it never tested: that the transcript is available, and stable, while you are still speaking. Getting that right took three attempts.

**1. The app's own streaming.** VoiceInk can stream Parakeet and confirm words as it goes. In a 33-second dictation it confirmed text once, 25 words, 14 seconds in. Nothing was ever ready to send. The streamed transcript was also worse than the normal one, with capitals and punctuation missing, so streaming went back off.

**2. Repeated full passes.** Parakeet is fast enough to simply transcribe everything said so far, again and again: 0.2 s for 30 seconds of audio, 0.8 s for 3.5 minutes. So every 2.5 seconds the normal speech model runs over the recording so far, and text counts as settled once passes in a row agree on it. The final transcript still comes from one pass over the whole recording, exactly as before, so accuracy doesn't change.

**3. Making "agree" mean the right thing.** The first version compared sentence by sentence and froze the wording of settled text. Both were wrong. A later pass can punctuate the same words differently, and can change a word it heard a few seconds ago once more audio follows. The version that works:

- compares passes word by word, and needs three in a row to agree;
- never settles the last sentence, since it may still be growing;
- finds its place after the words already sent by looking for them near where they should be, allowing a couple to differ.

One more change came from watching it run: a chunk used to wait until 45 words had settled. Now, if the cleanup model is idle and about 18 words are waiting, they go out at once. An idle stage is wasted time, which is the pipelining lesson again.

## Results in the real code

[`local/experiments/replay.sh`](../local/experiments/replay.sh) plays a recorded dictation through the same Swift code the app runs, at the speed it was spoken, and times the wait after release.

| Recording | Words | One request | Pipelined | Chunks |
|---|---|---|---|---|
| 29 s | 79 | 4.4 s | **2.1 s** | 3 |
| 44 s | 105 | 5.0 s | **2.7 s** | 3 |
| 89 s | 197 | 6.6 s | **3.2 s** | 6 |
| 204 s | 315 | 14.2 s | **3.7 s** | 9 |

- About 2× faster at 30 to 90 seconds and about 4× at 3.5 minutes. The wait grows slowly with length instead of in step with it.
- The simulation predicted about 1.7 s. The real figure is higher because settled text trails what you have said by a sentence or two, so more is left to clean at release than the simulation assumed.
- No chunk was rejected by the drift guard and no join was flagged, across 21 chunks.

## Line breaks that follow the dictation

The first live long dictations showed the chunks in the output. Every join was a blank line, so paragraphs fell wherever a chunk happened to be cut. Worse, a pass during recording sometimes put a full stop where the final transcript has none, so one sentence came out as two paragraphs: "if you call the function in part A of the code." / "The function lives at the same place".

The fix uses something already there at release: the final transcript, from one pass over the whole recording, with its own punctuation and paragraphs. For each join, look at what that transcript has between the two words on either side:

- a paragraph break: join with a blank line;
- a sentence end: join with a space;
- neither: it was one sentence, so drop the full stop and the capital the cut added.

The same check runs on the blank lines the model adds inside a chunk, which it does far more readily when it only sees 30 words. Lists, greetings and sign-offs are left alone. None of this calls the model, so it adds no wait.

## What this doesn't show yet

- **Four recordings from one speaker.** Enough to ship behind a setting, not enough to promise a number.
- **The replay is not the app.** It runs the same chunking, settling and joining code, but calls the speech model through a command-line tool and the cleanup model directly.
- **Corrections across a chunk boundary stay in.** "Mod it with, no, you don't have to mod it" was left as spoken, because each chunk is cleaned without its neighbours. A single request sometimes tidies that.
- **The join repair has still never run**, because no join has been flagged.
- **Formatting that spans the whole dictation** is only partly handled. A list split across two chunks is kept as one list, but the model never sees the whole dictation at once.
- **Live timings so far:** three long dictations waited 2.2 s, 2.5 s and 4.7 s, the last one 192 seconds and 304 words in 8 chunks.

## Next

1. Time it inside the app on real long dictations, and compare outputs with the single request by eye.
2. Shrink the lag between speaking and settling, which is now what sets the wait.
3. Find dictations that trip each join rule, and test the repair.
