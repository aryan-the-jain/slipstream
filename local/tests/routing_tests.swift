import Foundation

// Standalone checks for the routing logic. Run with local/test.sh (no Xcode needed).

var failures = 0
func check(_ condition: Bool, _ name: String) {
    if !condition {
        failures += 1
        print("FAIL: \(name)")
    }
}

// MARK: Fast path — short, clean dictations skip the cleanup model

for text in ["Check downloads.", "Yo, that is nice.", "Is this working right now?", "Did you just answer my question?"] {
    check(EnhancementFastPath.canSkipModel(text), "skips model: \(text)")
}

let needsModel: [(String, String)] = [
    ("no end punctuation", "Check downloads"),
    ("no capital", "check downloads."),
    ("filler", "Um, check the downloads."),
    ("self-correction", "Send it Friday, no wait, Thursday."),
    ("maths", "E squared plus five squared."),
    ("Greek letter", "What is epsilon again?"),
    ("spoken punctuation", "Dear Sam new paragraph see you soon."),
    ("possible list", "Buy milk, eggs, bread and butter."),
    ("repeated word", "We are so so behind."),
    ("code cue", "Rename the variable to learning rate."),
    ("too long", "This sentence is clean but it keeps going well past the limit of fourteen words in total."),
    ("empty", "   "),
]
for (why, text) in needsModel {
    check(!EnhancementFastPath.canSkipModel(text), "goes to model (\(why)): \(text)")
}

// MARK: Drift guard — reject cleanup output that is not what was said

let request = "Give me summary of the lecture in terms of, yeah, like rest of lecture 7 in terms of story, what did we continue to do."
let answered = """
    We continued to do:
    - Build on the previous concepts from lecture 6
    - Explore the application of machine learning models in real-world scenarios
    - Introduce new components of the model architecture
    - Discuss how data flows through the system
    """
check(EnhancementDriftGuard.driftReason(raw: request, cleaned: answered) != nil, "rejects an answer to the dictation")
check(
    EnhancementDriftGuard.driftReason(
        raw: request, cleaned: "Give me a summary of the lecture in terms of a story. What did we continue to do?") == nil,
    "accepts a cleaned-up request")

let long = "We will come back to the derivations. Now I'm starting to watch lectures. I will watch the next four lectures, eight, nine, ten and eleven. Also note there are only fourteen lectures, not sixteen. Ideally I want to do thirteen today."
check(EnhancementDriftGuard.driftReason(raw: long, cleaned: "I will watch the next four lectures.") != nil, "rejects a truncated dictation")

check(
    EnhancementDriftGuard.driftReason(
        raw: "um so tomorrow i need to finish the coursework go to the gym and email the speaker",
        cleaned: "Tomorrow I need to:\n- Finish the coursework\n- Go to the gym\n- Email the speaker") == nil,
    "accepts a list made from the same words")
check(
    EnhancementDriftGuard.driftReason(raw: "e squared plus five squared equals x squared", cleaned: "e² + 5² = x²") == nil,
    "accepts maths turned into symbols")
check(
    EnhancementDriftGuard.driftReason(raw: "can i drain it on my voice", cleaned: "Can I train it on my voice?") == nil,
    "accepts a one-word sound-alike fix")

// MARK: Number guard — the cleanup must not change a figure

func numberGuard(_ raw: String, _ cleaned: String) -> EnhancementNumberGuard.Outcome {
    EnhancementNumberGuard.check(raw: raw, cleaned: cleaned)
}
check(
    numberGuard(
        "So, I guess pretty good stuff, and I think it has been good amount over 30 seconds now.",
        "So, I guess pretty good stuff, and I think it has been good amount over 3.5 minutes now.")
        == .repaired(text: "So, I guess pretty good stuff, and I think it has been good amount over 30 seconds now.", sentences: 1),
    "puts back a sentence whose number was changed")
check(
    numberGuard(
        "okay this is fine. it has been over 30 seconds now. and that is all",
        "Okay, this is fine. It has been over 3 0 seconds now. And that is all.")
        == .repaired(text: "Okay, this is fine. It has been over 30 seconds now. And that is all.", sentences: 1),
    "repairs only the sentence with the changed number")
check(numberGuard("i need twenty five copies by nine pm", "I need 25 copies by 9pm.") == .unchanged, "accepts number words written as digits")
check(numberGuard("it grew by three point five percent", "It grew by 3.5%.") == .unchanged, "accepts a spoken decimal")
check(numberGuard("that was in twenty twenty six", "That was in 2026.") == .unchanged, "accepts a spoken year")
check(numberGuard("it costs two hundred and five pounds", "It costs £205.") == .unchanged, "accepts hundreds")
check(numberGuard("about one thousand people came", "About 1,000 people came.") == .unchanged, "accepts a thousands separator")
check(numberGuard("i'm not 100% sure", "I'm not 100% sure.") == .unchanged, "accepts a number that was already digits")
check(
    numberGuard("first pack the bag then book the taxi then leave", "1. Pack the bag\n2. Book the taxi\n3. Leave") == .unchanged,
    "ignores list numbering")
check(numberGuard("cut it in half", "Cut it in 1/2.") == .unchanged, "accepts a fraction word")
check(numberGuard("the sky is blue today", "The total was 42 pounds in March.") == .unrepairable, "gives up when the sentence is not one that was spoken")

// MARK: Chunker — cutting a dictation while it is still being spoken

func sentence(_ n: Int, _ tag: String) -> String {
    (["\(tag.capitalized)"] + Array(repeating: tag, count: n - 1)).joined(separator: " ") + "."
}

check(CleanupChunker.nextChunk(in: "This is short. And so is") == nil, "waits when little has been said")
check(CleanupChunker.nextChunk(in: sentence(60, "long")) == nil, "never sends the last sentence: it may still grow")
do {
    let pending = [sentence(20, "one"), sentence(20, "two"), sentence(20, "three"), "and then"].joined(separator: " ")
    let cut = CleanupChunker.nextChunk(in: pending)
    check(cut?.chunk == sentence(20, "one") + " " + sentence(20, "two"), "cuts at a sentence end below the target")
    check(cut?.rest.trimmingCharacters(in: .whitespaces) == sentence(20, "three") + " and then", "keeps the rest for later")
}
do {
    let pending = [sentence(40, "one"), "No wait, " + sentence(10, "two"), sentence(10, "three"), "tail"].joined(separator: " ")
    let cut = CleanupChunker.nextChunk(in: pending)
    check(cut?.chunk.contains("No wait") == true, "a correction stays with the sentence it corrects")
}
do {
    let pending = sentence(50, "one") + " Actually scrap"
    check(CleanupChunker.nextChunk(in: pending) == nil, "holds a full chunk back while a correction is being spoken")
    check(CleanupChunker.nextChunk(in: sentence(50, "one") + " Then we")?.chunk == sentence(50, "one"), "sends a full chunk once more speech follows")
}

do {
    let pending = sentence(10, "one") + " " + sentence(12, "two")
    check(CleanupChunker.nextChunk(in: pending, minWords: 18, lastSentenceComplete: true) == nil, "a small chunk waits while the model is busy")
    check(
        CleanupChunker.nextChunk(in: pending, minWords: 18, lastSentenceComplete: true, modelIdle: true)?.chunk == pending,
        "a small chunk goes out at once when the model is idle")
    check(
        CleanupChunker.nextChunk(in: sentence(10, "one"), minWords: 18, lastSentenceComplete: true, modelIdle: true) == nil,
        "too little text is not worth a request")
}

// MARK: Chunker — which sentences are settled while still recording

check(CleanupChunker.sentences("One. Two? Three") == ["One.", "Two?", "Three"], "splits sentences")
check(
    CleanupChunker.agreedText(passes: ["One two. Three four. Fi", "One two. Three four. Five six. Sev"])
        == "One two. Three four.", "settles what the passes agree on, never the last sentence")
check(
    CleanupChunker.agreedText(passes: ["One two. Three for. Five", "One two. Three four. Five six. Sev"])
        == "One two.", "stops at the first word the passes disagree on")
check(
    CleanupChunker.agreedText(passes: ["One two three. Four", "One two three. Four five. Six", "One, two. Three. Four five. Six sev"])
        == "One, two. Three.", "compares words, not punctuation, and uses the latest wording")
check(
    CleanupChunker.agreedText(passes: ["One two. Three.", "One two. Three."]) == "One two.",
    "a transcript that ends in a full stop still holds its last sentence back")
check(CleanupChunker.agreedText(passes: ["One two. Three."]) == "", "one pass on its own settles nothing")

// MARK: Chunker — finding what is left after the sent chunks

check(
    CleanupChunker.remainder(of: "We went to the shop today. Then we came home.", afterSent: "We went to the shop today.")
        == "Then we came home.", "finds the rest after the sent words")
check(
    CleanupChunker.remainder(of: "We went to Tesco and the big shop in town today. Then we came home.", afterSent: "we went to tescos and the big shop in town today")
        == "Then we came home.", "tolerates a changed word before the anchor")
check(
    CleanupChunker.remainder(of: "We went to the shop today.", afterSent: "We went to the shop today.") == "",
    "nothing left when everything was sent")
check(
    CleanupChunker.remainder(of: "Something else entirely was said here in the end.", afterSent: "We went to the shop today.") == nil,
    "gives up when the sent words are not in the final text")
check(
    CleanupChunker.remainder(
        of: "We went to the big shop in the town centre today. Then we came home.",
        afterSent: "We went to the big shop in a town center today.") == "Then we came home.",
    "tolerates two changed words near the end of what was sent")

// MARK: Chunker — joins

check(CleanupChunker.joinFlag(previousClean: "First part.", nextRaw: "Then the second.", nextClean: "Then the second.") == nil, "clean join passes")
check(CleanupChunker.joinFlag(previousClean: "First part.", nextRaw: "No wait, not that.", nextClean: "Not that.") != nil, "flags a correction across a join")
check(CleanupChunker.joinFlag(previousClean: "To do:\n- Milk\n- Eggs", nextRaw: "bread and butter", nextClean: "- Bread\n- Butter") != nil, "flags a list split across a join")
check(CleanupChunker.joinFlag(previousClean: "And then we went to the", nextRaw: "shop today.", nextClean: "Shop today.") != nil, "flags an unfinished sentence")
check(CleanupChunker.join(["One.", " Two. ", ""]) == "One.\n\nTwo.", "joins pieces as paragraphs")

// MARK: Chunker — line breaks follow the dictation, not the chunks

do {
    let final = "We went to the shop today. Then we came home.\n\nThe next day it rained, so we stayed in and read."
    check(
        CleanupChunker.assemble(
            cleaned: ["We went to the shop today.", "Then we came home.", "The next day it rained.", "So we stayed in and read."],
            raws: ["We went to the shop today.", "Then we came home.", "The next day it rained.", "So we stayed in and read."],
            finalText: final)
            == "We went to the shop today. Then we came home.\n\nThe next day it rained, so we stayed in and read.",
        "a sentence end joins with a space, a paragraph with a blank line, a cut sentence is mended")
}
check(
    CleanupChunker.assemble(
        cleaned: ["So if you call it in part A.", "I want to return there."],
        raws: ["So if you call it in part A.", "I want to return there."],
        finalText: "So if you call it in part A I want to return there.")
        == "So if you call it in part A I want to return there.",
    "a mended sentence keeps the capital of I")
check(
    CleanupChunker.assemble(
        cleaned: ["Tomorrow I need to:\n- Finish the coursework", "- Go to the gym\n- Email the speaker"],
        raws: ["tomorrow i need to finish the coursework", "go to the gym and email the speaker"],
        finalText: "tomorrow i need to finish the coursework go to the gym and email the speaker")
        == "Tomorrow I need to:\n- Finish the coursework\n- Go to the gym\n- Email the speaker",
    "a list split across chunks stays one list")
check(
    CleanupChunker.settleBreaks(
        in: "That is 2¹³.\n\nThat is 8192 bytes.  \nAnd it wins.", against: "That is 2 to the power 13. That is 8192 bytes.\n\nAnd it wins.")
        == "That is 2¹³. That is 8192 bytes.\n\nAnd it wins.",
    "a break inside a chunk stays only where the transcript has one")
check(
    CleanupChunker.settleBreaks(in: "Hey Sam,\n\nThanks for the help.\n\nCheers,\nAryan", against: "hey sam thanks for the help cheers aryan")
        == "Hey Sam,\n\nThanks for the help.\n\nCheers,\nAryan",
    "greetings and sign-offs keep their lines")
check(
    CleanupChunker.settleBreaks(in: "I need to:\n- Pack\n- Leave", against: "i need to pack and leave") == "I need to:\n- Pack\n- Leave",
    "lists keep their lines")

// Spelled-out letters go to the model.
check(!EnhancementFastPath.canSkipModel("What is N V link C to C?"), "spelled letters are not skipped")
check(!EnhancementFastPath.canSkipModel("I meant D D R."), "a spelled acronym is not skipped")
check(EnhancementFastPath.canSkipModel("So this CPU only has a single thread."), "a plain short sentence is still skipped")
check(EnhancementFastPath.canSkipModel("I think a plan is fine."), "the words I and a are not spelled letters")

// Sentence routing.
let routed = EnhancementFastPath.pieces(
    "How does irregular control flow place pressure on performance? If you want concurrency, I would assume multi-threaded is the way to go. And yeah, even for like real time analytics can be multi-threaded. That is what I do not understand.")
check(routed?.map(\.isClean) == [true, false, true], "only the sentence with a filler goes to the model")
check(routed?[1].text == "And yeah, even for like real time analytics can be multi-threaded.", "the dirty stretch is exactly that sentence")
check(EnhancementFastPath.pieces("Um so the thing is broken. Like it really is, you know.") == nil, "nothing clean means one request")
check(EnhancementFastPath.pieces("This is fine. This is also fine.") == nil, "one clean stretch is not split")
check(
    EnhancementFastPath.pieces("I need three things. First the charger, then the passport. That is all.") == nil,
    "a list cue keeps the dictation whole")
let paragraphs = EnhancementFastPath.pieces("This one is fine.\n\nUm this one is not. But this is.")
check(paragraphs?.first?.separator == "\n\n", "a paragraph break in the dictation is kept")

// On-screen terms.
let dictionary: Set<String> = ["the", "file", "edit", "view", "paper", "cores", "uses", "and", "memory", "with", "a", "new", "is", "built", "on", "it", "has", "link", "design", "computing"]
let screen = """
    File Edit View
    The Vera CPU uses NVLink-C2C and PCIe 6 with SOCAMM memory. Vera is built on Olympus cores.
    It has CXL and TEE-IO. NVLink-C2C is new. See https://example.com/a_b and v2.27 at 10:47.
    Olympus is a new design. PCIe 6 is new. THE FILE 12345678901234
    """
let screenTerms = ScreenTermExtractor.terms(in: screen, isCommonWord: { dictionary.contains($0) })
for term in ["NVLink-C2C", "PCIe", "SOCAMM", "CXL", "TEE-IO", "Vera", "Olympus", "CPU"] {
    check(screenTerms.contains(term), "\(term) is picked up from the screen")
}
for junk in ["File", "Edit", "THE", "FILE", "The", "It", "See", "12345678901234"] {
    check(!screenTerms.contains(junk), "\(junk) is not a term")
}
check(!screenTerms.contains { $0.contains("example") || $0.contains("27") || $0.contains("47") }, "links, versions and times are left out")
check(screenTerms.first == "NVLink-C2C" || screenTerms.first == "PCIe", "repeated technical terms rank first")
check(ScreenTermExtractor.terms(in: screen, isCommonWord: { dictionary.contains($0) }, limit: 3).count == 3, "the list is capped")

// A digit inside a known term is a spelling, not a changed figure.
check(
    EnhancementNumberGuard.check(raw: "what is n v link c to c", cleaned: "What is NVLink-C2C?", knownTerms: ["NVLink-C2C"]) == .unchanged,
    "a known term with a digit passes the number guard")
check(
    EnhancementNumberGuard.check(raw: "what is n v link c to c", cleaned: "What is NVLink-C2C?") != .unchanged,
    "without the term list the same digit is caught")

// Model routing.
check(!EnhancementFastPath.needsFormattingModel("What is the Vera Rubin platform and do I need to know it?"), "plain prose can use the small model")
check(EnhancementFastPath.needsFormattingModel("so the loss is x squared plus lambda times w"), "maths goes to the general model")
check(EnhancementFastPath.needsFormattingModel("the bug is in the parse args function"), "code goes to the general model")
check(EnhancementFastPath.needsFormattingModel("hey sam thanks for yesterday cheers aryan"), "a message goes to the general model")
check(!EnhancementFastPath.needsFormattingModel("My point is what is the point of adding sand at this point"), "a bare point is ordinary speech")
check(!EnhancementFastPath.needsFormattingModel("First tell me what the relation between them is."), "a bare first is ordinary speech")
check(EnhancementFastPath.needsFormattingModel("first pack the bag then book the taxi then leave"), "first then is a list")
check(EnhancementFastPath.needsFormattingModel("there are three points I want to make"), "a counted list goes to the general model")
check(EnhancementFastPath.needsFormattingModel("put these in bullet points"), "bullets go to the general model")
check(EnhancementFastPath.needsFormattingModel("point two is the cache size"), "a numbered point goes to the general model")

// Pipelined cleanup when the transcript changes under the chunks already sent.
let sentenceBank = (1...30).map { "Sentence number \($0) talks about the branch predictor and its history table in some detail." }
let longDictation = sentenceBank.joined(separator: " ")
do {
    var requests: [String] = []
    let session = PipelinedCleanupSession { text in
        requests.append(text)
        return text
    }
    let result = await session.finish(finalText: longDictation)
    check(result != nil, "a long dictation with nothing sent early is still cleaned in pieces")
    check(requests.count >= 3, "the pieces are separate requests")
    check(requests.allSatisfy { CleanupChunker.wordCount($0) <= 130 }, "no piece is longer than the time limit allows")
    check(
        CleanupChunker.wordCount(result?.text ?? "") == CleanupChunker.wordCount(longDictation),
        "the pieces join back into the whole dictation")
}
do {
    let session = PipelinedCleanupSession { $0 }
    let early = sentenceBank.prefix(8).joined(separator: " ")
    session.feed(confirmed: early)
    // A later pass hears the start differently: every sent chunk but the first is now wrong.
    let reheard = (sentenceBank.prefix(4) + (5...30).map { "Line \($0) is about a completely different thing now, the fetch queue." })
        .joined(separator: " ")
    session.feed(confirmed: reheard)
    let result = await session.finish(finalText: reheard)
    check(result != nil, "a changed transcript does not stop pipelined cleanup")
    check(
        CleanupChunker.wordCount(result?.text ?? "") == CleanupChunker.wordCount(reheard),
        "the result follows the final transcript after chunks were dropped")
    check(!(result?.text ?? "").contains("Sentence number 6"), "text from a dropped chunk is not pasted")
}
do {
    let session = PipelinedCleanupSession { $0 }
    let result = await session.finish(finalText: "A short one. Nothing was sent early.")
    check(result == nil, "a short dictation with nothing sent early goes as one request")
}

// A decimal is not the end of a sentence.
let decimal = EnhancementFastPath.pieces("Okay and now move this 4.5 hours from 4.30 to 10 which includes like a one hour dinner break. That is all I want.")
check(!(decimal ?? []).contains { $0.text.hasSuffix(" 4.") || $0.text.hasPrefix("5 hours") }, "sentence routing does not split 4.5")

// The speaker's own mishearing list.
let heard = ["clawed": "Claude", "cloud code": "Claude Code", "clod": "Claude"]
check(PersonalReplacements.apply(to: "Make a clawed artifact right now.", rules: heard) == "Make a Claude artifact right now.", "a listed mishearing is replaced")
check(PersonalReplacements.apply(to: "open Cloud  code and ask clod", rules: heard) == "open Claude Code and ask Claude", "phrases and capitals are handled")
check(PersonalReplacements.apply(to: "the clods and the cloud", rules: heard) == "the clods and the cloud", "only whole listed words change")

// A second listen is only trusted when it is about as long as the first.
check(ShortClipSpeech.accepts(second: "Okay, got it. Now you can give me questions.", first: "Okay, Gordon, now you can give me questions."), "second listen with similar length is used")
check(ShortClipSpeech.accepts(second: "Put TBD fund in community.", first: "Put uh TBD fund in community."), "second listen may drop fillers")
check(!ShortClipSpeech.accepts(second: "Thank you.", first: ""), "second listen on silence is ignored")
check(!ShortClipSpeech.accepts(second: "Thank you.", first: "Where was the deck that we sent to them last week"), "second listen that drops most words is ignored")
check(!ShortClipSpeech.accepts(second: "So the next one is the one. So the next one is the one. So the next one is the one.", first: "Go to the next one."), "second listen that invents text is ignored")

// Whisper's audio window is fitted to the clip, never below the floor.
check(ShortClipSpeech.audioWindow(seconds: 5, floor: 800) == 800, "a short clip uses the floor window")
check(ShortClipSpeech.audioWindow(seconds: 18, floor: 800) == 1050, "a longer clip gets a fitted window")
check(ShortClipSpeech.audioWindow(seconds: 28, floor: 800) == 0, "a clip near 30 s uses the full window")
check(ShortClipSpeech.audioWindow(seconds: 5, floor: 0) == 0, "no floor means the full window")

// Long recordings are cut at the quietest point 10 to 20 seconds after the last cut.
func tone(seconds: Double, level: Int16) -> Data {
    var data = Data()
    for index in 0..<Int(seconds * 16_000) {
        let sample = index % 2 == 0 ? level : -level
        withUnsafeBytes(of: sample.littleEndian) { data.append(contentsOf: $0) }
    }
    return data
}
let speech = tone(seconds: 14, level: 3000) + tone(seconds: 0.6, level: 20) + tone(seconds: 10, level: 3000)
let cut = PieceCutter.nextCut(in: speech, from: 0)
check(cut != nil && abs(Double(cut!) / 32_000 - 14.3) < 0.3, "cut lands in the pause")
check((cut ?? 1) % 2 == 0, "cut is on a sample boundary")
check(PieceCutter.nextCut(in: tone(seconds: 19, level: 3000), from: 0) == nil, "no cut until 20 seconds are recorded")
check(PieceCutter.nextCut(in: speech, from: cut ?? 0) == nil, "no second cut until 20 more seconds follow")

print(failures == 0 ? "All routing checks passed." : "\(failures) routing check(s) failed.")
exit(failures == 0 ? 0 : 1)
