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

print(failures == 0 ? "All routing checks passed." : "\(failures) routing check(s) failed.")
exit(failures == 0 ? 0 : 1)
