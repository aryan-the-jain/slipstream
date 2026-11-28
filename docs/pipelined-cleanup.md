# Pipelined cleanup

A hypothesis for making long dictations feel as fast as short ones, and the first experiment on it. Nothing here is in the app yet.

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

It also says what this is **not**. Ollama handles one request at a time here, so this is a pipeline, not a wider processor. Running chunks truly in parallel would be the superscalar version. That hasn't been measured. It needs Ollama set up to take several requests at once, which costs extra memory on a 16 GB machine that is already swapping, and the requests would still share one GPU, so it may not be faster at all. The pipeline gets most of the win without it.

## The cheap pass at the end

Cleaning chunks separately risks seams: a sentence cut in half, a list split across two chunks, "no wait" correcting something in the chunk before. A second full pass over the whole text would catch them, but it brings the long wait straight back.

The cheaper plan: chunks that came out clean are trusted. A rule check, with no model, looks at each join for three things:

- the next chunk starts with a correction ("actually", "no wait", "scratch that")
- a list ends one chunk and continues in the next
- the previous chunk doesn't end in sentence punctuation

Only a flagged join goes back to the model, and only the two sentences around it.

## Experiment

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

## What went wrong on the way

The first version gave each chunk the previous cleaned chunk as context, so the model could keep the thread. It did the opposite: the model **repeated the context back** into its output and lost about 60 words of the real chunk. Small models treat everything in the prompt as material. Cleaning each chunk with no knowledge of its neighbours fixed it, and the join check covers what the context was for.

## What this doesn't show yet

- **Twenty dictations from one speaker is a small sample.** It is enough to build on, not enough to promise a number.
- **The outputs have been counted, not read.** Word counts and the two guards say nothing about whether a list or a paragraph break came out worse in pieces.
- The wait is simulated. Nothing has run inside the app, where the speech model would also need to hand over text mid-recording.
- No join was flagged, so the repair step has never actually run.
- The chunker cuts on punctuation from the speech model. If that punctuation is wrong, the cut is wrong.
- Formatting that depends on the whole dictation, such as one long list, will come out differently in pieces.

## Next

1. Read the 50 joins by eye and compare each output with the single-call one.
2. Find dictations that should trip each join rule, and test the repair.
3. Build it into the app behind a setting, with the one-call path as the fallback.
