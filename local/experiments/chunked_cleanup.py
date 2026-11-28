#!/usr/bin/env python3
"""Experiment: clean a dictation in chunks, as if each chunk were cleaned while you were still speaking.

Not part of the app. It reads dictations from VoiceInk's history, cuts each
at sentence ends, cleans every chunk on its own with the local model, and
works out how long you would wait after letting go of the key.

    local/experiments/chunked_cleanup.py 105 108     # history row numbers

The write-up is in docs/pipelined-cleanup.md.
"""
import json, os, re, sqlite3, sys, time, urllib.request

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
HISTORY = os.path.expanduser("~/Library/Application Support/com.prakashjoshipax.VoiceInk/default.store")
MODEL = "qwen3:4b-instruct-2507-q4_K_M"
PROMPT = open(os.path.join(REPO, "local", "cleanup-prompt.txt")).read()
TARGET_WORDS = 45

CORRECTION = re.compile(r"^\W*(actually|no wait|no,? no|sorry|i mean|scrap that|scratch that|wait)\b", re.I)
LIST_LINE = re.compile(r"^\s*(-|\d+\.)\s")
FILLERS = {"um", "uh", "like", "you", "know", "sort", "okay", "yeah", "actually", "wait", "mean", "sorry",
           "just", "basically", "so", "the", "and"}


def sentences(text):
    parts = re.findall(r"[^.?!]+[.?!]+[\"')\]]*\s*|[^.?!]+$", text.strip())
    return [p.strip() for p in parts if p.strip()]


def chunks(text, target=TARGET_WORDS):
    """Cut at sentence ends, about `target` words per chunk."""
    out, current, count = [], [], 0
    for sentence in sentences(text):
        words = len(sentence.split())
        if current and count + words > target:
            out.append(" ".join(current))
            current, count = [], 0
        current.append(sentence)
        count += words
    if current:
        out.append(" ".join(current))
    if len(out) > 1 and len(out[-1].split()) < 8:  # a tiny tail joins the chunk before it
        out[-2] += " " + out.pop()
    return out


def clean(text):
    """One chunk through the cleanup model, with no knowledge of its neighbours."""
    body = json.dumps({"model": MODEL, "system": PROMPT, "prompt": f"\n<TRANSCRIPT>\n{text}\n</TRANSCRIPT>",
                       "stream": False, "think": False, "options": {"temperature": 0.3}}).encode()
    start = time.time()
    request = urllib.request.Request("http://127.0.0.1:11434/api/generate", body, {"Content-Type": "application/json"})
    reply = json.load(urllib.request.urlopen(request))
    return reply["response"].strip(), time.time() - start


def drift(raw, cleaned):
    """Same rules as EnhancementDriftGuard.swift: a reason to distrust the output, or None."""
    tokens = lambda s: [t for t in re.findall(r"[a-z]+", s.lower()) if len(t) >= 3]
    raw_words, new_words = tokens(raw), tokens(cleaned)
    if not new_words:
        return None
    prefixes = {t[:4] for t in raw_words}
    novel = sum(1 for t in new_words if t[:4] not in prefixes)
    raw_content = len([t for t in raw_words if t not in FILLERS])
    new_content = len([t for t in new_words if t not in FILLERS])
    kept = new_content / max(raw_content, 1)
    if novel >= 4 and novel / len(new_words) >= 0.4:
        return f"novel={novel}/{len(new_words)}"
    if kept > 2.0 and new_content >= 8:
        return f"grew={kept:.2f}"
    if kept < 0.55 and raw_content >= 15:
        return f"dropped={kept:.2f}"
    return None


def join_flag(prev_clean, next_raw, next_clean):
    """Rule check on one join between chunks: a reason it needs repair, or None."""
    last_line = prev_clean.splitlines()[-1]
    if CORRECTION.search(next_raw):
        return "correction cue"
    if LIST_LINE.search(last_line) and LIST_LINE.search(next_clean.splitlines()[0]):
        return "list spans join"
    if not re.search(r"[.?!:)\"'`]$", prev_clean.strip()) and not LIST_LINE.search(last_line):
        return "unfinished sentence"
    return None


def run(row):
    db = sqlite3.connect(f"file:{HISTORY}?mode=ro", uri=True)
    raw, audio, one_call = db.execute(
        "select ZTEXT, ZDURATION, ZENHANCEMENTDURATION from ZTRANSCRIPTION where Z_PK=?", (row,)).fetchone()
    pieces = chunks(raw)
    words = [len(p.split()) for p in pieces]
    cleaned, times, guards = [], [], []
    for piece in pieces:
        out, seconds = clean(piece)
        reason = drift(piece, out)
        guards.append(reason)
        cleaned.append(piece if reason else out)  # a rejected chunk falls back to its own raw words
        times.append(seconds)
    flags = [join_flag(cleaned[i], pieces[i + 1], cleaned[i + 1]) for i in range(len(pieces) - 1)]

    # Simulation: a chunk can start once its last word is spoken (even pace assumed)
    # and the model has finished the chunk before it. The model handles one at a time.
    total, model_free, spoken = sum(words), 0.0, 0
    for count, seconds in zip(words, times):
        spoken += count
        model_free = max(model_free, audio * spoken / total) + seconds

    print(f"=== row {row}: {audio:.0f}s of audio, {total} words, chunks {words}")
    print(f"one call in the app took: {one_call or 'no result'}")
    print(f"chunk times {[round(t, 1) for t in times]}, sum {sum(times):.1f}s")
    print(f"simulated wait after release: {model_free - audio:.1f}s")
    print(f"drift guard per chunk: {guards}")
    print(f"join flags: {flags}\n")
    print("\n\n".join(cleaned) + "\n")


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        run(int(arg))
